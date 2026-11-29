import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/backup/backup_controller.dart';
import 'package:zerotrust_messages/pages/backup_page.dart';
import 'package:zerotrust_messages/pages/settings_page.dart';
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
      snippet: '',
      date: DateTime(2026, 11, 29),
    ),
  ],
  messages: <int, List<SmsMessage>>{
    1: <SmsMessage>[for (int i = 3; i >= 1; i--) text(i, 'Ada $i')],
  },
);

Finder _key(String key) => find.byKey(ValueKey<String>(key));

/// The Backup page on one phone, unlocked. The account's own work (the
/// sealing, the server) runs outside the test's clock, so every step
/// that reaches it goes through [_work].
Future<ProviderContainer> _open(
  WidgetTester tester,
  FakeSyncBackend server,
  FakeSmsPlatform platform, {
  String device = 'phone-a',
  Locale locale = const Locale('en'),
  Widget home = const BackupPage(),
}) async {
  late final InMemoryItemStore store;
  late final ItemSyncEngine engine;
  await tester.runAsync(() async {
    store = InMemoryItemStore();
    engine = await ItemSyncEngine.fromVault(
      appId: 'messages',
      appKey: await KeyHierarchy.appKey(_dek, 'messages'),
      deviceId: device,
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
        (ref) async =>
            (store: store, engine: engine, deviceId: device, userId: 'user-1'),
      ),
    ],
  );
  // The account is unlocked before the page opens, as in the app.
  await tester.pumpWidget(app(const Placeholder()));
  await tester.pump();
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(Placeholder)),
  );
  await tester.runAsync(
    () => container.read(backupProvider.notifier).unlocked(),
  );
  await tester.pumpWidget(app(home));
  // The page fetches the list of backups by itself.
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

/// Another phone of the same account, with a finished backup.
Future<void> _otherPhoneBackedUp(
  WidgetTester tester,
  FakeSyncBackend server,
) async {
  await tester.runAsync(() async {
    final FakeSmsPlatform other = _phoneWithTexts()..phone = 'Old Phone';
    final InMemoryItemStore store = InMemoryItemStore();
    final ItemSyncEngine engine = await ItemSyncEngine.fromVault(
      appId: 'messages',
      appKey: await KeyHierarchy.appKey(_dek, 'messages'),
      deviceId: 'phone-old',
      store: store,
      backend: server,
    );
    final ProviderContainer app = ProviderContainer(
      overrides: [
        smsPlatformProvider.overrideWithValue(other),
        backupAccountProvider.overrideWithValue('user-1'),
        backupVaultProvider.overrideWith(
          (ref) async => (
            store: store,
            engine: engine,
            deviceId: 'phone-old',
            userId: 'user-1',
          ),
        ),
      ],
    );
    await app.read(backupProvider.notifier).unlocked();
    await app.read(backupProvider.notifier).turnOn();
    app.dispose();
  });
}

