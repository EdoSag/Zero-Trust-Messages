import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/when.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';

/// The ready-made times to send a message later.
enum SendWhen { in1Hour, tonight, tomorrowMorning }

/// The ready-made times that still lie ahead of [now]: in an hour,
/// tonight at 21:00 (until 20:00), tomorrow at 08:00.
Map<SendWhen, DateTime> sendTimeChoices(DateTime now) {
  final DateTime minute = DateTime(
    now.year,
    now.month,
    now.day,
    now.hour,
    now.minute,
  );
  return <SendWhen, DateTime>{
    SendWhen.in1Hour: minute.add(const Duration(hours: 1)),
    if (now.hour < 20)
      SendWhen.tonight: DateTime(now.year, now.month, now.day, 21),
    SendWhen.tomorrowMorning: DateTime(now.year, now.month, now.day + 1, 8),
  };
}

/// Asks when a message should go out: one of the ready-made times, or a
/// date and time of the user's own. Null when they back out, or pick a
/// time that has passed (said in a snackbar).
Future<DateTime?> pickSendTime(
  BuildContext context,
  WidgetRef ref, {
  DateTime? now,
}) async {
  final SmsPlatform platform = ref.read(smsPlatformProvider);
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final DateTime from = now ?? DateTime.now();
  bool exact = true;
  try {
    exact = await platform.canScheduleExactly();
  } on Object {
    // Unknown: nothing is said about being late.
  }
  if (!context.mounted) return null;
  final Map<SendWhen, DateTime> choices = sendTimeChoices(from);
  // A ready-made time, or the epoch for "pick date and time".
  final DateTime own = DateTime.fromMillisecondsSinceEpoch(0);
  final DateTime? picked = await showModalBottomSheet<DateTime>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext sheet) {
      final AppL10n l = sheet.l10n;
      final ThemeData theme = Theme.of(sheet);
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: 16,
                  end: 16,
                  bottom: 8,
                ),
                child: Text(
                  l.scheduleTitle,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              // Said every time until it's allowed, so a late message is
              // never a surprise.
              if (!exact)
                ListTile(
                  key: const ValueKey<String>('schedule-inexact'),
                  leading: const Icon(Icons.info_outline),
                  title: Text(l.scheduleMayBeLate),
                  subtitle: Text(l.scheduleMayBeLateBody),
                  onTap: () async {
                    await platform.openExactAlarmSettings();
                    ref.invalidate(exactSchedulingProvider);
                  },
                ),
              for (final MapEntry<SendWhen, DateTime> c in choices.entries)
                ListTile(
                  key: ValueKey<String>('send-${c.key.name}'),
                  leading: const Icon(Icons.schedule_outlined),
                  title: Text(switch (c.key) {
                    SendWhen.in1Hour => l.in1Hour,
                    SendWhen.tonight => l.tonight,
                    SendWhen.tomorrowMorning => l.tomorrowMorning,
                  }),
                  trailing: Text(
                    timeLabel(sheet, c.value),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onTap: () => Navigator.of(sheet).pop(c.value),
                ),
              ListTile(
                key: const ValueKey<String>('send-own-time'),
                leading: const Icon(Icons.edit_calendar_outlined),
                title: Text(l.pickDateAndTime),
                onTap: () => Navigator.of(sheet).pop(own),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: 16,
                  end: 16,
                  top: 8,
                  bottom: 16,
                ),
                child: Text(
                  l.scheduleNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (picked == null || !context.mounted) return null;
  if (picked != own) return picked;
  final DateTime today = DateTime(from.year, from.month, from.day);
  // What the pickers open on is an hour from now, which just before
  // midnight is tomorrow.
  final DateTime soon = from.add(const Duration(hours: 1));
  final DateTime? day = await showDatePicker(
    context: context,
    initialDate: DateTime(soon.year, soon.month, soon.day),
    firstDate: today,
    lastDate: today.add(const Duration(days: 366)),
  );
  if (day == null || !context.mounted) return null;
  final TimeOfDay? time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(soon),
  );
  if (time == null || !context.mounted) return null;
  final DateTime at = DateTime(
    day.year,
    day.month,
    day.day,
    time.hour,
    time.minute,
  );
  // Read again: picking took a while.
  if (!at.isAfter(now ?? DateTime.now())) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.scheduleInFuture)));
    return null;
  }
  return at;
}

