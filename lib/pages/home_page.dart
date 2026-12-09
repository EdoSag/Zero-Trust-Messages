import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/chat/chat_invite_links.dart';
import 'package:zerotrust_messages/chat/chat_invite_pages.dart';
import 'package:zerotrust_messages/chat/chat_pages.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/marked_pages.dart';
import 'package:zerotrust_messages/pages/new_message_page.dart';
import 'package:zerotrust_messages/pages/private_pages.dart';
import 'package:zerotrust_messages/pages/scheduled_pages.dart';
import 'package:zerotrust_messages/pages/settings_page.dart';
import 'package:zerotrust_messages/pages/spam_pages.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/kinds.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';
import 'package:zerotrust_messages/util/when.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';
import 'package:zerotrust_messages/widgets/found_text_tile.dart';

/// Who a conversation is with, as its row and its page show it.
String conversationTitle(AppL10n l, NameBook names, List<String> addresses) {
  if (addresses.isEmpty) return l.unknownSender;
  return <String>[
    for (final String a in addresses)
      names.nameOf(a) ?? (PhoneNumbers.isName(a) ? a : ltr(a)),
  ].join(', ');
}

/// Conversations matching [query] by name or number, and with
/// [newestText] by their newest text too.
List<Conversation> filterConversations(
  List<Conversation> all,
  NameBook names, {
  required String query,
  bool newestText = true,
}) {
  final String q = query.trim().toLowerCase();
  if (q.isEmpty) return all;
  final String digits = q.replaceAll(RegExp(r'[^0-9]'), '');
  return <Conversation>[
    for (final Conversation c in all)
      if ((newestText && c.snippet.toLowerCase().contains(q)) ||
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

/// Where a conversation is shown.
enum ConversationFolder {
  /// The main list.
  inbox,

  /// People who aren't in the contacts, when the user keeps them apart.
  unknown,

  /// The Archived page.
  archived,

  /// "Spam and blocked": blocked senders and what a rule caught.
  junk,
}

/// Whether a conversation is with someone the user knows: a name in the
/// contacts, or pinned by the user. With "unknown senders apart" on, the
/// others get a list of their own.
bool isKnown(Conversation c, NameBook names) =>
    c.pinned || c.addresses.any((String a) => names.nameOf(a) != null);

/// The conversations of one folder, pinned ones first; each group keeps
/// its order. [archived] picks the Archived page's when no [folder] is
/// given. [known] is set when unknown senders are kept apart: the main
/// list then holds only the ones it says yes to.
List<Conversation> listedConversations(
  List<Conversation> all, {
  bool archived = false,
  ConversationFolder? folder,
  bool Function(Conversation c)? known,
}) {
  final ConversationFolder f =
      folder ??
      (archived ? ConversationFolder.archived : ConversationFolder.inbox);
  bool here(Conversation c) => switch (f) {
    ConversationFolder.junk => c.junk,
    ConversationFolder.archived => !c.junk && c.archived,
    ConversationFolder.inbox =>
      !c.junk && !c.archived && (known == null || known(c)),
    ConversationFolder.unknown =>
      !c.junk && !c.archived && known != null && !known(c),
  };
  return <Conversation>[
    for (final Conversation c in all)
      if (here(c) && c.pinned) c,
    for (final Conversation c in all)
      if (here(c) && !c.pinned) c,
  ];
}

/// Who the conversation a text belongs to is with.
List<String> addressesOfThread(List<Conversation> all, SmsMessage m) {
  for (final Conversation c in all) {
    if (c.threadId == m.threadId) return c.addresses;
  }
  return <String>[if (m.address.trim().isNotEmpty) m.address.trim()];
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

  /// The list of unknown senders is on show, not the main one.
  bool _unknown = false;

  /// The kind picked in the tabs by kind; null shows all.
  TextKind? _kind;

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
    // A private-chat invite opened as a link, now or while locked.
    ChatInviteLinks.pending.addListener(_inviteArrived);
    _inviteArrived();
  }

  void _inviteArrived() {
    if (ChatInviteLinks.pending.value == null) return;
    Future<void>.microtask(() {
      if (!mounted) return;
      final String? link = ChatInviteLinks.claim();
      if (link == null) return;
      if (ref.read(ztLocalVaultOpenProvider)) {
        // Private chat goes through the account.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ZtL10n.of(context).errNeedsAccount)),
        );
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ChatUseInvitePage(initialLink: link),
        ),
      );
    });
  }

  @override
  void dispose() {
    ChatInviteLinks.pending.removeListener(_inviteArrived);
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool searching = _query.isNotEmpty;
    final bool apart = ref.watch(
      spamSettingsProvider.select((SpamSettings s) => s.unknownApart),
    );
    final bool sorted = ref.watch(
      spamSettingsProvider.select((SpamSettings s) => s.categories),
    );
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
          PopupMenuButton<String>(
            key: const ValueKey<String>('home-menu'),
            tooltip: context.l10n.more,
            onSelected: (String picked) => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => switch (picked) {
                  'archived' => const ArchivedPage(),
                  'spam' => const SpamPage(),
                  'starred' => const StarredPage(),
                  'scheduled' => const ScheduledPage(),
                  'private' => const PrivatePage(),
                  _ => const MessagesSettingsPage(),
                },
              ),
            ),
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'archived',
                child: Text(context.l10n.archived),
              ),
              PopupMenuItem<String>(
                value: 'starred',
                child: Text(context.l10n.starred),
              ),
              PopupMenuItem<String>(
                value: 'scheduled',
                child: Text(context.l10n.scheduled),
              ),
              PopupMenuItem<String>(
                value: 'private',
                child: Text(context.l10n.private),
              ),
              PopupMenuItem<String>(
                value: 'spam',
                child: Text(context.l10n.spamAndBlocked),
              ),
              PopupMenuItem<String>(
                value: 'settings',
                child: Text(context.l10n.settings),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          const DefaultAppBanner(),
          if (!searching) const PrivateChatsRow(),
          if (apart && !searching)
            _FolderPicker(
              unknown: _unknown,
              onPicked: (bool unknown) => setState(() => _unknown = unknown),
            ),
          if (sorted && !searching)
            _KindPicker(
              kind: _kind,
              onPicked: (TextKind? kind) => setState(() => _kind = kind),
            ),
          Expanded(
            child: ConversationList(
              query: _query,
              kind: sorted ? _kind : null,
              folder: apart && _unknown
                  ? ConversationFolder.unknown
                  : ConversationFolder.inbox,
            ),
          ),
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

/// With unknown senders kept apart: the main list, or theirs, with how
/// many of their conversations have something unread.
class _FolderPicker extends ConsumerWidget {
  const _FolderPicker({required this.unknown, required this.onPicked});

  final bool unknown;
  final ValueChanged<bool> onPicked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NameBook names = ref.watch(nameBookProvider);
    final int unread = listedConversations(
      ref.watch(conversationsProvider).value ?? const <Conversation>[],
      folder: ConversationFolder.unknown,
      known: (Conversation c) => isKnown(c, names),
    ).where((Conversation c) => c.unread > 0).length;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 0),
      child: Row(
        children: <Widget>[
          ChoiceChip(
            key: const ValueKey<String>('folder-inbox'),
            label: Text(context.l10n.messages),
            selected: !unknown,
            onSelected: (_) => onPicked(false),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            key: const ValueKey<String>('folder-unknown'),
            label: Text(
              unread > 0
                  ? context.l10n.unknownSendersCount(unread)
                  : context.l10n.unknownSenders,
            ),
            selected: unknown,
            onSelected: (_) => onPicked(true),
          ),
        ],
      ),
    );
  }
}

