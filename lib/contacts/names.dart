import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/contacts/vault_contacts.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

/// Names the phone's own contacts give numbers ZT Contacts doesn't know,
/// by the number as Android's message store spells it. Each number is
/// looked up once.
final systemNamesProvider = NotifierProvider<SystemNames, Map<String, String>>(
  SystemNames.new,
);

class SystemNames extends Notifier<Map<String, String>> {
  final Set<String> _asked = <String>{};

  @override
  Map<String, String> build() => const <String, String>{};

  /// Looks up the [numbers] not asked about before.
  Future<void> ensure(Iterable<String> numbers) async {
    final List<String> fresh = <String>[
      for (final String n in numbers.toSet())
        if (!PhoneNumbers.isName(n) && _asked.add(n)) n,
    ];
    if (fresh.isEmpty) return;
    final Map<String, String> found = await ref
        .read(smsPlatformProvider)
        .systemNames(fresh);
    if (found.isNotEmpty) state = <String, String>{...state, ...found};
  }
}

/// Puts a name on a number: ZT Contacts first, then the phone's own
/// contacts, else the number itself.
class NameBook {
  const NameBook(this.directory, this.system);

  final ContactDirectory directory;
  final Map<String, String> system;

  /// The name for [address], or null when nobody knows it.
  String? nameOf(String address) =>
      directory.lookup(address)?.name ?? system[address];

  /// Whether ZT Contacts knows [address].
  bool inContacts(String address) => directory.lookup(address) != null;
}

final nameBookProvider = Provider<NameBook>(
  (ref) => NameBook(
    ref.watch(contactDirectoryProvider),
    ref.watch(systemNamesProvider),
  ),
);