/// What a tap on a scheduled message can do.
enum ScheduledAction { sendNow, changeTime, editText, delete }

/// Asks what to do with a scheduled message.
Future<ScheduledAction?> pickScheduledAction(BuildContext context) =>
    showModalBottomSheet<ScheduledAction>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              key: const ValueKey<String>('scheduled-send-now'),
              leading: const Icon(Icons.send_outlined),
              title: Text(sheet.l10n.sendNow),
              onTap: () => Navigator.of(sheet).pop(ScheduledAction.sendNow),
            ),
            ListTile(
              key: const ValueKey<String>('scheduled-change-time'),
              leading: const Icon(Icons.schedule_outlined),
              title: Text(sheet.l10n.changeTime),
              onTap: () => Navigator.of(sheet).pop(ScheduledAction.changeTime),
            ),
            ListTile(
              key: const ValueKey<String>('scheduled-edit-text'),
              leading: const Icon(Icons.edit_outlined),
              title: Text(sheet.l10n.editText),
              onTap: () => Navigator.of(sheet).pop(ScheduledAction.editText),
            ),
            ListTile(
              key: const ValueKey<String>('scheduled-delete'),
              leading: const Icon(Icons.delete_outline),
              title: Text(sheet.l10n.delete),
              onTap: () => Navigator.of(sheet).pop(ScheduledAction.delete),
            ),
          ],
        ),
      ),
    );

/// What a scheduled message says under its words: when it goes out, or
/// why it didn't.
String scheduledStatus(
  BuildContext context,
  ScheduledMessage m,
  DateTime now,
) => switch (m.state) {
  ScheduledState.waiting => context.l10n.scheduledFor(
    sendTimeLabel(context, m.at, now),
  ),
  ScheduledState.missed => context.l10n.scheduledMissed,
  ScheduledState.failed => context.l10n.scheduledFailed,
};

/// A message waiting to go out, in its conversation: on the side of the
/// texts written here, outlined instead of filled, with a clock and its
/// time. Tapping it opens what can be done with it.
class ScheduledBubble extends StatelessWidget {
  const ScheduledBubble({
    super.key,
    required this.message,
    required this.now,
    this.onTap,
  });

  final ScheduledMessage message;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool waiting = message.state == ScheduledState.waiting;
    final Color line = waiting ? scheme.primary : scheme.error;
    const Radius round = Radius.circular(18);
    const Radius tail = Radius.circular(4);
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Material(
                color: scheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: const BorderRadiusDirectional.only(
                    topStart: round,
                    topEnd: round,
                    bottomStart: round,
                    bottomEnd: tail,
                  ),
                  side: BorderSide(color: line),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey<String>('scheduled-${message.id}'),
                  onTap: onTap,
                  onLongPress: onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Text(
                      message.body,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 2, 6, 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      waiting ? Icons.schedule : Icons.error_outline,
                      size: 12,
                      color: waiting ? scheme.onSurfaceVariant : scheme.error,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        scheduledStatus(context, message, now),
                        key: ValueKey<String>('scheduled-status-${message.id}'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: waiting
                              ? scheme.onSurfaceVariant
                              : scheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every message waiting to go out, the one that goes first at the top.
/// Tapping one opens its conversation, where it can be changed.
class ScheduledPage extends ConsumerWidget {
  const ScheduledPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<ScheduledMessage>> loaded = ref.watch(
      scheduledProvider,
    );
    final List<ScheduledMessage>? waiting = loaded.value;
    final NameBook names = ref.watch(nameBookProvider);
    final ThemeData theme = Theme.of(context);
    final DateTime now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.scheduled)),
      body: waiting == null
          ? const Center(child: CircularProgressIndicator())
          : waiting.isEmpty
          ? EmptyNote(
              icon: Icons.schedule_outlined,
              text: context.l10n.noScheduled,
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: waiting.length,
              itemBuilder: (BuildContext context, int i) {
                final ScheduledMessage m = waiting[i];
                final String title = conversationTitle(
                  context.l10n,
                  names,
                  m.addresses,
                );
                final bool late = m.state != ScheduledState.waiting;
                return ListTile(
                  key: ValueKey<String>('scheduled-row-${m.id}'),
                  leading: ContactAvatar(label: title),
                  title: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        m.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        scheduledStatus(context, m, now),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: late
                              ? theme.colorScheme.error
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  isThreeLine: true,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ThreadPage(addresses: m.addresses),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
