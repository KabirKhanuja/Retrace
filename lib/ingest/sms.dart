import 'package:flutter/services.dart';

import '../model/signal.dart';

/// One text as the phone stores it. [sent] is true for the sent box.
class SmsRaw {
  const SmsRaw({required this.address, required this.body, required this.time, this.sent = false, this.id});
  final String address;
  final String body;
  final DateTime time;
  final bool sent;
  final String? id;
}

/// What a known sender is, which decides the rules that apply to it.
enum _Cat { bank, food, shop, ride, train, air, transit, tickets, health, app }

/// Text messages (SMS) on this phone. Only evidence-like texts are kept:
/// payments, orders, rides, tickets, sign-ins and texts from real numbers.
/// Promotions and service noise are dropped. Message bodies are never logged
/// and one-time codes are never stored.
class Sms {
  static const _ch = MethodChannel('retrace/device');

  /// Origin on every SMS signal, so they can be told apart from WhatsApp.
  static const origin = 'SMS';

  /// Reads texts between [from] and [to] and keeps the useful ones.
  /// Throws PlatformException(code: 'no_access') when READ_SMS is refused.
  static Future<List<Signal>> read(DateTime from, DateTime to) async {
    final raw = await _ch.invokeListMethod<Map>('sms', {'from': from.millisecondsSinceEpoch, 'to': to.millisecondsSinceEpoch});
    return classify([
      for (final e in raw ?? const <Map>[])
        SmsRaw(
          id: e['id'] as String?,
          address: (e['address'] as String?) ?? '',
          body: (e['body'] as String?) ?? '',
          time: DateTime.fromMillisecondsSinceEpoch((e['date'] as num).toInt()),
          sent: e['type'] == 2,
        ),
    ]);
  }

  /// Turns raw texts into signals, oldest first. Pure, so it is testable.
  static List<Signal> classify(Iterable<SmsRaw> texts) => [for (final t in texts) ?one(t)]..sort((a, b) => a.time.compareTo(b.time));

  /// One text to one signal, or null when it is not evidence of anything.
  static Signal? one(SmsRaw m) {
    final body = m.body.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (body.isEmpty) return null;
    final h = _Header.of(m.address);
    final svc = _service(h, body);

    Signal make(String title, {String? detail, String? place}) => Signal(
      id: 'sms-${m.id ?? '${m.time.millisecondsSinceEpoch}-${m.address.hashCode & 0xffff}'}',
      kind: SignalKind.message,
      time: m.time,
      title: title,
      detail: detail,
      place: place,
      timeSource: TimeSource.smsReceived,
      origin: origin,
    );

    // One-time codes: evidence of a sign-in or a payment, never the code itself.
    if (_otp.hasMatch(body)) {
      if (svc?.cat == _Cat.ride && _rideWords.hasMatch(body)) return make('Booked a ride on ${svc!.name}', detail: svc.name);
      if (svc == null) return null;
      if (_txnWords.hasMatch(body)) {
        final at = _merchant(body, debit: true);
        return make(at == null ? 'Approved a payment' : 'Approved a payment at $at', detail: '${svc.name}: one-time code, not stored');
      }
      return make('Signed in to ${svc.name}', detail: '${svc.name}: one-time code, not stored');
    }

    // A real phone number: a person, unless it is plain spam.
    if (h.isNumber) {
      if (_spam.hasMatch(body)) return null;
      final who = maskNumber(m.address);
      return m.sent ? make('Sent a text to $who', detail: '"${_clip(body)}"') : make('Message from $who', detail: '$who: "${_clip(body)}"');
    }
    if (m.sent || h.promo) return null;

    final pay = _payment(body, h, svc);
    if (pay != null) return make(pay.title, detail: pay.detail);

    if (_promo.hasMatch(body) && !_confirmed.hasMatch(body)) return null;

    final r = switch (svc?.cat) {
      _Cat.food || _Cat.shop => _order(body, svc!.name),
      _Cat.ride => _ride(body, svc!.name),
      _Cat.train => _train(body),
      _Cat.air => _flight(body, svc!.name),
      _Cat.transit => _transit(body, svc!.name),
      _ => null,
    };
    final rest = r ?? (_train(body) ?? _tickets(body, svc?.name) ?? _appointment(body, svc?.name) ?? _pass(body, svc?.name));
    if (rest == null) return null;
    return make(rest.title, detail: rest.detail, place: rest.place);
  }

