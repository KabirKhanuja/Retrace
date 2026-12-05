/// Turns a natural question into a time window plus topic keywords.
/// Runs entirely on-device with plain rules, so it works offline and its
/// interpretation can be shown back to the user.
class ParsedQuery {
  const ParsedQuery({
    required this.from,
    required this.to,
    required this.keywords,
    required this.dateFound,
    required this.dateReading,
  });

  final DateTime from;
  final DateTime to;
  final List<String> keywords;

  /// False when no date phrase was found and we defaulted to today.
  final bool dateFound;

  /// How the date was read, e.g. "last Thursday".
  final String dateReading;
}

class QueryParser {
  static const _weekdays = [
    'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'
  ];
  static const _months = [
    'jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'
  ];
  static const _monthWords = {
    'jan', 'january', 'feb', 'february', 'mar', 'march', 'apr', 'april', 'may', 'jun', 'june',
    'jul', 'july', 'aug', 'august', 'sep', 'sept', 'september', 'oct', 'october', 'nov',
    'november', 'dec', 'december',
  };
  static const _stop = {
    'what', 'happened', 'happen', 'during', 'my', 'the', 'a', 'an', 'on', 'at', 'in', 'of',
    'last', 'this', 'past', 'did', 'do', 'i', 'me', 'was', 'were', 'show', 'tell', 'about',
    'when', 'where', 'how', 'and', 'to', 'for', 'from', 'with', 'day', 'today', 'yesterday',
    'before', 'after', 'week', 'reconstruct', 'is', 'it', 'go', 'went', 'whole',
  };

  static ParsedQuery parse(String query, DateTime now) {
    final q = query.toLowerCase();
    final today = DateTime(now.year, now.month, now.day);
    DateTime? day;
    DateTime? rangeEnd;
    var reading = '';

    if (q.contains('day before yesterday')) {
      day = today.subtract(const Duration(days: 2));
      reading = 'the day before yesterday';
    } else if (q.contains('yesterday')) {
      day = today.subtract(const Duration(days: 1));
      reading = 'yesterday';
    } else if (q.contains('today')) {
      day = today;
      reading = 'today';
    }

    if (day == null && RegExp(r'\blast week\b').hasMatch(q)) {
      final thisMonday = today.subtract(Duration(days: today.weekday - 1));
      day = thisMonday.subtract(const Duration(days: 7));
      rangeEnd = thisMonday;
      reading = 'last week (Mon–Sun)';
    }

    if (day == null) {
      final m = RegExp(r'\b(last|this|on|past)?\s*(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b')
          .firstMatch(q);
      if (m != null) {
        final mod = m.group(1);
        final wd = _weekdays.indexOf(m.group(2)!) + 1;
        var delta = (today.weekday - wd) % 7;
        if (delta == 0 && mod != 'this') delta = 7;
        day = today.subtract(Duration(days: delta));
        reading = '${mod == null ? '' : '$mod '}${_cap(m.group(2)!)}';
      }
    }

    if (day == null) {
      final a = RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)?\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*(?:,?\s+(\d{4}))?')
          .firstMatch(q);
      final b = RegExp(r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\s+(\d{1,2})(?:st|nd|rd|th)?\b(?:,?\s+(\d{4}))?')
          .firstMatch(q);
      int? d, mo, yr;
      if (a != null) {
        d = int.parse(a.group(1)!);
        mo = _months.indexOf(a.group(2)!) + 1;
        yr = int.tryParse(a.group(3) ?? '');
      } else if (b != null) {
        d = int.parse(b.group(2)!);
        mo = _months.indexOf(b.group(1)!) + 1;
        yr = int.tryParse(b.group(3) ?? '');
      }
      if (d != null && mo != null && d >= 1 && d <= 31) {
        DateTime candidate;
        if (yr != null) {
          candidate = DateTime(yr, mo, d);
        } else {
          candidate = DateTime(now.year, mo, d);
          if (candidate.isAfter(today)) candidate = DateTime(now.year - 1, mo, d);
        }
        day = candidate;
        reading = '$d ${_cap(_months[mo - 1])}${yr != null && yr != now.year ? ' $yr' : ''}';
      }
    }

    final found = day != null;
    day ??= today;
    if (!found) reading = 'today (no date in the question)';

    final keywords = RegExp(r'[a-z]+')
        .allMatches(q)
        .map((m) => m.group(0)!)
        .where((w) =>
            w.length > 2 &&
            !_stop.contains(w) &&
            !_weekdays.contains(w) &&
            !_monthWords.contains(w))
        .toList();

    // Up late: before 5 am, "today" still includes the day that just ended.
    var from = day;
    if (now.hour < 5 && day == today && rangeEnd == null) {
      from = today.subtract(const Duration(days: 1));
      reading = found ? 'today, including last night' : 'today and last night (no date in the question)';
    }

    return ParsedQuery(
      from: from,
      to: rangeEnd ?? day.add(const Duration(days: 1)),
      keywords: keywords,
      dateFound: found,
      dateReading: reading,
    );
  }

  /// Token-overlap score between question keywords and a title.
  /// Words match on a shared 5-letter stem so "presenting" hits "presentation".
  static int score(List<String> keywords, String title) {
    final words = RegExp(r'[a-z]+').allMatches(title.toLowerCase()).map((m) => m.group(0)!);
    var s = 0;
    for (final k in keywords) {
      if (words.any((w) => _stem(w) == _stem(k))) s++;
    }
    return s;
  }

  static String _stem(String w) => w.length <= 5 ? w : w.substring(0, 5);
  static String _cap(String s) => s[0].toUpperCase() + s.substring(1);
}
