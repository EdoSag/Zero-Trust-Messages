import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_content.dart';
import 'package:zerotrust_messages/chat/chat_group.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_messenger.dart';
import 'package:zerotrust_messages/chat/chat_relay.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';

import 'support/chat_phone.dart';
import 'support/fake_chat.dart';
import 'support/fake_sync_backend.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';
const String _carol = '00000000-0000-0000-0000-0000000ca201';
const String _dave = '00000000-0000-0000-0000-00000000da7e';

class _People {
  _People(this.server, this.alice, this.bob, this.carol, this.dave);

  final FakeChatServer server;
  final ChatPhone alice;
  final ChatPhone bob;
  final ChatPhone carol;
  final ChatPhone dave;

  Future<void> fetchAll() async {
    for (final ChatPhone p in <ChatPhone>[alice, bob, carol, dave]) {
      await p.fetch();
    }
  }
}

Future<_People> _people() async {
  final FakeChatServer server = FakeChatServer();
  final Map<String, FakeSyncBackend> vaults = <String, FakeSyncBackend>{};
  Future<ChatPhone> phone(String user, String name, int seed, int device) =>
      chatPhone(
        server,
        vaults,
        user,
        name: name,
        seed: seed,
        firstDeviceId: device,
      );
  final _People p = _People(
    server,
    await phone(_alice, 'a', 1, 7),
    await phone(_bob, 'b', 2, 3),
    await phone(_carol, 'c', 3, 11),
    await phone(_dave, 'd', 4, 15),
  );
  for (final ChatPhone x in <ChatPhone>[p.alice, p.bob, p.carol, p.dave]) {
    await x.on();
  }
  return p;
}

/// A sender that can say anything, as [phone]'s account.
ChatMessenger _raw(ChatPhone phone) => ChatMessenger(
  platform: phone.platform,
  directory: phone.directory,
  relay: phone.relay,
  trust: MemoryChatTrust(),
  now: () => chatTestNow,
);

Future<List<String>> _said(ChatPhone phone, String peer) async => <String>[
  for (final ChatMessage m in await phone.history.messages(peer))
    if (!m.isNote) '${m.from ?? 'me'}: ${m.gone ? '(gone)' : m.body}',
];

Future<List<ChatGroupChange>> _lines(ChatPhone phone, String peer) async =>
    <ChatGroupChange>[
      for (final ChatMessage m in await phone.history.messages(peer))
        if (m.kind == ChatMessage.groupNote) ChatGroupNote.decode(m.body)!.what,
    ];

Future<ChatGroup> _group(ChatPhone phone, String peer) async =>
    (await phone.service.group(peer))!;

void _later() => chatTestNow = chatTestNow.add(const Duration(minutes: 1));

