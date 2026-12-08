import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/backup/text_backup.dart';
import 'package:zerotrust_messages/sms/sms.dart';

/// Why the backup isn't up to date.
enum BackupProblem {
  none,

  /// The account couldn't be reached.
  offline,

  /// The account's storage is full.
  storageFull,

  /// Something else went wrong; the next run tries again.
  failed,

  /// ZT Messages may not read texts on this phone.
  cantRead,

  /// This phone's backup was deleted from another device, so it was
  /// turned off here.
  deletedElsewhere,
}

class BackupState {
  const BackupState({
    this.on = false,
    this.busy = false,
    this.done = 0,
    this.total = 0,
    this.upToDate = false,
    this.problem = BackupProblem.none,
    this.sets = const <BackupSet>[],
    this.setId,
    this.loading = false,
    this.restoring = false,
  });

  /// The choice made on this phone, for the account signed in. Off by
  /// default.
  final bool on;

  /// A backup run is going.
  final bool busy;

  /// Conversations done and to do, of the run or the restore going on.
  final int done;
  final int total;

  /// The last run since the app was unlocked ended with everything in the
  /// account.
  final bool upToDate;
  final BackupProblem problem;

  /// Every backup in the account, this phone's first.
  final List<BackupSet> sets;

  /// This phone's own backup.
  final String? setId;

  /// The list of backups is being fetched.
  final bool loading;

  /// Texts are being put back.
  final bool restoring;

  BackupSet? get own {
    for (final BackupSet s in sets) {
      if (s.id == setId) return s;
    }
    return null;
  }

  BackupState copyWith({
    bool? on,
    bool? busy,
    int? done,
    int? total,
    bool? upToDate,
    BackupProblem? problem,
    List<BackupSet>? sets,
    String? Function()? setId,
    bool? loading,
    bool? restoring,
  }) => BackupState(
    on: on ?? this.on,
    busy: busy ?? this.busy,
    done: done ?? this.done,
    total: total ?? this.total,
    upToDate: upToDate ?? this.upToDate,
    problem: problem ?? this.problem,
    sets: sets ?? this.sets,
    setId: setId == null ? this.setId : setId(),
    loading: loading ?? this.loading,
    restoring: restoring ?? this.restoring,
  );
}

/// The backup choice as it is kept on the phone: the account it was made
/// for, then the backup's id once there is one. Tied to the account so
/// that signing in as someone else never sends this phone's texts to an
/// account that didn't ask for them.
class BackupSetting {
  const BackupSetting(this.userId, [this.setId]);

  static BackupSetting? parse(String value) {
    if (value.isEmpty) return null;
    final int bar = value.indexOf('|');
    if (bar < 0) return BackupSetting(value);
    final String setId = value.substring(bar + 1);
    return BackupSetting(value.substring(0, bar), setId.isEmpty ? null : setId);
  }

  final String userId;
  final String? setId;

  @override
  String toString() => setId == null ? userId : '$userId|$setId';
}

/// What the backup needs from the unlocked account. Null while locked.
typedef BackupVault = ({
  LocalItemStore store,
  ItemSyncEngine engine,
  String deviceId,
  String userId,
});

/// Whose vault is open: the account's id, or 'local' when Messages is
/// used without an account. Null while locked.
final backupAccountProvider = Provider<String?>(
  (ref) => ref.watch(ztVaultOwnerProvider),
);

/// The app's own encrypted items of the unlocked account. Read only when
/// the backup is on or its page is open, so an account that never uses
/// the backup never opens them.
final backupVaultProvider = FutureProvider<BackupVault?>((ref) async {
  final String? userId = ref.watch(backupAccountProvider);
  if (userId == null) return null;
  try {
    return (
      store: await ref.watch(ztLocalStoreProvider.future),
      engine: await ref.watch(ztSyncEngineProvider.future),
      deviceId: await ref.watch(ztDeviceIdProvider.future),
      userId: userId,
    );
  } on VaultIsLocked {
    return null;
  }
});

/// How long Android's message store has to stay quiet before a run:
/// several texts in a row are one run.
final backupQuietProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 8),
);

final backupProvider = NotifierProvider<BackupController, BackupState>(
  BackupController.new,
);

