import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_invite.dart';
import 'package:zerotrust_messages/chat/chat_invite_links.dart';
import 'package:zerotrust_messages/chat/chat_keys_controller.dart';
import 'package:zerotrust_messages/chat/chat_messenger.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';

import 'support/chat_phone.dart';
import 'support/fake_chat.dart';
import 'support/fake_sync_backend.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';
const String _carol = '00000000-0000-0000-0000-0000000ca201';

final List<int> _fp = List<int>.generate(32, (int i) => i);

void main() {
  group('an invite link', () {
    test('reads back what it carries, with or without a name', () {
      final ChatInviteLink link = ChatInviteLink(
        userId: _bob,
        fingerprint: _fp,
        name: 'Bob',
      );
      final String text = link.toString();
      expect(text, startsWith('https://zerotrust.bz/join/messages#zc1.$_bob.'));
      final ChatInviteLink back = ChatInviteLink.parse(text);
      expect(back.userId, _bob);
      expect(back.fingerprint, _fp);
      expect(back.name, 'Bob');
      expect(link.qrData, text);

      final ChatInviteLink plain = ChatInviteLink(
        userId: _bob,
        fingerprint: _fp,
      );
      expect(plain.toString().split('#').last.split('.'), hasLength(3));
      expect(ChatInviteLink.parse(plain.toString()).name, isNull);

      // Only the part after # was pasted.
      final String bare = text.substring(text.indexOf('#') + 1);
      expect(ChatInviteLink.parse(bare).userId, _bob);
      // Spaces around a pasted link.
      expect(ChatInviteLink.parse('  $text\n').name, 'Bob');
    });

    test('names: Hebrew survives, control characters go, long ones are cut', () {
      expect(
        ChatInviteLink.parse(
          ChatInviteLink(
            userId: _bob,
            fingerprint: _fp,
            name: 'עדו',
          ).toString(),
        ).name,
        'עדו',
      );
      expect(ChatInviteLink.cleanName('  a\nb\u0000 '), 'a b');
      expect(ChatInviteLink.cleanName('   '), isNull);
      expect(ChatInviteLink.cleanName('x' * 100), hasLength(60));
      // A name that isn't text is dropped; the invite still works.
      final String broken =
          'zc1.$_bob.${ZtBase64.encode(_fp)}.${ZtBase64.encode(<int>[0xff, 0xfe])}';
      expect(ChatInviteLink.parse(broken).name, isNull);
      // Someone else's long name, put in by hand, is cut too.
      final String long =
          'zc1.$_bob.${ZtBase64.encode(_fp)}.${ZtBase64.encode(utf8.encode('y' * 500))}';
      expect(ChatInviteLink.parse(long).name, hasLength(60));
    });

    test('anything else is not an invite', () {
      final String fp = ZtBase64.encode(_fp);
      for (final String bad in <String>[
        '',
        'hello',
        'zc2.$_bob.$fp',
        'zc1.$_bob',
        'zc1.not-a-uuid.$fp',
        'zc1.${_bob.toUpperCase()}.$fp',
        'zc1.$_bob.${ZtBase64.encode(_fp.sublist(1))}',
        'zc1.$_bob.$fp.a.b',
        // A shared-space invite of another app.
        'https://zerotrust.bz/join/notes#zc1.$_bob.$fp',
      ]) {
        expect(
          () => ChatInviteLink.parse(bad),
          throwsFormatException,
          reason: bad,
        );
        expect(ChatInviteLink.isInvite(bad), isFalse, reason: bad);
      }
    });

    test('links that open the app wait until the list takes them', () {
      final String link = ChatInviteLink(
        userId: _bob,
        fingerprint: _fp,
      ).toString();
      expect(ChatInviteLinks.take(Uri.parse(link)), isTrue);
      expect(ChatInviteLinks.claim(), link);
      expect(ChatInviteLinks.claim(), isNull);
      // A broken invite is taken (it is for this app) but leads nowhere.
      expect(
        ChatInviteLinks.take(
          Uri.parse('https://zerotrust.bz/join/messages#zc1.x'),
        ),
        isTrue,
      );
      expect(ChatInviteLinks.claim(), isNull);
      // Password resets and other apps' invites are not.
      expect(
        ChatInviteLinks.take(
          Uri.parse('https://zerotrust.bz/auth/messages/#token_hash=x'),
        ),
        isFalse,
      );
      expect(
        ChatInviteLinks.take(Uri.parse('https://zerotrust.bz/join/notes#zt1')),
        isFalse,
      );
    });
  });

  group('opening an invite', () {
    setUp(() => chatTestNow = DateTime.utc(2026, 11, 30, 9));

    Future<(FakeChatServer, ChatPhone, ChatPhone)> pair() async {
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

    test(
      'starts a checked chat under the name in it, and messages go',
      () async {
        final (_, ChatPhone alice, ChatPhone bob) = await pair();
        await bob.service.saveMyName('  Bob  ');
        expect(await bob.service.myName(), 'Bob');
        final ChatInviteLink invite = (await bob.service.myInvite(
          name: await bob.service.myName(),
        ))!;
        expect(invite.userId, _bob);
        expect(
          invite.fingerprint,
          await bob.parts.identity.public.fingerprint(),
        );

        final int before = alice.state.version;
        final ChatPeer peer = await alice.service.acceptInvite(
          ChatInviteLink.parse(invite.toString()),
        );
        expect(peer.userId, _bob);
        expect(peer.name, 'Bob');
        expect(peer.verified, isTrue);
        expect(peer.identity, bob.parts.identity.public);
        expect(alice.state.version, greaterThan(before));
        // Nothing was sent.
        expect(await alice.history.messages(_bob), isEmpty);

        expect(await alice.service.send(_bob, 'hi'), ChatSendOutcome.sent);
        await bob.fetch();
        expect(await bob.texts(_alice), <String>['hi']);
        // Kept as checked after the first message too.
        expect((await alice.history.peer(_bob))!.verified, isTrue);

        // Opened again: the name given here stays.
        await alice.service.rename(_bob, 'Bobby');
        await alice.service.acceptInvite(invite);
        expect((await alice.history.peer(_bob))!.name, 'Bobby');
        // Cleared: back to no name.
        await alice.service.rename(_bob, '  ');
        expect((await alice.history.peer(_bob))!.name, isNull);
        expect((await alice.history.peer(_bob))!.verified, isTrue);
      },
    );

    test('a key the server swapped, an own invite, or someone without '
        'private chat start nothing', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await pair();
      final ChatInviteLink real = (await bob.service.myInvite())!;

      Future<ChatInviteProblem?> problem(ChatInviteLink link) async {
        try {
          await alice.service.acceptInvite(link);
          return null;
        } on ChatInviteException catch (e) {
          return e.problem;
        }
      }

      // The invite says one key, the server hands out another.
      expect(
        await problem(
          ChatInviteLink(userId: _bob, fingerprint: _fp, name: 'Bob'),
        ),
        ChatInviteProblem.keysDiffer,
      );
      expect(await alice.history.peer(_bob), isNull);

      expect(
        await problem((await alice.service.myInvite())!),
        ChatInviteProblem.own,
      );
      expect(
        await problem(ChatInviteLink(userId: _carol, fingerprint: _fp)),
        ChatInviteProblem.noPrivateChat,
      );

      // Bob turns private chat off.
      await bob.app.read(chatKeysProvider.notifier).turnOff();
      expect(await problem(real), ChatInviteProblem.noPrivateChat);

      // Not running here: no invite to show, none to open.
      final ChatPhone off = await chatPhone(
        FakeChatServer(),
        <String, FakeSyncBackend>{},
        _carol,
        name: 'c',
        seed: 3,
      );
      expect(await off.service.myInvite(), isNull);
      await expectLater(
        off.service.acceptInvite(real),
        throwsA(
          isA<ChatInviteException>().having(
            (ChatInviteException e) => e.problem,
            'problem',
            ChatInviteProblem.notRunning,
          ),
        ),
      );
    });

    test('an invite settles a key that changed', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await pair();
      // Alice once saw another key for Bob.
      final ZtIdentity old = await ZtIdentity.fromDek(List<int>.filled(32, 9));
      await alice.history.savePeer(
        ChatPeer(userId: _bob, identity: old.public, name: 'Bob'),
      );
      expect(await alice.service.send(_bob, 'x'), ChatSendOutcome.failed);
      expect(
        (await alice.history.messages(_bob)).single.problem,
        ChatSendProblem.identityChanged.name,
      );

      await alice.service.acceptInvite((await bob.service.myInvite())!);
      expect(await alice.service.send(_bob, 'y'), ChatSendOutcome.sent);
    });
  });
}
