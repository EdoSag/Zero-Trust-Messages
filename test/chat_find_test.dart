import 'dart:convert';

import 'package:crypto/crypto.dart' as hash;
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_finder.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';
import 'package:zerotrust_messages/contacts/contact.dart';

import 'support/chat_phone.dart';
import 'support/fake_chat.dart';
import 'support/fake_chat_finder.dart';
import 'support/fake_sync_backend.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';

void main() {
  group('a number to look up', () {
    test('becomes international, Israel when it starts with 0', () {
      expect(chatE164('050-123-4567'), '+972501234567');
      expect(chatE164('+972 50 123 4567'), '+972501234567');
      expect(chatE164('00972501234567'), '+972501234567');
      expect(chatE164('(052) 111 2222'), '+972521112222');
      expect(chatE164('+1 555 010 0000'), '+15550100000');
      expect(chatE164('012', countryCode: '44'), isNull);
      expect(chatE164('501234567'), isNull);
      expect(chatE164('Mom'), isNull);
      expect(chatE164(''), isNull);
      expect(chatE164('+0501234567'), isNull);
    });

    test('is sent as SHA-256 of the number, never the number', () {
      final String sent = chatNumberHash('+972501234567');
      expect(
        sent,
        base64.encode(hash.sha256.convert(utf8.encode('+972501234567')).bytes),
      );
      expect(base64.decode(sent), hasLength(32));
      expect(sent, isNot(contains('972')));
    });

    test('server reasons read back, anything else is a failure', () {
      expect(chatFindProblem('tooMany'), ChatFindProblem.tooMany);
      expect(chatFindProblem('notSetUp'), ChatFindProblem.notSetUp);
      expect(chatFindProblem('signedOut'), ChatFindProblem.failed);
      expect(chatFindProblem(null), ChatFindProblem.failed);
    });
  });

  group('finding by number', () {
    late FakeChatServer server;
    late ChatPhone alice;
    late ChatPhone bob;

    setUp(() async {
      server = FakeChatServer();
      final Map<String, FakeSyncBackend> vaults = <String, FakeSyncBackend>{};
      alice = await chatPhone(server, vaults, _alice, name: 'a', seed: 1);
      bob = await chatPhone(
        server,
        vaults,
        _bob,
        name: 'b',
        seed: 2,
        firstDeviceId: 3,
      );
      await bob.on();
    });

    test('needs private chat running', () async {
      await expectLater(
        alice.service.findByNumber('+972521112222'),
        throwsA(
          isA<ChatFindException>().having(
            (ChatFindException e) => e.problem,
            'problem',
            ChatFindProblem.noPrivateChat,
          ),
        ),
      );
    });

    test('finds only someone who proved the number, and saves them', () async {
      await alice.on();
      expect(await alice.service.findByNumber('+972521112222'), isNull);

      await bob.parts.finder.sendCode('+972521112222');
      await bob.parts.finder.checkCode('+972521112222', FakeChatFinder.code);
      expect(await bob.parts.finder.listed(), isTrue);

      final ChatPeer? peer = await alice.service.findByNumber(
        '+972521112222',
        name: 'Bob from contacts',
      );
      expect(peer?.userId, _bob);
      expect(peer?.name, 'Bob from contacts');
      expect(peer?.verified, isFalse);
      expect((await alice.history.peer(_bob))?.name, 'Bob from contacts');

      // A name already given stays.
      await alice.service.rename(_bob, 'Bobby');
      expect(
        (await alice.service.findByNumber(
          '+972521112222',
          name: 'Other',
        ))?.name,
        'Bobby',
      );

      // Messages go both ways after.
      await alice.service.send(_bob, 'found you');
      await bob.fetch();
      expect(await bob.texts(_alice), <String>['found you']);
    });

    test(
      'without a name, the number is the name; own number finds nobody',
      () async {
        await alice.on();
        await bob.parts.finder.sendCode('+972521112222');
        await bob.parts.finder.checkCode('+972521112222', FakeChatFinder.code);
        expect(
          (await alice.service.findByNumber('+972521112222'))?.name,
          '+972521112222',
        );

        await alice.parts.finder.sendCode('+972501234567');
        await alice.parts.finder.checkCode(
          '+972501234567',
          FakeChatFinder.code,
        );
        expect(await alice.service.findByNumber('+972501234567'), isNull);
      },
    );

    test(
      'proving a number someone else had moves it; Stop removes it',
      () async {
        await alice.on();
        await bob.parts.finder.sendCode('+972521112222');
        await bob.parts.finder.checkCode('+972521112222', FakeChatFinder.code);
        await alice.parts.finder.sendCode('+972521112222');
        await alice.parts.finder.checkCode(
          '+972521112222',
          FakeChatFinder.code,
        );
        expect(server.numbers, <String, String>{'+972521112222': _alice});
        expect(await bob.parts.finder.listed(), isFalse);

        await alice.parts.finder.remove();
        expect(server.numbers, isEmpty);
      },
    );
  });

  group('Find my ZT Contacts', () {
    late FakeChatServer server;
    late ChatPhone alice;

    setUp(() async {
      chatTestNow = DateTime.utc(2026, 12, 6, 9);
      server = FakeChatServer();
      final Map<String, FakeSyncBackend> vaults = <String, FakeSyncBackend>{};
      alice = await chatPhone(server, vaults, _alice, name: 'a', seed: 1);
      final ChatPhone bob = await chatPhone(
        server,
        vaults,
        _bob,
        name: 'b',
        seed: 2,
        firstDeviceId: 3,
      );
      await bob.on();
      await alice.on();
      server.numbers['+972521112222'] = _bob;
      server.numbers['+972500000000'] = _alice;
    });

    const List<Contact> book = <Contact>[
      Contact(id: 'c1', name: 'Bob', phones: <String>['052-111-2222']),
      Contact(id: 'c2', name: 'Me', phones: <String>['0500000000']),
      Contact(id: 'c3', name: 'Dana', phones: <String>['0549998888', 'Mom']),
    ];

    test('looks nothing up unless it is turned on', () async {
      final ChatContactsFound got = await alice.service.matchContacts(book);
      expect(got.found, isEmpty);
      expect(alice.parts.finder.lookups, isEmpty);
    });

    test('finds contacts on private chat, not oneself, and looks a number '
        'up again only after a week', () async {
      await alice.service.saveSettings(const ChatSettings(findContacts: true));
      ChatContactsFound got = await alice.service.matchContacts(book);
      expect(got.found, <String, String>{'+972521112222': _bob});
      expect(got.left, 0);
      expect(alice.parts.finder.lookups.single, hasLength(3));
      expect(await alice.service.knownNumber('+972521112222'), _bob);
      expect(await alice.service.knownNumber('+972549998888'), isNull);

      // The next day: nothing is looked up again, the answer is kept.
      chatTestNow = chatTestNow.add(const Duration(days: 1));
      got = await alice.service.matchContacts(book);
      expect(got.found, <String, String>{'+972521112222': _bob});
      expect(alice.parts.finder.lookups, hasLength(1));

      // A week on, Dana joined: she is found.
      server.numbers['+972549998888'] = '00000000-0000-0000-0000-00000000da4a';
      chatTestNow = chatTestNow.add(const Duration(days: 7));
      got = await alice.service.matchContacts(book);
      expect(
        got.found.keys,
        containsAll(<String>['+972521112222', '+972549998888']),
      );
      expect(alice.parts.finder.lookups, hasLength(2));
    });

    test('looks up at most 150 numbers a day, in batches of 50', () async {
      await alice.service.saveSettings(const ChatSettings(findContacts: true));
      final List<Contact> many = <Contact>[
        for (int i = 0; i < 200; i++)
          Contact(
            id: 'm$i',
            name: 'Person $i',
            phones: <String>['05${(30000000 + i).toString()}'],
          ),
      ];
      ChatContactsFound got = await alice.service.matchContacts(many);
      expect(
        <int>[
          for (final List<String> l in alice.parts.finder.lookups) l.length,
        ],
        <int>[50, 50, 50],
      );
      expect(got.left, 50);

      // Later the same day: the day's share is used up.
      got = await alice.service.matchContacts(many);
      expect(alice.parts.finder.lookups, hasLength(3));
      expect(got.left, 50);

      // The next day, the rest.
      chatTestNow = chatTestNow.add(const Duration(days: 1));
      got = await alice.service.matchContacts(many);
      expect(alice.parts.finder.lookups, hasLength(4));
      expect(alice.parts.finder.lookups.last, hasLength(50));
      expect(got.left, 0);
    });

    test('a lookup the server refuses leaves the numbers for later', () async {
      await alice.service.saveSettings(const ChatSettings(findContacts: true));
      alice.parts.finder.failing = ChatFindProblem.tooMany;
      ChatContactsFound got = await alice.service.matchContacts(book);
      expect(got.found, isEmpty);
      expect(got.left, 3);
      alice.parts.finder.failing = null;
      got = await alice.service.matchContacts(book);
      expect(got.found, <String, String>{'+972521112222': _bob});
    });

    test('meeting someone found keeps the contact\'s name, unless they have '
        'one here', () async {
      final ChatPeer? peer = await alice.service.meet(_bob, name: 'Bob B');
      expect(peer?.name, 'Bob B');
      expect((await alice.service.meet(_bob, name: 'Other'))?.name, 'Bob B');
      expect(await alice.service.meet(_alice, name: 'Me'), isNull);
    });
  });
}
