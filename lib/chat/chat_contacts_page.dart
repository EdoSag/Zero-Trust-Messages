import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';

import 'chat_history.dart';
import 'chat_pages.dart';
import 'chat_service.dart';

/// The people in ZT Contacts who can be written to in private chat
/// ("Find my ZT Contacts", off unless turned on).
class ChatContactsPage extends ConsumerStatefulWidget {
  const ChatContactsPage({super.key});

  @override
  ConsumerState<ChatContactsPage> createState() => _ChatContactsPageState();
}

class _ChatContactsPageState extends ConsumerState<ChatContactsPage> {
  bool _busy = false;

  ChatService get _service => ref.read(chatServiceProvider.notifier);

  Future<void> _turnOn(ChatSettings settings) async {
    setState(() => _busy = true);
    try {
      await _service.saveSettings(settings.copyWith(findContacts: true));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(Contact contact, String user) async {
    final ChatPeer? peer = await _service.meet(user, name: contact.name);
    if (peer == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatThreadPage(peer: peer.userId, name: peer.name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final ChatSettings? settings = ref.watch(chatSettingsProvider).value;
    final AsyncValue<({List<(Contact, String, String)> people, int left})?>
    found = ref.watch(chatContactMatchesProvider);
    final List<Widget> children;
    if (settings == null) {
      children = <Widget>[const Center(child: CircularProgressIndicator())];
    } else if (!settings.findContacts) {
      children = <Widget>[
        Text(l.chatContactsOff),
        const SizedBox(height: 12),
        Text(
          l.chatFindContactsBody,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey<String>('chat-contacts-turn-on'),
          onPressed: _busy ? null : () => _turnOn(settings),
          child: Text(l.chatContactsTurnOn),
        ),
      ];
    } else {
      final ({List<(Contact, String, String)> people, int left})? got =
          found.value;
      children = <Widget>[
        if (got == null)
          const Center(child: CircularProgressIndicator())
        else ...<Widget>[
          if (got.people.isEmpty)
            Text(
              l.chatContactsNone,
              key: const ValueKey<String>('chat-contacts-none'),
            ),
          for (final (Contact c, String number, String user) in got.people)
            ListTile(
              key: ValueKey<String>('chat-contact-$user'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_outline),
              title: Text(c.name),
              subtitle: Text(number, textDirection: TextDirection.ltr),
              onTap: () => _open(c, user),
            ),
          if (got.left > 0) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              l.chatContactsLeft(got.left),
              key: const ValueKey<String>('chat-contacts-left'),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ];
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.chatContactsTitle)),
      body: ZtReadableListView(
        padding: const EdgeInsets.all(16),
        children: children,
      ),
    );
  }
}