/// The tabs by kind above the list: all, and one for each [TextKind].
/// They scroll sideways on a narrow phone.
class _KindPicker extends StatelessWidget {
  const _KindPicker({required this.kind, required this.onPicked});

  final TextKind? kind;
  final ValueChanged<TextKind?> onPicked;

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    Widget chip(TextKind? k, String label) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        key: ValueKey<String>('kind-${k?.name ?? 'all'}'),
        label: Text(label),
        selected: kind == k,
        onSelected: (_) => onPicked(k),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 0),
      child: Row(
        children: <Widget>[
          chip(null, l.kindAll),
          chip(TextKind.personal, l.kindPersonal),
          chip(TextKind.transactions, l.kindTransactions),
          chip(TextKind.codes, l.kindCodes),
          chip(TextKind.offers, l.kindOffers),
        ],
      ),
    );
  }
}

class ConversationList extends ConsumerWidget {
  const ConversationList({
    super.key,
    this.query = '',
    this.archived = false,
    this.folder,
    this.kind,
  });

  /// Only conversations of this kind are listed; null lists all.
  final TextKind? kind;

  /// What is searched for. With it, every conversation is looked
  /// through, whatever its folder, and so are the words of every text.
  final String query;

  /// The Archived page's list instead of the main one.
  final bool archived;

