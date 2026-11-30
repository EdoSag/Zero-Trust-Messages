import 'dart:convert';

import 'package:crypto/crypto.dart' as hash;
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_finder.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';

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
}
