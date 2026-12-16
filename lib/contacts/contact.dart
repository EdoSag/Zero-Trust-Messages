import 'package:zt_suite_items/zt_suite_items.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

/// What Messages needs of a ZT Contacts contact. Read from the encrypted
/// Contacts items; Messages never writes them.
class Contact {
  const Contact({
    required this.id,
    required this.name,
    required this.phones,
    this.company = '',
    this.isFavorite = false,
    this.isBlocked = false,
  });

  final String id;
  final String name;
  final List<String> phones;
  final String company;
  final bool isFavorite;
  final bool isBlocked;

  /// A contact item's JSON (Contacts `VaultContact.toJson`), or null when it
  /// isn't a live contact. Read with the suite's contact reader
  /// ([SuiteContact]), which tolerates fields newer Contacts versions add.
  ///
  /// One rule stays Messages' own: a contact with no name or company is
  /// named by its first phone number, never by an email address, and one
  /// with neither name nor number isn't listed.
  static Contact? fromItem(String id, Map<String, Object?>? json) {
    final SuiteContact? c = SuiteContact.fromItem(id, json);
    if (c == null || json == null) return null;
    String name = c.name;
    if (!_named(json)) {
      if (c.phones.isEmpty) return null;
      name = c.phones.first;
    }
    return Contact(
      id: c.id,
      name: name,
      phones: c.phones,
      company: c.company,
      isFavorite: c.isFavorite,
      isBlocked: c.isBlocked,
    );
  }

  /// Whether the contact has a name or a company to show.
  static bool _named(Map<String, Object?> json) {
    String str(Object? v) => v is String ? v.trim() : '';
    return str(json['displayName']).isNotEmpty ||
        str(json['firstName']).isNotEmpty ||
        str(json['lastName']).isNotEmpty ||
        str(json['company']).isNotEmpty;
  }

  bool matches(String query) {
    final String q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (name.toLowerCase().contains(q) || company.toLowerCase().contains(q)) {
      return true;
    }
    final String digits = q.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length >= 3 &&
        phones.any((String p) => PhoneNumbers.normalize(p).contains(digits));
  }
}

/// Names by number, for conversations and notifications.
class ContactDirectory {
  ContactDirectory(this.contacts) {
    for (final Contact c in contacts) {
      for (final String p in c.phones) {
        final String key = PhoneNumbers.lookupKey(p);
        if (key.isNotEmpty) _byKey.putIfAbsent(key, () => c);
      }
    }
  }

  static final ContactDirectory empty = ContactDirectory(const []);

  final List<Contact> contacts;
  final Map<String, Contact> _byKey = <String, Contact>{};

  Contact? lookup(String number) => _byKey[PhoneNumbers.lookupKey(number)];

  /// Lookup key to name, handed to the notifications.
  Map<String, String> get namesByKey => <String, String>{
    for (final MapEntry<String, Contact> e in _byKey.entries)
      e.key: e.value.name,
  };
}
