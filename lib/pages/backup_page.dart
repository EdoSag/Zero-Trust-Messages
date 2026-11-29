import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/backup/backup_controller.dart';
import 'package:zerotrust_messages/backup/text_backup.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/when.dart';

/// What the backup is doing, or why it isn't up to date, in one line.
String backupStatus(BuildContext context, BackupState s, DateTime now) {
  final AppL10n l = context.l10n;
  if (s.busy) {
    return s.total > 0
        ? l.backupRunningCount(s.done, s.total)
        : l.backupRunning;
  }
  switch (s.problem) {
    case BackupProblem.offline:
      return l.backupOffline;
    case BackupProblem.storageFull:
      return l.backupStorageFull;
    case BackupProblem.failed:
      return l.backupFailed;
    case BackupProblem.cantRead:
      return l.backupCantRead;
    case BackupProblem.deletedElsewhere:
      return l.backupDeletedElsewhere;
    case BackupProblem.none:
  }
  if (s.upToDate) return l.backupUpToDate;
  final DateTime? updated = s.own?.updated;
  return updated == null
      ? l.backupNotYet
      : l.backupLast(sendTimeLabel(context, updated.toLocal(), now));
}

enum _SetAction { restore, delete }

/// "Backup" in settings: the switch (off by default), how the backup is
/// doing, and every backup in the account with the way back from it.
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  @override
  void initState() {
    super.initState();
    // After the first frame: fetching the list changes what is shown.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(backupProvider.notifier).refresh().ignore();
    });
  }

  void _say(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          // A snackbar with an action stays until dismissed unless it
          // has its own duration.
          duration: Duration(seconds: action == null ? 4 : 8),
          action: action,
        ),
      );
  }

  void _needsDefault() => _say(
    context.l10n.restoreNeedsDefault,
    action: SnackBarAction(
      label: context.l10n.setAsDefault,
      onPressed: () => becomeDefault(ref),
    ),
  );

  Future<void> _restore(BackupSet set) async {
    if (!await ref.read(smsPlatformProvider).isDefaultSmsApp()) {
      if (mounted) _needsDefault();
      return;
    }
    try {
      final int? added = await ref
          .read(backupProvider.notifier)
          .restore(set.id);
      if (added != null && mounted) _say(context.l10n.restored(added));
    } on RestoreRefused {
      if (mounted) _needsDefault();
    } on Object {
      if (mounted) _say(context.l10n.restoreFailed);
    }
  }

  Future<void> _delete(BackupSet set, {required bool own}) async {
    final bool sure =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext d) => AlertDialog(
            title: Text(d.l10n.deleteBackupQuestion),
            content: Text(
              own ? d.l10n.deleteOwnBackupBody : d.l10n.deleteBackupBody,
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(d).pop(false),
                child: Text(d.l10n.cancel),
              ),
              TextButton(
                key: const ValueKey<String>('delete-backup-sure'),
                onPressed: () => Navigator.of(d).pop(true),
                child: Text(d.l10n.delete),
              ),
            ],
          ),
        ) ??
        false;
    if (!sure) return;
    final bool sent = await ref.read(backupProvider.notifier).delete(set.id);
    if (!mounted) return;
    _say(sent ? context.l10n.backupDeleted : context.l10n.backupDeletedLater);
  }

  Future<void> _actions(BackupSet set, {required bool own}) async {
    final _SetAction? picked = await showModalBottomSheet<_SetAction>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              key: const ValueKey<String>('restore-backup'),
              leading: const Icon(Icons.settings_backup_restore),
              title: Text(sheet.l10n.restoreBackup),
              subtitle: Text(sheet.l10n.restoreBackupBody),
              onTap: () => Navigator.of(sheet).pop(_SetAction.restore),
            ),
            ListTile(
              key: const ValueKey<String>('delete-backup'),
              leading: const Icon(Icons.delete_outline),
              title: Text(sheet.l10n.deleteBackup),
              onTap: () => Navigator.of(sheet).pop(_SetAction.delete),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case _SetAction.restore:
        await _restore(set);
      case _SetAction.delete:
        await _delete(set, own: own);
    }
  }

  @override
  Widget build(BuildContext context) {
    final BackupState s = ref.watch(backupProvider);
    final BackupController backup = ref.read(backupProvider.notifier);
    final ThemeData theme = Theme.of(context);
    final AppL10n l = context.l10n;
    final DateTime now = DateTime.now();
    final BackupSet? own = s.own;
    final bool trouble = !s.busy && s.problem != BackupProblem.none;

    return Scaffold(
      appBar: AppBar(title: Text(l.backup)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: <Widget>[
          SwitchListTile(
            key: const ValueKey<String>('backup-switch'),
            secondary: const Icon(Icons.backup_outlined),
            title: Text(l.backupSwitch),
            subtitle: Text(l.backupSwitchBody),
            value: s.on,
            onChanged: (bool on) => on ? backup.turnOn() : backup.turnOff(),
          ),
          if (s.on || trouble)
            ListTile(
              key: const ValueKey<String>('backup-status'),
              leading: s.busy
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : Icon(
                      trouble
                          ? Icons.error_outline
                          : s.upToDate
                          ? Icons.check_circle_outline
                          : Icons.schedule_outlined,
                      color: trouble ? theme.colorScheme.error : null,
                    ),
              title: Text(backupStatus(context, s, now)),
              subtitle: Text(
                <String>[
                  if (own != null) l.backupHolds(own.texts, own.conversations),
                  l.backupWhileOpen,
                ].join('\n'),
              ),
            ),
          if (s.on)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: OutlinedButton.icon(
                key: const ValueKey<String>('backup-now'),
                onPressed: s.busy ? null : () => backup.backUp(),
                icon: const Icon(Icons.sync),
                label: Text(l.backupNow),
              ),
            ),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              l.backupsInAccount,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          if (s.restoring)
            ListTile(
              key: const ValueKey<String>('restore-progress'),
              leading: const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              title: Text(
                s.total > 0 ? l.restoringCount(s.done, s.total) : l.restoring,
              ),
            ),
          if (s.sets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: s.loading
                  ? const Center(child: CircularProgressIndicator())
                  : Text(
                      l.noBackups,
                      key: const ValueKey<String>('no-backups'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
            ),
          for (final BackupSet set in s.sets)
            ListTile(
              key: ValueKey<String>('backup-set-${set.id}'),
              leading: const Icon(Icons.smartphone),
              title: Text(
                <String>[
                  if (set.name.isEmpty) l.backupUnnamed else set.name,
                  if (set.id == s.setId) l.thisPhone,
                ].join(' · '),
              ),
              subtitle: Text(
                <String>[
                  l.backupHolds(set.texts, set.conversations),
                  if (set.updated != null)
                    l.backupLast(
                      sendTimeLabel(context, set.updated!.toLocal(), now),
                    ),
                ].join('\n'),
              ),
              isThreeLine: set.updated != null,
              enabled: !s.restoring,
              onTap: () => _actions(set, own: set.id == s.setId),
            ),
        ],
      ),
    );
  }
}
