import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_content.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_keys_controller.dart';
import 'package:zerotrust_messages/chat/chat_messenger.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';

import 'support/fake_chat.dart';
import 'support/chat_phone.dart';
import 'support/fake_sync_backend.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';

void main() {
  setUp(() => chatTestNow = DateTime.utc(2026, 11, 30, 9));

  group('a conversation', () {
    test('a message goes, is kept on both sides, and counts as unread '
        'until looked at', () async {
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
      expect(alice.state.running, isTrue);
      expect(bob.state.running, isTrue);

      expect(
        await alice.service.send(_bob, '  hello Bob  '),
        ChatSendOutcome.sent,
      );
      final ChatMessage mine = (await alice.history.messages(_bob)).single;
      expect(mine.body, 'hello Bob');
      expect(mine.mine, isTrue);
      expect(mine.status, ChatStatus.sent);
      expect(ChatContent.isId(mine.id), isTrue);

      await bob.fetch();
      final ChatMessage got = (await bob.history.messages(_alice)).single;
      expect(got.id, mine.id);
      expect(got.body, 'hello Bob');
      expect(got.mine, isFalse);
      expect(got.status, ChatStatus.received);
      expect(got.fromDevice, 7);
      expect(got.at, mine.at);
      expect(server.queue, isEmpty);

      List<ChatConversation> list = await bob.history.conversations();
      expect(list.single.peer, _alice);
      expect(list.single.unread, 1);
      await bob.service.markRead(_alice);
      list = await bob.history.conversations();
      expect(list.single.unread, 0);

      chatTestNow = chatTestNow.add(const Duration(minutes: 1));
      await bob.service.send(_alice, 'hi Alice', replyTo: got.id);
      await alice.fetch();
      expect(await alice.texts(_bob), <String>['hello Bob', 'hi Alice']);
      expect((await alice.history.messages(_bob)).last.replyTo, got.id);
      // The account's key for each other, as first seen, is kept.
      expect((await alice.history.peer(_bob))!.identity, isNotNull);
      expect((await bob.history.peer(_alice))!.identity, isNotNull);
    });

    test('what is sent reaches this account\'s other phones too', () async {
      final FakeChatServer server = FakeChatServer();
      final Map<String, FakeSyncBackend> vaults = <String, FakeSyncBackend>{};
      final ChatPhone alice = await chatPhone(
        server,
        vaults,
        _alice,
        name: 'a',
        seed: 1,
      );
      final ChatPhone tablet = await chatPhone(
        server,
        vaults,
        _alice,
        name: 't',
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
      await tablet.on();
      await bob.on();

      await alice.service.send(_bob, 'from the phone');
      await tablet.fetch();
      final ChatMessage copy = (await tablet.history.messages(_bob)).single;
      expect(copy.mine, isTrue);
      // Sent, or already delivered (Bob's phone took it at once).
      expect(copy.status.went, isTrue);
      expect(copy.body, 'from the phone');

      chatTestNow = chatTestNow.add(const Duration(minutes: 1));
      await bob.service.send(_alice, 'to both');
      await alice.fetch();
      await tablet.fetch();
      expect(await alice.texts(_bob), <String>['from the phone', 'to both']);
      expect(await tablet.texts(_bob), <String>['from the phone', 'to both']);

      // Both phones wrote the same items: after syncing, still one copy
      // of each.
      await alice.engine.sync();
      await tablet.engine.sync();
      await alice.engine.sync();
      expect(await alice.texts(_bob), <String>['from the phone', 'to both']);
      expect(await tablet.texts(_bob), <String>['from the phone', 'to both']);
    });
  });

  group('when sending fails', () {
    test(
      'the message stays, says why, and goes once when sent again',
      () async {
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

        expect(
          await alice.service.send(_bob, 'are you there?'),
          ChatSendOutcome.failed,
        );
        final ChatMessage failed = (await alice.history.messages(_bob)).single;
        expect(failed.status, ChatStatus.failed);
        expect(failed.problem, ChatSendProblem.noPrivateChat.name);

        await bob.on();
        expect(
          await alice.service.resend(_bob, failed.id),
          ChatSendOutcome.sent,
        );
        final ChatMessage sent = (await alice.history.messages(_bob)).single;
        expect(sent.status, ChatStatus.sent);
        expect(sent.problem, isNull);
        expect(sent.id, failed.id);
        // Sent again although it arrived: the other side keeps it once.
        await alice.history.put(
          sent.withStatus(ChatStatus.failed, problem: 'x'),
        );
        expect(
          await alice.service.resend(_bob, failed.id),
          ChatSendOutcome.sent,
        );
        await bob.fetch();
        expect(await bob.texts(_alice), <String>['are you there?']);
        // A message that went can't be sent again.
        expect(
          await alice.service.resend(_bob, failed.id),
          ChatSendOutcome.badText,
        );
      },
    );

    test('a send cut short by closing the app can be sent again', () async {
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
      // Kept as "sending", then the app was closed before it went.
      final ChatMessage cut = ChatMessage(
        peer: _bob,
        id: ChatContent.newId(Random(7)),
        mine: true,
        at: chatTestNow,
        order: chatTestNow,
        status: ChatStatus.sending,
        body: 'cut short',
      );
      await alice.history.put(cut);
      // One that is being sent right now, on another phone perhaps.
      chatTestNow = chatTestNow.add(const Duration(minutes: 5));
      final ChatMessage now = ChatMessage(
        peer: _bob,
        id: ChatContent.newId(Random(8)),
        mine: true,
        at: chatTestNow,
        order: chatTestNow,
        status: ChatStatus.sending,
        body: 'going now',
      );
      await alice.history.put(now);

      // Opened again.
      alice.app.read(chatLockedProvider.notifier).set(true);
      await alice.service.update();
      alice.app.read(chatLockedProvider.notifier).set(false);
      await alice.service.update();
      final ChatMessage after = (await alice.history.message(
        _bob,
        cut.id,
        mine: true,
      ))!;
      expect(after.status, ChatStatus.failed);
      expect(after.problem, ChatSendProblem.failed.name);
      expect(
        (await alice.history.message(_bob, now.id, mine: true))!.status,
        ChatStatus.sending,
      );
      expect(await alice.service.resend(_bob, cut.id), ChatSendOutcome.sent);
      await bob.fetch();
      expect(await bob.texts(_alice), <String>['cut short']);
    });

    test(
      'nothing goes while chat isn\'t running, and texts are checked',
      () async {
        final FakeChatServer server = FakeChatServer();
        final Map<String, FakeSyncBackend> vaults = <String, FakeSyncBackend>{};
        final ChatPhone alice = await chatPhone(
          server,
          vaults,
          _alice,
          name: 'a',
          seed: 1,
        );
        expect(alice.state.running, isFalse);
        expect(await alice.service.send(_bob, 'x'), ChatSendOutcome.notRunning);

        await alice.on();
        expect(await alice.service.send(_bob, '   '), ChatSendOutcome.badText);
        expect(
          await alice.service.send(_bob, 'x' * (ChatContent.maxBody + 1)),
          ChatSendOutcome.badText,
        );
        expect(await alice.history.messages(_bob), isEmpty);

        // Locked: it stops; unlocked: it runs again.
        alice.app.read(chatLockedProvider.notifier).set(true);
        await alice.service.update();
        expect(alice.state.running, isFalse);
        expect(server.listeners[_alice], isEmpty);
        alice.app.read(chatLockedProvider.notifier).set(false);
        await alice.service.update();
        expect(alice.state.running, isTrue);

        // Turned off: it stops.
        await alice.app.read(chatKeysProvider.notifier).turnOff();
        await alice.service.update();
        expect(alice.state.running, isFalse);
      },
    );
  });

  group('what arrives', () {
    test(
      'only real messages are kept, and a copy needs its own account',
      () async {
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
        final ChatPhone tablet = await chatPhone(
          server,
          vaults,
          _alice,
          name: 't',
          seed: 1,
        );
        await alice.on();
        await bob.on();
        await tablet.on();

        // Bob's own messenger, sending what the app never would.
        final ChatMessenger raw = ChatMessenger(
          platform: bob.platform,
          directory: bob.directory,
          relay: bob.relay,
          trust: MemoryChatTrust(),
          now: () => chatTestNow,
        );
        Future<void> send(String to, Object json) =>
            raw.send(to, Uint8List.fromList(utf8.encode(jsonEncode(json))));
        final String id = ChatContent.newId(Random(1));
        final int t = chatTestNow.millisecondsSinceEpoch;
        await send(_alice, 'not a message');
        await send(_alice, <String, Object?>{
          'v': 1,
          'k': 'text',
          'i': 'short',
          't': t,
        });
        // Bob claims his message is Alice's own copy of one to Carol: it is
        // filed as his.
        await send(_alice, <String, Object?>{
          'v': 1,
          'k': 'text',
          'i': id,
          't': t,
          'b': 'mine, really',
          'to': 'carol',
        });
        // A kind this version doesn't know is kept, to say so.
        await send(_alice, <String, Object?>{
          'v': 2,
          'k': 'poll',
          'i': ChatContent.newId(Random(2)),
          't': t,
        });
        // A time no DateTime can hold: dropped, and it holds up nothing.
        await send(_alice, <String, Object?>{
          'v': 1,
          'k': 'text',
          'i': ChatContent.newId(Random(4)),
          't': 8640000000000001,
          'b': 'from beyond',
        });
        await send(_alice, <String, Object?>{
          'v': 1,
          'k': 'text',
          'i': ChatContent.newId(Random(5)),
          't': -1e300,
          'b': 'from before',
        });
        await alice.fetch();
        final List<ChatMessage> got = await alice.history.messages(_bob);
        expect(got, hasLength(2));
        expect(got.first.body, 'mine, really');
        expect(got.first.mine, isFalse);
        expect(got.last.known, isFalse);
        expect((await alice.history.conversations()).single.peer, _bob);
        expect(
          server.queue.where(
            (FakeQueued q) => q.toUser == _alice && q.toDevice == 7,
          ),
          isEmpty,
        );

        // The same message again: kept once.
        await send(_alice, <String, Object?>{
          'v': 1,
          'k': 'text',
          'i': id,
          't': t,
          'b': 'changed',
        });
        await alice.fetch();
        expect((await alice.history.messages(_bob)).first.body, 'mine, really');

        // A copy from Alice's own phone that doesn't say whom it was for.
        final ChatMessenger own = ChatMessenger(
          platform: alice.platform,
          directory: alice.directory,
          relay: alice.relay,
          trust: MemoryChatTrust(),
          now: () => chatTestNow,
        );
        await own.send(
          _alice,
          ChatContent(
            id: ChatContent.newId(Random(3)),
            sentAt: chatTestNow,
            kind: ChatContent.textKind,
            body: 'lost',
          ).encode(),
        );
        await tablet.fetch();
        expect(await tablet.history.conversations(), hasLength(1));
        expect(
          (await tablet.history.messages(_bob)).map((ChatMessage m) => m.body),
          isNot(contains('lost')),
        );
      },
    );
  });
}