  /// "+91 98xxx xx210": country code and the ends kept, the middle hidden.
  static String maskNumber(String address) {
    var d = address.replaceAll(RegExp(r'\D'), '');
    var cc = '';
    if (d.length == 12 && d.startsWith('91')) {
      cc = '+91 ';
      d = d.substring(2);
    } else if (d.length == 11 && d.startsWith('0')) {
      d = d.substring(1);
    } else if (address.trim().startsWith('+') && d.length > 10) {
      cc = '+${d.substring(0, d.length - 10)} ';
      d = d.substring(d.length - 10);
    }
    if (d.length < 6) return '$cc$d';
    final masked = '${d.substring(0, 2)}${'x' * (d.length - 5)}${d.substring(d.length - 3)}';
    return d.length == 10 ? '$cc${masked.substring(0, 5)} ${masked.substring(5)}' : '$cc$masked';
  }

  // ------------------------------------------------------------------ rules

  /// Known senders. DLT headers look like "VM-HDFCBK-S"; the middle part is
  /// matched against [header], and the body against [word] as a fallback.
  static final _services = <({RegExp header, RegExp? word, String name, _Cat cat})>[
    for (final (h, w, n, c) in const [
      (r'^HDFC', null, 'HDFC Bank', _Cat.bank),
      (r'SBI|^SBIN', null, 'SBI', _Cat.bank),
      (r'^ICICI', null, 'ICICI Bank', _Cat.bank),
      (r'^AXIS', null, 'Axis Bank', _Cat.bank),
      (r'^KOTAK', null, 'Kotak Bank', _Cat.bank),
      (r'^PNB', null, 'PNB', _Cat.bank),
      (r'^BOB|^BARODA', null, 'Bank of Baroda', _Cat.bank),
      (r'^CANBNK', null, 'Canara Bank', _Cat.bank),
      (r'^UNION', null, 'Union Bank', _Cat.bank),
      (r'^IDFC', null, 'IDFC First Bank', _Cat.bank),
      (r'^INDUS', null, 'IndusInd Bank', _Cat.bank),
      (r'^YESBNK|^YESBK', null, 'Yes Bank', _Cat.bank),
      (r'^FEDBNK', null, 'Federal Bank', _Cat.bank),
      (r'^PAYTM', r'paytm', 'Paytm', _Cat.bank),
      (r'^AIRBNK|^AIRTEL', null, 'Airtel', _Cat.bank),
      (r'PHONPE|PHONEPE', r'phonepe', 'PhonePe', _Cat.app),
      (r'^GPAY|GOOGLE', r'google pay|\bgoogle\b', 'Google', _Cat.app),
      (r'^CRED', r'\bcred\b', 'CRED', _Cat.app),
      (r'SWIGGY|SWIGY', r'swiggy|instamart', 'Swiggy', _Cat.food),
      (r'ZOMATO', r'zomato', 'Zomato', _Cat.food),
      (r'ZEPTO', r'zepto', 'Zepto', _Cat.shop),
      (r'BLNKIT|BLINKT|BLINKIT', r'blinkit', 'Blinkit', _Cat.shop),
      (r'AMAZON|AMZN', r'amazon', 'Amazon', _Cat.shop),
      (r'FLPKRT|FLIPKT|FLIPKART', r'flipkart', 'Flipkart', _Cat.shop),
      (r'MYNTRA', r'myntra', 'Myntra', _Cat.shop),
      (r'BIGBSK|BGBSKT', r'bigbasket', 'BigBasket', _Cat.shop),
      (r'UBER', r'\buber\b', 'Uber', _Cat.ride),
      (r'^OLA', r'\bola\b', 'Ola', _Cat.ride),
      (r'RAPIDO', r'rapido', 'Rapido', _Cat.ride),
      (r'NAMMAY', r'namma yatri', 'Namma Yatri', _Cat.ride),
      (r'IRCTC', r'irctc', 'IRCTC', _Cat.train),
      (r'INDIGO|^IGOAIR|^6E', r'indigo', 'IndiGo', _Cat.air),
      (r'AIRIND|AIINDA|AIEXPR|AIXCNX', r'air india', 'Air India', _Cat.air),
      (r'AKASA', r'akasa', 'Akasa Air', _Cat.air),
      (r'SPICEJ', r'spicejet', 'SpiceJet', _Cat.air),
      (r'METRO|DMRC|MMOPL|MMRCL|BMRCL|PMRCL', r'\bmetro\b', 'Metro', _Cat.transit),
      (r'REDBUS', r'redbus', 'redBus', _Cat.transit),
      (r'MSRTC|KSRTC|TSRTC', null, 'State bus', _Cat.transit),
      (r'BMSHOW|BKMYSH|BMYSHW', r'bookmyshow', 'BookMyShow', _Cat.tickets),
      (r'DSTRCT', r'\bdistrict\b', 'District', _Cat.tickets),
      (r'^PVR', r'\bpvr\b', 'PVR', _Cat.tickets),
      (r'PRACTO', r'practo', 'Practo', _Cat.health),
      (r'APOLLO', r'apollo', 'Apollo', _Cat.health),
      (r'WHTSAP|WHATSAPP', r'whatsapp', 'WhatsApp', _Cat.app),
      (r'INSTAG|META', r'instagram', 'Instagram', _Cat.app),
      (r'UIDAI|AADHAR', r'aadhaar', 'Aadhaar', _Cat.app),
      (r'DIGILK', r'digilocker', 'DigiLocker', _Cat.app),
    ])
      (header: RegExp(h), word: w == null ? null : RegExp(w, caseSensitive: false), name: n, cat: c),
  ];