void main() {
  testWidgets('off by default, with nothing in the account', (
    WidgetTester tester,
  ) async {
    final FakeSyncBackend server = FakeSyncBackend();
    await _open(tester, server, _phoneWithTexts());
    await _work(tester);

    expect(tester.widget<SwitchListTile>(_key('backup-switch')).value, isFalse);
    expect(find.textContaining('not even us'), findsOneWidget);
    expect(_key('backup-status'), findsNothing);
    expect(_key('backup-now'), findsNothing);
    expect(find.text('No backups in your account yet.'), findsOneWidget);
    expect(server.rows, isEmpty);

    // The switch is the first thing on the page, the list under it.
    final Rect toggle = tester.getRect(_key('backup-switch'));
    expect(toggle.top, lessThan(120));
    expect(
      tester.getRect(find.text('Backups in your account')).top,
      greaterThan(toggle.bottom),
    );
  });

  testWidgets('turning it on backs up and shows how it stands', (
    WidgetTester tester,
  ) async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _open(tester, server, platform);

    await tester.tap(_key('backup-switch'));
    await _work(tester);
    await _work(tester);

    expect(app.read(backupProvider).upToDate, isTrue);
    expect(tester.widget<SwitchListTile>(_key('backup-switch')).value, isTrue);
    expect(find.text('Up to date'), findsOneWidget);
    expect(find.textContaining('3 texts in 1 conversation'), findsNWidgets(2));
    expect(find.text('Test Phone · This phone'), findsOneWidget);
    expect(find.textContaining('Last backed up'), findsOneWidget);
    expect(platform.backupChoice, startsWith('user-1|'));

    // Top to bottom: the switch, how it stands, the button, the list.
    final Rect status = tester.getRect(_key('backup-status'));
    final Rect now = tester.getRect(_key('backup-now'));
    final Rect set = tester.getRect(
      _key('backup-set-${app.read(backupProvider).setId}'),
    );
    expect(
      status.top,
      greaterThanOrEqualTo(tester.getRect(_key('backup-switch')).bottom),
    );
    expect(now.top, greaterThanOrEqualTo(status.bottom));
    expect(set.top, greaterThan(now.bottom));
    // The button fits the page, with room at both sides.
    expect(now.left, greaterThanOrEqualTo(16));
    expect(now.right, lessThanOrEqualTo(800 - 16));

    // Off again: the backup stays listed.
    await tester.tap(_key('backup-switch'));
    await _work(tester);
    expect(tester.widget<SwitchListTile>(_key('backup-switch')).value, isFalse);
    expect(_key('backup-status'), findsNothing);
    expect(find.text('Test Phone · This phone'), findsOneWidget);
    expect(platform.backupChoice, '');
  });

  testWidgets("another phone's backup can be brought back here", (
    WidgetTester tester,
  ) async {
    final FakeSyncBackend server = FakeSyncBackend();
    await _otherPhoneBackedUp(tester, server);
    final FakeSmsPlatform platform = FakeSmsPlatform();
    final ProviderContainer app = await _open(
      tester,
      server,
      platform,
      device: 'phone-new',
    );
    await _work(tester);

    expect(find.text('Old Phone'), findsOneWidget);
    expect(find.textContaining('3 texts in 1 conversation'), findsOneWidget);

    await tester.tap(find.text('Old Phone'));
    await tester.pumpAndSettle();
    expect(find.text('Bring these texts back to this phone'), findsOneWidget);
    // The way back is above the way to delete.
    expect(
      tester.getRect(_key('restore-backup')).bottom,
      lessThanOrEqualTo(tester.getRect(_key('delete-backup')).top),
    );
    await tester.tap(_key('restore-backup'));
    await tester.pump();
    await _work(tester);
    await _work(tester);

    expect(platform.texts.values.single.length, 3);
    expect(find.text('3 texts brought back.'), findsOneWidget);
    expect(app.read(backupProvider).restoring, isFalse);
    expect(_key('restore-progress'), findsNothing);
    // Nothing of this phone's own went anywhere: its backup is still off.
    expect(app.read(backupProvider).on, isFalse);
  });

  testWidgets('bringing texts back asks for the default app first', (
    WidgetTester tester,
  ) async {
    final FakeSyncBackend server = FakeSyncBackend();
    await _otherPhoneBackedUp(tester, server);
    final FakeSmsPlatform platform = FakeSmsPlatform(isDefault: false);
    await _open(tester, server, platform, device: 'phone-new');
    await _work(tester);

    await tester.tap(find.text('Old Phone'));
    await tester.pumpAndSettle();
    await tester.tap(_key('restore-backup'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Only the default Messages app'),
      findsOneWidget,
    );
    expect(platform.restores, isEmpty);
    await tester.tap(find.text('Set as default'));
    await tester.pump();
    expect(platform.defaultRequests, 1);
  });

  testWidgets('a backup is deleted only after asking', (
    WidgetTester tester,
  ) async {
    final FakeSyncBackend server = FakeSyncBackend();
    await _otherPhoneBackedUp(tester, server);
    final ProviderContainer app = await _open(
      tester,
      server,
      FakeSmsPlatform(),
      device: 'phone-new',
    );
    await _work(tester);

    await tester.tap(find.text('Old Phone'));
    await tester.pumpAndSettle();
    await tester.tap(_key('delete-backup'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this backup?'), findsOneWidget);
    expect(find.textContaining('stay where they are'), findsOneWidget);

    // Cancel: still there.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(app.read(backupProvider).sets.length, 1);

    await tester.tap(find.text('Old Phone'));
    await tester.pumpAndSettle();
    await tester.tap(_key('delete-backup'));
    await tester.pumpAndSettle();
    await tester.tap(_key('delete-backup-sure'));
    await tester.pump();
    await _work(tester);
    await _work(tester);

    expect(app.read(backupProvider).sets, isEmpty);
    expect(find.text('Old Phone'), findsNothing);
    expect(find.text('Backup deleted.'), findsOneWidget);
    expect(find.text('No backups in your account yet.'), findsOneWidget);
  });

  testWidgets('Settings says whether it is on, and leads to the page', (
    WidgetTester tester,
  ) async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _open(
      tester,
      server,
      platform,
      home: const Scaffold(body: BackupTile()),
    );

    expect(find.text('Backup'), findsOneWidget);
    expect(find.textContaining('only on this phone'), findsOneWidget);

    await tester.tap(_key('backup-row'));
    await tester.pump();
    await _work(tester);
    await _work(tester);
    expect(_key('backup-switch'), findsOneWidget);
    await tester.tap(_key('backup-switch'));
    await _work(tester);
    await _work(tester);
    expect(app.read(backupProvider).upToDate, isTrue);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('kept in your account'), findsOneWidget);
  });

  testWidgets('says why the backup is behind', (WidgetTester tester) async {
    final FakeSyncBackend server = FakeSyncBackend()..offline = true;
    final ProviderContainer app = await _open(
      tester,
      server,
      _phoneWithTexts(),
    );

    await tester.tap(_key('backup-switch'));
    await _work(tester);
    await _work(tester);

    expect(app.read(backupProvider).problem, BackupProblem.offline);
    expect(find.textContaining("Couldn't reach your account"), findsOneWidget);
    expect(find.text('Up to date'), findsNothing);

    // Back in reach: the button brings it up to date.
    server.offline = false;
    await tester.tap(_key('backup-now'));
    await _work(tester);
    await _work(tester);
    expect(find.text('Up to date'), findsOneWidget);
  });

  testWidgets('in Hebrew, right to left', (WidgetTester tester) async {
    final FakeSyncBackend server = FakeSyncBackend();
    final ProviderContainer app = await _open(
      tester,
      server,
      _phoneWithTexts(),
      locale: const Locale('he'),
    );
    await tester.tap(_key('backup-switch'));
    await _work(tester);
    await _work(tester);

    expect(app.read(backupProvider).upToDate, isTrue);
    expect(find.text('גיבוי'), findsOneWidget);
    expect(find.text('גיבוי הודעות לחשבון שלי'), findsOneWidget);
    expect(find.text('מעודכן'), findsOneWidget);
    expect(find.text('Test Phone · הטלפון הזה'), findsOneWidget);
    expect(find.textContaining('3 הודעות ב-שיחה אחת'), findsNWidgets(2));
    // The switch itself sits at the left, its words to the right of it.
    final Rect toggle = tester.getRect(
      find.descendant(of: _key('backup-switch'), matching: find.byType(Switch)),
    );
    final Rect words = tester.getRect(find.text('גיבוי הודעות לחשבון שלי'));
    expect(toggle.right, lessThan(words.left));
    expect(words.right, lessThan(800 - 40));
  });
}
