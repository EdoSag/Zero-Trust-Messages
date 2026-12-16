import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zt_suite_items/zt_suite_items.dart';
import 'package:zerotrust_messages/app/locked_names.dart';
import 'package:zerotrust_messages/backup/backup_controller.dart';
import 'package:zerotrust_messages/chat/chat_settings_page.dart';
import 'package:zerotrust_messages/web_link/web_link_settings_page.dart';
import 'package:zerotrust_messages/contacts/vault_contacts.dart';
import 'package:zerotrust_messages/pages/bubbles_tile.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/backup_page.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/quick_replies_page.dart';
import 'package:zerotrust_messages/pages/spam_pages.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

/// Asks for the phone's own number on a SIM that doesn't say it.
Future<void> _typeNumber(
  BuildContext context,
  WidgetRef ref,
  OwnNumber n,
) async {
  final String? typed = await showDialog<String>(
    context: context,
    builder: (_) => _OwnNumberDialog(number: n.number),
  );
  if (typed == null) return;
  final String number = typed.trim();
  // Emptied: forgotten. Anything else has to be a number.
  if (number.isNotEmpty && !PhoneNumbers.looksDialable(number)) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.notAPhoneNumber)));
    return;
  }
  await ref.read(smsPlatformProvider).setOwnNumber(n.sim, number);
  ref.invalidate(ownNumbersProvider);
}

class _OwnNumberDialog extends StatefulWidget {
  const _OwnNumberDialog({required this.number});

  /// The number typed before, or ''.
  final String number;

  @override
  State<_OwnNumberDialog> createState() => _OwnNumberDialogState();
}

class _OwnNumberDialogState extends State<_OwnNumberDialog> {
  late final TextEditingController _field = TextEditingController(
    text: widget.number,
  );

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.yourNumber),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(context.l10n.yourNumberWhy),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey<String>('own-number-field'),
            controller: _field,
            autofocus: true,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: context.l10n.yourNumber),
            onSubmitted: (String v) => Navigator.of(context).pop(v),
          ),
        ],
      ),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.cancel),
      ),
      TextButton(
        key: const ValueKey<String>('own-number-save'),
        onPressed: () => Navigator.of(context).pop(_field.text),
        child: Text(context.l10n.save),
      ),
    ],
  );
}

/// "Your number" in settings: one row per SIM. The number is read from
/// the SIM; for a SIM that doesn't say it, the user can type it.
class OwnNumberTiles extends ConsumerWidget {
  const OwnNumberTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<OwnNumber> own =
        ref.watch(ownNumbersProvider).value ?? const <OwnNumber>[];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final OwnNumber n in own)
          ListTile(
            key: ValueKey<String>('own-number-${n.sim}'),
            leading: const Icon(Icons.sim_card_outlined),
            title: Text(
              own.length > 1
                  ? context.l10n.yourNumberOnSim(
                      n.name.isNotEmpty
                          ? n.name
                          : context.l10n.simNumber(n.slot),
                    )
                  : context.l10n.yourNumber,
            ),
            subtitle: Text(
              !n.known
                  ? context.l10n.yourNumberMissing
                  : n.fromSim
                  ? context.l10n.yourNumberFromSim(ltr(n.number))
                  : context.l10n.yourNumberTyped(ltr(n.number)),
            ),
            isThreeLine: true,
            // What the SIM says isn't the user's to change here.
            onTap: n.fromSim ? null : () => _typeNumber(context, ref, n),
          ),
      ],
    );
  }
}

/// Shown while Android won't let scheduled messages go out on the minute:
/// opens its "Alarms & reminders" page for ZT Messages. Gone once that is
/// allowed.
class ExactSchedulingTile extends ConsumerStatefulWidget {
  const ExactSchedulingTile({super.key});

  @override
  ConsumerState<ExactSchedulingTile> createState() =>
      _ExactSchedulingTileState();
}