  static ({String name, _Cat cat})? _service(_Header h, String body) {
    if (!h.isNumber) {
      for (final s in _services) {
        if (s.header.hasMatch(h.id)) return (name: s.name, cat: s.cat);
      }
    }
    for (final s in _services) {
      if (s.word?.hasMatch(body) ?? false) return (name: s.name, cat: s.cat);
    }
    return null;
  }

  static final _otp = RegExp(r'\b(otp|one[- ]?time (password|code)|verification code|login code|security code|code is|is your code)\b', caseSensitive: false);
  static final _txnWords = RegExp(r'\b(txn|transaction|payment|purchase|pay)\b', caseSensitive: false);
  static final _spam = RegExp(r'\b(won|winner|lottery|lucky draw|loan|pre-?approved|kyc|claim now|reward points|cashback|bit\.ly)\b', caseSensitive: false);
  static final _promo = RegExp(
    r'\b(sale|offers?|discount|cashback|coupon|promo|recharge now|loans?|win|won|hurry|limited (time|period)|unsubscribe|opt[- ]?out|deals?|upto|exclusive|congratulations|lucky|rewards?|subscribe)\b|(?<!toll )\bfree\b|\d+\s*%\s*off|% off',
    caseSensitive: false,
  );
  static final _confirmed = RegExp(
    r'\b(delivered|out for delivery|order (is |has been )?(placed|confirmed)|pnr|booking (id|confirmed|is confirmed)|appointment|trip (is )?completed|ticket (is )?confirmed)\b',
    caseSensitive: false,
  );

  // --------------------------------------------------------------- payments
  static final _amount = RegExp(r'(?:\brs\.?|\binr|₹)\s*([\d,]+(?:\.\d{1,2})?)', caseSensitive: false);
  static final _amountBare = RegExp(r'\b(?:debited|credited)\s+(?:by|with|for)\s+([\d,]+(?:\.\d{1,2})?)\b', caseSensitive: false);
  static final _bankish = RegExp(r'\b(a/c|a/c\.|acct|account|card|upi|vpa|bank|neft|imps|rtgs|atm)\b|a/c', caseSensitive: false);
  static final _debit = RegExp(r'\b(debited|spent|paid|sent|withdrawn|purchase)\b', caseSensitive: false);
  static final _credit = RegExp(r'\b(credited|received|deposited|refund(ed)?)\b', caseSensitive: false);
  static final _notDone = RegExp(
    r'\b(will be|due|requested|request|collect|failed|declined|unsuccessful|pre-?approved|eligible|won|lottery|reminder)\b',
    caseSensitive: false,
  );

