import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/backup/backup_controller.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/private_pages.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/private/private_controller.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';
import 'support/fake_sync_backend.dart';

final Uint8List _dek = Uint8List.fromList(List<int>.generate(32, (i) => i));

const String _ada = '+447700900123';

FakeSmsPlatform _phoneWithTexts() => FakeSmsPlatform(
  conversations: <Conversation>[
    Conversation(
      threadId: 1,
      addresses: const <String>[_ada],
      snippet: 'Ada 3',
      date: DateTime(2026, 11, 29),
    ),
  ],
  messages: <int, List<SmsMessage>>{
    1: <SmsMessage>[
      text(3, 'Ada 3'),
      text(2, 'Ada 2', box: SmsBox.sent),
      text(1, 'Ada 1'),
    ],
  },
);

Finder _key(String key) => find.byKey(ValueKey<String>(key));

/// [home] on one phone, unlocked. With [private], the conversation with
/// Ada was made private before. The account's own work (the sealing, the
/// server) runs outside the test's clock, so every step that reaches it
/// goes through [_work].
Future<ProviderContainer> _open(
  WidgetTester tester,
  FakeSyncBackend server,
  FakeSmsPlatform platform, {
  required Widget home,
  bool private = false,
  Locale locale = const Locale('en'),
}) async {
  late final InMemoryItemStore store;
  late final ItemSyncEngine engine;
  await tester.runAsync(() async {
    store = InMemoryItemStore();
    engine = await ItemSyncEngine.fromVault(
      appId: 'messages',
      appKey: await KeyHierarchy.appKey(_dek, 'messages'),
      deviceId: 'phone-a',
      store: store,
      backend: server,
    );
  });
  Widget app(Widget home) => inApp(
    home,
    platform: platform,
    locale: locale,
    overrides: [
      backupAccountProvider.overrideWithValue('user-1'),
      backupVaultProvider.overrideWith(
        (ref) async => (
          store: store,
          engine: engine,
          deviceId: 'phone-a',
          userId: 'user-1',
        ),
      ),
    ],
  );
  // The account is unlocked before the page opens, as in the app.
  await tester.pumpWidget(app(const Placeholder()));
  await tester.pump();
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(Placeholder)),
  );
  await tester.runAsync(() async {
    final PrivateController controller = container.read(
      privateProvider.notifier,
    );
    await controller.unlocked();
    if (private) await controller.makePrivate(_ada);
  });
  await tester.pumpWidget(app(home));
  await _work(tester);
  await _work(tester);
  return container;
}

