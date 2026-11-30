import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_inbox.dart';
import 'package:zerotrust_messages/chat/chat_platform.dart';
import 'package:zerotrust_messages/chat/chat_relay.dart';

import 'support/fake_chat.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';

/// Puts a phone of [user] on the list, as turning private chat on does.
Future<ChatDevice> _list(FakeChatServer server, String user, int id) async {
  final ChatDevice device = await FakeChatPlatform(
    name: '$id',
    firstDeviceId: id,
  ).create(user);
  server.devices.putIfAbsent(user, () => <int, FakeChatRow>{})[id] =
      FakeChatRow(device, 'sig');
  return device;
}

ChatOutgoing _for(ChatDevice device, String body) => ChatOutgoing(
  deviceId: device.deviceId,
  registrationId: device.registrationId,
  body: body,
);

void main() {
  group('what the relay says', () {
    test('a send that went through, as the server answers it', () {
      final ChatSendResult r = ChatSendResult.fromJson(<String, dynamic>{
        'ok': true,
        'sent': 2,
        'at': '2026-11-29T19:20:00.123456+00:00',
      });
      expect(r.ok, isTrue);
      expect(r.sent, 2);
      expect(r.at, DateTime.utc(2026, 11, 29, 19, 20, 0, 123, 456));
      expect(r.missing, isEmpty);
      expect(r.gone, isFalse);
    });

    test('a send that was refused says which phones to fix', () {
      final ChatSendResult r = ChatSendResult.fromJson(<String, dynamic>{
        'ok': false,
        'missing': <dynamic>[4],
        'extra': <dynamic>[5, 6],
        'stale': <dynamic>[3],
        'gone': false,
      });
      expect(r.ok, isFalse);
      expect(r.sent, 0);
      expect(r.at, isNull);
      expect(r.missing, <int>[4]);
      expect(r.extra, <int>[5, 6]);
      expect(r.stale, <int>[3]);

      expect(
        ChatSendResult.fromJson(<String, dynamic>{
          'ok': false,
          'missing': <dynamic>[],
          'extra': <dynamic>[1],
          'stale': <dynamic>[],
          'gone': true,
        }).gone,
        isTrue,
      );
    });

    test('a sealed message is sent in the shape the server reads', () {
      expect(
        const ChatOutgoing(
          deviceId: 7,
          registrationId: 1234,
          body: 'AbC_-',
        ).toJson(),
        <String, Object?>{
          'device_id': 7,
          'registration_id': 1234,
          'body': 'AbC_-',
        },
      );
    });

    test('a waiting message is read as the server sends it', () {
      final ChatIncoming m = ChatIncoming.fromRow(<String, dynamic>{
        'id': 41,
        'from_user': _bob,
        'from_device': 9,
        'body': 'AbC_-',
        'created_at': '2026-11-29T21:20:00+02:00',
      })!;
      expect(m.id, 41);
      expect(m.fromUser, _bob);
      expect(m.fromDevice, 9);
      expect(m.body, 'AbC_-');
      expect(m.at, DateTime.utc(2026, 11, 29, 19, 20));
      // A row that is not a message is passed over, not a crash.
      expect(ChatIncoming.fromRow(<String, dynamic>{'id': 42}), isNull);
    });

    test('database errors are told apart', () {
      ChatRelayProblem of(String? code, String message) =>
          SupabaseChatRelay.problemOf(code, message);
      expect(of('PGRST202', 'no function'), ChatRelayProblem.notSetUp);
      expect(of('PGRST205', 'no table'), ChatRelayProblem.notSetUp);
      expect(of('P0001', 'zt_chat_no_device'), ChatRelayProblem.noDevice);
      expect(of('P0001', 'zt_chat_bad_message'), ChatRelayProblem.badMessage);
      expect(
        of('P0001', 'zt_chat_too_many_sends'),
        ChatRelayProblem.tooManySends,
      );
      expect(of('P0001', 'zt_chat_queue_full'), ChatRelayProblem.queueFull);
      expect(of('23503', 'foreign key'), ChatRelayProblem.failed);
      expect(of(null, 'timeout'), ChatRelayProblem.failed);
    });
  });

  group('the inbox', () {
    late FakeChatServer server;
    late ChatDevice alicePhone;
    late ChatDevice bobPhone;
    late FakeChatRelay alice;
    late FakeChatRelay bob;
    late List<String> opened;

    setUp(() async {
      server = FakeChatServer();
      alicePhone = await _list(server, _alice, 7);
      bobPhone = await _list(server, _bob, 9);
      alice = FakeChatRelay(server, _alice);
      bob = FakeChatRelay(server, _bob);
      opened = <String>[];
    });

    Future<void> bobWrites(String body) async {
      final ChatSendResult r = await bob.send(
        to: _alice,
        fromDevice: bobPhone.deviceId,
        messages: <ChatOutgoing>[_for(alicePhone, body)],
      );
      expect(r.ok, isTrue);
    }

    ChatInbox inbox({ChatIncomingHandler? handle, int batch = 100}) =>
        ChatInbox(
          alice,
          deviceId: alicePhone.deviceId,
          batch: batch,
          handle: handle ?? (ChatIncoming m) async => opened.add(m.body),
        );

    test('hands over what waits, in order, and the relay forgets it', () async {
      await bobWrites('one');
      await bobWrites('two');
      await bobWrites('three');

      expect(await inbox().drain(), 3);
      expect(opened, <String>['one', 'two', 'three']);
      expect(server.queue, isEmpty);
      // Nothing waits: nothing happens.
      expect(await inbox().drain(), 0);
    });

    test('says who the message is from', () async {
      await bobWrites('hello');
      late ChatIncoming got;
      await inbox(handle: (ChatIncoming m) async => got = m).drain();
      expect(got.fromUser, _bob);
      expect(got.fromDevice, 9);
      expect(got.at, server.now);
    });

    test('takes only this phone\'s messages', () async {
      final ChatDevice tablet = await _list(server, _alice, 8);
      final ChatSendResult r = await bob.send(
        to: _alice,
        fromDevice: bobPhone.deviceId,
        messages: <ChatOutgoing>[
          _for(alicePhone, 'for the phone'),
          _for(tablet, 'for the tablet'),
        ],
      );
      expect(r.sent, 2);

      await inbox().drain();
      expect(opened, <String>['for the phone']);
      expect(server.queue.single.toDevice, 8);
    });

    test('a message the app can\'t take now stays, with the ones after '
        'it', () async {
      await bobWrites('one');
      await bobWrites('two');
      await bobWrites('three');
      bool storageWorks = false;
      final ChatInbox box = inbox(
        handle: (ChatIncoming m) async {
          if (m.body == 'two' && !storageWorks) throw StateError('disk full');
          opened.add(m.body);
        },
      );

      expect(await box.drain(), 1);
      expect(opened, <String>['one']);
      expect(server.queue.map((FakeQueued q) => q.message.body), <String>[
        'two',
        'three',
      ]);

      storageWorks = true;
      expect(await box.drain(), 2);
      expect(opened, <String>['one', 'two', 'three']);
      expect(server.queue, isEmpty);
    });

    test('a message is not handed over twice when the relay could not be '
        'told', () async {
      await bobWrites('one');
      server.loseNextTaken = true;
      final ChatInbox box = inbox();

      await expectLater(box.drain(), throwsA(isA<ChatRelayException>()));
      expect(opened, <String>['one']);
      expect(server.queue, hasLength(1));

      await bobWrites('two');
      expect(await box.drain(), 1);
      expect(opened, <String>['one', 'two']);
      expect(server.queue, isEmpty);
    });

    test('goes on until nothing waits, however many there are', () async {
      for (int i = 0; i < 7; i++) {
        await bobWrites('m$i');
      }
      expect(await inbox(batch: 3).drain(), 7);
      expect(opened, <String>[for (int i = 0; i < 7; i++) 'm$i']);
      expect(server.queue, isEmpty);
    });

    test('while the app is open a new message arrives by itself', () async {
      final ChatInbox box = inbox();
      await bobWrites('before');
      await box.start();
      expect(box.isListening, isTrue);
      expect(opened, <String>['before']);

      await bobWrites('live');
      await pumpEventQueue();
      expect(opened, <String>['before', 'live']);
      expect(server.queue, isEmpty);

      await box.stop();
      expect(box.isListening, isFalse);
      await bobWrites('after');
      await pumpEventQueue();
      expect(opened, <String>['before', 'live']);
      expect(server.queue, hasLength(1));
    });

    test('a message that came while nobody listened is fetched when '
        'listening connects again', () async {
      final ChatInbox box = inbox();
      await box.start();
      await pumpEventQueue();
      // The connection drops; meanwhile Bob writes, and his bell rings
      // for nobody.
      final List<void Function()> listening = <void Function()>[
        ...server.listeners[_alice]!,
      ];
      server.listeners[_alice]!.clear();
      await bobWrites('while away');
      await pumpEventQueue();
      expect(opened, isEmpty);

      server.listeners[_alice]!.addAll(listening);
      alice.reconnect();
      await pumpEventQueue();
      expect(opened, <String>['while away']);
      expect(server.queue, isEmpty);
      await box.stop();
    });

    test('a message that arrives during a fetch is not left behind', () async {
      final Completer<void> slow = Completer<void>();
      final ChatInbox box = inbox(
        handle: (ChatIncoming m) async {
          if (m.body == 'one') await slow.future;
          opened.add(m.body);
        },
      );
      await bobWrites('one');
      await box.start().timeout(
        const Duration(milliseconds: 10),
        onTimeout: () {},
      );
      // The first fetch is still busy with "one" when "two" rings.
      await bobWrites('two');
      final Future<int> second = box.drain();
      slow.complete();
      expect(await second, 2);
      expect(opened, <String>['one', 'two']);
      expect(server.queue, isEmpty);
      await box.stop();
    });

    test('no connection: starting is quiet, asking says so', () async {
      await bobWrites('one');
      server.relayFailing = ChatRelayProblem.failed;
      final ChatInbox box = inbox();
      await box.start();
      expect(opened, isEmpty);
      await expectLater(
        box.drain(),
        throwsA(
          isA<ChatRelayException>().having(
            (ChatRelayException e) => e.problem,
            'problem',
            ChatRelayProblem.failed,
          ),
        ),
      );

      server.relayFailing = null;
      expect(await box.drain(), 1);
      expect(opened, <String>['one']);
      await box.stop();
    });
  });

  group('the stand-in relay keeps the server\'s rules', () {
    test('every phone of the recipient, or nothing', () async {
      final FakeChatServer server = FakeChatServer();
      final ChatDevice phone = await _list(server, _alice, 7);
      final ChatDevice tablet = await _list(server, _alice, 8);
      final ChatDevice bobPhone = await _list(server, _bob, 9);
      final FakeChatRelay bob = FakeChatRelay(server, _bob);

      ChatSendResult r = await bob.send(
        to: _alice,
        fromDevice: 9,
        messages: <ChatOutgoing>[_for(phone, 'm')],
      );
      expect(r.ok, isFalse);
      expect(r.missing, <int>[8]);

      r = await bob.send(
        to: _alice,
        fromDevice: 9,
        messages: <ChatOutgoing>[
          _for(phone, 'm'),
          const ChatOutgoing(deviceId: 8, registrationId: 1, body: 'm'),
        ],
      );
      expect(r.stale, <int>[8]);
      expect(server.queue, isEmpty);

      await expectLater(
        bob.send(to: _alice, fromDevice: 3, messages: <ChatOutgoing>[]),
        throwsA(isA<ChatRelayException>()),
      );

      // A copy for one's own other phones leaves the sending phone out.
      final FakeChatRelay alice = FakeChatRelay(server, _alice);
      r = await alice.send(
        to: _alice,
        fromDevice: 7,
        messages: <ChatOutgoing>[_for(tablet, 'copy')],
      );
      expect(r.ok, isTrue);
      expect(bobPhone.deviceId, 9);
    });
  });
}
