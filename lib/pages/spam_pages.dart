import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

/// Puts a sender on the phone's list of blocked numbers ([on]) or takes
/// it off. The list is Android's own, shared with the Phone app, and
/// only the default Messages app may change it.
///
/// Blocking asks first, and offers to delete the conversation
/// ([threadId]) with it; [onDeleted] runs after that.
Future<void> setSenderBlocked(
  BuildContext context,
  WidgetRef ref, {
  required String address,
  required String title,
  required bool on,
  int? threadId,
  VoidCallback? onDeleted,
}) async {
  final SmsPlatform platform = ref.read(smsPlatformProvider);
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final AppL10n l = context.l10n;
  if (!await platform.canBlock()) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l.needDefaultToBlock),
          // A snackbar with an action stays until dismissed unless it
          // has its own duration.
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: l.setAsDefault,
            onPressed: () => becomeDefault(ref),
          ),
        ),
      );
    return;
  }
  bool delete = false;
  if (on) {
    if (!context.mounted) return;
    final ({bool delete})? answer = await showDialog<({bool delete})>(
      context: context,
      builder: (BuildContext d) =>
          _BlockDialog(title: title, canDelete: threadId != null),
    );
    if (answer == null) return;
    delete = answer.delete;
  }
  if (!await platform.setBlocked(address, on)) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l.couldntBlock)));
    return;
  }
  if (delete && threadId != null) await platform.deleteThread(threadId);
  platform.changes.value++;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(on ? l.blockedNow : l.unblockedNow)));
  if (delete) onDeleted?.call();
}

class _BlockDialog extends StatefulWidget {
  const _BlockDialog({required this.title, required this.canDelete});

  final String title;
  final bool canDelete;

  @override
  State<_BlockDialog> createState() => _BlockDialogState();
}

class _BlockDialogState extends State<_BlockDialog> {
  bool _delete = false;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.blockQuestion(widget.title)),
    contentPadding: const EdgeInsets.only(top: 16, bottom: 8),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(context.l10n.blockBody),
        ),
        if (widget.canDelete)
          CheckboxListTile(
            key: const ValueKey<String>('block-delete'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(context.l10n.blockDeleteToo),
            value: _delete,
            onChanged: (bool? v) => setState(() => _delete = v ?? false),
          ),
      ],
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.cancel),
      ),
      TextButton(
        key: const ValueKey<String>('block-yes'),
        onPressed: () => Navigator.of(context).pop((delete: _delete)),
        child: Text(context.l10n.block),
      ),
    ],
  );
}

/// The user says a conversation a rule caught is fine: it goes back to
/// the list, and no rule catches its sender again.
Future<void> markNotSpam(WidgetRef ref, Conversation c) async {
  final SmsPlatform platform = ref.read(smsPlatformProvider);
  await platform.setSpam(c.threadId, c.address, false);
  await ref.read(spamSettingsProvider.notifier).reload();
  platform.changes.value++;
}

/// Above the texts of a conversation that is blocked or was caught by a
/// rule: why it is quiet, and the way back.
class JunkBanner extends ConsumerWidget {
  const JunkBanner({
    super.key,
    required this.conversation,
    required this.title,
  });

  final Conversation conversation;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final bool blocked = conversation.blocked;
    return Material(
      key: const ValueKey<String>('junk-banner'),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
        child: Row(
          children: <Widget>[
            Icon(
              blocked ? Icons.block : Icons.report_gmailerrorred_outlined,
              size: 18,
              color: theme.colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  blocked
                      ? context.l10n.blockedBanner
                      : context.l10n.spamBanner,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
            TextButton(
              key: const ValueKey<String>('junk-undo'),
              onPressed: () => blocked
                  ? setSenderBlocked(
                      context,
                      ref,
                      address: conversation.address,
                      title: title,
                      on: false,
                    )
                  : markNotSpam(ref, conversation),
              child: Text(
                blocked ? context.l10n.unblock : context.l10n.notSpam,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Conversations kept out of the list: blocked senders, and the ones a
/// rule of the user's caught. Nothing here was deleted.
class SpamPage extends StatelessWidget {
  const SpamPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.l10n.spamAndBlocked),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('spam-settings'),
          tooltip: context.l10n.spamProtection,
          icon: const Icon(Icons.tune),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SpamSettingsPage()),
          ),
        ),
      ],
    ),
    body: const ConversationList(folder: ConversationFolder.junk),
  );
}

/// "Spam protection" in settings: unknown senders apart, the rules, the
/// senders they leave alone, and the way to the phone's blocked numbers.
class SpamSettingsPage extends ConsumerStatefulWidget {
  const SpamSettingsPage({super.key});

