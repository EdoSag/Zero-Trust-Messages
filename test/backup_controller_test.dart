import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/backup/backup_controller.dart';
import 'package:zerotrust_messages/backup/text_backup.dart';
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

/// The app on one phone, unlocked as [user].
Future<ProviderContainer> _app(
  FakeSyncBackend server,
  FakeSmsPlatform platform, {
  String device = 'phone-a',
  String? user = 'user-1',
}) async {
  final InMemoryItemStore store = InMemoryItemStore();
  final ItemSyncEngine engine = await ItemSyncEngine.fromVault(
    appId: 'messages',
    appKey: await KeyHierarchy.appKey(_dek, 'messages'),
    deviceId: device,
    store: store,
    backend: server,
  );
  final ProviderContainer container = ProviderContainer(
    overrides: [
      smsPlatformProvider.overrideWithValue(platform),
      backupAccountProvider.overrideWithValue(user),
      backupQuietProvider.overrideWithValue(Duration.zero),
      backupVaultProvider.overrideWith(
        (ref) async => user == null
            ? null
            : (store: store, engine: engine, deviceId: device, userId: user),
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(backupProvider.notifier).unlocked();
  return container;
}

/// Waits for a run started by a change to end.
Future<void> _settled(ProviderContainer app) async {
  for (int i = 0; i < 200; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (!app.read(backupProvider).busy && i > 2) return;
  }
  fail('the backup never finished');
}

void main() {
  test('the backup is off until it is turned on', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);

    expect(app.read(backupProvider).on, isFalse);
    // A text comes in: still nothing leaves the phone.
    platform.changes.value++;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await app.read(backupProvider.notifier).backUp();
    expect(server.rows, isEmpty);
    expect(platform.backupReads, isEmpty);
  });

  test(
    'turning it on backs up, and the choice is kept for the account',
    () async {
      final FakeSyncBackend server = FakeSyncBackend();
      final FakeSmsPlatform platform = _phoneWithTexts();
      final ProviderContainer app = await _app(server, platform);

      await app.read(backupProvider.notifier).turnOn();

      final BackupState s = app.read(backupProvider);
      expect(s.on, isTrue);
      expect(s.busy, isFalse);
      expect(s.upToDate, isTrue);
      expect(s.problem, BackupProblem.none);
      expect(s.own!.texts, 3);
      expect(s.own!.name, 'Test Phone');
      expect(platform.backupChoice, 'user-1|${s.setId}');
      expect(server.rows, isNotEmpty);

      // The app is opened again later: on, and up to date by itself.
      final ProviderContainer again = await _app(server, platform);
      expect(again.read(backupProvider).on, isTrue);
      expect(again.read(backupProvider).setId, s.setId);
      expect(again.read(backupProvider).upToDate, isTrue);
    },
  );

  test('a text that comes in is backed up by itself', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);
    await app.read(backupProvider.notifier).turnOn();

    platform.texts[1] = <SmsMessage>[text(4, 'Ada 4'), ...platform.texts[1]!];
    platform.changes.value++;
    await _settled(app);

    expect(app.read(backupProvider).own!.texts, 4);
    expect(app.read(backupProvider).upToDate, isTrue);
  });

  test("another account on the same phone doesn't get the texts", () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    await (await _app(server, platform)).read(backupProvider.notifier).turnOn();
    final int rows = server.rows.length;
    platform.backupReads.clear();

    final ProviderContainer other = await _app(
      server,
      platform,
      user: 'user-2',
    );
    platform.changes.value++;
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(other.read(backupProvider).on, isFalse);
    expect(platform.backupReads, isEmpty);
    expect(server.rows.length, rows);
    // The first account's choice is still there for when it comes back.
    expect(platform.backupChoice, startsWith('user-1|'));
  });

  test('turned off and on again, it goes on with the same backup', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);
    final BackupController backup = app.read(backupProvider.notifier);
    await backup.turnOn();
    final String first = app.read(backupProvider).setId!;

    await backup.turnOff();
    expect(platform.backupChoice, '');
    expect(app.read(backupProvider).on, isFalse);
    // The backup stays in the account.
    expect(app.read(backupProvider).sets.single.id, first);

    // Even with the phone's settings gone, as after clearing them.
    final ProviderContainer again = await _app(server, platform);
    await again.read(backupProvider.notifier).turnOn();
    expect(again.read(backupProvider).setId, first);
    expect(again.read(backupProvider).sets.length, 1);
  });

  test('says when the account can not be reached, and goes on later', () async {
    final FakeSyncBackend server = FakeSyncBackend()..offline = true;
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);
    final BackupController backup = app.read(backupProvider.notifier);

    await backup.turnOn();
    expect(app.read(backupProvider).on, isTrue);
    expect(app.read(backupProvider).problem, BackupProblem.offline);
    expect(app.read(backupProvider).upToDate, isFalse);
    expect(app.read(backupProvider).busy, isFalse);

    server.offline = false;
    await backup.backUp();
    expect(app.read(backupProvider).problem, BackupProblem.none);
    expect(app.read(backupProvider).upToDate, isTrue);
    expect(app.read(backupProvider).own!.texts, 3);
  });

  test('says when the account is full', () async {
    final FakeSyncBackend server = FakeSyncBackend()..full = true;
    final ProviderContainer app = await _app(server, _phoneWithTexts());

    await app.read(backupProvider.notifier).turnOn();

    expect(app.read(backupProvider).problem, BackupProblem.storageFull);
    expect(app.read(backupProvider).upToDate, isFalse);
    expect(server.rows, isEmpty);

    // Room was made: everything goes up.
    server.full = false;
    await app.read(backupProvider.notifier).backUp();
    expect(app.read(backupProvider).problem, BackupProblem.none);
    expect(app.read(backupProvider).upToDate, isTrue);
  });

  test("says when the phone won't let texts be read", () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts()..canRead = false;
    final ProviderContainer app = await _app(server, platform);

    await app.read(backupProvider.notifier).turnOn();

    expect(app.read(backupProvider).problem, BackupProblem.cantRead);
    expect(server.rows, isEmpty);
  });

  test('a new phone brings the texts back; its own backup follows', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform old = _phoneWithTexts();
    await (await _app(server, old)).read(backupProvider.notifier).turnOn();

    final FakeSmsPlatform fresh = FakeSmsPlatform()..phone = 'New Phone';
    final ProviderContainer app = await _app(server, fresh, device: 'phone-b');
    final BackupController backup = app.read(backupProvider.notifier);
    await backup.refresh();
    final BackupSet theirs = app.read(backupProvider).sets.single;
    expect(theirs.name, 'Test Phone');
    expect(app.read(backupProvider).own, isNull);

    final int changes = fresh.changes.value;
    expect(await backup.restore(theirs.id), 3);
    expect(fresh.texts.values.single.length, 3);
    expect(app.read(backupProvider).restoring, isFalse);
    // The conversation list is told.
    expect(fresh.changes.value, greaterThan(changes));

    // Backing up on the new phone makes a backup of its own.
    await backup.turnOn();
    final BackupState s = app.read(backupProvider);
    expect(s.sets.length, 2);
    expect(s.sets.first.name, 'New Phone');
    expect(s.own!.texts, 3);
  });

  test("texts can't be brought back unless it is the default app", () async {
    final FakeSyncBackend server = FakeSyncBackend();
    await (await _app(
      server,
      _phoneWithTexts(),
    )).read(backupProvider.notifier).turnOn();
    final ProviderContainer app = await _app(
      server,
      FakeSmsPlatform(isDefault: false),
      device: 'phone-b',
    );
    final BackupController backup = app.read(backupProvider.notifier);
    await backup.refresh();

    await expectLater(
      backup.restore(app.read(backupProvider).sets.single.id),
      throwsA(isA<RestoreRefused>()),
    );
    expect(app.read(backupProvider).restoring, isFalse);
  });

  test("deleting this phone's backup turns the backup off here", () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);
    final BackupController backup = app.read(backupProvider.notifier);
    await backup.turnOn();

    expect(await backup.delete(app.read(backupProvider).setId!), isTrue);

    final BackupState s = app.read(backupProvider);
    expect(s.on, isFalse);
    expect(s.setId, isNull);
    expect(s.sets, isEmpty);
    expect(platform.backupChoice, '');
    expect(server.rows.values.where((RemoteItem r) => !r.deleted).length, 1);
    // The texts on the phone stay.
    expect(platform.texts[1]!.length, 3);
  });

  test('a backup deleted from another device turns itself off', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);
    await app.read(backupProvider.notifier).turnOn();
    final String setId = app.read(backupProvider).setId!;

    final ProviderContainer other = await _app(
      server,
      FakeSmsPlatform(),
      device: 'phone-b',
    );
    await other.read(backupProvider.notifier).refresh();
    expect(await other.read(backupProvider.notifier).delete(setId), isTrue);

    await app.read(backupProvider.notifier).backUp();

    final BackupState s = app.read(backupProvider);
    expect(s.on, isFalse);
    expect(s.problem, BackupProblem.deletedElsewhere);
    expect(s.sets, isEmpty);
    expect(platform.backupChoice, '');
    // Nothing was written back.
    expect(server.rows.values.where((RemoteItem r) => !r.deleted).length, 1);
  });

  test('locking stops everything; unlocking picks it up again', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final ProviderContainer app = await _app(server, platform);
    final BackupController backup = app.read(backupProvider.notifier);
    await backup.turnOn();

    backup.locked();
    platform.texts[1] = <SmsMessage>[text(4, 'Ada 4'), ...platform.texts[1]!];
    platform.backupReads.clear();
    platform.changes.value++;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await backup.backUp();
    expect(platform.backupReads, isEmpty);
    expect(app.read(backupProvider).upToDate, isFalse);

    await backup.unlocked();
    expect(app.read(backupProvider).own!.texts, 4);
    expect(app.read(backupProvider).upToDate, isTrue);
  });
}
