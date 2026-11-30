import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/thread_page.dart' show MessageComposer;
import 'package:zerotrust_messages/util/when.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';

import 'chat_history.dart';
import 'chat_invite.dart';
import 'chat_invite_pages.dart';
import 'chat_keys_controller.dart';
import 'chat_service.dart';

/// The private conversations, newest first. Empty (null) while chat
/// isn't running.
final FutureProvider<List<ChatConversation>?> chatConversationsProvider =
    FutureProvider<List<ChatConversation>?>((Ref ref) async {
      ref.watch(chatServiceProvider.select((ChatServiceState s) => s.version));
      final ChatHistory? history = ref
          .read(chatServiceProvider.notifier)
          .history;
      return history?.conversations();
    });

/// One private conversation, oldest message first.
final chatMessagesProvider = FutureProvider.autoDispose
    .family<List<ChatMessage>, String>((Ref ref, String peer) async {
      ref.watch(chatServiceProvider.select((ChatServiceState s) => s.version));
      final ChatHistory? history = ref
          .read(chatServiceProvider.notifier)
          .history;
      return await history?.messages(peer) ?? <ChatMessage>[];
    });

/// What the account keeps about one person: their name here, and whether
/// their key was checked.
final chatPeerProvider = FutureProvider.autoDispose.family<ChatPeer?, String>((
  Ref ref,
  String peer,
) async {
  ref.watch(chatServiceProvider.select((ChatServiceState s) => s.version));
  final ChatHistory? history = ref.read(chatServiceProvider.notifier).history;
  return history?.peer(peer);
});

/// What a person is called in private chat until they are linked to a
/// contact: the name they go by here, or "ZT user" and the start of
/// their account id.
String chatName(AppL10n l, String peer, String? name) =>
    name ?? '${l.ztUser} ${peer.length > 4 ? peer.substring(0, 4) : peer}';

/// Why a message wasn't sent, in words.
String chatProblemText(AppL10n l, String? problem) => switch (problem) {
  'noPrivateChat' => l.chatProblemNoPrivateChat,
  'identityChanged' => l.chatProblemIdentityChanged,
  'tooMany' => l.chatProblemTooMany,
  'notOn' => l.chatProblemNotOn,
  _ => l.chatProblemFailed,
};

/// The row on the conversation list that leads to the private chats,
/// shown while private chat runs.
class PrivateChatsRow extends ConsumerWidget {
  const PrivateChatsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(
      chatServiceProvider.select((ChatServiceState s) => s.running),
    )) {
      return const SizedBox.shrink();
    }
    final List<ChatConversation> all =
        ref.watch(chatConversationsProvider).value ?? <ChatConversation>[];
    final int unread = all.fold(
      0,
      (int n, ChatConversation c) => n + (c.unread > 0 ? 1 : 0),
    );
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ListTile(
      key: const ValueKey<String>('private-chats-row'),
      leading: CircleAvatar(
        backgroundColor: scheme.tertiaryContainer,
        foregroundColor: scheme.onTertiaryContainer,
        child: const Icon(Icons.lock_outline),
      ),
      title: Text(context.l10n.privateChats),
      trailing: unread == 0
          ? const Icon(Icons.chevron_right)
          : Badge(
              label: Text(context.l10n.privateChatsNew(unread)),
              backgroundColor: scheme.tertiary,
              textColor: scheme.onTertiary,
            ),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ChatListPage())),
    );
  }
}