  static ({String title, String detail})? _payment(String body, _Header h, ({String name, _Cat cat})? svc) {
    final isBank = svc?.cat == _Cat.bank;
    if (!isBank && !_bankish.hasMatch(body)) return null;
    if (_notDone.hasMatch(body) || _spam.hasMatch(body)) return null;
    final d = _debit.firstMatch(body), c = _credit.firstMatch(body);
    if (d == null && c == null) return null;
    final debit = c == null || (d != null && d.start < c.start);
    final raw = (_amount.firstMatch(body) ?? _amountBare.firstMatch(body))?.group(1);
    final value = raw == null ? null : double.tryParse(raw.replaceAll(',', ''));
    if (value == null || value <= 0) return null;
    final amt = '₹${inr(value)}';
    final who = _merchant(body, debit: debit) ?? (svc != null && !isBank ? svc.name : null);
    final via = [
      if (isBank) svc!.name else if (svc != null) svc.name else 'Bank',
      if (RegExp(r'\bupi\b|vpa', caseSensitive: false).hasMatch(body)) 'UPI' else if (RegExp(r'\bcard\b', caseSensitive: false).hasMatch(body)) 'card',
    ].join(' ');
    final String title;
    if (!debit) {
      final refund = RegExp(r'\brefund', caseSensitive: false).hasMatch(body);
      title = refund ? 'Refund of $amt${who == null ? '' : ' from $who'}' : 'Received $amt${who == null ? '' : ' from $who'}';
    } else if (RegExp(r'\batm\b|withdrawn|cash withdrawal', caseSensitive: false).hasMatch(body)) {
      title = 'Withdrew $amt in cash';
    } else if (RegExp(r'\bspent\b|\bcard\b', caseSensitive: false).hasMatch(body) && who != null) {
      title = 'Spent $amt at $who';
    } else {
      title = 'Paid $amt${who == null ? '' : ' to $who'}';
    }
    return (title: title, detail: via);
  }

  /// Payee or merchant, best effort: "at SWIGGY", "To CANTEEN", "; SWIGGY
  /// credited", "from VPA rahul.k@okaxis". Account numbers are refused.
  static String? _merchant(String body, {required bool debit}) {
    const stop = r'(?=\s+(?:on|via|ref|refno|upi|txn|avl|bal|dated|at|for)\b|\s*[.,;(]|\s+\d|$)';
    final vpa = RegExp(debit ? r'\b(?:to|at)\s+(?:vpa\s+)?([\w.\-]+@[a-z]+)' : r'\b(?:from|by)\s+(?:vpa\s+)?([\w.\-]+@[a-z]+)', caseSensitive: false);
    final pats = [
      vpa,
      ...debit
          ? [
              RegExp(r';\s*([^;]+?)\s+credited', caseSensitive: false),
              RegExp(r'\bat\s+(?:vpa\s+)?([A-Za-z@][\w@.&\x27\- ]{1,40}?)' + stop, caseSensitive: false),
              RegExp(r'\b(?:to|trf to)\s+(?:vpa\s+)?([A-Za-z@][\w@.&\x27\- ]{1,40}?)' + stop, caseSensitive: false),
            ]
          : [RegExp(r'\b(?:from|by)\s+(?:vpa\s+)?([A-Za-z][\w@.&\x27\- ]{1,40}?)' + stop, caseSensitive: false)],
    ];
    for (final p in pats) {
      for (final m in p.allMatches(body)) {
        final name = _pretty(m.group(1)!);
        if (name != null) return name;
      }
    }
    return null;
  }

