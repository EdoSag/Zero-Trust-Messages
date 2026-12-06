import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_content.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_messenger.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';
import 'package:zerotrust_messages/chat/chat_relay.dart';

import 'support/chat_phone.dart';
import 'support/fake_chat.dart';
import 'support/fake_sync_backend.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';

/// Alice and Bob, both on.
Future<(FakeChatServer, ChatPhone, ChatPhone)> _two() async {
  final FakeChatServer server = FakeChatServer();
  final Map<String, FakeSyncBackend> vaults = <String, FakeSyncBackend>{};
  final ChatPhone alice = await chatPhone(
    server,
    vaults,
    _alice,
    name: 'a',
    seed: 1,
  );
  final ChatPhone bob = await chatPhone(
    server,
    vaults,
    _bob,
    name: 'b',
    seed: 2,
    firstDeviceId: 3,
  );
  await alice.on();
  await bob.on();
  return (server, alice, bob);
}

/// A sender that can say anything, as Bob.
ChatMessenger _raw(ChatPhone phone) => ChatMessenger(
  platform: phone.platform,
  directory: phone.directory,
  relay: phone.relay,
  trust: MemoryChatTrust(),
  now: () => chatTestNow,
);

Future<ChatMessage> _only(ChatPhone phone, String peer) async =>
    (await phone.history.messages(peer)).single;