void main() {
  setUp(() => chatTestNow = DateTime.utc(2026, 12, 7, 9));

  test('a group is made, everyone in it gets it, and messages go to each '
      'person sealed on their own', () async {
    final _People p = await _people();
    final ChatGroup made = (await p.alice.service.createGroup(
      'Hiking',
      <String>[_bob, _carol],
    ))!;
    expect(made.members, <String>{_alice, _bob, _carol});
    expect(made.admin, _alice);
    await p.fetchAll();
    for (final ChatPhone x in <ChatPhone>[p.bob, p.carol]) {
      final ChatGroup g = await _group(x, made.peer);
      expect(g.name, 'Hiking');
      expect(g.members, made.members);
      expect(g.admin, _alice);
      expect(await _lines(x, made.peer), <ChatGroupChange>[
        ChatGroupChange.made,
      ]);
    }
    // Dave isn't in it: he got nothing.
    expect(await p.dave.service.group(made.peer), isNull);

    _later();
    final int before = p.server.everQueued.length;
    expect(
      await p.alice.service.send(made.peer, 'Saturday?'),
      ChatSendOutcome.sent,
    );
    // One sealed copy for Bob's phone and one for Carol's (Alice has no
    // other phone): nothing on the relay says "group".
    expect(p.server.everQueued.length - before, 2);
    await p.fetchAll();
    expect(await _said(p.bob, made.peer), <String>['$_alice: Saturday?']);
    expect(await _said(p.carol, made.peer), <String>['$_alice: Saturday?']);
    expect(await _said(p.alice, made.peer), <String>['me: Saturday?']);
    expect(await p.bob.texts(_alice), isEmpty);

    _later();
    await p.bob.service.send(made.peer, 'Yes!');
    await p.fetchAll();
    expect(await _said(p.alice, made.peer), <String>[
      'me: Saturday?',
      '$_bob: Yes!',
    ]);
    expect(await _said(p.carol, made.peer), <String>[
      '$_alice: Saturday?',
      '$_bob: Yes!',
    ]);
    // Groups have no receipts: Alice's message just says sent.
    final ChatMessage mine = (await p.alice.history.messages(
      made.peer,
    )).firstWhere((ChatMessage m) => m.mine);
    expect(mine.status, ChatStatus.sent);
    final List<ChatConversation> list = await p.carol.history.conversations();
    expect(list.single.group?.name, 'Hiking');
    expect(list.single.unread, 2);
  });

  test('an answer that comes before the group itself is kept until the '
      'group comes, not lost', () async {
    final _People p = await _people();
    // Alice's phone tells Bob first; Carol's copy is slow, and Bob
    // answers before it comes.
    const String id = 'abcdefabcdefabcdefabcdefabcdef12';
    final Uint8List note = ChatContent.groupInfo(
      id,
      ChatGroupInfo(
        name: 'Trip',
        members: <String>{_alice, _bob, _carol},
        admin: _alice,
        made: chatTestNow,
      ).encode(),
      sentAt: chatTestNow,
    ).encode();
    await _raw(p.alice).send(_bob, note);
    await p.bob.fetch();
    final String peer = ChatGroup.peerOf(id);
    _later();
    expect(await p.bob.service.send(peer, 'Count me in'), ChatSendOutcome.sent);
    await p.carol.fetch();
    expect(await p.carol.service.group(peer), isNull);
    expect(await _said(p.carol, peer), isEmpty);

    await _raw(p.alice).send(_carol, note);
    await p.carol.fetch();
    expect((await _group(p.carol, peer)).name, 'Trip');
    expect(await _said(p.carol, peer), <String>['$_bob: Count me in']);
  });

  test('a change that could not be told is told again after the next '
      'fetch', () async {
    final _People p = await _people();
    final ChatGroup g = (await p.alice.service.createGroup(
      'Book club',
      <String>[_bob, _carol],
    ))!;
    await p.fetchAll();
    _later();
    p.server.sendFailing = ChatRelayProblem.failed;
    expect(await p.carol.service.leaveGroup(g), ChatChangeOutcome.failed);
    expect((await _group(p.carol, g.peer)).left, isTrue);
    expect((await _group(p.carol, g.peer)).owed, contains(_alice));
    await p.alice.fetch();
    expect((await _group(p.alice, g.peer)).members, contains(_carol));

    p.server.sendFailing = null;
    await p.carol.fetch();
    await pumpEventQueue();
    await p.alice.fetch();
    await p.bob.fetch();
    expect((await _group(p.alice, g.peer)).members, <String>{_alice, _bob});
    expect((await _group(p.bob, g.peer)).members, <String>{_alice, _bob});
    expect((await _group(p.carol, g.peer)).owed, isEmpty);
  });

  test('someone not in the group can neither write in it nor change it, '
      'and only the maker takes people out', () async {
    final _People p = await _people();
    final ChatGroup g = (await p.alice.service.createGroup('Family', <String>[
      _bob,
      _carol,
    ]))!;
    await p.fetchAll();

    // Dave knows the id but isn't in the group.
    _later();
    await _raw(p.dave).send(
      _bob,
      ChatContent.text('let me in', sentAt: chatTestNow).inGroup(g.id).encode(),
    );
    await _raw(p.dave).send(
      _bob,
      ChatContent.groupInfo(
        g.id,
        ChatGroupInfo(
          name: 'Mine now',
          members: <String>{_alice, _bob, _carol, _dave},
          admin: _dave,
        ).encode(),
        sentAt: chatTestNow,
      ).encode(),
    );
    // Bob (not the maker) tries to take Carol out.
    await _raw(p.bob).send(
      _alice,
      ChatContent.groupInfo(
        g.id,
        ChatGroupInfo(
          name: 'Family',
          members: <String>{_alice, _bob},
          admin: _alice,
        ).encode(),
        sentAt: chatTestNow,
      ).encode(),
    );
    await p.fetchAll();
    expect(await _said(p.bob, g.peer), isEmpty);
    expect((await _group(p.bob, g.peer)).name, 'Family');
    expect((await _group(p.bob, g.peer)).members, hasLength(3));
    expect((await _group(p.alice, g.peer)).members, contains(_carol));

    // An old change (by its sender's clock) doesn't undo a newer one.
    _later();
    await p.bob.service.renameGroup(g, 'Family 2');
    await p.fetchAll();
    await _raw(p.carol).send(
      _alice,
      ChatContent.groupInfo(
        g.id,
        ChatGroupInfo(
          name: 'Old',
          members: <String>{_alice, _bob, _carol},
          admin: _alice,
        ).encode(),
        sentAt: chatTestNow.subtract(const Duration(minutes: 5)),
      ).encode(),
    );
    await p.fetchAll();
    for (final ChatPhone x in <ChatPhone>[p.alice, p.bob, p.carol]) {
      expect((await _group(x, g.peer)).name, 'Family 2');
    }
  });

  test('the maker adds and takes out; whoever is out gets nothing more '
      'and can send nothing', () async {
    final _People p = await _people();
    ChatGroup g = (await p.alice.service.createGroup('Work', <String>[
      _bob,
      _carol,
    ]))!;
    await p.fetchAll();

    _later();
    expect(
      await p.alice.service.addToGroup(g, <String>[_dave]),
      ChatChangeOutcome.done,
    );
    await p.fetchAll();
    expect((await _group(p.dave, g.peer)).members, hasLength(4));
    expect(await _lines(p.dave, g.peer), <ChatGroupChange>[
      ChatGroupChange.added,
    ]);
    expect(await _lines(p.bob, g.peer), <ChatGroupChange>[
      ChatGroupChange.made,
      ChatGroupChange.added,
    ]);

    _later();
    g = await _group(p.alice, g.peer);
    // Bob can't take anyone out: only Alice made it.
    expect(
      await p.bob.service.removeFromGroup(await _group(p.bob, g.peer), _carol),
      ChatChangeOutcome.notAllowed,
    );
    expect(
      await p.alice.service.removeFromGroup(g, _carol),
      ChatChangeOutcome.done,
    );
    await p.fetchAll();
    final ChatGroup carols = await _group(p.carol, g.peer);
    expect(carols.left, isTrue);
    expect((await _group(p.bob, g.peer)).members, isNot(contains(_carol)));
    expect((await _lines(p.carol, g.peer)).last, ChatGroupChange.removed);

    _later();
    await p.alice.service.send(g.peer, 'without Carol');
    await p.fetchAll();
    expect(await _said(p.dave, g.peer), <String>['$_alice: without Carol']);
    expect(await _said(p.carol, g.peer), isEmpty);
    expect(
      await p.carol.service.send(g.peer, 'hello?'),
      ChatSendOutcome.failed,
    );
    await p.fetchAll();
    expect(await _said(p.alice, g.peer), <String>['me: without Carol']);
  });

  test('leaving tells the others and stops what comes after', () async {
    final _People p = await _people();
    final ChatGroup g = (await p.alice.service.createGroup('Trip', <String>[
      _bob,
      _carol,
    ]))!;
    await p.fetchAll();
    _later();
    expect(
      await p.bob.service.leaveGroup(await _group(p.bob, g.peer)),
      ChatChangeOutcome.done,
    );
    await p.fetchAll();
    expect((await _group(p.bob, g.peer)).left, isTrue);
    expect((await _group(p.alice, g.peer)).members, <String>{_alice, _carol});
    expect((await _lines(p.carol, g.peer)).last, ChatGroupChange.left);
    _later();
    await p.carol.service.send(g.peer, 'bye Bob');
    await p.fetchAll();
    expect(await _said(p.bob, g.peer), isEmpty);
    expect(await _said(p.alice, g.peer), <String>['$_carol: bye Bob']);
  });

  test('reactions, changes and deletions reach everyone; only the writer '
      'changes a message', () async {
    final _People p = await _people();
    final ChatGroup g = (await p.alice.service.createGroup(
      'Book club',
      <String>[_bob, _carol],
    ))!;
    await p.fetchAll();
    _later();
    await p.alice.service.send(g.peer, 'Chapter 3');
    await p.fetchAll();
    final ChatMessage atBob = (await p.bob.history.messages(
      g.peer,
    )).firstWhere((ChatMessage m) => !m.isNote);

    expect(await p.bob.service.react(atBob, '👍'), ChatChangeOutcome.done);
    await p.fetchAll();
    for (final ChatPhone x in <ChatPhone>[p.alice, p.carol]) {
      final ChatMessage m = (await x.history.messages(
        g.peer,
      )).firstWhere((ChatMessage m) => !m.isNote);
      expect(m.reactions, <String, String>{_bob: '👍'});
    }

    // Carol says Alice's message now says something else: ignored.
    final ChatMessage atAlice = (await p.alice.history.messages(
      g.peer,
    )).firstWhere((ChatMessage m) => !m.isNote);
    await _raw(p.carol).send(
      _bob,
      ChatContent.edit(
        atAlice.id,
        'Chapter 9',
        sentAt: chatTestNow,
      ).inGroup(g.id).encode(),
    );
    await p.fetchAll();
    expect(await _said(p.bob, g.peer), <String>['$_alice: Chapter 3']);

    expect(
      await p.alice.service.edit(atAlice, 'Chapter 4'),
      ChatChangeOutcome.done,
    );
    await p.fetchAll();
    expect(await _said(p.bob, g.peer), <String>['$_alice: Chapter 4']);
    expect(await _said(p.carol, g.peer), <String>['$_alice: Chapter 4']);

    expect(
      await p.alice.service.deleteForEveryone(
        (await p.alice.history.messages(
          g.peer,
        )).firstWhere((ChatMessage m) => !m.isNote),
      ),
      ChatChangeOutcome.done,
    );
    await p.fetchAll();
    expect(await _said(p.carol, g.peer), <String>['$_alice: (gone)']);
  });

  test('two people may use the same message id: neither writes over the '
      "other's", () async {
    final _People p = await _people();
    final ChatGroup g = (await p.alice.service.createGroup('Ids', <String>[
      _bob,
      _carol,
    ]))!;
    await p.fetchAll();
    const String id = '0123456789abcdef0123456789abcdef';
    for (final (ChatPhone from, String text) in <(ChatPhone, String)>[
      (p.bob, 'from Bob'),
      (p.carol, 'from Carol'),
    ]) {
      await _raw(from).send(
        _alice,
        ChatContent(
          id: id,
          sentAt: chatTestNow,
          kind: ChatContent.textKind,
          body: text,
        ).inGroup(g.id).encode(),
      );
    }
    await p.alice.fetch();
    expect((await _said(p.alice, g.peer))..sort(), <String>[
      '$_bob: from Bob',
      '$_carol: from Carol',
    ]);
  });

  test("a group reaches this account's other phones, and a picture is "
      'readable by everyone in it', () async {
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
    final ChatPhone carol = await chatPhone(
      server,
      vaults,
      _carol,
      name: 'c',
      seed: 3,
      firstDeviceId: 11,
    );
    for (final ChatPhone x in <ChatPhone>[alice, tablet, bob, carol]) {
      await x.on();
    }
    final ChatGroup g = (await alice.service.createGroup('Photos', <String>[
      _bob,
      _carol,
    ]))!;
    await tablet.fetch();
    expect((await _group(tablet, g.peer)).members, hasLength(3));
    expect(await _lines(tablet, g.peer), <ChatGroupChange>[
      ChatGroupChange.made,
    ]);

    _later();
    final Uint8List picture = Uint8List.fromList(utf8.encode('jpeg' * 50));
    await alice.service.sendMedia(
      g.peer,
      picture,
      kind: ChatContent.pictureKind,
      mime: 'image/jpeg',
    );
    expect(server.mediaReaders.values.single, <String>{_alice, _bob, _carol});
    await bob.fetch();
    await carol.fetch();
    await tablet.fetch();
    for (final ChatPhone x in <ChatPhone>[bob, carol, tablet]) {
      final ChatMessage m = (await x.history.messages(
        g.peer,
      )).firstWhere((ChatMessage m) => !m.isNote);
      expect(m.kind, ChatContent.pictureKind);
      expect(await x.service.mediaOf(m), picture);
    }

    // Both of Alice's phones wrote the same items: one of each after
    // syncing.
    await alice.engine.sync();
    await tablet.engine.sync();
    await alice.engine.sync();
    expect(await alice.history.messages(g.peer), hasLength(2));
    expect(await tablet.history.messages(g.peer), hasLength(2));
  });

  group('ChatGroupInfo', () {
    test('round-trips, and refuses what isn\'t one', () {
      final ChatGroupInfo info = ChatGroupInfo(
        name: 'A',
        members: <String>{_alice, _bob},
        admin: _alice,
        names: <String, String>{_bob: 'Bob', _dave: 'not in it'},
      );
      final ChatGroupInfo back = ChatGroupInfo.decode(info.encode())!;
      expect(back.name, 'A');
      expect(back.members, <String>{_alice, _bob});
      expect(back.names, <String, String>{_bob: 'Bob'});
      expect(ChatGroupInfo.decode('nope'), isNull);
      expect(
        ChatGroupInfo.decode(
          jsonEncode(<String, Object?>{
            'n': 'x',
            'm': <String>['not-an-account'],
            'a': _alice,
          }),
        ),
        isNull,
      );
      expect(
        ChatGroupInfo.decode(
          jsonEncode(<String, Object?>{
            'n': 'x',
            'm': <String>[
              for (int i = 0; i <= ChatGroup.maxMembers; i++)
                '00000000-0000-0000-0000-${i.toRadixString(16).padLeft(12, '0')}',
            ],
            'a': _alice,
          }),
        ),
        isNull,
      );
    });

    test('a content with a group id that is not one is not a message', () {
      final Uint8List bad = Uint8List.fromList(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'v': 1,
            'k': 'text',
            'i': '0123456789abcdef0123456789abcdef',
            't': 0,
            'g': '../x',
          }),
        ),
      );
      expect(ChatContent.decode(bad), isNull);
      expect(
        ChatGroup.idOf('group-0123456789abcdef0123456789abcdef'),
        isNotNull,
      );
      expect(ChatGroup.idOf(_alice), isNull);
    });
  });
}
