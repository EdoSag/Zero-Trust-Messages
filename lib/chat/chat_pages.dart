import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/quick_replies_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart'
    show AttachKind, MessageComposer, pickAttachKind;
import 'package:zerotrust_messages/util/file_size.dart';
import 'package:zerotrust_messages/util/when.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';

import 'chat_compare_page.dart';
import 'chat_content.dart';
import 'chat_group.dart';
import 'chat_group_pages.dart';
import 'chat_history.dart';
import 'chat_invite.dart';
import 'chat_invite_pages.dart';
import 'chat_media_views.dart';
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
  'mediaNotSetUp' => l.chatProblemMediaNotSetUp,
  'mediaFull' => l.chatProblemMediaFull,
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
class ChatListPage extends ConsumerStatefulWidget {
  const ChatListPage({super.key});

  @override
  ConsumerState<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends ConsumerState<ChatListPage> {
  @override
  void initState() {
    super.initState();
    _chat.screen(open: true);
    _chat.seen();
  }

  late final ChatService _chat = ref.read(chatServiceProvider.notifier);

  @override
  void dispose() {
    _chat.screen(open: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
              itemBuilder: (BuildContext context, int i) => _ConversationTile(
                conversation: list[i],
                me: ref.read(chatServiceProvider.notifier).me,
              ),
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
  const _ConversationTile({required this.conversation, this.me});

  final ChatConversation conversation;

  /// This account.
  final String? me;

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final ChatConversation c = conversation;
    final String name = chatName(l, c.peer, c.name);
    final ChatMessage m = c.newest;
    final String text = m.kind == ChatMessage.brokenNote
        ? l.chatNoteBroken(name)
        : m.kind == ChatMessage.resetNote
        ? l.chatNoteReset(name)
        : m.kind == ChatMessage.groupNote
        ? chatGroupNoteText(l, m, me: me, names: c.names)
        : chatMessageText(l, m);
    final String? from = m.from;
    final String preview = m.status == ChatStatus.failed
        ? l.notSent
        : m.mine
        ? l.chatYou(text)
        : from != null
        ? l.chatFrom(chatName(l, from, c.names[from]), text)
        : text;
    final bool unread = c.unread > 0;
    return ListTile(
      key: ValueKey<String>('chat-${c.peer}'),
      leading: Badge(
        backgroundColor: theme.colorScheme.tertiary,
        alignment: AlignmentDirectional.bottomEnd,
        label: Icon(Icons.lock, size: 10, color: theme.colorScheme.onTertiary),
        child: c.group != null
            ? CircleAvatar(
                backgroundColor: theme.colorScheme.secondaryContainer,
                child: Icon(
                  Icons.group,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              )
            : ContactAvatar(label: name),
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

  /// The message the next one answers.
  ChatMessage? _replyTo;

  /// This account's message the box is changing.
  ChatMessage? _editing;

  /// A voice note is being recorded.
  bool _recording = false;

  /// A picked video may be getting smaller right now.
  bool _preparing = false;
  String _lastText = '';

  ChatService get _service => ref.read(chatServiceProvider.notifier);

  late final ChatService _chat = ref.read(chatServiceProvider.notifier);

  late final SmsPlatform _sms = ref.read(smsPlatformProvider);

  @override
  void initState() {
    super.initState();
    _text.addListener(_typed);
    _chat.viewing(widget.peer);
    _chat.screen(open: true);
    _chat.seen();
  }

  @override
  void dispose() {
    if (_recording) _sms.voiceCancel().ignore();
    _chat.viewing(null);
    _chat.screen(open: false);
    _text.removeListener(_typed);
    _text.dispose();
    super.dispose();
  }

  /// Something was written (not only the cursor moved): they may see it.
  void _typed() {
    final String now = _text.text;
    if (now == _lastText) return;
    _lastText = now;
    if (now.trim().isNotEmpty && _editing == null) {
      _service.typing(widget.peer).ignore();
    }
  }

  void _failed(ChatChangeOutcome outcome) {
    if (!mounted) return;
    final AppL10n l = context.l10n;
    final String? text = switch (outcome) {
      ChatChangeOutcome.done || ChatChangeOutcome.notAllowed => null,
      ChatChangeOutcome.notRunning => l.chatNotRunning,
      ChatChangeOutcome.failed => l.chatChangeFailed,
    };
    if (text != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _saveEdit(ChatMessage m) async {
    final String body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    final ChatChangeOutcome outcome = await _service.edit(m, body);
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (outcome == ChatChangeOutcome.done ||
          outcome == ChatChangeOutcome.notAllowed) {
        _editing = null;
        _text.clear();
      }
    });
    _failed(outcome);
  }

  Future<void> _send() async {
    final ChatMessage? editing = _editing;
    if (editing != null) return _saveEdit(editing);
    final String body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    final AppL10n l = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final ChatMessage? replyTo = _replyTo;
    setState(() {
      _sending = true;
      _replyTo = null;
    });
    _text.clear();
    final ChatSendOutcome outcome = await _service.send(
      widget.peer,
      body,
      replyTo: replyTo?.id,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    switch (outcome) {
      case ChatSendOutcome.notRunning:
        _text.text = body;
        setState(() => _replyTo = replyTo);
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

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// What came of sending a picture or voice note (a failure shows on
  /// the message itself).
  void _mediaSent(ChatSendOutcome outcome) {
    if (!mounted) return;
    final AppL10n l = context.l10n;
    switch (outcome) {
      case ChatSendOutcome.notRunning:
        _say(l.chatNotRunning);
      case ChatSendOutcome.badText:
        _say(l.chatTooLong);
      case ChatSendOutcome.sent:
      case ChatSendOutcome.failed:
        break;
    }
  }

  /// Asks what to attach, then picks and sends it.
  Future<void> _attach() async {
    final AttachKind? kind = await pickAttachKind(context, forChat: true);
    if (kind == null || !mounted) return;
    if (kind == AttachKind.picture) {
      await _sendPicture();
      return;
    }
    final AppL10n l = context.l10n;
    final bool video = kind == AttachKind.video;
    if (_preparing) return;
    setState(() => _preparing = video);
    ChatFile? file;
    String? trouble;
    try {
      file = await _sms.pickChatFile(video: video);
    } on FileTooBig catch (e) {
      final int? seconds = e.seconds;
      trouble = seconds != null
          ? l.chatVideoTooLong((seconds / 60).floor())
          : video
          ? l.videoTooBig(fileSize(e.limit))
          : l.chatFileTooBig(fileSize(e.limit));
    } on Object {
      trouble = l.fileUnreadable;
    }
    if (!mounted) return;
    setState(() => _preparing = false);
    if (trouble != null) {
      _say(trouble);
      return;
    }
    if (file == null) return;
    final ChatMessage? replyTo = _replyTo;
    setState(() => _replyTo = null);
    _mediaSent(
      await _service.sendMedia(
        widget.peer,
        file.bytes,
        kind: file.type.startsWith('video/')
            ? ChatContent.videoKind
            : ChatContent.fileKind,
        mime: file.type,
        fileName: file.name,
        replyTo: replyTo?.id,
      ),
    );
  }

  Future<void> _sendPicture() async {
    final AppL10n l = context.l10n;
    final ChatPicture? picture;
    try {
      picture = await _sms.pickChatPicture();
    } on UnreadablePicture {
      _say(l.chatPictureUnreadable);
      return;
    }
    if (picture == null || !mounted) return;
    final ChatMessage? replyTo = _replyTo;
    setState(() => _replyTo = null);
    _mediaSent(
      await _service.sendMedia(
        widget.peer,
        picture.bytes,
        kind: ChatContent.pictureKind,
        mime: 'image/jpeg',
        width: picture.width,
        height: picture.height,
        replyTo: replyTo?.id,
      ),
    );
  }

  Future<void> _record() async {
    final AppL10n l = context.l10n;
    if (!await _sms.askMic() || !mounted) {
      _say(l.chatMicNeeded);
      return;
    }
    if (!await _sms.voiceStart()) {
      _say(l.chatMicNeeded);
      return;
    }
    if (!mounted) {
      _sms.voiceCancel().ignore();
      return;
    }
    setState(() => _recording = true);
  }

  Future<void> _stopRecording({required bool send}) async {
    if (!_recording) return;
    setState(() => _recording = false);
    if (!send) {
      await _sms.voiceCancel();
      return;
    }
    final ({Uint8List bytes, int millis})? voice = await _sms.voiceStop();
    if (voice == null || voice.bytes.isEmpty || !mounted) return;
    final ChatMessage? replyTo = _replyTo;
    setState(() => _replyTo = null);
    _mediaSent(
      await _service.sendMedia(
        widget.peer,
        voice.bytes,
        kind: ChatContent.voiceKind,
        mime: 'audio/mp4',
        millis: voice.millis,
        replyTo: replyTo?.id,
      ),
    );
  }

  Future<void> _rename(String? current) async {
    final String? name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initial: current ?? ''),
    );
    if (name == null || !mounted) return;
    await ref.read(chatServiceProvider.notifier).rename(widget.peer, name);
  }

  Future<bool> _sure(String title, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.l10n.cancel),
            ),
            TextButton(
              key: const ValueKey<String>('chat-delete-sure'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(yes),
            ),
          ],
        ),
      ) ==
      true;

  /// What can be done with [m]: react, answer, copy, change, delete.
  Future<void> _actions(ChatMessage m) async {
    final AppL10n l = context.l10n;
    final bool shown = m.known && !m.gone;
    final bool canChange = _service.canChange(m);
    // A picture or voice note can be taken back, but not rewritten.
    final bool canEdit = canChange && !m.isMedia;
    final String? me = _service.me;
    final String? action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            if (shown)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 4,
                  children: <Widget>[
                    for (final String emoji in chatQuickReactions)
                      IconButton(
                        key: ValueKey<String>('chat-react-$emoji'),
                        isSelected: me != null && m.reactions[me] == emoji,
                        onPressed: () =>
                            Navigator.of(context).pop('react:$emoji'),
                        icon: Text(emoji, style: const TextStyle(fontSize: 26)),
                      ),
                  ],
                ),
              ),
            if (shown)
              ListTile(
                key: const ValueKey<String>('chat-action-reply'),
                leading: const Icon(Icons.reply),
                title: Text(l.chatReply),
                onTap: () => Navigator.of(context).pop('reply'),
              ),
            if (shown && !m.isMedia)
              ListTile(
                key: const ValueKey<String>('chat-action-copy'),
                leading: const Icon(Icons.copy),
                title: Text(l.copy),
                onTap: () => Navigator.of(context).pop('copy'),
              ),
            if (canEdit)
              ListTile(
                key: const ValueKey<String>('chat-action-edit'),
                leading: const Icon(Icons.edit_outlined),
                title: Text(l.chatEdit),
                onTap: () => Navigator.of(context).pop('edit'),
              ),
            if (canChange)
              ListTile(
                key: const ValueKey<String>('chat-action-delete-all'),
                leading: const Icon(Icons.delete_sweep_outlined),
                title: Text(l.chatDeleteForEveryone),
                onTap: () => Navigator.of(context).pop('deleteAll'),
              ),
            ListTile(
              key: const ValueKey<String>('chat-action-delete-me'),
              leading: const Icon(Icons.delete_outline),
              title: Text(l.chatDeleteForMe),
              onTap: () => Navigator.of(context).pop('deleteMe'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action.startsWith('react:')) {
      _failed(await _service.react(m, action.substring(6)));
      return;
    }
    switch (action) {
      case 'reply':
        setState(() {
          _editing = null;
          _replyTo = m;
        });
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.body));
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l.copied)));
        }
      case 'edit':
        setState(() {
          _replyTo = null;
          _editing = m;
          _lastText = m.body;
          _text.text = m.body;
        });
      case 'deleteAll':
        if (await _sure(
          l.chatDeleteEveryoneTitle,
          l.chatDeleteEveryoneBody,
          l.delete,
        )) {
          _failed(await _service.deleteForEveryone(m));
        }
      case 'deleteMe':
        if (await _sure(l.chatDeleteMeTitle, l.chatDeleteMeBody, l.delete)) {
          _failed(await _service.deleteForMe(m));
        }
    }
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
    final bool isGroup = ChatGroup.isGroup(widget.peer);
    final ({ChatGroup group, Map<String, String> names})? inGroup = isGroup
        ? ref.watch(chatGroupProvider(widget.peer)).value
        : null;
    final ChatGroup? group = inGroup?.group;
    final Map<String, String> names =
        inGroup?.names ?? const <String, String>{};
    final String name = isGroup
        ? group?.name ?? widget.name ?? ''
        : chatName(l, widget.peer, called);
    final bool verified = !isGroup && (peer?.verified ?? false);
    final bool typing =
        !isGroup &&
        ref.watch(
          chatTypingProvider.select((Set<String> s) => s.contains(widget.peer)),
        );
    final bool left = group?.left ?? false;
    final String? me = ref.read(chatServiceProvider.notifier).me;
    final Map<String, ChatMessage> byId = <String, ChatMessage>{
      for (final ChatMessage m in messages) m.id: m,
    };
    final ChatMessage? replyTo = _replyTo;
    final ChatMessage? editing = _editing;
    return Scaffold(
      appBar: AppBar(
        actions: <Widget>[
          if (running && isGroup)
            IconButton(
              key: const ValueKey<String>('chat-group-info'),
              tooltip: l.chatGroupInfo,
              icon: const Icon(Icons.group_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ChatGroupInfoPage(peer: widget.peer),
                ),
              ),
            ),
          if (running && !isGroup)
            IconButton(
              key: const ValueKey<String>('chat-compare'),
              tooltip: l.chatCompareKeys,
              icon: Icon(
                verified ? Icons.verified_user : Icons.verified_user_outlined,
              ),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      ChatComparePage(peer: widget.peer, name: name),
                ),
              ),
            ),
          if (running && !isGroup)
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
                          typing
                              ? l.chatTyping
                              : group != null
                              ? '${l.peopleCount(group.members.length)} · '
                                    '${l.privateChatEncrypted}'
                              : verified
                              ? l.chatVerifiedEncrypted
                              : l.privateChatEncrypted,
                          key: typing
                              ? const ValueKey<String>('chat-typing')
                              : null,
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
                final String? answers = m.replyTo;
                final String? from = m.from;
                final ChatMessage? quoted = answers == null
                    ? null
                    : byId[answers];
                return ChatBubble(
                  key: ValueKey<String>('chat-bubble-${m.itemId}'),
                  message: m,
                  me: me,
                  peerName: isGroup
                      ? quoted?.from == null
                            ? null
                            : chatName(l, quoted!.from!, names[quoted.from])
                      : name,
                  sender: from == null ? null : chatName(l, from, names[from]),
                  noteText: m.kind == ChatMessage.groupNote
                      ? chatGroupNoteText(l, m, me: me, names: names)
                      : null,
                  quoted: quoted,
                  onRetry: m.status == ChatStatus.failed && running
                      ? () => _service.resend(widget.peer, m.id)
                      : null,
                  onActions: running && chatOn ? () => _actions(m) : null,
                  onReaction: running && chatOn
                      ? (String emoji) async =>
                            _failed(await _service.react(m, emoji))
                      : null,
                );
              },
            ),
          ),
          if (left)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                l.chatGroupYouLeft,
                key: const ValueKey<String>('chat-group-you-left'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else if (!running || !chatOn)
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
          else ...<Widget>[
            if (replyTo != null || editing != null)
              _ComposerNote(
                key: const ValueKey<String>('chat-composer-note'),
                title: editing != null
                    ? l.chatEditing
                    : l.chatReplyingTo(replyTo!.mine ? l.chatYouName : name),
                text: chatMessageText(l, (editing ?? replyTo)!),
                onClose: () => setState(() {
                  if (editing != null) _text.clear();
                  _editing = null;
                  _replyTo = null;
                }),
              ),
            if (_preparing)
              Padding(
                key: const ValueKey<String>('making-video-smaller'),
                padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4),
                child: Row(
                  children: <Widget>[
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(l.makingVideoSmaller)),
                  ],
                ),
              ),
            if (_recording)
              ChatVoiceRecorder(
                onCancel: () => _stopRecording(send: false),
                onSend: () => _stopRecording(send: true),
              )
            else
              MessageComposer(
                controller: _text,
                sending: _sending,
                onSend: _send,
                hint: l.chatWriteHint,
                onAttach: editing == null ? _attach : null,
                onRecord: editing == null ? _record : null,
                onQuickReply: () async {
                  final String? reply = await pickQuickReply(context, ref);
                  if (reply != null && mounted) insertQuickReply(_text, reply);
                },
              ),
          ],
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