/// The private conversations.
class ChatListPage extends ConsumerWidget {
  const ChatListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppL10n l = context.l10n;
    final bool running = ref.watch(
      chatServiceProvider.select((ChatServiceState s) => s.running),
    );
    final AsyncValue<List<ChatConversation>?> all = ref.watch(
      chatConversationsProvider,
    );
    final List<ChatConversation> list = all.value ?? <ChatConversation>[];
    return Scaffold(
      appBar: AppBar(title: Text(l.privateChats)),
      floatingActionButton: running
          ? FloatingActionButton.extended(
              key: const ValueKey<String>('chat-new'),
              onPressed: () => showNewChatSheet(context),
              icon: const Icon(Icons.add_comment_outlined),
              label: Text(l.chatNewChat),
            )
          : null,
      body: !running
          ? _Empty(title: l.privateChats, body: l.chatNotRunning)
          : list.isEmpty
          ? (all.isLoading
                ? const Center(child: CircularProgressIndicator())
                : _Empty(title: l.chatNoneYet, body: l.chatNoneYetBody))
          : ListView.builder(
              itemCount: list.length,
              itemBuilder: (BuildContext context, int i) =>
                  _ConversationTile(conversation: list[i]),
            ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.lock_outline,
              size: 48,
              color: theme.colorScheme.tertiary,
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({required this.conversation});

  final ChatConversation conversation;

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final ChatConversation c = conversation;
    final String name = chatName(l, c.peer, c.name);
    final ChatMessage m = c.newest;
    final String text = m.known ? m.body : l.chatNeedsNewer;
    final String preview = m.status == ChatStatus.failed
        ? l.notSent
        : m.mine
        ? l.chatYou(text)
        : text;
    final bool unread = c.unread > 0;
    return ListTile(
      key: ValueKey<String>('chat-${c.peer}'),
      leading: Badge(
        backgroundColor: theme.colorScheme.tertiary,
        alignment: AlignmentDirectional.bottomEnd,
        label: Icon(Icons.lock, size: 10, color: theme.colorScheme.onTertiary),
        child: ContactAvatar(label: name),
      ),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: unread ? const TextStyle(fontWeight: FontWeight.bold) : null,
      ),
      subtitle: Text(
        preview,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: m.status == ChatStatus.failed ? theme.colorScheme.error : null,
          fontWeight: unread ? FontWeight.w600 : null,
        ),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Text(
            rowLabel(context, m.order.toLocal(), DateTime.now()),
            style: theme.textTheme.labelSmall,
          ),
          if (unread) ...<Widget>[
            const SizedBox(height: 4),
            Badge(
              label: Text('${c.unread}'),
              backgroundColor: theme.colorScheme.tertiary,
              textColor: theme.colorScheme.onTertiary,
            ),
          ],
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ChatThreadPage(peer: c.peer, name: c.name),
        ),
      ),
    );
  }
}

/// One private conversation: its messages and a box to write.
class ChatThreadPage extends ConsumerStatefulWidget {
  const ChatThreadPage({super.key, required this.peer, this.name});

  final String peer;
  final String? name;

  @override
  ConsumerState<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends ConsumerState<ChatThreadPage> {
  final TextEditingController _text = TextEditingController();
  bool _sending = false;
  int _readCount = -1;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final String body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    final AppL10n l = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    _text.clear();
    final ChatSendOutcome outcome = await ref
        .read(chatServiceProvider.notifier)
        .send(widget.peer, body);
    if (!mounted) return;
    setState(() => _sending = false);
    switch (outcome) {
      case ChatSendOutcome.notRunning:
        _text.text = body;
        messenger.showSnackBar(SnackBar(content: Text(l.chatNotRunning)));
      case ChatSendOutcome.badText:
        _text.text = body;
        messenger.showSnackBar(SnackBar(content: Text(l.chatTooLong)));
      case ChatSendOutcome.sent:
      case ChatSendOutcome.failed:
        // A failure shows on the message itself.
        break;
    }
  }

