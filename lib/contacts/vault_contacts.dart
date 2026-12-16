import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zt_suite_items/zt_suite_items.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/data/mirror_items.dart';

/// The ZT Contacts app id, whose items hold the address book.
const String contactsAppId = 'contacts';

/// The Contacts app key of the unlocked account, by app id: derived from
/// the account key at unlock (see AppGate) and zeroed when the vault
/// locks. Messages only ever reads with it. Without an account there is
/// none.
final siblingKeysProvider =
    NotifierProvider<ZtSiblingKeys, Map<String, Uint8List>>(
      () => ZtSiblingKeys(<String>{contactsAppId}),
    );

/// The app's own encrypted copy of the address book (`messages_contacts`),
/// opened with the Contacts key and kept up to date from the account's
/// Contacts items. Read only; separate from ZT Contacts' own file, so
/// deleting it loses nothing.
final contactsMirrorProvider = FutureProvider<ZtSiblingMirror>(
  (ref) => openSiblingMirror(
    ref,
    reader: 'messages',
    appId: contactsAppId,
    key: ref.watch(
      siblingKeysProvider.select(
        (Map<String, Uint8List> keys) => keys[contactsAppId],
      ),
    ),
  ),
);

/// [contacts] sorted by name, capitals aside.
List<Contact> contactsByName(List<Contact> contacts) {
  // Each name is lowered once, not once per comparison.
  final List<(String, Contact)> keyed = <(String, Contact)>[
    for (final Contact c in contacts) (c.name.toLowerCase(), c),
  ]..sort(((String, Contact) a, (String, Contact) b) => a.$1.compareTo(b.$1));
  return <Contact>[for (final (String, Contact) k in keyed) k.$2];
}

/// The address book in [mirror] now, then after every change, sorted by
/// name. Only the contacts that changed are read again (see [MirrorItems]):
/// the store announces every write, pulls included.
Stream<List<Contact>> watchContacts(ZtSiblingMirror mirror) =>
    MirrorItems<Contact>.of(
      mirror.store,
      refreshed: const Stream<void>.empty(),
      parse: Contact.fromItem,
    ).watch().map(contactsByName);

/// The address book, sorted by name. Empty while locked or before the
/// first pull.
final contactsProvider = StreamProvider<List<Contact>>((ref) async* {
  // Without an account there is no ZT Contacts address book to read.
  if (ref.watch(ztLocalVaultOpenProvider)) {
    yield const <Contact>[];
    return;
  }
  final ZtSiblingMirror mirror = await ref.watch(contactsMirrorProvider.future);
  yield* watchContacts(mirror);
});

final contactDirectoryProvider = Provider<ContactDirectory>((ref) {
  final List<Contact>? contacts = ref.watch(contactsProvider).value;
  return contacts == null ? ContactDirectory.empty : ContactDirectory(contacts);
});
