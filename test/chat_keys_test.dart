import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/chat/chat_directory.dart';
import 'package:zerotrust_messages/chat/chat_keys_controller.dart';
import 'package:zerotrust_messages/chat/chat_platform.dart';
import 'package:zerotrust_messages/chat/chat_settings_page.dart';

import 'support/fake_chat.dart';
import 'support/fake_sms_platform.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';

Future<ZtIdentity> _identity(int seed) =>
    ZtIdentity.fromDek(List<int>.filled(32, seed));

/// One phone of [user], unlocked, talking to [server].
class _Phone {
  _Phone(this.app, this.platform, this.directory);

  final ProviderContainer app;
  final FakeChatPlatform platform;
  final FakeChatDirectory directory;

  ChatKeysController get chat => app.read(chatKeysProvider.notifier);
  ChatKeysState get state => app.read(chatKeysProvider);
}

Future<_Phone> _phone(
  FakeChatServer server, {
  String user = _alice,
  int seed = 1,
  FakeChatPlatform? platform,
}) async {
  final FakeChatPlatform p = platform ?? FakeChatPlatform();
  final FakeChatDirectory directory = FakeChatDirectory(server, user);
  final ZtIdentity identity = await _identity(seed);
  final ProviderContainer app = ProviderContainer(
    overrides: [
      chatPlatformProvider.overrideWithValue(p),
      chatDirectoryProvider.overrideWithValue(directory),
      chatIdentityProvider.overrideWithValue(identity),
      chatClockProvider.overrideWithValue(() => p.now),
    ],
  );
  addTearDown(app.dispose);
  return _Phone(app, p, directory);
}