/// The reactions offered first.
const List<String> chatQuickReactions = <String>[
  '👍',
  '❤️',
  '😂',
  '😮',
  '😢',
  '🙏',
];

/// What the next message answers, or the message being changed, above
/// the box.
class _ComposerNote extends StatelessWidget {
  const _ComposerNote({
    super.key,
    required this.title,
    required this.text,
    required this.onClose,
  });

  final String title;
  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerHigh,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 4, 6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.tertiary,
                  ),
                ),
                Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey<String>('chat-composer-note-close'),
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            icon: const Icon(Icons.close),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

/// A private message: the accent colour and a lock tell it from a text.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.message,
    this.onRetry,
    this.onActions,
    this.onReaction,
    this.quoted,
    this.peerName,
    this.me,
    this.sender,
    this.noteText,
  });

  final ChatMessage message;

  /// In a group, who wrote it (shown above it).
  final String? sender;

  /// What a line about the conversation says, when the page worked it
  /// out (a group's changes).
  final String? noteText;

  /// Set for a message that wasn't sent: tapping it sends it again.
  final VoidCallback? onRetry;

  /// Holding it opens what can be done with it.
  final VoidCallback? onActions;

  /// Tapping a reaction under it sets (or takes back) the same one.
  final ValueChanged<String>? onReaction;

  /// The message it answers, when that is here.
  final ChatMessage? quoted;

  /// What the other person is called, for an answer to them.
  final String? peerName;

  /// This account, to tell its own reactions.
  final String? me;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppL10n l = context.l10n;
    final ChatMessage m = message;
    if (m.isNote) {
      final String who = peerName ?? '';
      return Padding(
        key: const ValueKey<String>('chat-note'),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: InkWell(
          onLongPress: onActions,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(Icons.info_outline, size: 16, color: scheme.tertiary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  noteText ??
                      (m.kind == ChatMessage.brokenNote
                          ? l.chatNoteBroken(who)
                          : l.chatNoteReset(who)),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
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
    final String time = timeLabel(context, m.at.toLocal());
    final String status = switch (m.status) {
      ChatStatus.sending => l.sending,
      ChatStatus.failed =>
        '${onRetry == null ? l.notSent : l.notSentTapToRetry} '
            '${chatProblemText(l, m.problem)}',
      _ => m.edited != null && !m.gone ? '$time · ${l.chatEdited}' : time,
    };
    final (IconData, String, Color)? tick = !m.mine || m.gone
        ? null
        : switch (m.status) {
            ChatStatus.sent => (Icons.done, l.chatTickSent, scheme.tertiary),
            ChatStatus.delivered => (
              Icons.done_all,
              l.chatTickDelivered,
              scheme.tertiary,
            ),
            ChatStatus.read => (Icons.done_all, l.chatTickRead, scheme.primary),
            _ => null,
          };
    const Radius round = Radius.circular(18);
    const Radius tail = Radius.circular(4);
    final TextStyle? textStyle = theme.textTheme.bodyLarge?.copyWith(
      color: foreground,
    );
    final TextStyle? noteStyle = theme.textTheme.bodyMedium?.copyWith(
      color: foreground,
      fontStyle: FontStyle.italic,
    );
    final Widget text = m.gone
        ? Text(
            l.chatDeleted,
            key: const ValueKey<String>('chat-deleted'),
            style: noteStyle,
          )
        : !m.known
        ? Text(l.chatNeedsNewer, style: noteStyle)
        : m.isMedia
        ? ChatMediaBody(message: m, foreground: foreground)
        // Selectable, except where a tap or a hold does something
        // (selection would take it).
        : onRetry == null && onActions == null
        ? SelectableText(m.body, style: textStyle)
        : Text(m.body, style: textStyle);
    final ChatMessage? q = quoted;
    final Map<String, int> reactions = <String, int>{};
    for (final String emoji in m.reactions.values) {
      reactions[emoji] = (reactions[emoji] ?? 0) + 1;
    }
    final String? mineReaction = me == null ? null : m.reactions[me];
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
                  onLongPress: onActions,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (sender != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              sender!,
                              key: const ValueKey<String>('chat-sender'),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.tertiary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (q != null && !m.gone)
                          Container(
                            key: const ValueKey<String>('chat-quote'),
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              8,
                              4,
                              8,
                              4,
                            ),
                            decoration: BoxDecoration(
                              color: foreground.withValues(alpha: 0.08),
                              border: BorderDirectional(
                                start: BorderSide(
                                  color: scheme.tertiary,
                                  width: 3,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  q.mine ? l.chatYouName : peerName ?? '',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: scheme.tertiary,
                                  ),
                                ),
                                Text(
                                  chatMessageText(l, q),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: foreground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        text,
                      ],
                    ),
                  ),
                ),
              ),
              if (reactions.isNotEmpty && !m.gone)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Wrap(
                    spacing: 4,
                    children: <Widget>[
                      for (final MapEntry<String, int> r in reactions.entries)
                        ActionChip(
                          key: ValueKey<String>('chat-reaction-${r.key}'),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          backgroundColor: r.key == mineReaction
                              ? scheme.tertiaryContainer
                              : null,
                          label: Text(
                            r.value > 1 ? '${r.key} ${r.value}' : r.key,
                          ),
                          onPressed: onReaction == null
                              ? null
                              : () => onReaction!(r.key),
                        ),
                    ],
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
                    if (tick != null) ...<Widget>[
                      const SizedBox(width: 4),
                      Icon(
                        tick.$1,
                        key: ValueKey<String>('chat-tick-${m.status.name}'),
                        size: 14,
                        color: tick.$3,
                        semanticLabel: tick.$2,
                      ),
                    ],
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
