import 'package:flutter/material.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/excerpt.dart';
import 'package:zerotrust_messages/util/when.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';

/// One text outside its conversation (a search result, a starred text):
/// who the conversation is with, the text, and when.
class FoundTextTile extends StatelessWidget {
  const FoundTextTile({
    super.key,
    required this.message,
    required this.title,
    required this.now,
    this.query = '',
    this.onTap,
    this.trailing,
  });

  final SmsMessage message;

  /// Who the conversation is with.
  final String title;
  final DateTime now;

  /// The words searched for, shown in bold where the text has them.
  final String query;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // A picture message can come without words.
    final String words = <String>[
      if (message.subject.isNotEmpty) message.subject,
      if (message.body.isNotEmpty) message.body,
    ].join(' ');
    final Excerpt cut = Excerpt.around(
      words.isEmpty && message.mms ? context.l10n.pictureOrGroupMessage : words,
      query,
    );
    return ListTile(
      leading: ContactAvatar(label: title),
      title: Row(
        children: <Widget>[
          Expanded(
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 8),
          Text(
            rowLabel(context, message.date, now),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      subtitle: Text.rich(
        TextSpan(
          children: <InlineSpan>[
            if (message.mine) TextSpan(text: '${context.l10n.you}: '),
            TextSpan(text: cut.before),
            TextSpan(
              text: cut.match,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
            TextSpan(text: cut.after),
          ],
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: trailing,
      onTap: onTap,
    );
  }
}
