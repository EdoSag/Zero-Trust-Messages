import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';

/// "Today", "Yesterday" or the date, in the app's language.
String dayLabel(DateTime date, DateTime now) {
  final DateTime d = DateTime(date.year, date.month, date.day);
  final DateTime today = DateTime(now.year, now.month, now.day);
  final int days = today.difference(d).inDays;
  if (days == 0) return currentL10n.today;
  if (days == 1) return currentL10n.yesterday;
  // "Nov 9" / "9 בנוב׳", in the app's language (Intl.defaultLocale).
  return date.year == now.year
      ? DateFormat.MMMd().format(date)
      : DateFormat.yMMMd().format(date);
}

/// The time of day as the phone shows times (12 or 24 hours).
String timeLabel(BuildContext context, DateTime date) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// When a conversation was last active, for its row: the time today, else
/// the day.
String rowLabel(BuildContext context, DateTime date, DateTime now) {
  final bool sameDay =
      date.year == now.year && date.month == now.month && date.day == now.day;
  return sameDay ? timeLabel(context, date) : dayLabel(date, now);
}
