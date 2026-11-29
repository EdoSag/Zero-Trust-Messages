/// Matching of phone numbers, without a numbering-plan database: good
/// enough to put names on conversations and to search.
abstract final class PhoneNumbers {
  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);
  static final RegExp _nonDigit = RegExp(r'[^0-9]');

  /// Digits only, keeping a leading `+`.
  static String normalize(String number) {
    final String trimmed = number.trim();
    final String digits = trimmed.replaceAll(_nonDigit, '');
    return trimmed.startsWith('+') ? '+$digits' : digits;
  }

  /// A sender that is a name, not a number ("MyBank"). It can't be texted
  /// back, and it never matches a contact.
  static bool isName(String address) => _letter.hasMatch(address);

  /// The key two spellings of one number share: its last 9 digits, so
  /// "+44 7700 900123" and "07700 900123" match. Short codes match whole.
  /// A sender name has no key. Must stay the same as
  /// `PhoneNumbers.lookupKey` in the Android code.
  static String lookupKey(String number) {
    if (isName(number)) return '';
    final String digits = number.replaceAll(_nonDigit, '');
    return digits.length > 9 ? digits.substring(digits.length - 9) : digits;
  }

  static bool same(String a, String b) {
    final String ka = lookupKey(a);
    return ka.isNotEmpty && ka == lookupKey(b);
  }

  /// Whether [text] could be a number to send a text to.
  static bool looksDialable(String text) {
    final String t = text.trim();
    if (t.isEmpty || isName(t)) return false;
    return RegExp(r'^[+]?[0-9 ()\-.*#]{2,}$').hasMatch(t) &&
        t.replaceAll(_nonDigit, '').length >= 2;
  }
}
