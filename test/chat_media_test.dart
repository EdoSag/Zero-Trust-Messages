import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_content.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_media.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';

import 'support/chat_phone.dart';
import 'support/fake_chat.dart';
import 'support/fake_sync_backend.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';
const String _carol = '00000000-0000-0000-0000-0000000ca201';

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

/// Bytes that stand for a picture: easy to spot if they leak.
final Uint8List _picture = Uint8List.fromList(
  utf8.encode('PLAIN-PICTURE-BYTES ' * 200),
);

Future<ChatMessage> _only(ChatPhone phone, String peer) async =>
    (await phone.history.messages(peer)).single;

void main() {
  setUp(() => chatTestNow = DateTime.utc(2026, 12, 7, 9));

  group('ChatMedia', () {
    test('a file keeps its name, cleaned of folders and odd characters', () {
      expect(ChatMedia.cleanFileName('bill.pdf'), 'bill.pdf');
      expect(ChatMedia.cleanFileName('../../etc/passwd'), '....etcpasswd');
      expect(ChatMedia.cleanFileName('a\\b\u0000c.txt'), 'abc.txt');
      expect(ChatMedia.cleanFileName('  '), isNull);
      expect(ChatMedia.cleanFileName(7), isNull);
      expect(ChatMedia.cleanFileName('x' * 300)!.length, 100);
      expect(ChatMedia.cleanFileName('חשבון.pdf'), 'חשבון.pdf');
    });

    test('an older message without a file name still opens', () {
      final ChatMedia media = ChatMedia(
        name: '11111111-2222-3333-4444-555555555555/${'a' * 32}',
        key: Uint8List(32),
        size: 10,
        mime: 'video/mp4',
        fileName: 'clip.mp4',
      );
      expect(ChatMedia.decode(media.encode())!.fileName, 'clip.mp4');
      final ChatMedia plain = ChatMedia(
        name: media.name,
        key: Uint8List(32),
        size: 10,
        mime: 'image/jpeg',
      );
      expect(plain.encode().contains('"f"'), isFalse);
      expect(ChatMedia.decode(plain.encode())!.fileName, isNull);
    });

    test('seals and opens, and what travels says where and how', () async {
      final (ChatMedia media, Uint8List sealed) = await ChatMedia.seal(
        _picture,
        owner: _alice,
        mime: 'image/jpeg',
        width: 800,
        height: 600,
      );
      expect(media.owner, _alice);
      expect(media.id, hasLength(32));
      expect(media.size, _picture.length);
      expect(
        utf8.decode(sealed, allowMalformed: true),
        isNot(contains('PLAIN')),
      );
      expect(await media.open(sealed), _picture);

      final ChatMedia back = ChatMedia.decode(media.encode())!;
      expect(back.name, media.name);
      expect(back.key, media.key);
      expect(back.width, 800);
      expect(back.height, 600);
      expect(await back.open(sealed), _picture);
    });

    test('a body that is not one, or points outside a folder, is refused', () {
      expect(ChatMedia.decode('hello'), isNull);
      expect(ChatMedia.decode('{}'), isNull);
      expect(
        ChatMedia.decode(
          jsonEncode(<String, Object?>{
            'n': '../$_alice/0123456789abcdef0123456789abcdef',
            'k': base64.encode(List<int>.filled(32, 1)),
            's': 10,
            'm': 'image/jpeg',
          }),
        ),
        isNull,
      );
    });

    test('remembers at most so many uploads, letting the oldest go', () {
      ChatMediaUploads u = const ChatMediaUploads();
      for (int i = 0; i < ChatMediaUploads.maxNoted + 3; i++) {
        u = u.with_('f$i', i);
      }
      expect(u.at, hasLength(ChatMediaUploads.maxNoted));
      expect(u.at.containsKey('f0'), isFalse);
      expect(u.at.containsKey('f${ChatMediaUploads.maxNoted + 2}'), isTrue);
      expect(u.without(<String>['f3']).at.containsKey('f3'), isFalse);
      final ChatMediaUploads back = ChatMediaUploads.fromJson(u.toJson('x'));
      expect(back.at, u.at);
    });
  });

  group('sending', () {
    test('a picture goes up encrypted, only the two may read it, and the '
        'other side opens it', () async {
      final (FakeChatServer server, ChatPhone alice, ChatPhone bob) =
          await _two();
      expect(
        await alice.service.sendMedia(
          _bob,
          _picture,
          kind: ChatContent.pictureKind,
          mime: 'image/jpeg',
          width: 4,
          height: 3,
        ),
        ChatSendOutcome.sent,
      );
      final ChatMessage sent = await _only(alice, _bob);
      expect(sent.kind, ChatContent.pictureKind);
      expect(sent.status, ChatStatus.sent);
      final ChatMedia media = sent.media!;
      expect(server.media.keys.single, media.name);
      expect(
        utf8.decode(server.media[media.name]!, allowMalformed: true),
        isNot(contains('PLAIN')),
      );
      expect(server.mediaReaders[media.name], <String>{_alice, _bob});

      // The sender's phone kept its copy: no download to show it.
      expect(await alice.service.mediaOf(sent), _picture);

      await bob.fetch();
      final ChatMessage got = await _only(bob, _alice);
      expect(got.kind, ChatContent.pictureKind);
      expect(got.media!.width, 4);
      expect(await bob.service.mediaOf(got), _picture);
      // Kept (encrypted) after the first time.
      server.media.clear();
      expect(await bob.service.mediaOf(got), _picture);
      expect(bob.parts.mediaCache.files.values.single, isNot(equals(_picture)));

      // Someone else can't read it, even knowing the name.
      final FakeChatMediaStore carol = FakeChatMediaStore(server, _carol);
      server.media[media.name] = Uint8List(10);
      await expectLater(
        carol.download(media.name),
        throwsA(
          isA<ChatMediaException>().having(
            (ChatMediaException e) => e.problem,
            'problem',
            ChatMediaProblem.gone,
          ),
        ),
      );
    });

    test('a voice note keeps its length', () async {
      final (_, ChatPhone alice, ChatPhone bob) = await _two();
      await alice.service.sendMedia(
        _bob,
        _picture,
        kind: ChatContent.voiceKind,
        mime: 'audio/mp4',
        millis: 7300,
      );
      await bob.fetch();
      final ChatMessage got = await _only(bob, _alice);
      expect(got.kind, ChatContent.voiceKind);
      expect(got.media!.millis, 7300);
      expect(await bob.service.mediaOf(got), _picture);
    });

    test('when the server has no place for files yet the message fails '
        'and says so, and goes when sent again', () async {
      final (FakeChatServer server, ChatPhone alice, ChatPhone bob) =
          await _two();
      server.mediaFailing = ChatMediaProblem.notSetUp;
      expect(
        await alice.service.sendMedia(
          _bob,
          _picture,
          kind: ChatContent.pictureKind,
          mime: 'image/jpeg',
        ),
        ChatSendOutcome.failed,
      );
      ChatMessage m = await _only(alice, _bob);
      expect(m.status, ChatStatus.failed);
      expect(m.problem, 'mediaNotSetUp');
      expect(server.queue, isEmpty);

      server.mediaFailing = ChatMediaProblem.full;
      await alice.service.resend(_bob, m.id);
      expect((await _only(alice, _bob)).problem, 'mediaFull');

      server.mediaFailing = null;
      expect(await alice.service.resend(_bob, m.id), ChatSendOutcome.sent);
      m = await _only(alice, _bob);
      expect(m.status, ChatStatus.sent);
      await bob.fetch();
      expect(await bob.service.mediaOf(await _only(bob, _alice)), _picture);
    });

    test('too big, empty, or not a picture or voice note is refused', () async {
      final (_, ChatPhone alice, _) = await _two();
      expect(
        await alice.service.sendMedia(
          _bob,
          Uint8List(0),
          kind: ChatContent.pictureKind,
          mime: 'image/jpeg',
        ),
        ChatSendOutcome.badText,
      );
      expect(
        await alice.service.sendMedia(
          _bob,
          Uint8List(ChatMedia.maxBytes + 1),
          kind: ChatContent.pictureKind,
          mime: 'image/jpeg',
        ),
        ChatSendOutcome.badText,
      );
      expect(
        await alice.service.sendMedia(
          _bob,
          _picture,
          kind: ChatContent.textKind,
          mime: 'image/jpeg',
        ),
        ChatSendOutcome.badText,
      );
      expect(await alice.history.messages(_bob), isEmpty);
    });

    test('a picture can be deleted but not edited', () async {
      final (_, ChatPhone alice, _) = await _two();
      await alice.service.sendMedia(
        _bob,
        _picture,
        kind: ChatContent.pictureKind,
        mime: 'image/jpeg',
      );
      final ChatMessage m = await _only(alice, _bob);
      expect(
        await alice.service.edit(m, 'words'),
        ChatChangeOutcome.notAllowed,
      );
    });

    test('a picture taken back is gone for both, and its file leaves the '
        'server', () async {
      final (FakeChatServer server, ChatPhone alice, ChatPhone bob) =
          await _two();
      await alice.service.sendMedia(
        _bob,
        _picture,
        kind: ChatContent.pictureKind,
        mime: 'image/jpeg',
      );
      await bob.fetch();
      expect(server.media, hasLength(1));
      final ChatMessage m = await _only(alice, _bob);
      expect(alice.service.canChange(m), isTrue);
      expect(
        await alice.service.deleteForEveryone(m),
        ChatChangeOutcome.done,
      );
      await Future<void>.delayed(Duration.zero);
      expect(server.media, isEmpty);
      expect((await _only(alice, _bob)).gone, isTrue);
      await bob.fetch();
      expect((await _only(bob, _alice)).gone, isTrue);
    });

    test('a picture deleted while it goes up stays deleted when the upload '
        'fails', () async {
      final (FakeChatServer server, ChatPhone alice, _) = await _two();
      server.mediaHold = Completer<void>();
      final Future<ChatSendOutcome> sending = alice.service.sendMedia(
        _bob,
        _picture,
        kind: ChatContent.pictureKind,
        mime: 'image/jpeg',
      );
      List<ChatMessage> kept = <ChatMessage>[];
      for (int i = 0; i < 200 && kept.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
        kept = await alice.history.messages(_bob);
      }
      expect(kept.single.status, ChatStatus.sending);
      await alice.service.deleteForMe(kept.single);
      server.mediaFailing = ChatMediaProblem.failed;
      server.mediaHold!.complete();
      expect(await sending, ChatSendOutcome.failed);
      expect(await alice.history.messages(_bob), isEmpty);
    });
  });

  test('files older than 30 days are deleted from the server; newer ones '
      'stay', () async {
    final (FakeChatServer server, ChatPhone alice, _) = await _two();
    await alice.service.sendMedia(
      _bob,
      _picture,
      kind: ChatContent.pictureKind,
      mime: 'image/jpeg',
    );
    final String old = server.media.keys.single;
    chatTestNow = chatTestNow.add(const Duration(days: 20));
    await alice.service.sendMedia(
      _bob,
      _picture,
      kind: ChatContent.voiceKind,
      mime: 'audio/mp4',
      millis: 1000,
    );
    expect(server.media, hasLength(2));

    await alice.service.sweepMedia();
    expect(server.media, hasLength(2));

    chatTestNow = chatTestNow.add(const Duration(days: 11));
    await alice.service.sweepMedia();
    expect(server.media.keys, isNot(contains(old)));
    expect(server.media, hasLength(1));
    expect((await alice.history.uploads()).at.keys, server.media.keys);
  });
}