  static final _notAName = RegExp(
    r'\b(a/c|acct|account|bank|card|your|you|ur|mobile|number|upi|ref|xx|sms|block|dispute|call|customer|care|us|self)\b|^\W',
    caseSensitive: false,
  );

  /// "SWIGGY" -> Swiggy, "rahul.k@okaxis" -> Rahul K. Null for anything that
  /// looks like an account, a code or boilerplate.
  static String? _pretty(String s) {
    var t = s.trim();
    if (t.contains('@')) t = t.split('@').first.replaceAll(RegExp(r'[._\-]+'), ' ');
    if (RegExp(r'\d{3,}').hasMatch(t) || _notAName.hasMatch(t)) return null;
    t = t.replaceAll(RegExp(r'\b(pvt|private|ltd|limited|llp|india|ind)\b\.?', caseSensitive: false), '').trim();
    if (t.length < 2) return null;
    for (final svc in _services) {
      if (svc.word?.hasMatch(t) ?? false) return svc.name;
    }
    return t
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w.length <= 1 ? w.toUpperCase() : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
        .join(' ');
  }

  /// Indian digit grouping: 1250 -> "1,250", 125000 -> "1,25,000".
  static String inr(double v) {
    final whole = v.truncate();
    final paise = ((v - whole) * 100).round();
    var s = whole.toString();
    if (s.length > 3) {
      final head = s.substring(0, s.length - 3), tail = s.substring(s.length - 3);
      final parts = <String>[];
      for (var i = head.length; i > 0; i -= 2) {
        parts.insert(0, head.substring(i - 2 < 0 ? 0 : i - 2, i));
      }
      s = '${parts.join(',')},$tail';
    }
    return paise == 0 ? s : '$s.${paise.toString().padLeft(2, '0')}';
  }

  // ------------------------------------------------------- orders and rides
  static _Hit? _order(String body, String name) {
    final from = RegExp(r'order from ([A-Z][\w&\x27 ]{1,30}?)(?=\s+(?:is|has|was|will)\b|[.,!])').firstMatch(body)?.group(1);
    final item = RegExp('["“‘]([^"”’]{3,60})["”’]').firstMatch(body)?.group(1);
    final what = from ?? item;
    final detail = what == null ? name : '$name: $what';
    bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(body);
    if (has(r'\bcancel')) return _Hit('Cancelled an order on $name', detail);
    if (has(r'(will be|to be|being) delivered|out for delivery|on (its|the) way|arriving|picked up')) return _Hit('$name order on the way', detail);
    if (has(r'\bdelivered\b')) return _Hit('Delivered by $name', detail);
    if (has(r'\b(shipped|dispatched)\b')) return _Hit('$name order shipped', detail);
    if (has(r'\border\b.*\b(placed|confirmed|received|accepted)\b|thank(s| you) for (your )?order|\bordered\b')) return _Hit('Ordered from $name', detail);
    return null;
  }

  static final _rideWords = RegExp(r'\b(ride|trip|driver|captain|pickup|pick-up|cab|auto|bike)\b', caseSensitive: false);

  static _Hit? _ride(String body, String name) {
    bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(body);
    final fare = _amount.firstMatch(body)?.group(1);
    final value = fare == null ? null : double.tryParse(fare.replaceAll(',', ''));
    final detail = value == null ? name : '$name: fare ₹${inr(value)}';
    if (has(r'\bcancel')) return _Hit('Cancelled a ride on $name', name);
    if (has(r'(trip|ride) (is |has been )?(completed|ended)|thanks for (riding|travell?ing)|total fare|you paid|receipt|invoice')) {
      return _Hit('Finished a ride on $name', detail);
    }
    if (_rideWords.hasMatch(body) || has(r'\b(booked|confirmed|arriving|is here|on the way)\b')) return _Hit('Booked a ride on $name', detail);
    return null;
  }

