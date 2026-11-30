import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/backup/backup_controller.dart';
import 'package:zerotrust_messages/private/private_controller.dart';
import 'package:zerotrust_messages/private/private_texts.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

import 'support/fake_sms_platform.dart';
import 'support/fake_sync_backend.dart';

final Uint8List _dek = Uint8List.fromList(List<int>.generate(32, (i) => i));

const String _ada = '+447700900123';
final String _adaKey = PhoneNumbers.lookupKey(_ada);

FakeSmsPlatform _phoneWithTexts() => FakeSmsPlatform(
  conversations: <Conversation>[
    Conversation(
      threadId: 1,
      addresses: const <String>[_ada],
      snippet: '',
      date: DateTime(2026, 11, 29),
    ),
  ],
  messages: <int, List<SmsMessage>>{
    1: <SmsMessage>[for (int i = 3; i >= 1; i--) text(i, 'Ada $i')],
  },
);

/// The app on one phone, unlocked as [user]. [store] is the phone's own
/// copy of the account's items: a new, empty one unless given.
Future<ProviderContainer> _app(
  FakeSyncBackend server,
  FakeSmsPlatform platform, {
  String device = 'phone-a',
  String user = 'user-1',
  InMemoryItemStore? store,
}) async {
  final InMemoryItemStore items = store ?? InMemoryItemStore();
  final ItemSyncEngine engine = await ItemSyncEngine.fromVault(
    appId: 'messages',
    appKey: await KeyHierarchy.appKey(_dek, 'messages'),
    deviceId: device,
    store: items,
    backend: server,
  );
  final ProviderContainer container = ProviderContainer(
    overrides: [
      smsPlatformProvider.overrideWithValue(platform),
      backupAccountProvider.overrideWithValue(user),
      backupQuietProvider.overrideWithValue(Duration.zero),
      privateLookDelayProvider.overrideWithValue(Duration.zero),
      backupVaultProvider.overrideWith(
        (ref) async =>
            (store: items, engine: engine, deviceId: device, userId: user),
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(privateProvider.notifier).unlocked();
  return container;
}

/// Lets work started by a change (a text arrived) finish.
Future<void> _settled(ProviderContainer app) async {
  await Future<void>.delayed(const Duration(milliseconds: 20));
  await app.read(privateProvider.notifier).texts(_adaKey);
}

void main() {
  test('an account without private conversations sends and holds '
      'nothing', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);

    await platform.receive(_ada, 'An ordinary text');
    await _settled(app);

    // It looked whether another phone made someone private: nobody.
    expect(app.read(privateProvider).loaded, isTrue);
    expect(app.read(privateProvider).people, isEmpty);
    expect(server.rows, isEmpty);
    expect(platform.privateLists, isEmpty);
    expect(platform.journal, isEmpty);
    expect(platform.texts[1], hasLength(4));
  });

  test('a phone that held nothing learns, after unlocking, who another '
      'phone made private', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final ProviderContainer first = await _app(server, _phoneWithTexts());
    await first.read(privateProvider.notifier).makePrivate(_ada);

    final FakeSmsPlatform second = _phoneWithTexts();
    final ProviderContainer app = await _app(server, second, device: 'phone-b');
    await _settled(app);

    expect(second.privateLists['user-1'], <String>[_adaKey]);
    expect(app.read(privateProvider).isPrivate(_ada), isTrue);
    // Its own texts with her moved too.
    expect(second.texts, isEmpty);
    await second.receive(_ada, 'To the second phone');
    expect(second.texts, isEmpty);
  });

  test(
    'making a conversation private moves it, and the phone is told',
    () async {
      final FakeSyncBackend server = FakeSyncBackend();
      final FakeSmsPlatform platform = _phoneWithTexts();
      final ProviderContainer app = await _app(server, platform);
      final int changes = platform.changes.value;

      final PrivateResult result = await app
          .read(privateProvider.notifier)
          .makePrivate(_ada);

      expect(result, PrivateResult.done);
      final PrivateState s = app.read(privateProvider);
      expect(s.busy, isFalse);
      expect(s.problem, PrivateProblem.none);
      expect(s.people.single.address, _ada);
      expect(s.people.single.preview, 'Ada 3');
      expect(s.isPrivate('07700 900123'), isTrue);
      expect(s.isPrivate('+15550111'), isFalse);
      expect(platform.privateLists['user-1'], <String>[_adaKey]);
      expect(platform.texts, isEmpty);
      expect(platform.threads, isEmpty);
      // The list of conversations reads the store again.
      expect(platform.changes.value, greaterThan(changes));
      expect(
        await app.read(privateProvider.notifier).texts(_adaKey),
        hasLength(3),
      );
    },
  );

  test('without a connection nothing is made private', () async {
    final FakeSyncBackend server = FakeSyncBackend()..offline = true;
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);

    expect(
      await app.read(privateProvider.notifier).makePrivate(_ada),
      PrivateResult.offline,
    );

    expect(platform.privateLists, isEmpty);
    expect(platform.texts[1], hasLength(3));
    expect(app.read(privateProvider).people, isEmpty);
    expect(app.read(privateProvider).busy, isFalse);
  });

  test('when the account is full, the conversation stays as it was', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);
    server.full = true;

    expect(
      await app.read(privateProvider.notifier).makePrivate(_ada),
      PrivateResult.storageFull,
    );

    expect(platform.privateLists, isEmpty);
    expect(platform.texts[1], hasLength(3));
    expect(platform.deletedPrivate, isEmpty);
    expect(app.read(privateProvider).people, isEmpty);
    // A text from her is an ordinary text.
    await platform.receive(_ada, 'Still here');
    expect(platform.texts[1], hasLength(4));
    expect(platform.journal, isEmpty);
  });

  test('it needs the default Messages app', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts()..isDefault = false;
    final ProviderContainer app = await _app(server, platform);

    expect(
      await app.read(privateProvider.notifier).makePrivate(_ada),
      PrivateResult.needsDefault,
    );
    expect(platform.privateLists, isEmpty);
    expect(server.rows, isEmpty);
  });

  test('a private text that arrives while the app is open shows by '
      'itself', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);
    await app.read(privateProvider.notifier).makePrivate(_ada);
    final int version = app.read(privateProvider).version;

    await platform.receive(_ada, 'Psst');
    await _settled(app);

    final PrivateState s = app.read(privateProvider);
    expect(s.version, greaterThan(version));
    expect(s.people.single.preview, 'Psst');
    expect(s.people.single.unread, isTrue);
    expect(platform.journal, isEmpty);
    expect(platform.texts, isEmpty);

    await app.read(privateProvider.notifier).markRead(_adaKey);
    expect(app.read(privateProvider).people.single.unread, isFalse);

    // Written here: kept the same way, with how it went.
    await platform.send(_ada, 'Shh');
    await _settled(app);
    final List<PrivateText> texts = await app
        .read(privateProvider.notifier)
        .texts(_adaKey);
    expect(texts.last.body, 'Shh');
    expect(texts.last.type, 2);
    expect(platform.texts, isEmpty);
  });

  test('a text another phone kept makes an open conversation read '
      'again', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final ProviderContainer first = await _app(server, _phoneWithTexts());
    await first.read(privateProvider.notifier).makePrivate(_ada);
    final FakeSmsPlatform other = FakeSmsPlatform();
    final ProviderContainer second = await _app(
      server,
      other,
      device: 'phone-b',
    );
    await _settled(second);

    final int version = first.read(privateProvider).version;
    await other.receive(_ada, 'To the second phone');
    await _settled(second);

    // Nothing is written on the first phone for it: the text only comes
    // down. A conversation on screen there must still read again.
    await first.read(privateProvider.notifier).refresh();
    expect(first.read(privateProvider).version, greaterThan(version));
    expect(
      (await first.read(privateProvider.notifier).texts(_adaKey)).last.body,
      'To the second phone',
    );
  });

  test('texts that arrived while locked are there after unlocking', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final InMemoryItemStore store = InMemoryItemStore();
    ProviderContainer app = await _app(server, platform, store: store);
    await app.read(privateProvider.notifier).makePrivate(_ada);

    app.read(privateProvider.notifier).locked();
    expect(app.read(privateProvider).people, isEmpty);
    await platform.receive(_ada, 'While locked');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    // Nothing can be done with it yet.
    expect(platform.journal, hasLength(1));

    app = await _app(server, platform, store: store);

    expect(platform.journal, isEmpty);
    expect(app.read(privateProvider).people.single.preview, 'While locked');
    expect(app.read(privateProvider).people.single.unread, isTrue);
  });

  test('a phone whose items were never fetched goes on holding private '
      'texts back, and decides nothing', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer first = await _app(server, platform);
    await first.read(privateProvider.notifier).makePrivate(_ada);
    first.read(privateProvider.notifier).locked();
    await platform.receive(_ada, 'Held');

    // The app's items were lost on the phone (a new, empty copy), and
    // the account can't be reached.
    server.offline = true;
    final InMemoryItemStore empty = InMemoryItemStore();
    ProviderContainer app = await _app(server, platform, store: empty);

    expect(app.read(privateProvider).problem, PrivateProblem.offline);
    expect(platform.privateLists['user-1'], <String>[_adaKey]);
    expect(platform.journal, isNotEmpty);
    expect(platform.texts, isEmpty);

    // Back within reach: everything is where it belongs.
    server.offline = false;
    app = await _app(server, platform, store: empty);

    expect(app.read(privateProvider).problem, PrivateProblem.none);
    expect(app.read(privateProvider).people.single.preview, 'Held');
    expect(platform.journal, isEmpty);
    expect(platform.texts, isEmpty);
  });

  test('someone else signing in on the phone gets none of it', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer first = await _app(server, platform);
    await first.read(privateProvider.notifier).makePrivate(_ada);
    first.read(privateProvider.notifier).locked();
    await platform.receive(_ada, 'For the first account');

    final FakeSyncBackend otherServer = FakeSyncBackend();
    final ProviderContainer other = await _app(
      otherServer,
      platform,
      user: 'user-2',
    );
    await other.read(privateProvider.notifier).refresh();

    expect(other.read(privateProvider).people, isEmpty);
    expect(otherServer.rows, isEmpty);
    // Still held for the first account, still out of the store.
    expect(platform.journal, hasLength(1));
    expect(platform.privateLists['user-1'], <String>[_adaKey]);
    expect(platform.texts, isEmpty);
  });

  test('making it not private puts the texts back', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);
    await app.read(privateProvider.notifier).makePrivate(_ada);
    await platform.receive(_ada, 'One more');
    await _settled(app);

    expect(
      await app.read(privateProvider.notifier).makeOpen(_adaKey),
      PrivateResult.done,
    );

    expect(app.read(privateProvider).people, isEmpty);
    expect(platform.privateLists, isEmpty);
    expect(
      platform.texts.values.single.map((SmsMessage m) => m.body),
      unorderedEquals(<String>['Ada 1', 'Ada 2', 'Ada 3', 'One more']),
    );
    // Nothing of it is left in the account.
    expect(
      server.rows.entries.where(
        (MapEntry<String, RemoteItem> e) =>
            !e.value.deleted && !e.key.contains('/private-'),
      ),
      isEmpty,
    );
  });

  test('deleting a private conversation', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);
    await app.read(privateProvider.notifier).makePrivate(_ada);

    expect(await app.read(privateProvider.notifier).clear(_adaKey), isTrue);

    expect(await app.read(privateProvider.notifier).texts(_adaKey), isEmpty);
    expect(app.read(privateProvider).people.single.preview, '');
    expect(platform.texts, isEmpty);
    expect(platform.privateLists['user-1'], <String>[_adaKey]);
  });
}
