/// A text cut down to the part around what was searched for.
class Excerpt {
  const Excerpt(this.before, this.match, this.after);

  /// What comes before the found words, the found words as the text has
  /// them, and what comes after. [match] is empty when the words aren't
  /// in the text.
  final String before;
  final String match;
  final String after;

  /// [body] on one line, starting a few words before [query] so the found
  /// words show in a row that fits two lines.
  factory Excerpt.around(String body, String query, {int lead = 24}) {
    final String text = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    final String q = query.trim();
    final String lower = text.toLowerCase();
    // A few letters change length in lower case; then the place found
    // wouldn't be the same place in the text.
    final int at = q.isEmpty || lower.length != text.length
        ? -1
        : lower.indexOf(q.toLowerCase());
    if (at < 0) return Excerpt(text, '', '');
    int start = at <= lead ? 0 : at - lead;
    if (start > 0) {
      // From the start of a word, when one starts close by.
      final int space = text.indexOf(' ', start);
      if (space >= 0 && space < at) start = space + 1;
    }
    return Excerpt(
      '${start > 0 ? '…' : ''}${text.substring(start, at)}',
      text.substring(at, at + q.length),
      text.substring(at + q.length),
    );
  }
}