/// Keeps this phone's texts backed up to the account while the app is
/// open and unlocked, when the user turned that on. The account's key is
/// only there while unlocked, so nothing is backed up behind the lock.
class BackupController extends Notifier<BackupState> {
  TextBackup? _backup;
  bool _unlocked = false;
  bool _running = false;
  bool _again = false;
  Completer<void>? _ended;
  Timer? _soon;

  SmsPlatform get _platform => ref.read(smsPlatformProvider);

  @override
  BackupState build() {
    final SmsPlatform platform = ref.watch(smsPlatformProvider);
    platform.changes.addListener(_changed);
    ref.onDispose(() {
      platform.changes.removeListener(_changed);
      _soon?.cancel();
    });
    return const BackupState();
  }

  void _changed() {
    if (!state.on || !_unlocked) return;
    _soon?.cancel();
    _soon = Timer(ref.read(backupQuietProvider), () => backUp().ignore());
  }

  /// The account was unlocked: the backup, when on, catches up with what
  /// came in while the app was closed.
  Future<void> unlocked() async {
    _unlocked = true;
    _backup = null;
    final String? userId = ref.read(backupAccountProvider);
    final BackupSetting? setting = BackupSetting.parse(
      await _platform.backupSetting(),
    );
    final bool on =
        userId != null && setting != null && setting.userId == userId;
    state = BackupState(on: on, setId: on ? setting.setId : null);
    if (on) await backUp();
  }

  /// The account was locked: its key is gone, so everything stops.
  void locked() {
    _unlocked = false;
    _backup = null;
    _soon?.cancel();
    state = BackupState(on: state.on, setId: state.setId);
  }

  Future<BackupVault?> _vault() async {
    if (!_unlocked) return null;
    try {
      return await ref.read(backupVaultProvider.future);
    } on Object {
      return null;
    }
  }

  Future<TextBackup?> _open() async {
    final BackupVault? vault = await _vault();
    if (vault == null) return null;
    final TextBackup? open = _backup;
    if (open != null && identical(open.engine, vault.engine)) return open;
    return _backup = TextBackup(
      platform: _platform,
      store: vault.store,
      engine: vault.engine,
      deviceId: vault.deviceId,
    );
  }

  /// Sends what was saved and fetches what other devices did. False,
  /// with [BackupState.problem] set, when it didn't work.
  Future<bool> _sync(TextBackup backup) async {
    try {
      final SyncResult result = await backup.engine.sync();
      if (result.storageFull) {
        state = state.copyWith(problem: BackupProblem.storageFull);
        return false;
      }
      return true;
    } on Object {
      if (_unlocked) state = state.copyWith(problem: BackupProblem.offline);
      return false;
    }
  }

  Future<void> _keep(BackupSetting? setting) =>
      _platform.setBackupSetting(setting?.toString() ?? '');

  /// Turns the backup on for this phone and starts the first run.
  Future<void> turnOn() async {
    final BackupVault? vault = await _vault();
    if (vault == null) return;
    await _keep(BackupSetting(vault.userId, state.setId));
    state = state.copyWith(on: true, problem: BackupProblem.none);
    await backUp();
  }

  /// Stops backing up. What is in the account stays there until it is
  /// deleted from the list.
  Future<void> turnOff() async {
    _soon?.cancel();
    await _keep(null);
    state = state.copyWith(
      on: false,
      upToDate: false,
      problem: BackupProblem.none,
    );
  }

  /// Brings the backup up to date now. One run at a time: a change that
  /// comes in during a run is taken by another run right after it.
  Future<void> backUp() async {
    if (!state.on) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    final Completer<void> ended = _ended = Completer<void>();
    try {
      do {
        _again = false;
        await _run();
      } while (_again && state.on && _unlocked);
    } finally {
      _running = false;
      ended.complete();
    }
  }