  // ---------------------------------------------------------------- travel
  /// Station and airport codes for the cities people travel between most.
  static const _cities = {
    'CSMT': 'Mumbai',
    'CSTM': 'Mumbai',
    'LTT': 'Mumbai',
    'MMCT': 'Mumbai',
    'BCT': 'Mumbai',
    'DR': 'Mumbai',
    'BDTS': 'Mumbai',
    'BOM': 'Mumbai',
    'PUNE': 'Pune',
    'PNQ': 'Pune',
    'NDLS': 'Delhi',
    'NZM': 'Delhi',
    'DLI': 'Delhi',
    'ANVT': 'Delhi',
    'DEL': 'Delhi',
    'SBC': 'Bengaluru',
    'YPR': 'Bengaluru',
    'SMVB': 'Bengaluru',
    'BLR': 'Bengaluru',
    'MAS': 'Chennai',
    'MS': 'Chennai',
    'MAA': 'Chennai',
    'HWH': 'Kolkata',
    'SDAH': 'Kolkata',
    'KOAA': 'Kolkata',
    'CCU': 'Kolkata',
    'SC': 'Hyderabad',
    'HYB': 'Hyderabad',
    'KCG': 'Hyderabad',
    'HYD': 'Hyderabad',
    'ADI': 'Ahmedabad',
    'AMD': 'Ahmedabad',
    'JP': 'Jaipur',
    'JAI': 'Jaipur',
    'LKO': 'Lucknow',
    'NGP': 'Nagpur',
    'BPL': 'Bhopal',
    'MAO': 'Goa',
    'GOI': 'Goa',
    'GOX': 'Goa',
    'ERS': 'Kochi',
    'COK': 'Kochi',
  };

  static String _city(String code) => _cities[code] ?? code;

  static _Hit? _train(String body) {
    final pnr = RegExp(r'PNR\s*(?:no\.?|number)?\s*[:\-]?\s*(\d{10})', caseSensitive: false).firstMatch(body)?.group(1);
    if (pnr == null || !RegExp(r'\b(TRN|train|DOJ|IRCTC|coach|berth)\b', caseSensitive: false).hasMatch(body)) return null;
    final trn = RegExp(r'\b(?:TRN|train(?: no\.?)?)\s*[:\-]?\s*(\d{5})', caseSensitive: false).firstMatch(body)?.group(1);
    final route = RegExp(r'\b([A-Z]{2,5})\s*-\s*([A-Z]{2,5})\b').firstMatch(body);
    final doj = RegExp(r'DOJ\s*[:\-]?\s*([\d][\d\-/]{5,9})', caseSensitive: false).firstMatch(body)?.group(1);
    final to = route == null ? '' : ' to ${_city(route.group(2)!)}';
    final parts = [if (trn != null) 'train $trn', if (route != null) 'from ${_city(route.group(1)!)}', if (doj != null) 'travel $doj'];
    final detail = parts.isEmpty ? 'IRCTC' : 'IRCTC: ${parts.join(', ')}';
    if (RegExp(r'\bcancel', caseSensitive: false).hasMatch(body)) return _Hit('Cancelled train ticket PNR $pnr$to', detail);
    return _Hit('Train ticket PNR $pnr$to', detail);
  }

  static _Hit? _flight(String body, String name) {
    bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(body);
    final route = RegExp(r'\b([A-Z]{3})\s*(?:-|to)\s*([A-Z]{3})\b').firstMatch(body);
    final to = route == null ? '' : ' to ${_city(route.group(2)!)}';
    final detail = route == null ? name : '$name: from ${_city(route.group(1)!)}';
    if (has(r'\bcancel')) return _Hit('$name flight cancelled', name);
    if (has(r'check(ed)?[- ]?in|boarding')) return _Hit('Checked in for $name flight$to', detail);
    if (has(r'\b(pnr|booking|booked|confirmed|itinerary)\b')) return _Hit('Booked a $name flight$to', detail);
    return null;
  }

  static _Hit? _transit(String body, String name) {
    bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(body);
    if (has(r'\bmetro\b') && has(r'\b(ticket|qr|journey|trip|entry|exit)\b')) return _Hit('Bought a metro ticket', name);
    if (has(r'\b(ticket|booking|boarding|seat)\b') && has(r'\b(confirmed|booked|successful)\b')) return _Hit('Booked a bus ticket on $name', name);
    return null;
  }

