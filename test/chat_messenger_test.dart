import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/chat/chat_keys_controller.dart';
import 'package:zerotrust_messages/chat/chat_directory.dart';
import 'package:zerotrust_messages/chat/chat_inbox.dart';
import 'package:zerotrust_messages/chat/chat_messenger.dart';
import 'package:zerotrust_messages/chat/chat_platform.dart';
import 'package:zerotrust_messages/chat/chat_relay.dart';

import 'support/fake_chat.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';
const String _carol = '00000000-0000-0000-0000-0000000ca201';

/// One phone, with its keys, the list, the relay and the messenger.
class _Phone {
  _Phone(
    this.app,
    this.platform,
    this.directory,
    this.relay,
    this.messenger,
    this.trust,
  );

  final MemoryChatTrust trust;

  final ProviderContainer app;
  final FakeChatPlatform platform;
  final FakeChatDirectory directory;
  final FakeChatRelay relay;
  final ChatMessenger messenger;

  ChatKeysController get chat => app.read(chatKeysProvider.notifier);
  int get deviceId => app.read(chatKeysProvider).deviceId!;

  Future<ChatSendResult> send(String to, String text) =>
      messenger.send(to, Uint8List.fromList(utf8.encode(text)));

  /// Opens what waits for this phone, and lets the relay forget it.
  Future<List<ChatReceived>> receive() async {
    final List<ChatIncoming> waiting = await relay.waiting(deviceId);
    final List<ChatReceived> opened = <ChatReceived>[
      for (final ChatIncoming m in waiting) ?await messenger.open(m),
    ];
    final List<int> ids = <int>[for (final ChatIncoming m in waiting) m.id];
    await relay.taken(ids);
    await messenger.stored(ids);
    return opened;
  }

  Future<List<String>> read() async => <String>[
    for (final ChatReceived r in await receive()) utf8.decode(r.plain),
  ];
}

DateTime _clock = DateTime.utc(2026, 11, 29, 12);

Future<_Phone> _phone(
  FakeChatServer server,
  String user, {
  required String name,
  int seed = 1,
  int firstDeviceId = 7,
  int registrationBase = 1233,
  bool on = true,
}) async {
  final FakeChatPlatform platform = FakeChatPlatform(
    name: name,
    firstDeviceId: firstDeviceId,
    registrationBase: registrationBase,
  );
  final FakeChatDirectory directory = FakeChatDirectory(server, user);
  final FakeChatRelay relay = FakeChatRelay(server, user);
  final ZtIdentity identity = await ZtIdentity.fromDek(
    List<int>.filled(32, seed),
  );
  final ProviderContainer app = ProviderContainer(
    overrides: [
      chatPlatformProvider.overrideWithValue(platform),
      chatDirectoryProvider.overrideWithValue(directory),
      chatIdentityProvider.overrideWithValue(identity),
      chatClockProvider.overrideWithValue(() => platform.now),
    ],
  );
  addTearDown(app.dispose);
  final MemoryChatTrust trust = MemoryChatTrust();
  final _Phone phone = _Phone(
    app,
    platform,
    directory,
    relay,
    ChatMessenger(
      platform: platform,
      directory: directory,
      relay: relay,
      trust: trust,
      now: () => _clock,
    ),
    trust,
  );
  if (on) {
    await phone.chat.turnOn();
    expect(app.read(chatKeysProvider).listed, isTrue);
  }
  return phone;
}

Matcher _problem(ChatSendProblem problem) => throwsA(
  isA<ChatSendException>().having(
    (ChatSendException e) => e.problem,
    'problem',
    problem,
  ),
);

