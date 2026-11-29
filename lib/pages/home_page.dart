import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/new_message_page.dart';
import 'package:zerotrust_messages/pages/settings_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';
import 'package:zerotrust_messages/util/when.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';

/// Who a conversation is with, as its row and its page show it.
String conversationTitle(AppL10n l, NameBook names, List<String> addresses) {
  if (addresses.isEmpty) return l.unknownSender;
  return <String>[
    for (final String a in addresses)
      names.nameOf(a) ?? (PhoneNumbers.isName(a) ? a : ltr(a)),
  ].join(', ');
}

/// Conversations matching [query] by name, number or their newest text.
List<Conversation> filterConversations(
  List<Conversation> all,
  NameBook names, {
  required String query,
}) {
  final String q = query.trim().toLowerCase();
  if (q.isEmpty) return all;
  final String digits = q.replaceAll(RegExp(r'[^0-9]'), '');
  return <Conversation>[
    for (final Conversation c in all)
      if (c.snippet.toLowerCase().contains(q) ||
          c.addresses.any(
            (String a) =>
                a.toLowerCase().contains(q) ||
                (names.nameOf(a)?.toLowerCase().contains(q) ?? false) ||
                (digits.length >= 3 &&
                    PhoneNumbers.normalize(a).contains(digits)),
          ))
        c,
  ];
}

/// The conversations, with search, the new message button and settings.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    // Numbers ZT Contacts doesn't know may have a name in the phone's own
    // contacts.
    ref.listenManual(conversationsProvider, (
      _,
      AsyncValue<List<Conversation>> next,
    ) {
      final List<Conversation>? list = next.value;
      if (list == null) return;
      final NameBook book = ref.read(nameBookProvider);
      ref.read(systemNamesProvider.notifier).ensure(<String>[
        for (final Conversation c in list)
          for (final String a in c.addresses)
            if (!book.inContacts(a)) a,
      ]);
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool searching = _query.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: SearchBar(
          controller: _search,
          hintText: context.l10n.searchMessages,
          leading: const Icon(Icons.search),
          elevation: const WidgetStatePropertyAll<double>(0),
          onChanged: (String v) => setState(() => _query = v.trim()),
          trailing: <Widget>[
            if (searching)
              IconButton(
                tooltip: context.l10n.clearSearch,
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  _search.clear();
                  _query = '';
                }),
              ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: context.l10n.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const MessagesSettingsPage(),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          const DefaultAppBanner(),
          Expanded(child: ConversationList(query: _query)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'new-message',
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const NewMessagePage())),
        icon: const Icon(Icons.chat_bubble_outline),
        label: Text(context.l10n.newMessage),
      ),
    );
  }
}

/// Asks to become the default Messages app, which receiving, sending and
/// deleting texts need. Once it is, warns when notifications are off.
class DefaultAppBanner extends ConsumerWidget {
  const DefaultAppBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SmsPlatform platform = ref.watch(smsPlatformProvider);
    if (!platform.isSupported) return const SizedBox.shrink();
    final bool isDefault = ref.watch(defaultSmsAppProvider).value ?? true;
    if (isDefault) {
      final bool ready = ref.watch(notificationsReadyProvider).value ?? true;
      if (ready) return const SizedBox.shrink();
      return MaterialBanner(
        leading: const Icon(Icons.notifications_off_outlined),
        content: Text(context.l10n.notificationsOff),
        actions: <Widget>[
          TextButton(
            onPressed: () async {
              // Asks for the notification permission first; if it was
              // refused before, opens the system setting instead.
              await platform.requestPermissions();
              if (!await platform.notificationsReady()) {
                await platform.openNotificationSettings();
              }
              ref.invalidate(notificationsReadyProvider);
            },
            child: Text(context.l10n.allow),
          ),
        ],
      );
    }
    // Before any text can be read, the welcome in the list asks instead.
    final bool canRead = ref.watch(canReadMessagesProvider).value ?? false;
    if (!canRead) return const SizedBox.shrink();
    return MaterialBanner(
      leading: const Icon(Icons.chat_bubble_outline),
      content: Text(context.l10n.makeDefault),
      actions: <Widget>[
        TextButton(
          onPressed: () => becomeDefault(ref),
          child: Text(context.l10n.setAsDefault),
        ),
      ],
    );
  }
}

/// Shows Android's "Set as default Messages app?" question, then asks for
/// what the role doesn't bring (notifications, the phone's contacts).
Future<void> becomeDefault(WidgetRef ref) async {
  final SmsPlatform platform = ref.read(smsPlatformProvider);
  final bool ok = await platform.requestDefaultSmsApp();
  if (ok) await platform.requestPermissions();
  ref.invalidate(defaultSmsAppProvider);
  platform.changes.value++;
}

class ConversationList extends ConsumerWidget {
  const ConversationList({super.key, this.query = ''});

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SmsPlatform platform = ref.watch(smsPlatformProvider);
    final bool? canRead = ref.watch(canReadMessagesProvider).value;
    if (canRead == false) return const _Welcome();