void main() {
  setUp(() => chatTestNow = DateTime.utc(2026, 12, 6, 9));
  _notifications();

  group('receipts', () {
    test('a message shows delivered once it arrived, and read once looked '
        'at', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await alice.service.send(_bob, 'hello');
      expect((await _only(alice, _bob)).status, ChatStatus.sent);

      await bob.fetch();
      await alice.fetch();
      expect((await _only(alice, _bob)).status, ChatStatus.delivered);

      await bob.service.markRead(_alice);
      await alice.fetch();
      expect((await _only(alice, _bob)).status, ChatStatus.read);

      // Looking again tells nothing new.
      await bob.service.markRead(_alice);
      await alice.fetch();
      expect((await _only(alice, _bob)).status, ChatStatus.read);
    });

    test('a receipt that comes while the message still says "sending" '
        'moves it on', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      final ChatMessage sending = ChatMessage(
        peer: _bob,
        id: '0123456789abcdef0123456789abcdef',
        mine: true,
        at: chatTestNow,
        order: chatTestNow,
        status: ChatStatus.sending,
        body: 'hello',
      );
      await alice.history.put(sending);
      await _raw(bob).send(
        _alice,
        ChatContent.receipt(
          <String>['0123456789abcdef0123456789abcdef'],
          read: false,
          sentAt: chatTestNow,
        ).encode(),
      );
      await alice.fetch();
      expect((await _only(alice, _bob)).status, ChatStatus.delivered);
    });

    test('a receipt that couldn\'t go is sent with the next fetch', () async {
      final (FakeChatServer server, ChatPhone alice, ChatPhone bob) =
          await _two();
      await alice.service.send(_bob, 'hello');
      server.sendFailing = ChatRelayProblem.failed;
      await bob.fetch();
      await pumpEventQueue();
      server.sendFailing = null;
      await alice.fetch();
      expect((await _only(alice, _bob)).status, ChatStatus.sent);

      await bob.fetch();
      await pumpEventQueue();
      await alice.fetch();
      expect((await _only(alice, _bob)).status, ChatStatus.delivered);
    });

    test(
      'notes go quiet (they don\'t wake a closed app); messages don\'t',
      () async {
        final (FakeChatServer server, ChatPhone alice, ChatPhone bob) =
            await _two();
        await alice.service.send(_bob, 'hello');
        expect(
          server.everQueued
              .where((FakeQueued q) => q.toUser == _bob)
              .single
              .quiet,
          isFalse,
        );
        await bob.fetch();
        await pumpEventQueue();
        final List<FakeQueued> toAlice = <FakeQueued>[
          for (final FakeQueued q in server.everQueued)
            if (q.toUser == _alice) q,
        ];
        expect(toAlice, isNotEmpty);
        expect(toAlice.every((FakeQueued q) => q.quiet), isTrue);
      },
    );

    test('with read receipts off, no "read" goes, and none shows', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await bob.service.saveSettings(const ChatSettings(readReceipts: false));
      await alice.service.send(_bob, 'one');
      await bob.fetch();
      await bob.service.markRead(_alice);
      await alice.fetch();
      expect((await _only(alice, _bob)).status, ChatStatus.delivered);

      // Bob shares them, Alice doesn't: she doesn't see his either.
      await bob.service.saveSettings(const ChatSettings());
      await alice.service.saveSettings(const ChatSettings(readReceipts: false));
      chatTestNow = chatTestNow.add(const Duration(minutes: 1));
      await alice.service.send(_bob, 'two');
      await bob.fetch();
      await bob.service.markRead(_alice);
      await alice.fetch();
      expect(
        (await alice.history.messages(_bob)).map((ChatMessage m) => m.status),
        <ChatStatus>[ChatStatus.delivered, ChatStatus.delivered],
      );
    });

    test('a receipt can only name this account\'s own messages', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await bob.service.send(_alice, 'from Bob');
      await alice.fetch();
      final ChatMessage his = await _only(alice, _bob);
      await _raw(bob).send(
        _alice,
        ChatContent.receipt(
          <String>[his.id],
          read: true,
          sentAt: chatTestNow,
        ).encode(),
      );
      await alice.fetch();
      expect((await _only(alice, _bob)).status, ChatStatus.received);
    });
  });

  group('reactions', () {
    test('show on both sides, and the same one again takes it back', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await alice.service.send(_bob, 'lunch?');
      await bob.fetch();
      final ChatMessage got = await _only(bob, _alice);

      expect(await bob.service.react(got, '👍'), ChatChangeOutcome.done);
      expect((await _only(bob, _alice)).reactions, <String, String>{
        _bob: '👍',
      });
      await alice.fetch();
      expect((await _only(alice, _bob)).reactions, <String, String>{
        _bob: '👍',
      });

      await alice.service.react(await _only(alice, _bob), '❤️');
      await bob.fetch();
      expect((await _only(bob, _alice)).reactions, <String, String>{
        _bob: '👍',
        _alice: '❤️',
      });

      await bob.service.react(await _only(bob, _alice), '👍');
      await alice.fetch();
      expect((await _only(alice, _bob)).reactions, <String, String>{
        _alice: '❤️',
      });
    });
  });

  group('changing a message', () {
    test('an edit and a deletion reach the other side', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await alice.service.send(_bob, 'see you at 5');
      await bob.fetch();

      chatTestNow = chatTestNow.add(const Duration(minutes: 2));
      expect(
        await alice.service.edit(await _only(alice, _bob), 'see you at 6'),
        ChatChangeOutcome.done,
      );
      await bob.fetch();
      ChatMessage got = await _only(bob, _alice);
      expect(got.body, 'see you at 6');
      expect(got.edited, chatTestNow);
      expect((await _only(alice, _bob)).body, 'see you at 6');

      expect(
        await alice.service.deleteForEveryone(await _only(alice, _bob)),
        ChatChangeOutcome.done,
      );
      await bob.fetch();
      got = await _only(bob, _alice);
      expect(got.gone, isTrue);
      expect(got.body, isEmpty);
      expect((await _only(alice, _bob)).gone, isTrue);
    });

    test('only the writer can change a message, and only for a day', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await alice.service.send(_bob, 'mine');
      await bob.fetch();
      final ChatMessage got = await _only(bob, _alice);
      expect(bob.service.canChange(got), isFalse);
      expect(
        await bob.service.edit(got, 'changed'),
        ChatChangeOutcome.notAllowed,
      );

      // Bob says he changed Alice's message: nothing happens.
      await _raw(bob).send(
        _alice,
        ChatContent.edit(got.id, 'forged', sentAt: chatTestNow).encode(),
      );
      await _raw(
        bob,
      ).send(_alice, ChatContent.delete(got.id, sentAt: chatTestNow).encode());
      await alice.fetch();
      expect((await _only(alice, _bob)).body, 'mine');
      expect((await _only(alice, _bob)).gone, isFalse);

      chatTestNow = chatTestNow.add(const Duration(hours: 25));
      final ChatMessage old = await _only(alice, _bob);
      expect(alice.service.canChange(old), isFalse);
      expect(
        await alice.service.deleteForEveryone(old),
        ChatChangeOutcome.notAllowed,
      );
    });

    test('read receipts turned off after one couldn\'t go: it doesn\'t go '
        'later', () async {
      final (FakeChatServer server, ChatPhone alice, ChatPhone bob) =
          await _two();
      await alice.service.send(_bob, 'hello');
      await bob.fetch();
      await pumpEventQueue();
      server.sendFailing = ChatRelayProblem.failed;
      await bob.service.markRead(_alice);
      await bob.service.saveSettings(const ChatSettings(readReceipts: false));
      server.sendFailing = null;
      await bob.fetch();
      await pumpEventQueue();
      await alice.fetch();
      expect((await _only(alice, _bob)).status, ChatStatus.delivered);
    });

    test('a message deleted for oneself while it was going stays deleted, '
        'whether it went or not', () async {
      final (FakeChatServer server, ChatPhone alice, _) = await _two();
      for (final bool fails in <bool>[false, true]) {
        server.sendGate = Completer<void>();
        server.sendFailing = null;
        final Future<ChatSendOutcome> going = alice.service.send(
          _bob,
          fails ? 'fails' : 'goes',
        );
        await pumpEventQueue();
        await alice.service.deleteForMe(await _only(alice, _bob));
        if (fails) server.sendFailing = ChatRelayProblem.failed;
        server.sendGate!.complete();
        await going;
        expect(await alice.history.messages(_bob), isEmpty);
        chatTestNow = chatTestNow.add(const Duration(minutes: 1));
      }
      server.sendGate = null;
    });

    test('a message deleted for oneself doesn\'t come back when the relay '
        'brings it again', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await alice.service.send(_bob, 'hello');
      await bob.fetch();
      final ChatMessage m = await _only(bob, _alice);
      await bob.service.deleteForMe(m);
      expect(await bob.history.messages(_alice), isEmpty);
      expect(await bob.history.add(m), isFalse);
      expect(await bob.history.messages(_alice), isEmpty);
    });

    test('deleting for oneself leaves the other side\'s copy', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await alice.service.send(_bob, 'keep it');
      await bob.fetch();
      await alice.service.deleteForMe(await _only(alice, _bob));
      expect(await alice.history.messages(_bob), isEmpty);
      expect(await bob.texts(_alice), <String>['keep it']);
    });
  });

  group('typing', () {
    test('shows on the other side, at most every few seconds', () async {
      final (FakeChatServer server, ChatPhone alice, ChatPhone bob) =
          await _two();
      await alice.service.typing(_bob);
      final int queued = server.queue.length;
      await alice.service.typing(_bob);
      expect(server.queue.length, queued);
      await bob.fetch();
      expect(bob.app.read(chatTypingProvider), contains(_alice));

      // A message from her ends it.
      await alice.service.send(_bob, 'done');
      await bob.fetch();
      expect(bob.app.read(chatTypingProvider), isNot(contains(_alice)));
    });

    test('nothing shows when it is off, or when it is old', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await bob.service.saveSettings(const ChatSettings(typing: false));
      await alice.service.typing(_bob);
      await bob.fetch();
      expect(bob.app.read(chatTypingProvider), isEmpty);

      await bob.service.saveSettings(const ChatSettings());
      await _raw(alice).send(
        _bob,
        ChatContent.typing(
          sentAt: chatTestNow.subtract(const Duration(minutes: 5)),
        ).encode(),
      );
      await bob.fetch();
      expect(bob.app.read(chatTypingProvider), isEmpty);
    });
  });

  test('a newer version\'s note is dropped, its message shown as one it '
      'can\'t read', () async {
    final (_, ChatPhone alice, ChatPhone bob) = await _two();
    final ChatMessenger raw = _raw(alice);
    await raw.send(
      _bob,
      ChatContent(
        id: ChatContent.newId(Random(5)),
        sentAt: chatTestNow,
        kind: 'poll-vote',
        control: true,
      ).encode(),
    );
    await raw.send(
      _bob,
      ChatContent(
        id: ChatContent.newId(Random(6)),
        sentAt: chatTestNow,
        kind: 'poll',
        body: 'Where?',
      ).encode(),
    );
    await bob.fetch();
    final ChatMessage shown = await _only(bob, _alice);
    expect(shown.kind, 'poll');
    expect(shown.known, isFalse);
  });

  test('notes round-trip through their encoding', () {
    final ChatContent r = ChatContent.receipt(
      <String>[ChatContent.newId(Random(1)), 'not-an-id'],
      read: true,
      sentAt: chatTestNow,
    );
    final ChatContent back = ChatContent.decode(r.encode())!;
    expect(back.kind, ChatContent.receiptKind);
    expect(back.control, isTrue);
    expect(back.body, 'r');
    expect(back.ids, hasLength(1));
    final ChatContent e = ChatContent.decode(
      ChatContent.edit(
        ChatContent.newId(Random(2)),
        'new',
        sentAt: chatTestNow,
      ).copyFor(_bob).encode(),
    )!;
    expect(e.target, isNotNull);
    expect(e.to, _bob);
    expect(e.body, 'new');
  });
}