void main() {
  setUp(() => _clock = DateTime.utc(2026, 11, 29, 12));

  group('two people', () {
    test('the first message starts the conversation; the answer comes back '
        'on it', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone alice = await _phone(server, _alice, name: 'a');
      final _Phone bob = await _phone(
        server,
        _bob,
        name: 'b',
        seed: 2,
        firstDeviceId: 3,
      );

      final ChatSendResult sent = await alice.send(_bob, 'hello Bob');
      expect(sent.ok, isTrue);
      expect(sent.sent, 1);
      // The conversation was started from the list, using up one of
      // Bob's one-time keys of each kind.
      expect(alice.platform.started, hasLength(1));
      expect(alice.platform.started.single.preKey, isNotNull);
      expect(server.devices[_bob]![3]!.ec, hasLength(49));
      expect(server.devices[_bob]![3]!.kyber, hasLength(49));
      // What travels is padded: a short text looks like any other.
      expect(server.queue.single.message.body.length, greaterThan(200));

      final List<ChatReceived> got = await bob.receive();
      expect(got, hasLength(1));
      expect(utf8.decode(got.single.plain), 'hello Bob');
      expect(got.single.fromUser, _alice);
      expect(got.single.fromDevice, 7);
      expect(got.single.at, server.now);
      expect(got.single.identityChanged, isFalse);
      expect(server.queue, isEmpty);

      expect((await bob.send(_alice, 'hi Alice')).ok, isTrue);
      // Bob answered on the conversation Alice started: no keys fetched.
      expect(bob.platform.started, isEmpty);
      expect(server.devices[_alice]![7]!.ec, hasLength(50));
      expect(await alice.read(), <String>['hi Alice']);

      await alice.send(_bob, 'one');
      await alice.send(_bob, 'two');
      expect(await bob.read(), <String>['one', 'two']);
      expect(alice.platform.started, hasLength(1));
    });

    test('every phone of the person gets the message, and copies reach '
        'one\'s own other phones', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone alice = await _phone(server, _alice, name: 'a');
      final _Phone tablet = await _phone(server, _alice, name: 't');
      expect(tablet.deviceId, 17);
      final _Phone bob = await _phone(
        server,
        _bob,
        name: 'b',
        seed: 2,
        firstDeviceId: 3,
      );

      expect((await bob.send(_alice, 'to both')).sent, 2);
      expect(await alice.read(), <String>['to both']);
      expect(await tablet.read(), <String>['to both']);

      // What Alice writes to Bob goes to her tablet too, as a copy.
      expect((await alice.send(_bob, 'answer')).sent, 1);
      expect((await alice.send(_alice, 'answer')).sent, 1);
      expect(await bob.read(), <String>['answer']);
      expect(await tablet.read(), <String>['answer']);
      expect(await alice.read(), isEmpty);

      // Bob has no other phone: nothing to copy to, and that is fine.
      final ChatSendResult alone = await bob.send(_bob, 'copy');
      expect(alone.ok, isTrue);
      expect(alone.sent, 0);
      expect(server.queue, isEmpty);
    });
  });

  group('when the picture of someone\'s phones is out of date', () {
    test('a phone added since is found and gets the message too', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone alice = await _phone(server, _alice, name: 'a');
      final _Phone bob = await _phone(
        server,
        _bob,
        name: 'b',
        seed: 2,
        firstDeviceId: 3,
      );
      expect((await bob.send(_alice, 'one')).sent, 1);

      // Within the hour Bob's phone keeps what it looked up; Alice adds
      // a tablet meanwhile.
      final _Phone tablet = await _phone(server, _alice, name: 't');
      expect((await bob.send(_alice, 'two')).sent, 2);
      expect(await alice.read(), <String>['one', 'two']);
      expect(await tablet.read(), <String>['two']);
    });

    test('a phone that is gone is dropped', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone alice = await _phone(server, _alice, name: 'a');
      final _Phone tablet = await _phone(server, _alice, name: 't');
      final _Phone bob = await _phone(
        server,
        _bob,
        name: 'b',
        seed: 2,
        firstDeviceId: 3,
      );
      expect((await bob.send(_alice, 'one')).sent, 2);

      await tablet.chat.turnOff();
      expect(server.devices[_alice]!.keys, <int>[7]);
      expect((await bob.send(_alice, 'two')).sent, 1);
      expect(await bob.platform.sessionDevices(_alice), <int>[7]);
      expect(await alice.read(), <String>['one', 'two']);
    });

    test('a phone set up again starts over with its new keys', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone alice = await _phone(server, _alice, name: 'a');
      final _Phone bob = await _phone(
        server,
        _bob,
        name: 'b',
        seed: 2,
        firstDeviceId: 3,
      );
      await bob.send(_alice, 'one');
      expect(await alice.read(), <String>['one']);

      // Same phone number on the list, new keys.
      final int before = server.devices[_alice]![7]!.device.registrationId;
      await alice.chat.turnOff();
      await alice.chat.turnOn();
      expect(alice.deviceId, 7);
      expect(server.devices[_alice]![7]!.device.registrationId, isNot(before));

      expect((await bob.send(_alice, 'two')).sent, 1);
      expect(bob.platform.started, hasLength(2));
      expect(await alice.read(), <String>['two']);
      // And the conversation goes on both ways.
      await alice.send(_bob, 'got it');
      expect(await bob.read(), <String>['got it']);
    });

    test('keys that don\'t hold are never skipped: the send fails', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone alice = await _phone(server, _alice, name: 'a');
      await _phone(server, _bob, name: 'b', seed: 2, firstDeviceId: 3);
      // Bob's row carries keys of another phone (its account signed the
      // phone, but not these keys).
      final FakeChatRow row = server.devices[_bob]![3]!;
      final ChatDevice d = row.device;
      row.device = ChatDevice(
        account: d.account,
        deviceId: d.deviceId,
        registrationId: d.registrationId,
        identityKey: d.identityKey,
        signedPreKey: server.devices[_alice]![7]!.device.signedPreKey,
        kyberPreKey: d.kyberPreKey,
      );

      await expectLater(
        alice.send(_bob, 'hello'),
        _problem(ChatSendProblem.failed),
      );
      expect(server.queue, isEmpty);
      expect(alice.platform.sessions, isEmpty);
    });
  });

  group('account keys', () {
    test('a new account key stops sending until the user decides, and '
        'what comes from it is marked', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone alice = await _phone(server, _alice, name: 'a');
      final _Phone bob = await _phone(
        server,
        _bob,
        name: 'b',
        seed: 2,
        firstDeviceId: 3,
      );
      await bob.send(_alice, 'one');
      expect(await alice.read(), <String>['one']);
      await alice.send(_bob, 'answer');
      expect(await bob.read(), <String>['answer']);

      // Another account key now speaks for Alice (a new phone of hers,
      // or someone who took over the account).
      final _Phone other = await _phone(
        server,
        _alice,
        name: 'n',
        seed: 9,
        registrationBase: 4000,
      );
      expect(server.devices[_alice]!.keys, <int>[7]);

      await expectLater(
        bob.send(_alice, 'two'),
        _problem(ChatSendProblem.identityChanged),
      );
      expect(server.queue, isEmpty);

      await other.send(_bob, 'it is me');
      final List<ChatReceived> got = await bob.receive();
      expect(got, hasLength(1));
      expect(utf8.decode(got.single.plain), 'it is me');
      expect(got.single.identityChanged, isTrue);
      // Alice's old phone is off the list: nothing reaches it.
      expect(await alice.read(), isEmpty);

      // Bob compares keys with the new one and accepts it: once the
      // messenger forgets the keys it held, writing works again.
      await bob.trust.remember(_alice, server.accounts[_alice]!);
      bob.messenger.forget(_alice);
      await bob.send(_alice, 'two');
      expect(await other.read(), <String>['two']);
    });
  });

  group('opening', () {
    test(
      'what can never be opened is let go; a failing library keeps it',
      () async {
        final FakeChatServer server = FakeChatServer();
        final _Phone alice = await _phone(server, _alice, name: 'a');
        final _Phone bob = await _phone(
          server,
          _bob,
          name: 'b',
          seed: 2,
          firstDeviceId: 3,
        );
        await alice.send(_bob, 'once');
        final ChatIncoming message = (await bob.relay.waiting(3)).single;
        expect(utf8.decode((await bob.messenger.open(message))!.plain), 'once');

        // Until the app stored it, the same message opens again, the same.
        expect(utf8.decode((await bob.messenger.open(message))!.plain), 'once');
        await bob.messenger.stored(<int>[message.id]);
        // Opened before.
        expect(await bob.messenger.open(message), isNull);

        // From a phone Alice's account never signed.
        ChatIncoming from(String user, int device) => ChatIncoming(
          id: 99,
          fromUser: user,
          fromDevice: device,
          body: message.body,
          at: message.at,
        );
        expect(await bob.messenger.open(from(_alice, 50)), isNull);
        // From someone without private chat.
        expect(await bob.messenger.open(from(_carol, 7)), isNull);
        // Sealed for another phone, or not a sealed message at all.
        await alice.send(_bob, 'twice');
        final ChatIncoming next = (await bob.relay.waiting(3)).last;
        expect(
          await alice.messenger.open(
            ChatIncoming(
              id: next.id,
              fromUser: _bob,
              fromDevice: 3,
              body: next.body,
              at: next.at,
            ),
          ),
          isNull,
        );
        expect(
          await bob.messenger.open(
            ChatIncoming(
              id: 100,
              fromUser: _alice,
              fromDevice: 7,
              body: 'not-a-message',
              at: next.at,
            ),
          ),
          isNull,
        );

        // The library fails to load: it can't be opened now, so it stays.
        bob.platform.broken = true;
        await expectLater(bob.messenger.open(next), throwsA(anything));
        bob.platform.broken = false;
        expect(utf8.decode((await bob.messenger.open(next))!.plain), 'twice');
      },
    );
  });

  group('storing what arrived', () {
    test('a message whose storing failed opens again, the same', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone alice = await _phone(server, _alice, name: 'a');
      final _Phone bob = await _phone(
        server,
        _bob,
        name: 'b',
        seed: 2,
        firstDeviceId: 3,
      );
      await alice.send(_bob, 'keep me');
      await alice.send(_bob, 'and me');

      final List<String> stored = <String>[];
      bool diskFull = true;
      final ChatInbox inbox = ChatInbox(
        bob.relay,
        deviceId: 3,
        handle: (ChatIncoming m) async {
          final ChatReceived? r = await bob.messenger.open(m);
          if (diskFull) throw StateError('disk full');
          if (r != null) stored.add(utf8.decode(r.plain));
        },
        onTaken: bob.messenger.stored,
      );

      // Opened, then storing failed: it stays on the relay.
      expect(await inbox.drain(), 0);
      expect(server.queue, hasLength(2));
      expect(bob.platform.keptOpened, hasLength(1));

      diskFull = false;
      expect(await inbox.drain(), 2);
      expect(stored, <String>['keep me', 'and me']);
      expect(server.queue, isEmpty);
      // Gone from the relay: nothing is kept any more.
      expect(bob.platform.keptOpened, isEmpty);
    });
  });

  group('when sending can\'t work', () {
    test('says why', () async {
      final FakeChatServer server = FakeChatServer();
      final _Phone alice = await _phone(server, _alice, name: 'a');
      final _Phone off = await _phone(
        server,
        _carol,
        name: 'c',
        seed: 3,
        on: false,
      );
      await _phone(server, _bob, name: 'b', seed: 2, firstDeviceId: 3);

      // Carol never turned private chat on: not to her, not from her.
      await expectLater(
        alice.send(_carol, 'x'),
        _problem(ChatSendProblem.noPrivateChat),
      );
      await expectLater(off.send(_bob, 'x'), _problem(ChatSendProblem.notOn));
      await expectLater(off.send(_carol, 'x'), _problem(ChatSendProblem.notOn));

      // Signed out.
      alice.relay.userId = null;
      await expectLater(alice.send(_bob, 'x'), _problem(ChatSendProblem.notOn));
      alice.relay.userId = _alice;

      server.relayFailing = ChatRelayProblem.tooManySends;
      await expectLater(
        alice.send(_bob, 'x'),
        _problem(ChatSendProblem.tooMany),
      );
      server.relayFailing = ChatRelayProblem.queueFull;
      await expectLater(
        alice.send(_bob, 'x'),
        _problem(ChatSendProblem.tooMany),
      );
      server.relayFailing = ChatRelayProblem.failed;
      await expectLater(
        alice.send(_bob, 'x'),
        _problem(ChatSendProblem.failed),
      );
      server.relayFailing = null;

      // The list can't be reached.
      server.failing = ChatDirectoryProblem.failed;
      _clock = _clock.add(ChatMessenger.fresh);
      await expectLater(
        alice.send(_bob, 'x'),
        _problem(ChatSendProblem.failed),
      );
      server.failing = null;

      // Bob turned private chat off since.
      expect((await alice.send(_bob, 'still here')).ok, isTrue);
      server.accounts.remove(_bob);
      server.devices.remove(_bob);
      await expectLater(
        alice.send(_bob, 'x'),
        _problem(ChatSendProblem.noPrivateChat),
      );
    });
  });

  group('padding', () {
    test('hides the length to within 160 bytes and comes off again', () {
      for (final int n in <int>[0, 1, 158, 159, 160, 161, 400]) {
        final Uint8List plain = Uint8List.fromList(
          List<int>.generate(n, (int i) => i % 7),
        );
        final Uint8List padded = ChatPadding.pad(plain);
        expect(padded.length % ChatPadding.block, 0);
        expect(padded.length, greaterThan(n));
        expect(padded.length - n, lessThanOrEqualTo(ChatPadding.block));
        expect(ChatPadding.unpad(padded), plain);
      }
      // Text that ends in zeros keeps them.
      expect(
        ChatPadding.unpad(ChatPadding.pad(Uint8List.fromList(<int>[1, 0, 0]))),
        <int>[1, 0, 0],
      );
      expect(ChatPadding.unpad(Uint8List(160)), isNull);
      expect(ChatPadding.unpad(Uint8List.fromList(<int>[1, 2, 0])), isNull);
      expect(ChatPadding.unpad(Uint8List(0)), isNull);
    });
  });
}