    final AsyncValue<List<Conversation>> loaded = ref.watch(
      conversationsProvider,
    );
    final List<Conversation>? all = loaded.value;
    if (all == null) {
      return loaded.hasError
          ? _Empty(
              icon: Icons.error_outline,
              text: context.l10n.couldntReadMessages,
            )
          : const Center(child: CircularProgressIndicator());
    }
    final NameBook names = ref.watch(nameBookProvider);
    final List<Conversation> shown = filterConversations(
      all,
      names,
      query: query,
    );
    if (shown.isEmpty) {
      return _Empty(
        icon: query.isEmpty ? Icons.forum_outlined : Icons.search_off,
        text: query.isEmpty
            ? context.l10n.noMessagesYet
            : context.l10n.noMessagesMatch(query),
      );
    }
    final DateTime now = DateTime.now();
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: shown.length,
      itemBuilder: (BuildContext context, int i) {
        final Conversation c = shown[i];
        return ConversationTile(
          key: ValueKey<int>(c.threadId),
          conversation: c,
          title: conversationTitle(context.l10n, names, c.addresses),
          now: now,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  ThreadPage(threadId: c.threadId, addresses: c.addresses),
            ),
          ),
          onLongPress: () => _actions(context, ref, platform, c, names),
        );
      },
    );
  }

  Future<void> _actions(
    BuildContext context,
    WidgetRef ref,
    SmsPlatform platform,
    Conversation c,
    NameBook names,
  ) async {
    final String title = conversationTitle(context.l10n, names, c.addresses);
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (c.unread > 0)
              ListTile(
                leading: const Icon(Icons.mark_chat_read_outlined),
                title: Text(sheet.l10n.markAsRead),
                onTap: () => Navigator.of(sheet).pop('read'),
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(sheet.l10n.deleteConversation),
              onTap: () => Navigator.of(sheet).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    if (!await platform.isDefaultSmsApp()) {
      if (context.mounted) showNeedsDefault(context, ref);
      return;
    }
    if (picked == 'read') {
      await platform.markThreadRead(c.threadId);
    } else if (context.mounted &&
        await confirmDeleteConversation(context, title)) {
      await platform.deleteThread(c.threadId);
    }
    platform.changes.value++;
  }
}

/// Android only lets the default Messages app change texts: says so, with
/// the button to become it.
void showNeedsDefault(BuildContext context, WidgetRef ref) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(context.l10n.needDefaultToChange),
        // A snackbar with an action stays until dismissed unless it has
        // its own duration.
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: context.l10n.setAsDefault,
          onPressed: () => becomeDefault(ref),
        ),
      ),
    );
}

Future<bool> confirmDeleteConversation(
  BuildContext context,
  String title,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (BuildContext d) => AlertDialog(
        title: Text(d.l10n.deleteConversationQuestion(title)),
        content: Text(d.l10n.deleteConversationBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: Text(d.l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(d).pop(true),
            child: Text(d.l10n.delete),
          ),
        ],
      ),
    ) ??
    false;

/// One conversation: who, the start of its newest text, when, and how
/// many texts are unread.
class ConversationTile extends StatelessWidget {
  const ConversationTile({
    super.key,
    required this.conversation,
    required this.title,
    required this.now,
    this.onTap,
    this.onLongPress,
  });

  final Conversation conversation;
  final String title;
  final DateTime now;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool unread = conversation.unread > 0;
    final String snippet = conversation.snippet.trim().isEmpty
        ? context.l10n.pictureOrGroupMessage
        : conversation.snippet.replaceAll(RegExp(r'\s+'), ' ').trim();
    return ListTile(
      leading: ContactAvatar(label: title),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: unread ? const TextStyle(fontWeight: FontWeight.w700) : null,
      ),
      subtitle: Text(
        snippet,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: unread
            ? TextStyle(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              )
            : null,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Text(
            rowLabel(context, conversation.date, now),
            style: theme.textTheme.labelSmall?.copyWith(
              color: unread
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (unread) ...<Widget>[
            const SizedBox(height: 4),
            Badge(
              label: Text('${conversation.unread}'),
              backgroundColor: theme.colorScheme.primary,
              textColor: theme.colorScheme.onPrimary,
              // Read aloud as "3 unread messages", not a bare number.
              child: Semantics(
                label: context.l10n.unreadCount(conversation.unread),
                child: const SizedBox.shrink(),
              ),
            ),
          ],
        ],
      ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// First run, before ZT Messages may read any text: what it does, and the
/// two ways in.
class _Welcome extends ConsumerWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.chat_bubble_outline,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                context.l10n.welcomeTitle,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(context.l10n.welcomeBody, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(
                context.l10n.makeDefaultNote,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              // The theme's filled buttons are as wide as they can be, so
              // each sits on its own line, never side by side in a Row.
              FilledButton(
                key: const ValueKey<String>('welcome-set-default'),
                onPressed: () => becomeDefault(ref),
                child: Text(context.l10n.setAsDefault),
              ),
              const SizedBox(height: 4),
              TextButton(
                key: const ValueKey<String>('welcome-read-only'),
                onPressed: () async {
                  final SmsPlatform platform = ref.read(smsPlatformProvider);
                  await platform.requestPermissions();
                  ref.invalidate(defaultSmsAppProvider);
                  platform.changes.value++;
                },
                child: Text(context.l10n.showMyMessagesOnly),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
