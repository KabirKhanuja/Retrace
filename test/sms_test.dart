import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/ingest/sms.dart';
import 'package:lifecache/model/signal.dart';

void main() {
  final t = DateTime(2026, 12, 5, 13, 2);
  Signal? one(String address, String body, {bool sent = false}) =>
      Sms.one(SmsRaw(address: address, body: body, time: t, sent: sent));

  group('payments', () {
    test('HDFC UPI debit names the payee', () {
      final s = one('VM-HDFCBK-S',
          'Sent Rs.120.00 From HDFC Bank A/C *1234 To CANTEEN On 05/12/26 Ref 433912345678 Not You? Call 18002586161/SMS BLOCK UPI to 7308080808')!;
      expect(s.title, 'Paid ₹120 to Canteen');
      expect(s.detail, 'HDFC Bank UPI');
      expect(s.kind, SignalKind.message);
      expect(s.origin, Sms.origin);
      expect(s.detail, isNot(contains('1234')));
    });

    test('SBI UPI debit without a currency sign', () {
      final s = one('AD-SBIUPI',
          'Dear UPI user A/C X1234 debited by 120.0 on date 05Dec26 trf to CANTEEN Refno 433912345678. If not u? call 1800111109. -SBI')!;
      expect(s.title, 'Paid ₹120 to Canteen');
      expect(s.detail, 'SBI UPI');
    });

    test('ICICI debit picks the credited merchant', () {
      final s = one('JD-ICICIB-S',
          'ICICI Bank Acct XX123 debited for Rs 349.00 on 05-Dec-26; SWIGGY credited. UPI:433912345678. Call 18002662 for dispute. SMS BLOCK 123 to 9215676766.')!;
      expect(s.title, 'Paid ₹349 to Swiggy');
      expect(s.detail, 'ICICI Bank UPI');
    });

    test('card spend reads as spent at a merchant', () {
      final s = one('VM-HDFCBK', 'Rs.1250.50 spent on HDFC Bank Card x1234 at SWIGGY on 2026-12-05:13:02:11. Not you? Call 18002586161')!;
      expect(s.title, 'Spent ₹1,250.50 at Swiggy');
    });

    test('UPI credit from a VPA', () {
      final s = one('VM-HDFCBK-S',
          'Credit Alert! Rs.500.00 credited to HDFC Bank A/c XX1234 on 05-12-26 from VPA rahul.k@okaxis (UPI 433912345678)')!;
      expect(s.title, 'Received ₹500 from Rahul K');
    });

    test('collect requests and autopay notices are not payments', () {
      expect(one('VM-HDFCBK', 'Rahul has requested Rs.500 from you on UPI. Pay or decline in your app.'), isNull);
      expect(one('VM-HDFCBK', 'Rs 199 will be debited from your A/c XX1234 on 10-Dec for Netflix autopay.'), isNull);
    });

    test('Indian digit grouping', () {
      expect(Sms.inr(125000), '1,25,000');
      expect(Sms.inr(999), '999');
    });
  });

  group('orders, rides and travel', () {
    test('Swiggy order', () {
      final s = one('JD-SWIGGY-T', 'Your order from Burger King is confirmed and will reach you in 30 mins. Track: swig.gy/abc')!;
      expect(s.title, 'Ordered from Swiggy');
      expect(s.detail, 'Swiggy: Burger King');
    });

    test('Amazon delivery', () {
      final s = one('AX-AMAZON', 'Delivered: "boAt Airdopes 141" Your package was delivered. Track at amzn.in/d/x')!;
      expect(s.title, 'Delivered by Amazon');
    });

    test('Uber ride OTP becomes a ride, not a code', () {
      final s = one('VK-UBERIN', 'Your Uber OTP is 4821. Your driver Ramesh is arriving in a white Swift.')!;
      expect(s.title, 'Booked a ride on Uber');
      expect('${s.title}${s.detail}', isNot(contains('4821')));
    });

    test('Uber trip receipt', () {
      final s = one('VK-UBERIN', 'Thanks for riding with Uber. Total fare Rs 212.00 paid by cash.')!;
      expect(s.title, 'Finished a ride on Uber');
      expect(s.detail, 'Uber: fare ₹212');
    });

    test('IRCTC PNR names the destination', () {
      final s = one('VM-IRCTCI', 'PNR:4512345678,TRN:12127,DOJ:08-12-26,SL,PUNE-CSMT,Dep:06:15,S5 32,Fare:235,SC Ch:0+PG Ch:0. -IRCTC')!;
      expect(s.title, 'Train ticket PNR 4512345678 to Mumbai');
      expect(s.detail, 'IRCTC: train 12127, from Pune, travel 08-12-26');
    });

    test('movie tickets carry the venue as place', () {
      final s = one('VM-BMSHOW', 'Booking confirmed for Pushpa 2 (UA) at PVR Phoenix Mall on Sat, 07 Dec 06:30 PM. Seats: J10, J11.')!;
      expect(s.title, 'Booked tickets for Pushpa 2');
      expect(s.place, 'PVR Phoenix Mall');
    });

    test('clinic appointment', () {
      final s = one('VM-PRACTO', 'Your appointment with Dr. Mehta at Ruby Hall Clinic on 9 Dec, 11:00 AM is confirmed.')!;
      expect(s.title, 'Booked an appointment with Dr. Mehta');
      expect(s.place, 'Ruby Hall Clinic');
    });
  });

  group('codes, promotions and people', () {
    test('sign-in OTP keeps the service and drops every digit', () {
      final s = one('VM-SWIGGY', '483920 is your OTP to log in to Swiggy. Do not share it with anyone.')!;
      expect(s.title, 'Signed in to Swiggy');
      expect('${s.title}${s.detail}', isNot(contains(RegExp(r'\d'))));
    });

    test('OTP from an unknown service is dropped', () {
      expect(one('VM-XYZABC', '483920 is your verification code.'), isNull);
    });

    test('promotions are dropped', () {
      expect(one('VM-SWIGGY-P', 'Craving pizza? Get 60% off on your next order. Order now!'), isNull);
      expect(one('AX-AIRTEL', 'Recharge now with Rs 299 and get unlimited calls! Offer valid till Sunday.'), isNull);
      expect(one('VM-HDFCBK', 'Congratulations! You are pre-approved for a loan of Rs 5,00,000. Click to apply.'), isNull);
      expect(one('VM-ZOMATO', 'Weekend sale is live! Flat Rs 100 off. T&C apply.'), isNull);
    });

    test('a text from a person masks the number', () {
      final s = one('+919876543210', 'Reached the canteen, where are you?')!;
      expect(s.title, 'Message from +91 98xxx xx210');
      expect(s.detail, '+91 98xxx xx210: "Reached the canteen, where are you?"');
      expect(s.title, isNot(contains('76543')));
    });

    test('a sent text', () {
      final s = one('9876543210', 'Coming in 10 min', sent: true)!;
      expect(s.title, 'Sent a text to 98xxx xx210');
      expect(s.detail, '"Coming in 10 min"');
    });

    test('long bodies are clipped', () {
      final s = one('+919876543210', 'a' * 400)!;
      expect(s.detail!.length, lessThan(160));
    });

    test('classify drops noise and sorts by time', () {
      final out = Sms.classify([
        SmsRaw(address: '+919876543210', body: 'later', time: t.add(const Duration(hours: 1))),
        SmsRaw(address: 'VM-JIOINF', body: 'You have used 90% of your daily data.', time: t),
        SmsRaw(address: 'VM-HDFCBK', body: 'Sent Rs.50.00 From HDFC Bank A/C *1234 To TEA STALL On 05/12/26', time: t),
      ]);
      expect(out.map((s) => s.title), ['Paid ₹50 to Tea Stall', 'Message from +91 98xxx xx210']);
    });
  });
}
