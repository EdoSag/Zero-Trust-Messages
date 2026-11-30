import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_keys_controller.dart';
import 'package:zerotrust_messages/chat/chat_pages.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';

import 'support/chat_phone.dart';
import 'support/fake_chat.dart';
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
      platform: FakeSmsPlatform(),
      locale: locale,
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
    expect(sent.status, ChatStatus.sent);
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
    expect(mine.last.status, ChatStatus.sent);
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
}