class _ExactSchedulingTileState extends ConsumerState<ExactSchedulingTile> {
  // Back from Android's settings: it may be allowed now.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(exactSchedulingProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(exactSchedulingProvider).value ?? true) {
      return const SizedBox.shrink();
    }
    return ListTile(
      key: const ValueKey<String>('exact-scheduling'),
      leading: const Icon(Icons.schedule_outlined),
      title: Text(context.l10n.exactSchedulingTitle),
      subtitle: Text(context.l10n.exactSchedulingBody),
      isThreeLine: true,
      onTap: () => ref.read(smsPlatformProvider).openExactAlarmSettings(),
    );
  }
}

/// "Backup" in settings: whether this phone's texts are kept in the
/// account, and the way to the page that turns it on.
class BackupTile extends ConsumerWidget {
  const BackupTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
    key: const ValueKey<String>('backup-row'),
    leading: const Icon(Icons.backup_outlined),
    title: Text(context.l10n.backup),
    subtitle: Text(
      ref.watch(backupProvider.select((BackupState s) => s.on))
          ? context.l10n.backupRowOn
          : context.l10n.backupRowOff,
    ),
    onTap: () => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const BackupPage())),
  );
}

/// Two choices about what the list holds: tabs by kind, and deleting
/// one-time codes a day after they arrive. Both are off by default.
class KindAndCodeTiles extends StatelessWidget {
  const KindAndCodeTiles({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[SortByKindTile(), DeleteCodesTile()],
  );
}

/// Tabs by kind in the conversation list. Off by default.
class SortByKindTile extends ConsumerWidget {
  const SortByKindTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SwitchListTile(
    key: const ValueKey<String>('sort-by-kind'),
    secondary: const Icon(Icons.label_outline),
    title: Text(context.l10n.sortByKind),
    subtitle: Text(context.l10n.sortByKindBody),
    isThreeLine: true,
    value: ref.watch(
      spamSettingsProvider.select((SpamSettings s) => s.categories),
    ),
    onChanged: (bool on) => ref
        .read(spamSettingsProvider.notifier)
        .set(ref.read(spamSettingsProvider).copyWith(categories: on)),
  );
}

/// Deleting one-time codes a day after they arrive. Off by default.
class DeleteCodesTile extends ConsumerWidget {
  const DeleteCodesTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SwitchListTile(
    key: const ValueKey<String>('delete-codes'),
    secondary: const Icon(Icons.auto_delete_outlined),
    title: Text(context.l10n.deleteCodes),
    subtitle: Text(context.l10n.deleteCodesBody),
    isThreeLine: true,
    value: ref.watch(
      spamSettingsProvider.select((SpamSettings s) => s.deleteCodes),
    ),
    onChanged: (bool on) => ref
        .read(spamSettingsProvider.notifier)
        .set(ref.read(spamSettingsProvider).copyWith(deleteCodes: on)),
  );
}

/// The shared Zero-Trust settings screen, with Messages' own settings in
/// groups of their own, and the text backup on its Backup page.
class MessagesSettingsPage extends ConsumerWidget {
  const MessagesSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ZtSettingsPage(
      showSyncStatus: false,
      onSignedOut: () =>
          Navigator.of(context).popUntil((Route<dynamic> r) => r.isFirst),
      privacyPolicyUrl: Uri.parse('https://zerotrust.bz/privacy/'),
      termsUrl: Uri.parse('https://zerotrust.bz/terms/'),
      supportUrl: Uri.parse('https://zerotrust.bz/support/'),
      groups: groups(context, ref),
      backupRows: <ZtSettingsRow>[
        ZtSettingsRow(
          title: context.l10n.backup,
          subtitle: ref.watch(backupProvider.select((BackupState s) => s.on))
              ? context.l10n.backupRowOn
              : context.l10n.backupRowOff,
          child: const BackupTile(),
        ),
      ],
    );
  }