void main() {
  group('turning private chat on', () {
    test('makes the keys and lists them, signed by the account', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone phone = await _phone(server);
      expect(phone.state.supported, isTrue);
      expect(phone.state.on, isFalse);

      await phone.chat.turnOn();

      expect(phone.state.on, isTrue);
      expect(phone.state.listed, isTrue);
      expect(phone.state.busy, isFalse);
      expect(phone.state.problem, ChatKeysProblem.none);
      expect(phone.state.deviceId, 7);
      expect(phone.state.oneTimeKeys, ChatKeysController.full);

      // The account's public identity, and the phone under it.
      final ZtIdentity identity = await _identity(1);
      expect(server.accounts[_alice], identity.public);
      final FakeChatRow row = server.devices[_alice]![7]!;
      expect(row.device.identityKey, startsWith('pid1'));
      expect(row.ec, hasLength(50));
      expect(row.kyber, hasLength(50));
      // The phone knows the server has them.
      expect(phone.platform.ec.values.every((bool up) => up), isTrue);
      expect(phone.platform.kyber.values.every((bool up) => up), isTrue);

      // The signature is the account's, over this account, this phone
      // and this key, and over nothing else.
      Future<bool> signs({String user = _alice, int device = 7, String? key}) =>
          Signing.verify(
            chatDeviceStatement(
              userId: user,
              deviceId: device,
              registrationId: 1234,
              identityKey: key ?? row.device.identityKey,
            ),
            signature: ZtBase64.decode(row.identitySig),
            publicKey: identity.public.signPublic,
          );
      expect(await signs(), isTrue);
      expect(await signs(user: _bob), isFalse);
      expect(await signs(device: 8), isFalse);
      expect(await signs(key: FakeChatPlatform.key('other', 44)), isFalse);
    });

    test('takes another number when another phone has this one', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone first = await _phone(server);
      await first.chat.turnOn();
      // A second phone of the same account picks the same number.
      final _Phone second = await _phone(
        server,
        platform: FakeChatPlatform(name: 'q'),
      );
      await second.chat.turnOn();

      expect(second.state.listed, isTrue);
      expect(second.state.deviceId, 17);
      expect(server.devices[_alice]!.keys, unorderedEquals(<int>[7, 17]));
      // The first phone's row is untouched.
      expect(server.devices[_alice]![7]!.device.identityKey, startsWith('pid'));
      expect(
        server.devices[_alice]![17]!.device.identityKey,
        startsWith('qid'),
      );
    });

    test('says so when five phones have it on, and keeps no keys', () async {
      final FakeChatServer server = FakeChatServer();
      for (int i = 0; i < 5; i++) {
        final _Phone p = await _phone(
          server,
          platform: FakeChatPlatform(name: 'n$i', firstDeviceId: 20 + i),
        );
        await p.chat.turnOn();
        expect(p.state.listed, isTrue);
      }
      final _Phone sixth = await _phone(
        server,
        platform: FakeChatPlatform(name: 'six', firstDeviceId: 40),
      );
      await sixth.chat.turnOn();

      expect(sixth.state.on, isFalse);
      expect(sixth.state.problem, ChatKeysProblem.tooManyDevices);
      expect(await sixth.platform.device(), isNull);
      expect(server.devices[_alice], hasLength(5));
    });

    test('says so when the account has no private chat yet', () async {
      final FakeChatServer server = FakeChatServer()
        ..failing = ChatDirectoryProblem.notSetUp;
      final _Phone phone = await _phone(server);
      await phone.chat.turnOn();

      expect(phone.state.on, isFalse);
      expect(phone.state.problem, ChatKeysProblem.notSetUp);
      expect(await phone.platform.device(), isNull);
    });

    test('offline: the keys wait on the phone and are listed later', () async {
      final FakeChatServer server = FakeChatServer()
        ..failing = ChatDirectoryProblem.failed;
      final _Phone phone = await _phone(server);
      await phone.chat.turnOn();

      expect(phone.state.on, isTrue);
      expect(phone.state.listed, isFalse);
      expect(phone.state.problem, ChatKeysProblem.offline);
      final String key = (await phone.platform.device())!.identityKey;

      server.failing = null;
      await phone.chat.check();
      expect(phone.state.listed, isTrue);
      expect(phone.state.problem, ChatKeysProblem.none);
      // The same keys, not new ones.
      expect(server.devices[_alice]![7]!.device.identityKey, key);
    });

    test('a phone that can\'t run Signal\'s library says so', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone phone = await _phone(
        server,
        platform: FakeChatPlatform()..broken = true,
      );
      await phone.chat.turnOn();
      expect(phone.state.on, isFalse);
      expect(phone.state.problem, ChatKeysProblem.phone);
      expect(server.accounts, isEmpty);
    });
  });

  group('each unlock', () {
    test('finds the keys again and checks in, at most every 6 hours', () async {
      final FakeChatServer server = FakeChatServer();
      final FakeChatPlatform platform = FakeChatPlatform();
      await (await _phone(server, platform: platform)).chat.turnOn();
      // The app starts again: nothing is remembered but what the phone keeps.
      final _Phone phone = await _phone(server, platform: platform);
      expect(phone.state.on, isFalse);

      await phone.chat.unlocked();
      expect(phone.state.on, isTrue);
      expect(phone.state.listed, isTrue);
      final FakeChatRow row = server.devices[_alice]![7]!;
      expect(row.checkIns, 1);
      // Nothing to top up: no new keys were made.
      expect(row.ec, hasLength(50));

      final int calls = server.calls;
      platform.now = platform.now.add(const Duration(hours: 1));
      await phone.chat.unlocked();
      expect(server.calls, calls);

      platform.now = platform.now.add(const Duration(hours: 6));
      await phone.chat.unlocked();
      expect(row.checkIns, 2);
    });

    test('tops up the one-time keys once they run low', () async {
      final FakeChatServer server = FakeChatServer();
      final FakeChatPlatform platform = FakeChatPlatform();
      await (await _phone(server, platform: platform)).chat.turnOn();
      // Bob starts conversations: each one takes a key of each kind.
      final FakeChatDirectory bob = FakeChatDirectory(server, _bob);
      for (int i = 0; i < 30; i++) {
        await bob.fetchKeys(_alice);
      }
      final FakeChatRow row = server.devices[_alice]![7]!;
      expect(row.ec, hasLength(20));

      // 20 left is not low yet.
      await (await _phone(server, platform: platform)).chat.unlocked();
      expect(row.ec, hasLength(20));

      await bob.fetchKeys(_alice);
      final _Phone phone = await _phone(server, platform: platform);
      await phone.chat.unlocked();
      expect(row.ec, hasLength(50));
      expect(row.kyber, hasLength(50));
      expect(phone.state.oneTimeKeys, 50);
      // New keys, with numbers never used before.
      expect(row.ec.map((ChatOneTimeKey k) => k.id).toSet(), hasLength(50));
      expect(row.ec.last.id, 81);
    });

    test('replaces the lasting keys after a week', () async {
      final FakeChatServer server = FakeChatServer();
      final FakeChatPlatform platform = FakeChatPlatform();
      await (await _phone(server, platform: platform)).chat.turnOn();
      final FakeChatRow row = server.devices[_alice]![7]!;
      expect(row.device.signedPreKey.id, 1);

      platform.now = platform.now.add(const Duration(days: 6));
      await (await _phone(server, platform: platform)).chat.unlocked();
      expect(row.device.signedPreKey.id, 1);

      platform.now = platform.now.add(const Duration(days: 1));
      await (await _phone(server, platform: platform)).chat.unlocked();
      expect(row.device.signedPreKey.id, 2);
      expect(row.device.kyberPreKey.id, greaterThan(1));
      // The phone is the same phone.
      expect(row.device.identityKey, startsWith('pid1'));
    });

    test('a phone that dropped off the list comes back with the keys it '
        'holds now', () async {
      final FakeChatServer server = FakeChatServer();
      final FakeChatPlatform platform = FakeChatPlatform();
      await (await _phone(server, platform: platform)).chat.turnOn();
      // Off for months: the list let go of the phone, and its lasting
      // keys are due to be replaced.
      server.devices[_alice]!.clear();
      platform.now = platform.now.add(const Duration(days: 100));

      final _Phone phone = await _phone(server, platform: platform);
      await phone.chat.unlocked();
      expect(phone.state.listed, isTrue);
      final ChatDevice held = (await platform.device())!;
      expect(held.signedPreKey.id, 2);
      // What people are handed is what the phone can open.
      final FakeChatRow row = server.devices[_alice]![7]!;
      expect(row.device.signedPreKey.id, 2);
      expect(row.device.signedPreKey.key, held.signedPreKey.key);
      expect(row.device.kyberPreKey.id, held.kyberPreKey.id);
      expect(row.device.kyberPreKey.key, held.kyberPreKey.key);
      expect(row.ec, hasLength(50));
    });

    test('keys replaced while the list could not be reached are published '
        'at the next check', () async {
      final FakeChatServer server = FakeChatServer();
      final FakeChatPlatform platform = FakeChatPlatform();
      await (await _phone(server, platform: platform)).chat.turnOn();
      final FakeChatRow row = server.devices[_alice]![7]!;
      // The keys were replaced on the phone, and the list never heard.
      await platform.rotate();
      expect(row.device.signedPreKey.id, 1);

      platform.now = platform.now.add(const Duration(hours: 7));
      await (await _phone(server, platform: platform)).chat.unlocked();
      expect(row.device.signedPreKey.id, 2);
      expect(
        row.device.kyberPreKey.id,
        (await platform.device())!.kyberPreKey.id,
      );
    });

    test('one-time keys whose upload answer was lost are kept and found on '
        'the list', () async {
      final FakeChatServer server = FakeChatServer();
      final FakeChatPlatform platform = FakeChatPlatform();
      server.loseNextUploadAnswer = true;
      final _Phone first = await _phone(server, platform: platform);
      await first.chat.turnOn();
      // The list has the keys; the phone was told the upload failed.
      final FakeChatRow row = server.devices[_alice]![7]!;
      expect(row.ec, hasLength(50));
      expect(first.state.problem, ChatKeysProblem.offline);
      expect(platform.ec.values.where((bool known) => known), isEmpty);

      // Bob starts a conversation on one of them meanwhile.
      final ChatPeerKeys taken = (await FakeChatDirectory(
        server,
        _bob,
      ).fetchKeys(_alice))!;
      final int used = taken.devices.single.preKey!.id;

      final _Phone phone = await _phone(server, platform: platform);
      await phone.chat.unlocked();
      expect(phone.state.problem, ChatKeysProblem.none);
      expect(phone.state.listed, isTrue);
      // No second batch was made: the list had enough.
      expect(row.ec, hasLength(49));
      expect(platform.ec, hasLength(50));
      // The phone still holds the key Bob took, and knows the list has
      // the other 49.
      expect(platform.ec.containsKey(used), isTrue);
      expect(platform.ec.values.where((bool known) => known), hasLength(49));
      expect(platform.kyber.values.where((bool known) => known), hasLength(49));
    });

    test('another account on the same phone starts without keys', () async {
      final FakeChatServer server = FakeChatServer();
      final FakeChatPlatform platform = FakeChatPlatform();
      await (await _phone(server, platform: platform)).chat.turnOn();

      final _Phone bob = await _phone(
        server,
        user: _bob,
        seed: 2,
        platform: platform,
      );
      await bob.chat.unlocked();
      expect(bob.state.on, isFalse);
      expect(platform.resets, 1);
      expect(server.accounts.containsKey(_bob), isFalse);
      // Alice's keys stay listed for her other phones to see.
      expect(server.accounts.containsKey(_alice), isTrue);
    });

    test('does nothing where private chat can\'t run', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone phone = await _phone(
        server,
        platform: FakeChatPlatform()..isSupported = false,
      );
      await phone.chat.unlocked();
      await phone.chat.turnOn();
      expect(phone.state.supported, isFalse);
      expect(phone.state.on, isFalse);
      expect(server.calls, 0);
    });
  });

  group('turning private chat off', () {
    test('takes the phone off the list and forgets its keys', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone phone = await _phone(server);
      await phone.chat.turnOn();
      final _Phone other = await _phone(
        server,
        platform: FakeChatPlatform(name: 'q', firstDeviceId: 9),
      );
      await other.chat.turnOn();

      expect(await phone.chat.turnOff(), isTrue);
      expect(phone.state.on, isFalse);
      expect(await phone.platform.device(), isNull);
      // The other phone, and so the account, stay listed.
      expect(server.devices[_alice]!.keys, <int>[9]);
      expect(server.accounts.containsKey(_alice), isTrue);

      expect(await other.chat.turnOff(), isTrue);
      expect(server.accounts.containsKey(_alice), isFalse);
    });

    test('changes nothing when the list can\'t be reached', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone phone = await _phone(server);
      await phone.chat.turnOn();
      server.failing = ChatDirectoryProblem.failed;

      expect(await phone.chat.turnOff(), isFalse);
      expect(phone.state.on, isTrue);
      expect(phone.state.problem, ChatKeysProblem.offline);
      expect(await phone.platform.device(), isNotNull);
    });

    test('turning it on again gives the phone new keys', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone phone = await _phone(server);
      await phone.chat.turnOn();
      final String before = server.devices[_alice]![7]!.device.identityKey;
      await phone.chat.turnOff();
      await phone.chat.turnOn();
      expect(
        server.devices[_alice]![7]!.device.identityKey,
        isNot(equals(before)),
      );
    });
  });

  group('someone else\'s keys', () {
    test('only phones the account signed are kept', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone alice = await _phone(server);
      await alice.chat.turnOn();
      // The server slips in a phone of its own, and one copied from Bob.
      final _Phone bob = await _phone(
        server,
        user: _bob,
        seed: 2,
        platform: FakeChatPlatform(name: 'b', firstDeviceId: 3),
      );
      await bob.chat.turnOn();
      final FakeChatRow bobs = server.devices[_bob]![3]!;
      server.devices[_alice]![50] = FakeChatRow(
        ChatDevice(
          account: _alice,
          deviceId: 50,
          registrationId: 1,
          identityKey: FakeChatPlatform.key('evil', 44),
          signedPreKey: bobs.device.signedPreKey,
          kyberPreKey: bobs.device.kyberPreKey,
        ),
        FakeChatPlatform.key('notasignature', 86),
      );
      server.devices[_alice]![3] = FakeChatRow(bobs.device, bobs.identitySig);

      final ChatPeerKeys raw = (await bob.directory.fetchKeys(_alice))!;
      expect(raw.devices.map((ChatPeerDevice d) => d.deviceId), <int>[
        3,
        7,
        50,
      ]);
      final ChatPeerKeys checked = await raw.checked();
      expect(checked.devices.map((ChatPeerDevice d) => d.deviceId), <int>[7]);
      expect(checked.identity, (await _identity(1)).public);
      // What a first message needs came along.
      final ChatPeerDevice phone = checked.devices.single;
      expect(phone.signedPreKey!.id, 1);
      expect(phone.preKey!.id, 1);
      expect(phone.kyberPreKey!.sig, isNotEmpty);

      // Asking who someone is takes no key away.
      final int left = server.devices[_alice]![7]!.ec.length;
      final ChatPeerKeys who = (await bob.directory.identityOf(_alice))!;
      expect(who.devices.first.signedPreKey, isNull);
      expect(server.devices[_alice]![7]!.ec, hasLength(left));
      expect(await bob.directory.identityOf('nobody'), isNull);
    });

    test('the server\'s answer is read as it is sent', () async {
      final ZtIdentity identity = await _identity(1);
      final ChatPeerKeys keys = ChatPeerKeys.fromJson(<String, Object?>{
        'user_id': _alice,
        'identity': identity.public.toJson(),
        'devices': <Object?>[
          <String, Object?>{
            'device_id': 7,
            'registration_id': 107,
            'identity_key': 'IK',
            'identity_sig': 'SIG',
            'signed_prekey': <String, Object?>{
              'id': 2,
              'key': 'S',
              'sig': 'SS',
            },
            'kyber_prekey': <String, Object?>{
              'id': 3,
              'key': 'K',
              'sig': 'KS',
              'last_resort': true,
            },
            'prekey': null,
          },
          <String, Object?>{
            'device_id': 8,
            'registration_id': 108,
            'identity_key': 'IK2',
            'identity_sig': 'SIG2',
          },
        ],
      });
      expect(keys.identity, identity.public);
      expect(keys.devices[0].signedPreKey!.id, 2);
      expect(keys.devices[0].kyberPreKey!.key, 'K');
      expect(keys.devices[0].preKey, isNull);
      expect(keys.devices[1].signedPreKey, isNull);
    });

    test('database errors are told apart', () {
      ChatDirectoryProblem of(String? code, [String message = '']) =>
          SupabaseChatDirectory.problemOf(code, message);
      expect(of('PGRST205'), ChatDirectoryProblem.notSetUp);
      expect(of('PGRST202'), ChatDirectoryProblem.notSetUp);
      expect(of('42P01'), ChatDirectoryProblem.notSetUp);
      expect(
        of('P0001', 'zt_chat_too_many_devices'),
        ChatDirectoryProblem.tooManyDevices,
      );
      expect(
        of('P0001', 'zt_chat_too_many_fetches'),
        ChatDirectoryProblem.tooManyFetches,
      );
      expect(of('23505', 'duplicate key'), ChatDirectoryProblem.deviceIdTaken);
      expect(of('P0001', 'zt_chat_fixed_field'), ChatDirectoryProblem.failed);
      expect(of(null, 'timeout'), ChatDirectoryProblem.failed);
    });
  });

  group('the settings page', () {
    Future<FakeChatServer> pump(
      WidgetTester tester, {
      FakeChatServer? server,
      FakeChatPlatform? platform,
      Locale locale = const Locale('en'),
      Widget child = const ChatSettingsPage(),
      bool local = false,
    }) async {
      final FakeChatServer s = server ?? FakeChatServer();
      final ZtIdentity identity =
          await tester.runAsync(() => _identity(1)) as ZtIdentity;
      final FakeChatPlatform p = platform ?? FakeChatPlatform();
      await tester.pumpWidget(
        inApp(
          child,
          platform: FakeSmsPlatform(),
          locale: locale,
          overrides: [
            chatPlatformProvider.overrideWithValue(p),
            chatDirectoryProvider.overrideWithValue(
              FakeChatDirectory(s, _alice),
            ),
            chatIdentityProvider.overrideWithValue(identity),
            chatClockProvider.overrideWithValue(() => p.now),
            ztLocalVaultOpenProvider.overrideWithValue(local),
          ],
        ),
      );
      await tester.pumpAndSettle();
      return s;
    }

    Future<void> settle(WidgetTester tester) async {
      // Signing is real cryptography, which a fake clock doesn't run.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('turns private chat on and says how the keys stand', (
      WidgetTester tester,
    ) async {
      final FakeChatServer server = await pump(tester);
      SwitchListTile toggle() =>
          tester.widget(find.byKey(const ValueKey<String>('chat-on')));
      expect(toggle().value, isFalse);
      expect(find.byKey(const ValueKey<String>('chat-listed')), findsNothing);
      // The explanation is above the switch, what the server keeps below.
      expect(
        tester.getTopLeft(find.textContaining('Signal protocol')).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey<String>('chat-on'))).dy,
        ),
      );
      expect(
        tester.getTopLeft(find.textContaining('What the server keeps')).dy,
        greaterThan(
          tester
              .getBottomLeft(find.byKey(const ValueKey<String>('chat-on')))
              .dy,
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('chat-on')));
      await settle(tester);

      expect(toggle().value, isTrue);
      expect(server.devices[_alice], hasLength(1));
      expect(
        find.text(
          'This phone\'s keys are listed. 50 one-time keys are waiting to be used.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('chat-problem')), findsNothing);
    });

    testWidgets('asks before turning it off', (WidgetTester tester) async {
      final FakeChatServer server = await pump(tester);
      await tester.tap(find.byKey(const ValueKey<String>('chat-on')));
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey<String>('chat-on')));
      await tester.pumpAndSettle();
      expect(find.text('Turn private chat off?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(server.devices[_alice], hasLength(1));

      await tester.tap(find.byKey(const ValueKey<String>('chat-on')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('chat-turn-off')));
      await settle(tester);
      expect(server.accounts, isEmpty);
      final SwitchListTile toggle = tester.widget(
        find.byKey(const ValueKey<String>('chat-on')),
      );
      expect(toggle.value, isFalse);
    });

    testWidgets('offline: says so and offers to try again', (
      WidgetTester tester,
    ) async {
      final FakeChatServer server = FakeChatServer()
        ..failing = ChatDirectoryProblem.failed;
      await pump(tester, server: server);
      await tester.tap(find.byKey(const ValueKey<String>('chat-on')));
      await settle(tester);

      expect(
        find.text(
          'Couldn\'t reach your account. Check the connection and try again.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('chat-listed')), findsNothing);

      server.failing = null;
      await tester.tap(find.byKey(const ValueKey<String>('chat-try-again')));
      await settle(tester);
      expect(find.byKey(const ValueKey<String>('chat-listed')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('chat-problem')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('chat-try-again')),
        findsNothing,
      );
    });

    testWidgets('not open for accounts yet: stays off and says so', (
      WidgetTester tester,
    ) async {
      final FakeChatServer server = FakeChatServer()
        ..failing = ChatDirectoryProblem.notSetUp;
      await pump(tester, server: server);
      await tester.tap(find.byKey(const ValueKey<String>('chat-on')));
      await settle(tester);
      final SwitchListTile toggle = tester.widget(
        find.byKey(const ValueKey<String>('chat-on')),
      );
      expect(toggle.value, isFalse);
      expect(
        find.text(
          'Private chat isn\'t open for accounts yet. Try again after the next update.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('in Hebrew', (WidgetTester tester) async {
      await pump(tester, locale: const Locale('he'));
      expect(find.text('צ\'אט פרטי'), findsOneWidget);
      expect(find.text('צ\'אט פרטי בטלפון הזה'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('chat-on')));
      await settle(tester);
      expect(
        find.text(
          'המפתחות של הטלפון רשומים. 50 מפתחות חד-פעמיים ממתינים לשימוש.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'the Settings row says on or off, and is hidden where chat can\'t run',
      (WidgetTester tester) async {
        await pump(tester, child: const Scaffold(body: ChatTile()));
        expect(find.text('Private chat'), findsOneWidget);
        expect(find.text('Off'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey<String>('chat-row')));
        await tester.pumpAndSettle();
        expect(find.byType(ChatSettingsPage), findsOneWidget);
      },
    );

    testWidgets('without an account the Settings row says it needs one', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        local: true,
        child: const Scaffold(body: ChatTile()),
      );
      expect(find.text('Private chat'), findsOneWidget);
      expect(
        find.text('This needs an account. Sign in to use it.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey<String>('chat-row')));
      await tester.pumpAndSettle();
      expect(find.byType(ChatSettingsPage), findsNothing);
    });

    testWidgets('no Settings row where private chat can\'t run', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        platform: FakeChatPlatform()..isSupported = false,
        child: const Scaffold(body: ChatTile()),
      );
      expect(find.byKey(const ValueKey<String>('chat-row')), findsNothing);
    });
  });
}