  // -------------------------------------------------- bookings and events
  static _Hit? _tickets(String body, String? svc) {
    bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(body);
    final movie = svc == 'BookMyShow' || svc == 'District' || svc == 'PVR' || has(r'\b(movie|cinema|screen \d|audi)\b');
    if (!movie || !has(r'\b(booking|booked|confirmed|tickets?|seats?)\b')) return null;
    final m = RegExp(r'(?:for|:)\s+([^,:;]+?)\s+(?:\([^)]*\)\s+)?at\s+([^,;]+?)\s+on\b').firstMatch(body);
    final show = m?.group(1)?.trim(), venue = m?.group(2)?.trim();
    final from = svc ?? 'Tickets';
    return _Hit(show == null ? 'Booked movie tickets' : 'Booked tickets for $show', venue == null ? from : '$from: $venue', venue);
  }

  static _Hit? _appointment(String body, String? svc) {
    if (!RegExp(r'\bappointment\b', caseSensitive: false).hasMatch(body) ||
        !RegExp(r'\b(confirmed|booked|scheduled|fixed)\b', caseSensitive: false).hasMatch(body)) {
      return null;
    }
    final dr = RegExp(r'\b(Dr\.?\s?[A-Z][a-zA-Z]+(?:\s[A-Z][a-zA-Z]+)?)').firstMatch(body)?.group(1);
    final at = RegExp(r'\bat\s+([A-Z][^,.;]{2,40}?)(?=\s+on\b|\s+at\b|[,.;]|$)').firstMatch(body)?.group(1)?.trim();
    final place = at != null && !RegExp(r'^\d|\b(am|pm)\b', caseSensitive: false).hasMatch(at) ? at : null;
    final from = svc ?? 'Appointment';
    return _Hit(dr == null ? 'Booked an appointment' : 'Booked an appointment with $dr', place == null ? from : '$from: $place', place);
  }

  static _Hit? _pass(String body, String? svc) {
    if (!RegExp(r'\b(pass|ticket|registration|rsvp|entry)\b', caseSensitive: false).hasMatch(body) ||
        !RegExp(r'\b(confirmed|successful|booked|registered)\b', caseSensitive: false).hasMatch(body)) {
      return null;
    }
    final event =
        RegExp(r'\bfor\s+([A-Z][^,.;]{2,50}?)\s+(?:is|has been|was)\s+(?:confirmed|successful)').firstMatch(body)?.group(1) ??
        RegExp(r'registered for\s+([A-Z][^,.;]{2,50}?)(?=[,.;!]|\s+on\b|$)').firstMatch(body)?.group(1);
    return _Hit(event == null ? 'Got an event pass' : 'Got a pass for $event', svc ?? 'Event');
  }

  static String _clip(String s) => s.length <= 140 ? s : '${s.substring(0, 139).trimRight()}…';
}

/// A matched rule: what happened, a short "Sender: info" detail, maybe a place.
class _Hit {
  const _Hit(this.title, this.detail, [this.place]);
  final String title;
  final String detail;
  final String? place;
}

/// The sender of a text: a phone number, or a DLT header like "VM-HDFCBK-S"
/// (operator prefix, sender id, and a type suffix where P means promotion).
class _Header {
  const _Header(this.id, {this.isNumber = false, this.promo = false});
  final String id;
  final bool isNumber;
  final bool promo;

  static _Header of(String address) {
    final a = address.trim().toUpperCase();
    final digits = a.replaceAll(RegExp(r'[\s\-+()]'), '');
    if (RegExp(r'^\d{8,15}$').hasMatch(digits)) return _Header(digits, isNumber: true);
    final m = RegExp(r'^(?:[A-Z]{2}-)?([A-Z0-9]{3,9})(?:-([STPG]))?$').firstMatch(a);
    return m == null ? _Header(a) : _Header(m.group(1)!, promo: m.group(2) == 'P');
  }
}