void _notifications() {
  group('notifications', () {
    test('a message notifies, unless its conversation is on the screen; '
        'notes never do', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await alice.service.send(_bob, 'one');
      await bob.fetch();
      expect(bob.parts.notified.value, 1);

      // Bob looks at the conversation with Alice.
      bob.parts.onScreen = true;
      bob.service.viewing(_alice);
      chatTestNow = chatTestNow.add(const Duration(minutes: 1));
      await alice.service.send(_bob, 'two');
      await bob.fetch();
      expect(bob.parts.notified.value, 1);

      // The app goes off the screen, still on that conversation.
      bob.parts.onScreen = false;
      chatTestNow = chatTestNow.add(const Duration(minutes: 1));
      await alice.service.send(_bob, 'three');
      await bob.fetch();
      expect(bob.parts.notified.value, 2);

      // A reaction, a receipt or "typing" says nothing.
      bob.service.viewing(null);
      await alice.service.react(
        (await alice.history.messages(_bob)).first,
        '👍',
      );
      await alice.service.typing(_bob);
      await bob.fetch();
      expect(bob.parts.notified.value, 2);
      // Nor does a copy of one's own message.
      await bob.service.send(_alice, 'mine');
      expect(bob.parts.notified.value, 2);
      await alice.fetch();
      expect(alice.parts.notified.value, 1);
    });

    test('coming back to the app takes the notification down only when a '
        'private chat screen shows', () async {
      final (_, _, ChatPhone bob) = await _two();
      bob.service.resumed();
      expect(bob.parts.unnotified, 0);

      bob.service.screen(open: true);
      bob.service.resumed();
      expect(bob.parts.unnotified, 1);

      bob.service.screen(open: false);
      bob.service.resumed();
      expect(bob.parts.unnotified, 1);
    });
  });
}
