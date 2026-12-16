import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/testing.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zt_suite_items/zt_suite_items.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/contacts/vault_contacts.dart';

void main() {
  final Uint8List dek = Uint8List.fromList(List<int>.generate(32, (i) => i));

  test(
    'Messages reads what ZT Contacts wrote, with the same account key',
    () async {
      final FakeSyncBackend server = FakeSyncBackend();

      // ZT Contacts on another device saves a contact.
      final ItemSyncEngine contactsApp = await ItemSyncEngine.fromVault(
        appId: 'contacts',
        appKey: await KeyHierarchy.appKey(dek, 'contacts'),
        deviceId: 'contacts-device',
        store: InMemoryItemStore(),
        backend: server,
      );
      await contactsApp.save('c1', <String, Object?>{
        'kind': 'contact',
        '_v': 1,
        'displayName': 'Ada Lovelace',
        'phones': <String>['+44 7700 900123'],
      });
      await contactsApp.sync();

      // Messages derives the Contacts key from the same account key and pulls.
      final InMemoryItemStore mirror = InMemoryItemStore();
      final ItemSyncEngine messages = await ItemSyncEngine.fromVault(
        appId: contactsAppId,
        appKey: await KeyHierarchy.appKey(dek, contactsAppId),
        deviceId: 'messages-device',
        store: mirror,
        backend: ReadOnlySyncBackend(server),
      );
      final SyncResult result = await messages.sync();
      expect(result.rejected, isEmpty);

      final List<Contact> contacts = <Contact>[
        for (final LocalItem item in await mirror.all())
          ?Contact.fromItem(item.itemId, item.json),
      ];
      expect(contacts.single.name, 'Ada Lovelace');
    },
  );

  test('Messages can never upload Contacts items', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final ItemSyncEngine messages = await ItemSyncEngine.fromVault(
      appId: contactsAppId,
      appKey: await KeyHierarchy.appKey(dek, contactsAppId),
      deviceId: 'messages-device',
      store: InMemoryItemStore(),
      backend: ReadOnlySyncBackend(server),
    );
    await messages.save('x', <String, Object?>{'kind': 'contact'});
    await expectLater(messages.sync(), throwsStateError);
    expect(server.rows, isEmpty);
  });

  test('a key for another app cannot read Contacts items', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final ItemSyncEngine contactsApp = await ItemSyncEngine.fromVault(
      appId: 'contacts',
      appKey: await KeyHierarchy.appKey(dek, 'contacts'),
      deviceId: 'contacts-device',
      store: InMemoryItemStore(),
      backend: server,
    );
    await contactsApp.save('c1', <String, Object?>{'kind': 'contact'});
    await contactsApp.sync();

    final InMemoryItemStore mirror = InMemoryItemStore();
    final ItemSyncEngine wrongKey = await ItemSyncEngine.fromVault(
      appId: contactsAppId,
      appKey: await KeyHierarchy.appKey(dek, 'messages'),
      deviceId: 'messages-device',
      store: mirror,
      backend: ReadOnlySyncBackend(server),
    );
    final SyncResult result = await wrongKey.sync();
    expect(result.rejected, <String>['c1']);
    expect(await mirror.all(), isEmpty);
  });

  test('a contact with no name is named by its number, never its email', () {
    expect(
      Contact.fromItem('c1', <String, Object?>{
        'kind': 'contact',
        'emails': <String>['dana@example.com'],
        'phones': <String>['050-1234567'],
      })?.name,
      '050-1234567',
    );
    expect(
      Contact.fromItem('c2', <String, Object?>{
        'kind': 'contact',
        'emails': <String>['dana@example.com'],
      }),
      isNull,
    );
    expect(
      Contact.fromItem('c3', <String, Object?>{
        'kind': 'contact',
        'company': 'Acme',
        'phones': <String>['050-1234567'],
      })?.name,
      'Acme',
    );
  });

  test('the address book copy keeps its file name', () {
    expect(
      ZtSiblingMirror.nameFor(reader: 'messages', appId: contactsAppId),
      'messages_contacts',
    );
  });
}
