/// One-time codes ("Your code is 482913"): finding the code in a text so
/// it can be copied with one tap. Found on the phone, by the words of
/// the text alone.
///
/// The same rules are on the Android side (Codes.kt), where they serve
/// the notification's "Copy" button while the app is locked. A change
/// here belongs there too.
abstract final class Codes {
  // A word that says the text carries a code. Whole words only:
  // "barcode" and "opinion" say nothing.
  static final RegExp _word = RegExp(
    '(?<![a-z])(codes?|otp|passcodes?|passwords?|pin|verif[a-z]*|'
    'one[- ]time)(?![a-z])'
    '|(?<![א-ת])[הבלשומכו]{0,2}קוד(?![א-ת])|סיסמ|אימות',
    caseSensitive: false,
  );

  // The code itself: four to eight digits, or three and three ("123-456").
  static final RegExp _number = RegExp(
    r'(?<!\d)(\d{3}[- ]\d{3}|\d{4,8})(?!\d)',
  );

  static final RegExp _digit = RegExp(r'\d');
  static const String _joints = '.,/:- ';
  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);
  static const String _moneyBefore = '₪\$€£*#';
  static const List<String> _moneyAfter = <String>[
    '₪',
    'ש"ח',
    'ש״ח',
    'שח',
    'nis',
    'usd',
    'eur',
    '%',
    '\$',
    '€',
    '£',
  ];

  /// The one-time code in [body], digits only, or null. A text has one
  /// when it says so ("code", "קוד", ...) and holds a number that isn't
  /// part of a date, a time, a price or a longer number; of several, the
  /// one nearest to that word.
  static String? find(String body) {
    if (body.length > 1000) return null;
    final List<RegExpMatch> words = _word.allMatches(body).toList();
    if (words.isEmpty) return null;
    String? best;
    int? bestGap;
    for (final RegExpMatch m in _number.allMatches(body)) {
      final String found = m[0]!;
      if (!_standsAlone(body, m.start, m.end)) continue;
      int gap = body.length;
      for (final RegExpMatch w in words) {
        final int g = w.end <= m.start
            ? m.start - w.end
            : w.start >= m.end
            ? w.start - m.end
            : 0;
        if (g < gap) gap = g;
      }
      if (bestGap == null || gap < bestGap) {
        bestGap = gap;
        best = found.replaceAll(RegExp(r'\D'), '');
      }
    }
    return best;
  }

  static bool _isDigit(String? c) => c != null && _digit.hasMatch(c);

  static bool _isLetter(String? c) => c != null && _letter.hasMatch(c);

  static String? _at(String s, int i) => i >= 0 && i < s.length ? s[i] : null;

  /// Not a piece of a date, a time, a price or a longer number.
  static bool _standsAlone(String body, int start, int end) {
    final String? before = _at(body, start - 1);
    final String? before2 = _at(body, start - 2);
    final String? after = _at(body, end);
    final String? after2 = _at(body, end + 1);
    // A piece of a longer word ("AB123456CD"): a code made of letters
    // and digits isn't one this finds, and half of it is worse than none.
    if (_isLetter(before) || _isLetter(after)) return false;
    // A group of a number written with spaces ("020 7946 0958").
    if (before != null && _joints.contains(before) && _isDigit(before2)) {
      return false;
    }
    if (after != null && _joints.contains(after) && _isDigit(after2)) {
      return false;
    }
    if (before == '+') return false;
    if (before != null && _moneyBefore.contains(before)) return false;
    if (before == ' ' && before2 != null && _moneyBefore.contains(before2)) {
      return false;
    }
    final String rest = body.substring(end).trimLeft().toLowerCase();
    return !_moneyAfter.any(rest.startsWith);
  }
}