/// Runs [step] for real, then shows what came of it.
Future<void> _work(
  WidgetTester tester, [
  Future<Object?> Function()? step,
]) async {
  await tester.runAsync(() async {
    await step?.call();
    await Future<void>.delayed(const Duration(milliseconds: 60));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// [_work], until [done] or a few seconds have passed.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (int i = 0; i < 12 && !done(); i++) {
    await _work(tester);
  }
  await _work(tester);
}

void main() {
  testWidgets('with nobody private, the page says what it is for and what '
      'it doesn\'t do', (WidgetTester tester) async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    await _open(tester, server, platform, home: const PrivatePage());

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Private'), findsOneWidget);
    expect(_key('no-private'), findsOneWidget);
    expect(find.textContaining('Make private'), findsOneWidget);
    expect(find.textContaining('Your carrier'), findsOneWidget);
    // While it is on screen, a private text needs no notification.
    expect(platform.privateVisible, isTrue);
    // Looking at the page moved nothing.
    expect(platform.texts[1], hasLength(3));
  });

  testWidgets('a conversation is made private from its menu, after saying '
      'what that means', (WidgetTester tester) async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    await _open(
      tester,
      server,
      platform,
      home: const ThreadPage(threadId: 1, addresses: <String>[_ada]),
    );
    expect(_key('private-banner'), findsNothing);

    await tester.tap(_key('thread-menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make private'));
    await tester.pumpAndSettle();

    // Nothing has moved yet: first what it means, and what it doesn't.
    expect(find.textContaining('Make the conversation with'), findsOneWidget);
    expect(find.textContaining('only you can read them'), findsOneWidget);
    expect(find.textContaining('Your carrier'), findsOneWidget);
    expect(platform.texts[1], hasLength(3));

    await tester.tap(_key('make-private-yes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_key('moving-texts'), findsOneWidget);
    await _until(
      tester,
      () => find.byType(PrivateThreadPage).evaluate().isNotEmpty,
    );
    await _until(tester, () => find.text('Ada 1').evaluate().isNotEmpty);

    // Out of the phone's message store, and on show in its own page.
    expect(platform.texts, isEmpty);
    expect(_key('moving-texts'), findsNothing);
    expect(find.byType(PrivateThreadPage), findsOneWidget);
    expect(find.byType(ThreadPage), findsNothing);
    expect(find.text('Ada 1'), findsOneWidget);
    expect(find.text('Ada 3'), findsOneWidget);
    // Oldest at the top, the one written here on the far side.
    expect(
      tester.getTopLeft(find.text('Ada 1')).dy,
      lessThan(tester.getTopLeft(find.text('Ada 3')).dy),
    );
    expect(
      tester.getCenter(find.text('Ada 2')).dx,
      greaterThan(tester.getCenter(find.text('Ada 1')).dx),
    );
  });

  testWidgets('the private conversations are listed, and one opens with '
      'the box to write at the bottom', (WidgetTester tester) async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    await _open(
      tester,
      server,
      platform,
      home: const PrivatePage(),
      private: true,
    );

    final Finder row = _key('private-${_ada.substring(_ada.length - 9)}');
    expect(row, findsOneWidget);
    expect(find.text('Ada 3'), findsOneWidget);
    expect(_key('no-private'), findsNothing);
    // The row is at the top, under the title; what it doesn't do is
    // said under the list.
    expect(tester.getTopLeft(row).dy, lessThan(120));
    expect(
      tester.getTopLeft(_key('private-limits')).dy,
      greaterThan(tester.getBottomLeft(row).dy),
    );

    // A text from her arrives while the page is open.
    await _work(tester, () => platform.receive(_ada, 'Are you there?'));
    await _work(tester);
    expect(find.text('Are you there?'), findsOneWidget);
    final Text title = tester.widget<Text>(
      find.descendant(of: row, matching: find.textContaining('7700')),
    );
    expect(title.style?.fontWeight, FontWeight.w700);

    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _work(tester);
    await _work(tester);

    expect(find.byType(PrivateThreadPage), findsOneWidget);
    expect(find.text('Are you there?'), findsOneWidget);
    final Rect box = tester.getRect(_key('message-box'));
    final Size screen = tester.getSize(find.byType(Scaffold).last);
    expect(box.bottom, greaterThan(screen.height - 80));
    expect(
      tester.getBottomLeft(find.text('Are you there?')).dy,
      lessThan(box.top),
    );

    // Written here: it goes out, shows, and never gets into the store.
    await tester.enterText(_key('message-box'), 'On my way');
    await tester.pump();
    await tester.tap(_key('send'));
    await tester.pump();
    await _until(tester, () => find.text('On my way').evaluate().isNotEmpty);

    expect(platform.sent.last, (_ada, 'On my way'));
    expect(find.text('On my way'), findsOneWidget);
    expect(platform.texts, isEmpty);
    expect(
      tester.getTopLeft(find.text('On my way')).dy,
      greaterThan(tester.getTopLeft(find.text('Are you there?')).dy),
    );
  });

  testWidgets('making a conversation not private puts it back among the '
      'others', (WidgetTester tester) async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    await _open(
      tester,
      server,
      platform,
      home: const PrivateThreadPage(address: _ada),
      private: true,
    );
    expect(find.text('Ada 2'), findsOneWidget);

    await tester.tap(_key('private-menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make not private'));
    await tester.pumpAndSettle();
    expect(find.textContaining('other apps can read them'), findsOneWidget);
    await tester.tap(_key('private-yes'));
    await tester.pump();
    await _until(tester, () => find.byType(ThreadPage).evaluate().isNotEmpty);
    await _until(
      tester,
      () => find.byType(PrivateThreadPage).evaluate().isEmpty,
    );

    expect(
      platform.texts.values.single.map((SmsMessage m) => m.body),
      unorderedEquals(<String>['Ada 1', 'Ada 2', 'Ada 3']),
    );
    expect(platform.privateLists, isEmpty);
    expect(find.byType(PrivateThreadPage), findsNothing);
    expect(find.byType(ThreadPage), findsOneWidget);
    expect(_key('private-banner'), findsNothing);
  });

  testWidgets('without the default app role there is no box to write, and '
      'a way to get the role', (WidgetTester tester) async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _open(
      tester,
      server,
      platform,
      home: const PrivateThreadPage(address: _ada),
      private: true,
    );
    expect(_key('message-box'), findsOneWidget);

    // Another app was made the default one in Android's settings.
    platform.isDefault = false;
    app.invalidate(defaultSmsAppProvider);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(_key('message-box'), findsNothing);
    expect(_key('private-needs-default'), findsOneWidget);
    expect(find.text('Set as default'), findsOneWidget);
  });

  testWidgets('a new message to a private number opens the private '
      'conversation', (WidgetTester tester) async {
    const PrivateState nobody = PrivateState();
    expect(conversationPage(nobody, const <String>[_ada]), isA<ThreadPage>());
    final FakeSyncBackend server = FakeSyncBackend();
    final ProviderContainer app = await _open(
      tester,
      server,
      _phoneWithTexts(),
      home: const Placeholder(),
      private: true,
    );
    final PrivateState s = app.read(privateProvider);
    // However the number is spelled.
    expect(
      conversationPage(s, const <String>['07700 900123'], initialBody: 'Hi'),
      isA<PrivateThreadPage>().having(
        (PrivateThreadPage p) => p.initialBody,
        'words',
        'Hi',
      ),
    );
    expect(conversationPage(s, const <String>['+15550111']), isA<ThreadPage>());
    // A group she is in is not her private conversation.
    expect(
      conversationPage(s, const <String>[_ada, '+15550111']),
      isA<ThreadPage>(),
    );
  });

  testWidgets('"Private" is in the menu of the conversations', (
    WidgetTester tester,
  ) async {
    final FakeSyncBackend server = FakeSyncBackend();
    await _open(tester, server, _phoneWithTexts(), home: const HomePage());

    await tester.tap(_key('home-menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Private'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _work(tester);
    await _work(tester);

    expect(find.byType(PrivatePage), findsOneWidget);
    expect(_key('no-private'), findsOneWidget);
  });

  testWidgets('Hebrew: the page, with the time on the left of the row', (
    WidgetTester tester,
  ) async {
    final FakeSyncBackend server = FakeSyncBackend();
    await _open(
      tester,
      server,
      _phoneWithTexts(),
      home: const PrivatePage(),
      private: true,
      locale: const Locale('he'),
    );

    expect(find.text('פרטי'), findsOneWidget);
    final Finder row = _key('private-${_ada.substring(_ada.length - 9)}');
    final Finder name = find.descendant(
      of: row,
      matching: find.textContaining('7700'),
    );
    final Finder preview = find.text('Ada 3');
    expect(preview, findsOneWidget);
    // The name starts on the right; the time is on the left edge.
    final double width = tester.getSize(find.byType(Scaffold)).width;
    expect(tester.getTopRight(name).dx, greaterThan(width / 2));
    final Finder time = find.descendant(
      of: row,
      matching: find.byWidgetPredicate(
        (Widget w) =>
            w is Text && w != tester.widget(name) && w.data != 'Ada 3',
      ),
    );
    expect(tester.getCenter(time.first).dx, lessThan(width / 3));
    expect(find.textContaining('חברת הסלולר'), findsOneWidget);
  });
}
