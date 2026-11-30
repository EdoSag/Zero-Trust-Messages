/// A web link found in a text: where it is, and where it leads.
class FoundLink {
  const FoundLink(this.start, this.end, this.uri);

  final int start;
  final int end;
  final Uri uri;
}

/// Finding web links in a text's words, on the phone. Nothing is ever
/// fetched: no previews, so a sender never learns that a text was seen.
abstract final class Links {
  // Only what plainly is a link: an address with http(s):// or www. in
  // front. A bare "name.com" stays words.
  static final RegExp _link = RegExp(
    r'(https?://|www\.)[^\s<>"]+',
    caseSensitive: false,
  );

  /// What ends a sentence, not a link.
  static const String _trailing = '.,;:!?\'")]}>»”’';

  /// The links in [text], in order.
  static List<FoundLink> find(String text) {
    final List<FoundLink> out = <FoundLink>[];
    for (final RegExpMatch m in _link.allMatches(text)) {
      int end = m.end;
      while (end > m.start && _trailing.contains(text[end - 1])) {
        end--;
      }
      final String found = text.substring(m.start, end);
      final String address = found.toLowerCase().startsWith('www.')
          ? 'https://$found'
          : found;
      final Uri? uri = Uri.tryParse(address);
      if (uri == null || uri.host.isEmpty || !uri.host.contains('.')) continue;
      out.add(FoundLink(m.start, end, uri));
    }
    return out;
  }

  static bool has(String text) => find(text).isNotEmpty;
}