  Future<void> _rename(String? current) async {
    final String? name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initial: current ?? ''),
    );
    if (name == null || !mounted) return;
    await ref.read(chatServiceProvider.notifier).rename(widget.peer, name);
  }

  /// What arrived was looked at: it no longer counts as unread.
  void _markRead(List<ChatMessage> messages) {
    final int theirs = messages.where((ChatMessage m) => !m.mine).length;
    if (theirs == _readCount) return;
    _readCount = theirs;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(chatServiceProvider.notifier).markRead(widget.peer);
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final bool running = ref.watch(
      chatServiceProvider.select((ChatServiceState s) => s.running),
    );
    final bool chatOn = ref.watch(
      chatKeysProvider.select((ChatKeysState s) => s.on),
    );
    final List<ChatMessage> messages =
        ref.watch(chatMessagesProvider(widget.peer)).value ?? <ChatMessage>[];
    if (running) _markRead(messages);
    final AsyncValue<ChatPeer?> about = ref.watch(
      chatPeerProvider(widget.peer),
    );
    final ChatPeer? peer = about.value;
    // Their record, once there is one (a name cleared there stays cleared).
    final String? called = peer != null ? peer.name : widget.name;
    final String name = chatName(l, widget.peer, called);
    final bool verified = peer?.verified ?? false;
    return Scaffold(
      appBar: AppBar(
        actions: <Widget>[
          if (running)
            IconButton(
              key: const ValueKey<String>('chat-rename'),
              tooltip: l.chatRename,
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _rename(called),
            ),
        ],
        title: Row(
          children: <Widget>[
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        verified ? Icons.verified_user : Icons.lock,
                        key: ValueKey<String>(
                          verified ? 'chat-verified' : 'chat-lock',
                        ),
                        size: 12,
                        color: theme.colorScheme.tertiary,
                        semanticLabel: verified ? l.chatVerified : null,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          verified
                              ? l.chatVerifiedEncrypted
                              : l.privateChatEncrypted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView.builder(
              key: const ValueKey<String>('chat-messages'),
              reverse: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: messages.length,
              itemBuilder: (BuildContext context, int i) {
                final ChatMessage m = messages[messages.length - 1 - i];
                return ChatBubble(
                  key: ValueKey<String>('chat-bubble-${m.itemId}'),
                  message: m,
                  onRetry: m.status == ChatStatus.failed && running
                      ? () => ref
                            .read(chatServiceProvider.notifier)
                            .resend(widget.peer, m.id)
                      : null,
                );
              },
            ),
          ),
          if (!running || !chatOn)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                l.chatNotRunning,
                key: const ValueKey<String>('chat-not-running'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            MessageComposer(
              controller: _text,
              sending: _sending,
              onSend: _send,
              hint: l.chatWriteHint,
            ),
        ],
      ),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    return AlertDialog(
      title: Text(l.chatRenameTitle),
      content: TextField(
        key: const ValueKey<String>('chat-rename-field'),
        controller: _name,
        autofocus: true,
        maxLength: ChatInviteLink.maxName,
        textCapitalization: TextCapitalization.words,
        onSubmitted: (String v) => Navigator.of(context).pop(v),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        TextButton(
          key: const ValueKey<String>('chat-rename-save'),
          onPressed: () => Navigator.of(context).pop(_name.text),
          child: Text(l.save),
        ),
      ],
    );
  }
}

/// A private message: the accent colour and a lock tell it from a text.
class ChatBubble extends StatelessWidget {
  const ChatBubble({super.key, required this.message, this.onRetry});

  final ChatMessage message;

  /// Set for a message that wasn't sent: tapping it sends it again.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppL10n l = context.l10n;
    final ChatMessage m = message;
    final bool failed = m.status == ChatStatus.failed;
    final Color background = failed
        ? scheme.errorContainer
        : m.mine
        ? scheme.tertiaryContainer
        : scheme.surfaceContainerHighest;
    final Color foreground = failed
        ? scheme.onErrorContainer
        : m.mine
        ? scheme.onTertiaryContainer
        : scheme.onSurface;
    final String status = switch (m.status) {
      ChatStatus.sending => l.sending,
      ChatStatus.failed =>
        '${onRetry == null ? l.notSent : l.notSentTapToRetry} '
            '${chatProblemText(l, m.problem)}',
      _ => timeLabel(context, m.at.toLocal()),
    };
    const Radius round = Radius.circular(18);
    const Radius tail = Radius.circular(4);
    return Align(
      alignment: m.mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            crossAxisAlignment: m.mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (m.keyChanged)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.warning_amber, size: 14, color: scheme.error),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          l.chatKeyChanged,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Material(
                color: background,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadiusDirectional.only(
                    topStart: round,
                    topEnd: round,
                    bottomStart: m.mine ? round : tail,
                    bottomEnd: m.mine ? tail : round,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onRetry,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: m.known
                        // Selectable, except where a tap sends it again
                        // (selection would take the tap).
                        ? onRetry == null
                              ? SelectableText(
                                  m.body,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: foreground,
                                  ),
                                )
                              : Text(
                                  m.body,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: foreground,
                                  ),
                                )
                        : Text(
                            l.chatNeedsNewer,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: foreground,
                              fontStyle: FontStyle.italic,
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
                    Icon(Icons.lock, size: 10, color: scheme.tertiary),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        status,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: failed
                              ? scheme.error
                              : scheme.onSurfaceVariant,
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
