import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/chat/chat_content.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';

import 'support/fake_sync_backend.dart';

DateTime _t(int minute) => DateTime.utc(2026, 11, 30, 9, minute);

Future<ChatHistory> _history() async {
  final InMemoryItemStore store = InMemoryItemStore();
  return ChatHistory(
    store: store,
    engine: await ItemSyncEngine.fromVault(
      appId: 'messages',
      appKey: await KeyHierarchy.appKey(
        Uint8List.fromList(List<int>.filled(32, 1)),
        'messages',
      ),
      deviceId: 'd1',
      store: store,
      backend: FakeSyncBackend(),
    ),
  );
}

ChatMessage _message(
  String peer,
  String body, {
  required int minute,
  bool mine = false,
  String? id,
}) => ChatMessage(
  peer: peer,
  id: id ?? ChatContent.newId(Random(minute + body.length)),
  mine: mine,
  at: _t(minute),
  order: _t(minute),
  status: mine ? ChatStatus.sent : ChatStatus.received,
  body: body,
);

void main() {
  group('what a message carries', () {
    test('goes and comes back the same', () {
      final ChatContent c = ChatContent.text(
        'שלום, hello',
        sentAt: _t(1),
        replyTo: ChatContent.newId(Random(1)),
        random: Random(2),
      );
      final ChatContent back = ChatContent.decode(c.encode())!;
      expect(back.id, c.id);
      expect(back.sentAt, _t(1));
      expect(back.body, 'שלום, hello');
      expect(back.replyTo, c.replyTo);
      expect(back.to, isNull);
      expect(back.known, isTrue);
      expect(ChatContent.decode(c.copyFor('bob').encode())!.to, 'bob');
    });

    test(
      'what isn\'t a message is refused; an unknown kind is kept as such',
      () {
        Uint8List json(Object o) =>
            Uint8List.fromList(utf8.encode(jsonEncode(o)));
        final String id = ChatContent.newId(Random(3));
        expect(
          ChatContent.decode(Uint8List.fromList(<int>[0xff, 0xfe])),
          isNull,
        );
        expect(ChatContent.decode(json(<int>[1, 2])), isNull);
        expect(
          ChatContent.decode(json(<String, Object?>{'k': 'text', 'i': id})),
          isNull,
        );
        expect(
          ChatContent.decode(
            json(<String, Object?>{'k': 'text', 'i': 'ABC', 't': 1}),
          ),
          isNull,
        );
        expect(
          ChatContent.decode(
            json(<String, Object?>{
              'k': 'text',
              'i': id,
              't': 1,
              'b': 'x' * (ChatContent.maxBody + 1),
            }),
          ),
          isNull,
        );
        final ChatContent? poll = ChatContent.decode(
          json(<String, Object?>{
            'v': 9,
            'k': 'poll',
            'i': id,
            't': 1,
            'r': 'bad',
          }),
        );
        expect(poll!.known, isFalse);
        expect(poll.replyTo, isNull);
      },
    );
  });

  group('the account\'s items', () {
    test(
      'a message is kept once, and the conversations count what is unread',
      () async {
        final ChatHistory history = await _history();
        final ChatMessage hello = _message('bob', 'hello', minute: 1);
        expect(await history.add(hello), isTrue);
        expect(
          await history.add(
            _message('bob', 'changed', minute: 1, id: hello.id),
          ),
          isFalse,
        );
        // Mine with the same id is another message.
        expect(
          await history.add(
            _message('bob', 'mine', minute: 2, mine: true, id: hello.id),
          ),
          isTrue,
        );
        await history.add(_message('bob', 'again', minute: 3));
        await history.add(_message('carol', 'hi', minute: 2));

        expect(
          (await history.messages('bob')).map((ChatMessage m) => m.body),
          <String>['hello', 'mine', 'again'],
        );
        List<ChatConversation> list = await history.conversations();
        expect(list.map((ChatConversation c) => c.peer), <String>[
          'bob',
          'carol',
        ]);
        expect(list.first.unread, 2);
        expect(list.first.newest.body, 'again');

        await history.markRead('bob', _t(1));
        list = await history.conversations();
        expect(list.first.unread, 1);
        // Read never goes back.
        await history.markRead('bob', _t(0));
        expect((await history.peer('bob'))!.read, _t(1));
      },
    );

    test('a message reads back as it was written', () async {
      final ChatHistory history = await _history();
      final ChatMessage m = ChatMessage(
        peer: 'bob',
        id: ChatContent.newId(Random(4)),
        mine: true,
        at: _t(5),
        order: _t(6),
        status: ChatStatus.failed,
        body: 'x',
        replyTo: ChatContent.newId(Random(5)),
        problem: 'tooMany',
      );
      await history.put(m);
      final ChatMessage back = (await history.message(
        'bob',
        m.id,
        mine: true,
      ))!;
      expect(back.at, _t(5));
      expect(back.order, _t(6));
      expect(back.status, ChatStatus.failed);
      expect(back.problem, 'tooMany');
      expect(back.replyTo, m.replyTo);
      expect(back.withStatus(ChatStatus.sent).problem, isNull);
      final ChatMessage other = ChatMessage(
        peer: 'bob',
        id: ChatContent.newId(Random(6)),
        mine: false,
        at: _t(5),
        order: _t(5),
        status: ChatStatus.received,
        kind: 'poll',
        fromDevice: 3,
        keyChanged: true,
      );
      await history.put(other);
      final ChatMessage o = (await history.message(
        'bob',
        other.id,
        mine: false,
      ))!;
      expect(o.known, isFalse);
      expect(o.fromDevice, 3);
      expect(o.keyChanged, isTrue);
    });

    test('the account key first seen is kept with the person', () async {
      final ChatHistory history = await _history();
      final VaultChatTrust trust = VaultChatTrust(history);
      final ZtPublicIdentity bob = (await ZtIdentity.fromDek(
        List<int>.filled(32, 2),
      )).public;
      expect(await trust.seen('bob'), isNull);
      await history.savePeer(const ChatPeer(userId: 'bob', name: 'Bob'));
      await trust.remember('bob', bob);
      final ChatPeer p = (await history.peer('bob'))!;
      expect(p.identity, bob);
      expect(p.name, 'Bob');
      expect(await trust.seen('bob'), bob);
    });
  });
}
