import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:zerotrust_messages/chat/chat_contacts_page.dart';
import 'package:zerotrust_messages/chat/chat_find_pages.dart';
import 'package:zerotrust_messages/chat/chat_finder.dart';
import 'package:zerotrust_messages/chat/chat_group_pages.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_invite_pages.dart';
import 'package:zerotrust_messages/chat/chat_keys_controller.dart';
import 'package:zerotrust_messages/chat/chat_content.dart';
import 'package:zerotrust_messages/chat/chat_media_views.dart';
import 'package:zerotrust_messages/chat/chat_pages.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';
import 'package:zerotrust_messages/chat/chat_settings_page.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/l10n/generated/app_l10n.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/chat_phone.dart';
import 'support/fake_chat.dart';
import 'support/fake_chat_finder.dart';
import 'support/fake_sms_platform.dart';
import 'support/fake_sync_backend.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';

/// Alice's app on the screen, Bob's phone beside it.
class _World {
  _World(this.server, this.alice, this.bob, this.app);

  final FakeChatServer server;
  final ChatPhoneParts alice;
  final ChatPhone bob;
  final ProviderContainer app;

  ChatService get service => app.read(chatServiceProvider.notifier);
}

Future<_World> _world(
  WidgetTester tester, {
  Widget home = const Scaffold(body: PrivateChatsRow()),
  bool aliceOn = true,
  Locale locale = const Locale('en'),
  List<Contact> contacts = const <Contact>[],
  FakeSmsPlatform? sms,
}) async {
  chatTestNow = DateTime.utc(2026, 11, 30, 9);
  final FakeChatServer server = FakeChatServer();
  final Map<String, FakeSyncBackend> vaults = <String, FakeSyncBackend>{};
  late final ChatPhoneParts alice;
  late final ChatPhone bob;
  await tester.runAsync(() async {
    alice = await ChatPhoneParts.make(
      server,
      vaults,
      _alice,
      name: 'a',
      seed: 1,
    );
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
  await tester.pumpWidget(
    inApp(
      home,
      platform: sms ?? FakeSmsPlatform(),
      locale: locale,
      contacts: contacts,
      overrides: alice.overrides,
    ),
  );
  final ProviderContainer app = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  app.read(chatServiceProvider);
  if (aliceOn) {
    await tester.runAsync(() async {
      await app.read(chatKeysProvider.notifier).turnOn();
      await app.read(chatServiceProvider.notifier).update();
    });
  }
  await tester.pumpAndSettle();
  return _World(server, alice, bob, app);
}

/// Runs real async work (the vault, the fakes), then lets the screen catch up.
Future<void> _settle(WidgetTester tester, Future<void> Function() work) async {
  await tester.runAsync(work);
  await tester.runAsync(() => pumpEventQueue());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the row leads to the private chats, and shows what is new', (
    WidgetTester tester,
  ) async {
    final _World w = await _world(tester);
    expect(
      find.byKey(const ValueKey<String>('private-chats-row')),
      findsOneWidget,
    );
    expect(find.text('Private chats'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);

    await _settle(tester, () async {
      await w.bob.service.send(_alice, 'hello Alice');
      await w.service.fetch();
    });
    expect(find.text('1 new'), findsOneWidget);

    await tester.tap(find.text('Private chats'));
    await tester.pumpAndSettle();
    expect(find.text('hello Alice'), findsOneWidget);
    expect(find.textContaining('ZT user'), findsOneWidget);

    await tester.tap(find.text('hello Alice'));
    await _settle(tester, () async {});
    // The conversation, and it counts as read now.
    expect(find.text('Private chat · end-to-end encrypted'), findsOneWidget);
    expect(find.text('hello Alice'), findsOneWidget);
    await _settle(tester, () async {});
    final List<ChatConversation> list = (await tester.runAsync(
      () => w.service.history!.conversations(),
    ))!;
    expect(list.single.unread, 0);
    // Receipts still on their way.
    await _settle(tester, () => w.bob.fetch());
    await _settle(tester, () => w.service.fetch());
  });

  testWidgets('writing sends a private message; a failed one says why and '
      'goes when tapped', (WidgetTester tester) async {
    final _World w = await _world(
      tester,
      home: const ChatThreadPage(peer: _bob, name: 'Bob'),
    );
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('Private message'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'hi Bob',
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send));
    await _settle(tester, () async {
      await pumpEventQueue();
    });
    expect(find.text('hi Bob'), findsOneWidget);
    final ChatMessage sent = (await tester.runAsync(
      () => w.service.history!.messages(_bob),
    ))!.single;
    expect(sent.status.went, isTrue);
    // Mine are in the accent colour.
    final Material bubble = tester.widget<Material>(
      find
          .ancestor(of: find.text('hi Bob'), matching: find.byType(Material))
          .first,
    );
    expect(
      bubble.color,
      Theme.of(
        tester.element(find.text('hi Bob')),
      ).colorScheme.tertiaryContainer,
    );
    await _settle(tester, () => w.bob.fetch());
    expect(await tester.runAsync(() => w.bob.texts(_alice)), <String>[
      'hi Bob',
    ]);

    // Bob turns private chat off: the next message fails, and says why.
    await _settle(tester, () async {
      await w.bob.app.read(chatKeysProvider.notifier).turnOff();
    });
    chatTestNow = chatTestNow.add(const Duration(hours: 2));
    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'still there?',
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send));
    await _settle(tester, () async {
      await pumpEventQueue();
    });
    expect(find.textContaining('Not sent. Tap to try again.'), findsOneWidget);
    expect(find.textContaining("They don't use private chat"), findsOneWidget);

    // Back on: tapping sends it.
    await _settle(tester, () => w.bob.on());
    await tester.tap(find.text('still there?'));
    await _settle(tester, () async {
      await pumpEventQueue();
    });
    expect(find.textContaining('Not sent'), findsNothing);
    final List<ChatMessage> mine = (await tester.runAsync(
      () => w.service.history!.messages(_bob),
    ))!;
    expect(mine.last.status.went, isTrue);
    await _settle(tester, () => w.bob.fetch());
    await _settle(tester, () => w.service.fetch());
  });

  testWidgets('a video goes from the composer as a file row, the other side '
      'gets it, and a tap opens it in another app', (
    WidgetTester tester,
  ) async {
    final Uint8List clip = Uint8List.fromList(
      List<int>.generate(3000, (int i) => i % 251),
    );
    final FakeSmsPlatform sms = FakeSmsPlatform()
      ..nextChatFile = ChatFile(
        bytes: clip,
        name: 'beach day.mp4',
        type: 'video/mp4',
      );
    final _World w = await _world(
      tester,
      home: const ChatThreadPage(peer: _bob, name: 'Bob'),
      sms: sms,
    );
    await tester.tap(find.byKey(const ValueKey<String>('attach-picture')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Up to 8 MB. A bigger video is made smaller on your phone first.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('attach-kind-video')));
    await tester.pumpAndSettle();
    await _settle(tester, () => pumpEventQueue());
    await _settle(tester, () => pumpEventQueue());
    expect(sms.chatFileRequests, <bool>[true]);
    expect(find.byKey(const ValueKey<String>('chat-file')), findsOneWidget);
    expect(find.text('beach day.mp4'), findsOneWidget);
    expect(find.text('3 KB'), findsOneWidget);
    // The row stays inside the screen.
    final Rect row = tester.getRect(
      find.byKey(const ValueKey<String>('chat-file')),
    );
    expect(row.left, greaterThanOrEqualTo(0));
    expect(row.right, lessThanOrEqualTo(800));

    await tester.tap(find.byKey(const ValueKey<String>('chat-file')));
    await _settle(tester, () => pumpEventQueue());
    await _settle(tester, () => pumpEventQueue());
    expect(sms.openedChatFiles.single, ('beach day.mp4', 'video/mp4', 3000));

    final List<ChatMessage> mine = (await tester.runAsync(
      () => w.service.history!.messages(_bob),
    ))!;
    expect(mine.single.kind, ChatContent.videoKind);
    expect(mine.single.status.went, isTrue);
    await _settle(tester, () => w.bob.fetch());
    final List<ChatMessage> got = (await tester.runAsync(
      () => w.bob.history.messages(_alice),
    ))!;
    expect(got.single.kind, ChatContent.videoKind);
    expect(got.single.media!.fileName, 'beach day.mp4');
    expect(
      await tester.runAsync(() => w.bob.service.mediaOf(got.single)),
      clip,
    );
    expect(
      chatMessageText(lookupAppL10n(const Locale('en')), got.single),
      '🎬 beach day.mp4',
    );
    await _settle(tester, () => w.service.fetch());
  });

  testWidgets('a file too big for private chat says how much fits', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform sms = FakeSmsPlatform()
      ..nextChatFile = const FileTooBig(limit: 8 * 1024 * 1024);
    final _World w = await _world(
      tester,
      home: const ChatThreadPage(peer: _bob, name: 'Bob'),
      sms: sms,
    );
    await tester.tap(find.byKey(const ValueKey<String>('attach-picture')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('attach-kind-file')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(sms.chatFileRequests, <bool>[false]);
    expect(
      find.text('This file is too big for private chat. At most 8.0 MB fits.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('chat-file')), findsNothing);
    expect(
      (await tester.runAsync(() => w.service.history!.messages(_bob)))!,
      isEmpty,
    );
  });

  testWidgets('a picture and a voice note go from the composer, show in '
      'the conversation, and the other side gets them', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform sms = FakeSmsPlatform()
      ..nextChatPicture = ChatPicture(bytes: _png, width: 1, height: 1)
      ..nextVoice = (
        bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
        millis: 2400,
      );
    final _World w = await _world(
      tester,
      home: const ChatThreadPage(peer: _bob, name: 'Bob'),
      sms: sms,
    );
    expect(
      find.byKey(const ValueKey<String>('attach-picture')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('attach-picture')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('attach-kind-picture')));
    await tester.pumpAndSettle();
    await _settle(tester, () => pumpEventQueue());
    await _settle(tester, () => pumpEventQueue());
    expect(find.byKey(const ValueKey<String>('chat-picture')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('chat-picture')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('chat-picture-page')),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    // A voice note: record, then send.
    chatTestNow = chatTestNow.add(const Duration(minutes: 1));
    await tester.tap(find.byKey(const ValueKey<String>('chat-record-voice')));
    await _settle(tester, () => pumpEventQueue());
    expect(
      find.byKey(const ValueKey<String>('chat-voice-recorder')),
      findsOneWidget,
    );
    expect(sms.recording, isTrue);
    await tester.tap(find.byKey(const ValueKey<String>('chat-voice-send')));
    await _settle(tester, () => pumpEventQueue());
    await _settle(tester, () => pumpEventQueue());
    expect(find.byKey(const ValueKey<String>('message-box')), findsOneWidget);
    expect(find.text('0:02'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('chat-voice-play')));
    await _settle(tester, () => pumpEventQueue());
    await _settle(tester, () => pumpEventQueue());
    expect(sms.played.single, <int>[1, 2, 3, 4]);
    expect(find.byIcon(Icons.stop), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byIcon(Icons.stop), findsNothing);

    final List<ChatMessage> mine = (await tester.runAsync(
      () => w.service.history!.messages(_bob),
    ))!;
    expect(mine.map((ChatMessage m) => m.kind), <String>[
      ChatContent.pictureKind,
      ChatContent.voiceKind,
    ]);
    expect(mine.every((ChatMessage m) => m.status.went), isTrue);

    await _settle(tester, () => w.bob.fetch());
    final List<ChatMessage> got = (await tester.runAsync(
      () => w.bob.history.messages(_alice),
    ))!;
    expect(got.map((ChatMessage m) => m.kind), <String>[
      ChatContent.pictureKind,
      ChatContent.voiceKind,
    ]);
    expect(await tester.runAsync(() => w.bob.service.mediaOf(got.first)), _png);
    expect(
      chatMessageText(lookupAppL10n(const Locale('en')), got.last),
      '🎤 Voice note (0:02)',
    );
    await _settle(tester, () => w.service.fetch());
  });

  testWidgets('without the microphone a voice note says why; throwing one '
      'away sends nothing', (WidgetTester tester) async {
    final FakeSmsPlatform sms = FakeSmsPlatform()..micAllowed = false;
    final _World w = await _world(
      tester,
      home: const ChatThreadPage(peer: _bob, name: 'Bob'),
      sms: sms,
    );
    await tester.tap(find.byKey(const ValueKey<String>('chat-record-voice')));
    await _settle(tester, () => pumpEventQueue());
    expect(
      find.text('Allow the microphone to record voice notes.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('chat-voice-recorder')),
      findsNothing,
    );

    sms.micAllowed = true;
    ScaffoldMessenger.of(
      tester.element(find.byType(ChatThreadPage)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('chat-record-voice')));
    await _settle(tester, () => pumpEventQueue());
    await tester.tap(find.byKey(const ValueKey<String>('chat-voice-cancel')));
    await _settle(tester, () => pumpEventQueue());
    expect(sms.voiceCancels, 1);
    expect(
      await tester.runAsync(() => w.service.history!.messages(_bob)),
      isEmpty,
    );
  });

  testWidgets('New group: a name and people from the chats make a group, '
      'which opens and sends to each of them', (WidgetTester tester) async {
    final _World w = await _world(tester, home: const ChatNewGroupPage());
    expect(
      find.byKey(const ValueKey<String>('chat-group-no-people')),
      findsOneWidget,
    );
    await _settle(tester, () async {
      await w.bob.service.send(_alice, 'hi');
      await w.service.fetch();
    });
    await _settle(tester, () async {});
    expect(
      find.byKey(const ValueKey<String>('chat-group-pick-$_bob')),
      findsOneWidget,
    );
    final Finder create = find.byKey(
      const ValueKey<String>('chat-group-create'),
    );
    expect(tester.widget<FilledButton>(create).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-group-name')),
      'Weekend',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('chat-group-pick-$_bob')),
    );
    await tester.pump();
    await tester.tap(create);
    for (
      int i = 0;
      i < 5 && find.byType(ChatThreadPage).evaluate().isEmpty;
      i++
    ) {
      await _settle(tester, () async => pumpEventQueue());
    }
    expect(find.byType(ChatThreadPage), findsOneWidget);
    await _settle(tester, () async => pumpEventQueue());
    expect(find.text('Weekend'), findsOneWidget);
    expect(find.textContaining('2 people'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('chat-compare')), findsNothing);
    expect(find.textContaining('You made the group'), findsOneWidget);
    chatTestNow = chatTestNow.add(const Duration(minutes: 1));

    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'hello group',
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send));
    await _settle(tester, () async => pumpEventQueue());
    expect(find.text('hello group'), findsOneWidget);
    await _settle(tester, () => w.bob.fetch());
    final List<ChatConversation> bobs = (await tester.runAsync(
      () => w.bob.history.conversations(),
    ))!;
    final ChatConversation group = bobs.firstWhere(
      (ChatConversation c) => c.group != null,
    );
    expect(group.name, 'Weekend');
    expect(group.newest.body, 'hello group');
    expect(group.newest.from, _alice);

    await tester.tap(find.byKey(const ValueKey<String>('chat-group-info')));
    await _settle(tester, () async {});
    expect(
      find.byKey(const ValueKey<String>('chat-group-member-$_bob')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('chat-group-remove-$_bob')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('chat-group-leave')),
      findsOneWidget,
    );
    await _settle(tester, () => w.service.fetch());
  });

  testWidgets('in a group, a message shows who wrote it', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      inApp(
        Scaffold(
          body: ChatBubble(
            message: ChatMessage(
              peer: 'group-0123456789abcdef0123456789abcdef',
              id: '0123456789abcdef0123456789abcdef',
              mine: false,
              from: _bob,
              at: DateTime.utc(2026, 12, 7),
              order: DateTime.utc(2026, 12, 7),
              status: ChatStatus.received,
              body: 'see you',
            ),
            sender: 'Bob',
          ),
        ),
        platform: FakeSmsPlatform(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('chat-sender')), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Bob')).dy,
      lessThan(tester.getTopLeft(find.text('see you')).dy),
    );
  });

  testWidgets('without private chat running, nothing can be written', (
    WidgetTester tester,
  ) async {
    await _world(
      tester,
      home: const ChatThreadPage(peer: _bob),
      aliceOn: false,
    );
    expect(
      find.byKey(const ValueKey<String>('chat-not-running')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('message-box')), findsNothing);
  });

  testWidgets('the row is hidden while private chat is off', (
    WidgetTester tester,
  ) async {
    await _world(tester, aliceOn: false);
    expect(
      find.byKey(const ValueKey<String>('private-chats-row')),
      findsNothing,
    );
  });

  testWidgets('in Hebrew, the conversation reads right to left', (
    WidgetTester tester,
  ) async {
    await _world(
      tester,
      home: const ChatThreadPage(peer: _bob),
      locale: const Locale('he'),
    );
    expect(find.text('צ\'אט פרטי · מוצפן מקצה לקצה'), findsOneWidget);
    expect(find.text('הודעה פרטית'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('הודעה פרטית'))),
      TextDirection.rtl,
    );
  });

  testWidgets('New chat shows my invite, with my name in it', (
    WidgetTester tester,
  ) async {
    final _World w = await _world(tester, home: const ChatListPage());
    await _settle(tester, () => w.service.saveMyName('Alice'));
    await tester.tap(find.byKey(const ValueKey<String>('chat-new')));
    await tester.pumpAndSettle();
    expect(find.text('Show my invite'), findsOneWidget);
    expect(find.text('Use an invite'), findsOneWidget);
    await tester.tap(find.text('Show my invite'));
    await _settle(tester, () async {});
    await _settle(tester, () async {});

    expect(find.text('My invite'), findsOneWidget);
    expect(find.text('Alice'), findsOneWidget);
    expect(
      tester
          .widget<QrImageView>(
            find.byKey(const ValueKey<String>('chat-invite-qr')),
          )
          .semanticsLabel,
      'Your invite as a QR code',
    );
    expect(
      find.byKey(const ValueKey<String>('chat-invite-copy')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('chat-invite-send')),
      findsOneWidget,
    );
    // Copy and Send sit side by side, under the code.
    final Offset copy = tester.getCenter(
      find.byKey(const ValueKey<String>('chat-invite-copy')),
    );
    final Offset send = tester.getCenter(
      find.byKey(const ValueKey<String>('chat-invite-send')),
    );
    expect(copy.dy, send.dy);
    expect(
      copy.dy,
      greaterThan(
        tester
            .getBottomLeft(find.byKey(const ValueKey<String>('chat-invite-qr')))
            .dy,
      ),
    );
  });

  testWidgets('an invite opened as a link starts a checked chat, which can '
      'be renamed', (WidgetTester tester) async {
    late final String link;
    final _World w = await _world(tester, home: const SizedBox());
    await tester.runAsync(() async {
      link = (await w.bob.service.myInvite(name: 'Bob')).toString();
    });
    final NavigatorState nav = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => ChatUseInvitePage(initialLink: link),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Invite from Bob'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('chat-invite-start')));
    await _settle(tester, () async {
      await pumpEventQueue();
    });
    await _settle(tester, () async {});
    // The conversation, under the invite's name, with its key checked.
    expect(find.text('Bob'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('chat-verified')), findsOneWidget);
    expect(find.text('Private chat · key checked'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('message-box')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('chat-rename')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-rename-field')),
      'Bobby',
    );
    await tester.tap(find.byKey(const ValueKey<String>('chat-rename-save')));
    await _settle(tester, () async {
      await pumpEventQueue();
    });
    await _settle(tester, () async {});
    expect(find.text('Bobby'), findsOneWidget);
    final ChatPeer peer = (await tester.runAsync<ChatPeer?>(
      () => w.service.history!.peer(_bob),
    ))!;
    expect(peer.name, 'Bobby');
    expect(peer.verified, isTrue);
  });

  testWidgets('a broken or own invite says why, and starts nothing', (
    WidgetTester tester,
  ) async {
    final _World w = await _world(tester, home: const ChatUseInvitePage());
    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-invite-link')),
      'https://zerotrust.bz/join/messages#zc1.cut',
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('chat-invite-from')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey<String>('chat-invite-start')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining("This isn't a ZT Messages invite"),
      findsOneWidget,
    );

    late final String own;
    await tester.runAsync(() async {
      own = (await w.service.myInvite()).toString();
    });
    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-invite-link')),
      own,
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('chat-invite-error')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey<String>('chat-invite-start')));
    await _settle(tester, () async {
      await pumpEventQueue();
    });
    expect(find.textContaining('This is your own invite'), findsOneWidget);
    expect(find.byType(ChatUseInvitePage), findsOneWidget);
  });

  testWidgets('find me by my number: a code proves it, Stop deletes it', (
    WidgetTester tester,
  ) async {
    final _World w = await _world(tester, home: const ChatFindMePage());
    await _settle(tester, () async {});
    expect(find.text('Let people find me by my number'), findsOneWidget);
    expect(find.textContaining('Twilio'), findsOneWidget);
    // The SIM's number is offered; codes go to Israel only.
    expect(find.text('+15550100'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('chat-find-me-send')));
    await _settle(tester, () async {});
    expect(find.text('Codes go to Israeli numbers only, for now.'), findsOne);

    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-find-me-number')),
      '050-123-4567',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('chat-find-me-send')));
    await _settle(tester, () async {});
    expect(w.alice.finder.sent, <String>['+972501234567']);
    expect(find.textContaining('+972501234567'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-find-me-code')),
      '000000',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('chat-find-me-check')));
    await _settle(tester, () async {});
    expect(find.textContaining('That code is wrong'), findsOneWidget);
    expect(w.server.numbers, isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-find-me-code')),
      FakeChatFinder.code,
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('chat-find-me-check')));
    await _settle(tester, () async {});
    expect(w.server.numbers, <String, String>{'+972501234567': _alice});
    expect(
      find.byKey(const ValueKey<String>('chat-find-me-listed')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('chat-find-error')), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('chat-find-me-stop')));
    await _settle(tester, () async {});
    expect(w.server.numbers, isEmpty);
    expect(
      find.byKey(const ValueKey<String>('chat-find-me-send')),
      findsOneWidget,
    );
  });

  testWidgets('turning private chat off and on again shows the number is '
      'no longer listed', (WidgetTester tester) async {
    final _World w = await _world(tester, home: const ChatFindMePage());
    await tester.runAsync(() async {
      await w.alice.finder.sendCode('+972501234567');
      await w.alice.finder.checkCode('+972501234567', FakeChatFinder.code);
    });
    await _settle(tester, () async {
      w.app.invalidate(chatFindMeProvider);
    });
    expect(
      find.byKey(const ValueKey<String>('chat-find-me-listed')),
      findsOneWidget,
    );

    await _settle(tester, () async {
      await w.app.read(chatKeysProvider.notifier).turnOff();
    });
    await _settle(tester, () async {
      await w.app.read(chatKeysProvider.notifier).turnOn();
    });
    await _settle(tester, () async {});
    expect(w.server.numbers, isEmpty);
    expect(
      find.byKey(const ValueKey<String>('chat-find-me-listed')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('chat-find-me-send')),
      findsOneWidget,
    );
  });

  testWidgets('New chat finds someone by number and opens the chat; '
      'nobody found offers the invite', (WidgetTester tester) async {
    final _World w = await _world(tester, home: const ChatListPage());
    await tester.runAsync(() async {
      await w.bob.parts.finder.sendCode('+972521112222');
      await w.bob.parts.finder.checkCode('+972521112222', FakeChatFinder.code);
    });
    await tester.tap(find.byKey(const ValueKey<String>('chat-new')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find by phone number'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-find-number')),
      '0530000000',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('chat-find-number-go')));
    await _settle(tester, () async {});
    expect(
      find.byKey(const ValueKey<String>('chat-find-none')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('chat-find-invite')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-find-number')),
      'not a number',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('chat-find-number-go')));
    await _settle(tester, () async {});
    expect(find.text("That doesn't look like a phone number."), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-find-number')),
      '052-111-2222',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('chat-find-number-go')));
    await _settle(tester, () async {});
    await _settle(tester, () async {});
    expect(find.byType(ChatThreadPage), findsOneWidget);
    expect(find.text('+972521112222'), findsOneWidget);
    final ChatPeer? peer = await tester.runAsync<ChatPeer?>(
      () => w.service.history!.peer(_bob),
    );
    expect(peer?.name, '+972521112222');
    expect(peer?.verified, isFalse);
  });

  testWidgets('find by number says when the server is not set up', (
    WidgetTester tester,
  ) async {
    final _World w = await _world(tester, home: const ChatFindNumberPage());
    w.alice.finder.failing = ChatFindProblem.notSetUp;
    await tester.enterText(
      find.byKey(const ValueKey<String>('chat-find-number')),
      '0521112222',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('chat-find-number-go')));
    await _settle(tester, () async {});
    expect(
      find.text("Finding people by number isn't set up on the server yet."),
      findsOneWidget,
    );
  });

  testWidgets('holding a message reacts, answers, changes and deletes it; '
      'typing shows at the top', (WidgetTester tester) async {
    final _World w = await _world(
      tester,
      home: const ChatThreadPage(peer: _bob, name: 'Bob'),
    );
    await _settle(tester, () async {
      await w.bob.service.send(_alice, 'lunch?');
      await w.service.fetch();
    });
    expect(find.text('lunch?'), findsOneWidget);

    // A reaction.
    await tester.longPress(find.text('lunch?'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('chat-react-👍')));
    await _settle(tester, () async => pumpEventQueue());
    await _settle(tester, () async => pumpEventQueue());
    expect(
      find.byKey(const ValueKey<String>('chat-reaction-👍')),
      findsOneWidget,
    );
    await _settle(tester, () => w.bob.fetch());
    final ChatMessage his = (await tester.runAsync(
      () => w.bob.history.messages(_alice),
    ))!.single;
    expect(his.reactions, <String, String>{_alice: '👍'});

    // An answer.
    await tester.longPress(find.text('lunch?'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('chat-action-reply')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Replying to'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'sure, at 1',
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send));
    await _settle(tester, () async => pumpEventQueue());
    await _settle(tester, () async => pumpEventQueue());
    expect(find.textContaining('Replying to'), findsNothing);
    expect(find.byKey(const ValueKey<String>('chat-quote')), findsOneWidget);

    // A change.
    await tester.longPress(find.text('sure, at 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('chat-action-edit')));
    await tester.pumpAndSettle();
    expect(find.text('Editing message'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'sure, at 2',
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send));
    await _settle(tester, () async => pumpEventQueue());
    await _settle(tester, () async => pumpEventQueue());
    expect(find.text('sure, at 2'), findsOneWidget);
    expect(find.textContaining('edited'), findsOneWidget);

    // Deleted for everyone.
    await tester.longPress(find.text('sure, at 2'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('chat-action-delete-all')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('chat-delete-sure')));
    await _settle(tester, () async => pumpEventQueue());
    await _settle(tester, () async => pumpEventQueue());
    expect(find.text('sure, at 2'), findsNothing);
    expect(find.text('This message was deleted'), findsOneWidget);

    // Bob writes.
    w.app.read(chatTypingProvider.notifier).saw(_bob);
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('chat-typing')), findsOneWidget);
    await tester.pump(ChatTyping.shows + const Duration(seconds: 1));
    expect(find.byKey(const ValueKey<String>('chat-typing')), findsNothing);
  });

  testWidgets('read receipts and typing can be turned off for the account', (
    WidgetTester tester,
  ) async {
    final _World w = await _world(tester, home: const ChatSettingsPage());
    await _settle(tester, () async {});
    final Finder receipts = find.byKey(
      const ValueKey<String>('chat-read-receipts'),
    );
    await tester.scrollUntilVisible(receipts, 100);
    expect(tester.widget<SwitchListTile>(receipts).value, isTrue);
    await tester.tap(receipts);
    await _settle(tester, () async => pumpEventQueue());
    final Finder typing = find.byKey(
      const ValueKey<String>('chat-typing-setting'),
    );
    await tester.scrollUntilVisible(typing, 100);
    await tester.tap(typing);
    await _settle(tester, () async => pumpEventQueue());
    final ChatSettings saved = (await tester.runAsync(
      () => w.service.history!.settings(),
    ))!;
    expect(saved.readReceipts, isFalse);
    expect(saved.typing, isFalse);
    expect(tester.widget<SwitchListTile>(receipts).value, isFalse);

    // Find my ZT Contacts is off unless turned on.
    final Finder contacts = find.byKey(
      const ValueKey<String>('chat-find-contacts'),
    );
    await tester.scrollUntilVisible(contacts, 100);
    expect(tester.widget<SwitchListTile>(contacts).value, isFalse);
    await tester.tap(contacts);
    await _settle(tester, () async => pumpEventQueue());
    final ChatSettings after = (await tester.runAsync(
      () => w.service.history!.settings(),
    ))!;
    expect(after.findContacts, isTrue);
  });

  testWidgets('Find my ZT Contacts: off until turned on, then lists the '
      'contacts on private chat and opens their chat', (
    WidgetTester tester,
  ) async {
    final _World w = await _world(
      tester,
      home: const ChatContactsPage(),
      contacts: const <Contact>[
        Contact(id: 'c1', name: 'Bob B', phones: <String>['0521112222']),
        Contact(id: 'c2', name: 'Dana', phones: <String>['0549998888']),
      ],
    );
    w.server.numbers['+972521112222'] = _bob;
    await _settle(tester, () async {});
    expect(w.alice.finder.lookups, isEmpty);
    await tester.tap(
      find.byKey(const ValueKey<String>('chat-contacts-turn-on')),
    );
    await _settle(tester, () async => pumpEventQueue());
    await _settle(tester, () async => pumpEventQueue());
    expect(
      find.byKey(const ValueKey<String>('chat-contact-$_bob')),
      findsOneWidget,
    );
    expect(find.text('Bob B'), findsOneWidget);
    expect(find.text('Dana'), findsNothing);
    expect(w.alice.finder.lookups.single, hasLength(2));

    await tester.tap(find.byKey(const ValueKey<String>('chat-contact-$_bob')));
    for (
      int i = 0;
      i < 5 && find.byType(ChatThreadPage).evaluate().isEmpty;
      i++
    ) {
      await _settle(tester, () async => pumpEventQueue());
    }
    expect(find.byType(ChatThreadPage), findsOneWidget);
    final ChatPeer? peer = await tester.runAsync<ChatPeer?>(
      () => w.service.history!.peer(_bob),
    );
    expect(peer?.name, 'Bob B');
  });

  testWidgets('"Message securely" from ZT Contacts looks the number up '
      'at once', (WidgetTester tester) async {
    final _World w = await _world(tester, home: const Scaffold());
    w.server.numbers['+972521112222'] = _bob;
    Navigator.of(tester.element(find.byType(Scaffold))).push(
      MaterialPageRoute<void>(
        builder: (_) => const ChatFindNumberPage(number: '052-111-2222'),
      ),
    );
    await tester.pumpAndSettle();
    await _settle(tester, () async => pumpEventQueue());
    await _settle(tester, () async => pumpEventQueue());
    expect(w.alice.finder.lookups.single, <String>['+972521112222']);
    expect(find.byType(ChatThreadPage), findsOneWidget);
  });

  testWidgets('compare keys shows 60 digits and marks the key as checked', (
    WidgetTester tester,
  ) async {
    final _World w = await _world(
      tester,
      home: const ChatThreadPage(peer: _bob, name: 'Bob'),
    );
    await _settle(tester, () async {
      await w.bob.service.send(_alice, 'hello');
      await w.service.fetch();
    });
    await tester.tap(find.byKey(const ValueKey<String>('chat-compare')));
    await _settle(tester, () async => pumpEventQueue());
    await _settle(tester, () async => pumpEventQueue());
    final Finder groups = find.descendant(
      of: find.byKey(const ValueKey<String>('chat-safety-number')),
      matching: find.byType(Text),
    );
    expect(groups, findsNWidgets(12));
    expect(
      find.byKey(const ValueKey<String>('chat-compare-checked')),
      findsNothing,
    );

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('chat-mark-checked')),
      100,
    );
    await tester.tap(find.byKey(const ValueKey<String>('chat-mark-checked')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('chat-mark-checked-sure')),
    );
    await _settle(tester, () async => pumpEventQueue());
    await _settle(tester, () async => pumpEventQueue());
    expect(
      find.byKey(const ValueKey<String>('chat-compare-checked')),
      findsOneWidget,
    );
    expect(
      (await tester.runAsync(() => w.service.history!.peer(_bob)))!.verified,
      isTrue,
    );
  });
}

/// A 1x1 PNG.
final Uint8List _png = base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);