  /// The folder to show; the main list or, with [archived], the
  /// Archived page's when not given.
  final ConversationFolder? folder;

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
          ? EmptyNote(
              icon: Icons.error_outline,
              text: context.l10n.couldntReadMessages,
            )
          : const Center(child: CircularProgressIndicator());
    }
    final NameBook names = ref.watch(nameBookProvider);
    if (query.isNotEmpty) return _found(context, ref, platform, all, names);
    final ConversationFolder f =
        folder ??
        (archived ? ConversationFolder.archived : ConversationFolder.inbox);
    final bool apart = ref.watch(
      spamSettingsProvider.select((SpamSettings s) => s.unknownApart),
    );
    final List<Conversation> inFolder = listedConversations(
      all,
      folder: f,
      known: apart ? (Conversation c) => isKnown(c, names) : null,
    );
    final List<Conversation> shown = kind == null
        ? inFolder
        : <Conversation>[
            for (final Conversation c in inFolder)
              if (Kinds.of(
                    c,
                    known: c.addresses.any(
                      (String a) => names.nameOf(a) != null,
                    ),
                  ) ==
                  kind)
                c,
          ];
    if (shown.isEmpty && inFolder.isNotEmpty) {
      return EmptyNote(
        icon: Icons.label_outline,
        text: context.l10n.nothingOfKind,
      );
    }
    if (shown.isEmpty) {
      return switch (f) {
        ConversationFolder.archived => EmptyNote(
          icon: Icons.archive_outlined,
          text: context.l10n.noArchived,
        ),
        ConversationFolder.junk => EmptyNote(
          icon: Icons.block,
          text: context.l10n.noSpam,
        ),
        ConversationFolder.unknown => EmptyNote(
          icon: Icons.person_search_outlined,
          text: context.l10n.noUnknownSenders,
        ),
        ConversationFolder.inbox => EmptyNote(
          icon: Icons.forum_outlined,
          text: context.l10n.noMessagesYet,
        ),
      };
    }
    final DateTime now = DateTime.now();
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: shown.length,
      itemBuilder: (BuildContext context, int i) =>
          _tile(context, ref, platform, shown[i], names, now),
    );
  }

  Widget _tile(
    BuildContext context,
    WidgetRef ref,
    SmsPlatform platform,
    Conversation c,
    NameBook names,
    DateTime now,
  ) => ConversationTile(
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

  /// What a search found: conversations by who they are with, then every
  /// text that has the words in it.
  Widget _found(
    BuildContext context,
    WidgetRef ref,
    SmsPlatform platform,
    List<Conversation> all,
    NameBook names,
  ) {
    final bool inTexts = query.trim().length >= minTextSearchLength;
    final AsyncValue<List<SmsMessage>> search = inTexts
        ? ref.watch(textSearchProvider(query))
        : const AsyncData<List<SmsMessage>>(<SmsMessage>[]);
    // With one letter, only the newest text of each conversation is
    // looked at; from two letters on, every text is.
    final List<Conversation> people = filterConversations(
      all,
      names,
      query: query,
      newestText: !inTexts,
    );
    final List<SmsMessage> texts = search.value ?? const <SmsMessage>[];
    final bool looking = search.isLoading;
    if (people.isEmpty && texts.isEmpty && !looking) {
      return EmptyNote(
        icon: Icons.search_off,
        text: context.l10n.noMessagesMatch(query),
      );
    }
    final DateTime now = DateTime.now();
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: <Widget>[
        if (people.isNotEmpty && inTexts)
          _Header(text: context.l10n.conversations),
        for (final Conversation c in people)
          _tile(context, ref, platform, c, names, now),
        if (texts.isNotEmpty || looking) _Header(text: context.l10n.messages),
        if (looking && texts.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        for (final SmsMessage m in texts)
          FoundTextTile(
            key: ValueKey<String>('found-${m.id}'),
            message: m,
            title: conversationTitle(
              context.l10n,
              names,
              addressesOfThread(all, m),
            ),
            now: now,
            query: query,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ThreadPage(
                  threadId: m.threadId,
                  addresses: addressesOfThread(all, m),
                  around: m,
                ),
              ),
            ),
          ),
      ],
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
      // As tall as its rows need, and it scrolls on a small screen.
      isScrollControlled: true,
      builder: (BuildContext sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                title: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // A blocked or caught conversation is quiet and out of the
              // list already: pinning, archiving and muting say nothing.
              if (!c.junk) ...<Widget>[
                ListTile(
                  leading: Icon(
                    c.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                  ),
                  title: Text(c.pinned ? sheet.l10n.unpin : sheet.l10n.pin),
                  onTap: () => Navigator.of(sheet).pop('pin'),
                ),
                ListTile(
                  leading: Icon(
                    c.archived
                        ? Icons.unarchive_outlined
                        : Icons.archive_outlined,
                  ),
                  title: Text(
                    c.archived ? sheet.l10n.unarchive : sheet.l10n.archive,
                  ),
                  onTap: () => Navigator.of(sheet).pop('archive'),
                ),
                ListTile(
                  leading: Icon(
                    c.muted
                        ? Icons.notifications_outlined
                        : Icons.notifications_off_outlined,
                  ),
                  title: Text(c.muted ? sheet.l10n.unmute : sheet.l10n.mute),
                  onTap: () => Navigator.of(sheet).pop('mute'),
                ),
              ],
              if (c.spam)
                ListTile(
                  leading: const Icon(Icons.thumb_up_outlined),
                  title: Text(sheet.l10n.notSpam),
                  onTap: () => Navigator.of(sheet).pop('notSpam'),
                ),
              if (c.address.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.block),
                  title: Text(
                    c.blocked ? sheet.l10n.unblock : sheet.l10n.block,
                  ),
                  onTap: () => Navigator.of(sheet).pop('block'),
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
      ),
    );
    if (picked == null || !context.mounted) return;
    // Marks are the app's own, kept on this phone: no need to be the
    // default Messages app for them.
    if (picked == 'pin' || picked == 'archive' || picked == 'mute') {
      await setConversationMark(platform, c, picked);
      return;
    }
    if (picked == 'notSpam') {
      await markNotSpam(ref, c);
      return;
    }
    if (picked == 'block') {
      await setSenderBlocked(
        context,
        ref,
        address: c.address,
        title: title,
        on: !c.blocked,
        threadId: c.threadId,
      );
      return;
    }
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

/// Flips one mark of [c]: 'pin', 'archive' or 'mute'.
Future<void> setConversationMark(
  SmsPlatform platform,
  Conversation c,
  String mark,
) async {
  switch (mark) {
    case 'pin':
      await platform.setPinned(c.threadId, !c.pinned);
    case 'archive':
      await platform.setArchived(c.threadId, !c.archived);
    case 'mute':
      await platform.setMuted(c.threadId, !c.muted);
  }
  platform.changes.value++;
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
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (conversation.pinned)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: Icon(
                    Icons.push_pin,
                    key: ValueKey<String>('pinned-${conversation.threadId}'),
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                    semanticLabel: context.l10n.pinned,
                  ),
                ),
              if (conversation.muted)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: Icon(
                    Icons.notifications_off_outlined,
                    key: ValueKey<String>('muted-${conversation.threadId}'),
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                    semanticLabel: context.l10n.muted,
                  ),
                ),
              Text(
                rowLabel(context, conversation.date, now),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: unread
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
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

/// The name of a group of search results.
class _Header extends StatelessWidget {
  const _Header({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

/// Says a list has nothing in it.
class EmptyNote extends StatelessWidget {
  const EmptyNote({super.key, required this.icon, required this.text});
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