  @override
  ConsumerState<SpamSettingsPage> createState() => _SpamSettingsPageState();
}

class _SpamSettingsPageState extends ConsumerState<SpamSettingsPage> {
  final TextEditingController _word = TextEditingController();

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  void _set(SpamSettings settings) =>
      ref.read(spamSettingsProvider.notifier).set(settings);

  void _addWord(SpamSettings now) {
    final String word = _word.text.trim();
    if (word.isEmpty) return;
    _word.clear();
    if (now.keywords.any((String k) => k.toLowerCase() == word.toLowerCase())) {
      return;
    }
    _set(now.copyWith(keywords: <String>[...now.keywords, word]));
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final SpamSettings now = ref.watch(spamSettingsProvider);
    final NameBook names = ref.watch(nameBookProvider);
    final bool knowsHome = now.homeCode.isNotEmpty;
    Widget header(String text) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 20, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
    Widget note(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.spamProtection)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: <Widget>[
          SwitchListTile(
            key: const ValueKey<String>('unknown-apart'),
            secondary: const Icon(Icons.person_search_outlined),
            title: Text(l.unknownApart),
            subtitle: Text(l.unknownApartBody),
            isThreeLine: true,
            value: now.unknownApart,
            onChanged: (bool on) => _set(now.copyWith(unknownApart: on)),
          ),
          ListTile(
            key: const ValueKey<String>('blocked-numbers'),
            leading: const Icon(Icons.block),
            title: Text(l.blockedNumbers),
            subtitle: Text(l.blockedNumbersBody),
            onTap: () async {
              final ScaffoldMessengerState messenger = ScaffoldMessenger.of(
                context,
              );
              if (!await ref.read(smsPlatformProvider).openBlockedNumbers()) {
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text(l.needDefaultToBlock)));
              }
            },
          ),
          header(l.spamRules),
          note(l.spamRulesBody),
          SwitchListTile(
            key: const ValueKey<String>('rule-names'),
            title: Text(l.ruleNames),
            subtitle: Text(l.ruleNamesBody),
            isThreeLine: true,
            value: now.names,
            onChanged: (bool on) => _set(now.copyWith(names: on)),
          ),
          SwitchListTile(
            key: const ValueKey<String>('rule-short-codes'),
            title: Text(l.ruleShortCodes),
            subtitle: Text(l.ruleShortCodesBody),
            isThreeLine: true,
            value: now.shortCodes,
            onChanged: (bool on) => _set(now.copyWith(shortCodes: on)),
          ),
          SwitchListTile(
            key: const ValueKey<String>('rule-abroad'),
            title: Text(l.ruleAbroad),
            subtitle: Text(
              knowsHome
                  ? l.ruleAbroadBody(ltr('+${now.homeCode}'))
                  : l.ruleAbroadNeedsNumber,
            ),
            isThreeLine: true,
            value: now.abroad && knowsHome,
            onChanged: knowsHome
                ? (bool on) => _set(now.copyWith(abroad: on))
                : null,
          ),
          header(l.ruleWords),
          note(l.ruleWordsBody),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('rule-word'),
                    controller: _word,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(hintText: l.ruleWordHint),
                    onSubmitted: (_) => _addWord(now),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  key: const ValueKey<String>('rule-word-add'),
                  tooltip: l.add,
                  icon: const Icon(Icons.add),
                  onPressed: () => _addWord(now),
                ),
              ],
            ),
          ),
          if (now.keywords.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(
                spacing: 8,
                children: <Widget>[
                  for (final String word in now.keywords)
                    InputChip(
                      key: ValueKey<String>('rule-word-$word'),
                      label: Text(word),
                      onDeleted: () => _set(
                        now.copyWith(
                          keywords: <String>[
                            for (final String k in now.keywords)
                              if (k != word) k,
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (now.allowed.isNotEmpty) ...<Widget>[
            header(l.allowedSenders),
            note(l.allowedSendersBody),
            for (final String sender in now.allowed)
              ListTile(
                key: ValueKey<String>('allowed-$sender'),
                title: Text(
                  names.nameOf(sender) ??
                      (PhoneNumbers.isName(sender) ? sender : ltr(sender)),
                ),
                trailing: IconButton(
                  tooltip: l.remove,
                  icon: const Icon(Icons.close),
                  onPressed: () => _set(
                    now.copyWith(
                      allowed: <String>[
                        for (final String a in now.allowed)
                          if (a != sender) a,
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