  /// Messages' own settings, sorted into the groups the settings home
  /// lists.
  List<ZtSettingsGroup> groups(BuildContext context, WidgetRef ref) {
    final AppL10n l = context.l10n;
    final bool isDefault = ref.watch(defaultSmsAppProvider).value ?? false;
    final int contactCount = ref.watch(contactsProvider).value?.length ?? 0;

    void push(Widget page) => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));

    return <ZtSettingsGroup>[
      ZtSettingsGroup(
        id: 'texts',
        icon: Icons.chat_bubble_outline,
        title: l.settingsTexts,
        summary: isDefault ? l.summaryDefaultApp : l.summaryNotDefaultApp,
        rows: <ZtSettingsRow>[
          ZtSettingsRow.tile(
            ListTile(
              key: const ValueKey<String>('default-app-row'),
              leading: const Icon(Icons.chat_bubble_outline),
              title: Text(l.defaultMessagesApp),
              subtitle: Text(
                isDefault ? l.defaultMessagesAppOn : l.defaultMessagesAppOff,
              ),
              onTap: isDefault ? null : () => becomeDefault(ref),
            ),
          ),
          ZtSettingsRow.tile(
            SwitchListTile(
              key: const ValueKey<String>('delivery-reports'),
              secondary: const Icon(Icons.done_all),
              title: Text(l.deliveryReports),
              subtitle: Text(l.deliveryReportsBody),
              isThreeLine: true,
              value: ref.watch(deliveryReportsProvider),
              onChanged: (bool on) =>
                  ref.read(deliveryReportsProvider.notifier).set(on),
            ),
          ),
          ZtSettingsRow.tile(
            ListTile(
              key: const ValueKey<String>('quick-replies-row'),
              leading: const Icon(Icons.quickreply_outlined),
              title: Text(l.quickReplies),
              subtitle: Text(l.quickRepliesBody),
              onTap: () => push(const QuickRepliesPage()),
            ),
          ),
          ZtSettingsRow(title: l.yourNumber, child: const OwnNumberTiles()),
          // Shows itself only while scheduled messages may be late.
          const ZtSettingsRow.plain(ExactSchedulingTile()),
          ZtSettingsRow.tile(
            ListTile(
              leading: const Icon(Icons.contacts_outlined),
              title: Text(l.namesFromContacts),
              subtitle: Text(l.namesFromContactsBody(contactCount)),
              onTap: () async {
                final ZtSiblingMirror? mirror = ref
                    .read(contactsMirrorProvider)
                    .value;
                await mirror?.refresh();
              },
            ),
          ),
        ],
      ),
      ZtSettingsGroup(
        id: 'notifications',
        icon: Icons.notifications_outlined,
        title: l.notifications,
        rows: <ZtSettingsRow>[
          ZtSettingsRow.tile(
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: Text(l.notifications),
              subtitle: Text(l.notificationsBody),
              onTap: () =>
                  ref.read(smsPlatformProvider).openNotificationSettings(),
            ),
          ),
          ZtSettingsRow(
            title: l.bubbles,
            subtitle: l.bubblesBody,
            child: const BubblesTile(),
          ),
          ZtSettingsRow.tile(
            SwitchListTile(
              key: const ValueKey<String>('names-while-locked'),
              secondary: const Icon(Icons.badge_outlined),
              title: Text(l.namesWhileLocked),
              subtitle: Text(l.namesWhileLockedBody),
              isThreeLine: true,
              value: ref.watch(lockedNamesProvider),
              onChanged: (bool on) =>
                  ref.read(lockedNamesProvider.notifier).set(on),
            ),
          ),
        ],
      ),
      ZtSettingsGroup(
        id: 'spam',
        icon: Icons.shield_outlined,
        title: l.settingsSpam,
        rows: <ZtSettingsRow>[
          ZtSettingsRow.tile(
            ListTile(
              key: const ValueKey<String>('spam-row'),
              leading: const Icon(Icons.shield_outlined),
              title: Text(l.spamProtection),
              subtitle: Text(l.spamProtectionBody),
              onTap: () => push(const SpamSettingsPage()),
            ),
          ),
          ZtSettingsRow(
            title: l.sortByKind,
            subtitle: l.sortByKindBody,
            child: const SortByKindTile(),
          ),
          ZtSettingsRow(
            title: l.deleteCodes,
            subtitle: l.deleteCodesBody,
            child: const DeleteCodesTile(),
          ),
        ],
      ),
      ZtSettingsGroup(
        id: 'chat',
        icon: Icons.lock_outline,
        title: l.settingsChat,
        rows: <ZtSettingsRow>[
          ZtSettingsRow(title: l.privateChat, child: const ChatTile()),
          ZtSettingsRow(title: l.webLink, child: const WebLinkTile()),
        ],
      ),
    ];
  }
}
