import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/locked_names.dart';
import 'package:zerotrust_messages/contacts/vault_contacts.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';

/// The shared Zero-Trust settings screen, with Messages' own rows.
class MessagesSettingsPage extends ConsumerWidget {
  const MessagesSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isDefault = ref.watch(defaultSmsAppProvider).value ?? false;
    final int contactCount = ref.watch(contactsProvider).value?.length ?? 0;

    return ZtSettingsPage(
      showSyncStatus: false,
      onSignedOut: () =>
          Navigator.of(context).popUntil((Route<dynamic> r) => r.isFirst),
      privacyPolicyUrl: Uri.parse('https://zerotrust.bz/privacy/'),
      termsUrl: Uri.parse('https://zerotrust.bz/terms/'),
      supportUrl: Uri.parse('https://zerotrust.bz/support/'),
      onOpenUrl: (Uri url) =>
          launchUrl(url, mode: LaunchMode.externalApplication),
      appSection: <Widget>[
        ListTile(
          key: const ValueKey<String>('default-app-row'),
          leading: const Icon(Icons.chat_bubble_outline),
          title: Text(context.l10n.defaultMessagesApp),
          subtitle: Text(
            isDefault
                ? context.l10n.defaultMessagesAppOn
                : context.l10n.defaultMessagesAppOff,
          ),
          onTap: isDefault ? null : () => becomeDefault(ref),
        ),
        ListTile(
          leading: const Icon(Icons.notifications_outlined),
          title: Text(context.l10n.notifications),
          subtitle: Text(context.l10n.notificationsBody),
          onTap: () => ref.read(smsPlatformProvider).openNotificationSettings(),
        ),
        ListTile(
          leading: const Icon(Icons.contacts_outlined),
          title: Text(context.l10n.namesFromContacts),
          subtitle: Text(context.l10n.namesFromContactsBody(contactCount)),
          onTap: () async {
            final ContactsMirror? mirror = ref
                .read(contactsMirrorProvider)
                .value;
            await mirror?.refresh();
          },
        ),
        SwitchListTile(
          key: const ValueKey<String>('delivery-reports'),
          secondary: const Icon(Icons.done_all),
          title: Text(context.l10n.deliveryReports),
          subtitle: Text(context.l10n.deliveryReportsBody),
          isThreeLine: true,
          value: ref.watch(deliveryReportsProvider),
          onChanged: (bool on) =>
              ref.read(deliveryReportsProvider.notifier).set(on),
        ),
        SwitchListTile(
          key: const ValueKey<String>('names-while-locked'),
          secondary: const Icon(Icons.badge_outlined),
          title: Text(context.l10n.namesWhileLocked),
          subtitle: Text(context.l10n.namesWhileLockedBody),
          isThreeLine: true,
          value: ref.watch(lockedNamesProvider),
          onChanged: (bool on) =>
              ref.read(lockedNamesProvider.notifier).set(on),
        ),
      ],
    );
  }
}