  Future<void> _run() async {
    final TextBackup? backup = await _open();
    if (backup == null) return;
    final BackupVault? vault = await _vault();
    if (vault == null) return;
    if (!await _platform.canReadMessages()) {
      state = state.copyWith(problem: BackupProblem.cantRead, upToDate: false);
      return;
    }
    state = state.copyWith(
      busy: true,
      done: 0,
      total: 0,
      problem: BackupProblem.none,
    );
    try {
      if (!await _sync(backup)) return;
      String? setId = state.setId;
      if (setId == null) {
        // Turned off and on again, or the app's settings were cleared:
        // this phone goes on with the backup it already has.
        setId = (await backup.own())?.id ?? await backup.start();
        await _keep(BackupSetting(vault.userId, setId));
        final String kept = setId;
        state = state.copyWith(setId: () => kept);
      }
      final String name = await _platform.phoneName();
      final BackupOutcome outcome = await backup.run(
        setId: setId,
        name: name,
        saved: () async {
          if (!await _sync(backup)) throw const _Stopped();
        },
        progress: (int done, int total) {
          if (identical(_backup, backup)) {
            state = state.copyWith(done: done, total: total);
          }
        },
        stop: () => !state.on || !identical(_backup, backup),
      );
      if (!identical(_backup, backup)) return;
      if (outcome.gone) {
        await _keep(null);
        state = state.copyWith(
          on: false,
          setId: () => null,
          upToDate: false,
          problem: BackupProblem.deletedElsewhere,
          sets: await backup.sets(),
        );
        return;
      }
      if (outcome.changed) {
        // Sent, then looked at once more: another phone listing its
        // backup in the same moment may have taken this one's place in
        // the list (see TextBackup.ensureListed).
        for (int round = 0; round < 3; round++) {
          if (!await _sync(backup)) return;
          if (!await backup.ensureListed(outcome, name) && round > 0) break;
        }
      }
      state = state.copyWith(
        upToDate: outcome.finished,
        sets: await backup.sets(),
      );
    } on _Stopped {
      // _sync said why.
    } on Object {
      if (_unlocked && identical(_backup, backup)) {
        state = state.copyWith(problem: BackupProblem.failed);
      }
    } finally {
      state = state.copyWith(
        busy: false,
        upToDate: state.problem == BackupProblem.none && state.upToDate,
      );
    }
  }

  /// Fetches the list of backups in the account, for the backup page.
  Future<void> refresh() async {
    // The page is only there while unlocked, whether or not this was
    // told about it.
    if (!_unlocked) await unlocked();
    final TextBackup? backup = await _open();
    if (backup == null) return;
    state = state.copyWith(loading: true);
    try {
      // A run that is going fetches and sends by itself.
      if (!_running) {
        try {
          await backup.engine.sync();
        } on Object {
          // Offline: the list as this phone last saw it.
        }
      }
      if (identical(_backup, backup)) {
        state = state.copyWith(sets: await backup.sets());
      }
    } on Object {
      // Locked meanwhile.
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  /// Puts a backup's texts back on this phone. Returns how many were
  /// added, or null when it couldn't be done (see [BackupState.problem]).
  ///
  /// Throws [RestoreRefused] when ZT Messages isn't the default Messages
  /// app, and [BackupNotFound].
  Future<int?> restore(String setId) async {
    final TextBackup? backup = await _open();
    if (backup == null || state.restoring) return null;
    state = state.copyWith(restoring: true, done: 0, total: 0);
    try {
      try {
        await backup.engine.sync();
      } on Object {
        // Offline: whatever of the backup is on this phone already.
      }
      final int added = await backup.restore(
        setId,
        progress: (int done, int total) {
          state = state.copyWith(done: done, total: total);
        },
      );
      // The conversation list shows what came back.
      _platform.changes.value++;
      return added;
    } finally {
      state = state.copyWith(restoring: false);
    }
  }

  /// Deletes a backup from the account. This phone's own: the backup is
  /// turned off here first.
  Future<bool> delete(String setId) async {
    final TextBackup? backup = await _open();
    if (backup == null) return false;
    if (setId == state.setId) {
      await turnOff();
      // A run that is going stops at the next conversation; only then
      // are its items deleted, so none is written after them.
      if (_running) await _ended?.future;
      state = state.copyWith(setId: () => null);
    }
    try {
      await backup.delete(
        setId,
        saved: () async {
          try {
            await backup.engine.sync();
          } on Object {
            // Offline: all of it is deleted here first, and sent after.
          }
        },
      );
      final bool sent = await _sync(backup);
      state = state.copyWith(sets: await backup.sets());
      return sent;
    } on Object {
      state = state.copyWith(problem: BackupProblem.offline);
      return false;
    }
  }
}

class _Stopped implements Exception {
  const _Stopped();
}
