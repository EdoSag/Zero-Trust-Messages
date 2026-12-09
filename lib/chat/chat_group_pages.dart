import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';

import 'chat_group.dart';
import 'chat_history.dart';
import 'chat_pages.dart';
import 'chat_service.dart';

/// A group and what its people are called here. Null when [peer] isn't a
/// group (or private chat isn't running).
final chatGroupProvider = FutureProvider.autoDispose
    .family<({ChatGroup group, Map<String, String> names})?, String>((
      Ref ref,
      String peer,
    ) async {
      ref.watch(chatServiceProvider.select((ChatServiceState s) => s.version));
      final ChatService service = ref.read(chatServiceProvider.notifier);
      final ChatHistory? history = service.history;
      final ChatGroup? group = await service.group(peer);
      if (history == null || group == null) return null;
      return (group: group, names: await history.names(group));
    });

/// What [user] is called in a group: "You", the name here, or "ZT user".
String chatMemberName(
  AppL10n l,
  String user, {
  required String? me,
  required Map<String, String> names,
}) => user == me ? l.chatYouName : chatName(l, user, names[user]);

/// A group's line saying what changed.
String chatGroupNoteText(
  AppL10n l,
  ChatMessage m, {
  required String? me,
  required Map<String, String> names,
}) {
  final ChatGroupNote? note = ChatGroupNote.decode(m.body);
  if (note == null) return l.chatGroupChanged;
  String name(String user) => chatMemberName(l, user, me: me, names: names);
  final String who = name(note.by);
  final String people = note.who.map(name).join(', ');
  return switch (note.what) {
    ChatGroupChange.made => l.chatGroupMade(who, note.name ?? ''),
    ChatGroupChange.added => l.chatGroupAdded(who, people),
    ChatGroupChange.removed => l.chatGroupRemoved(who, people),
    ChatGroupChange.left => l.chatGroupLeft(who),
    ChatGroupChange.renamed => l.chatGroupRenamed(who, note.name ?? ''),
  };
}

/// The people this account chats with one to one, to put in a group.
final _chatPeopleProvider = FutureProvider.autoDispose<List<ChatConversation>>((
  Ref ref,
) async {
  final List<ChatConversation> all =
      await ref.watch(chatConversationsProvider.future) ?? <ChatConversation>[];
  return <ChatConversation>[
    for (final ChatConversation c in all)
      if (c.group == null) c,
  ];
});

/// Picks people from the one-to-one chats. [except] are left out.
class _PeoplePicker extends ConsumerWidget {
  const _PeoplePicker({
    required this.picked,
    required this.onChanged,
    this.except = const <String>{},
  });

  final Set<String> picked;
  final ValueChanged<Set<String>> onChanged;
  final Set<String> except;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppL10n l = context.l10n;
    final List<ChatConversation> people = <ChatConversation>[
      for (final ChatConversation c
          in ref.watch(_chatPeopleProvider).value ?? <ChatConversation>[])
        if (!except.contains(c.peer)) c,
    ];
    if (people.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          l.chatGroupNoPeople,
          key: const ValueKey<String>('chat-group-no-people'),
          textAlign: TextAlign.center,
        ),
      );
    }
    return Column(
      children: <Widget>[
        for (final ChatConversation c in people)
          CheckboxListTile(
            key: ValueKey<String>('chat-group-pick-${c.peer}'),
            value: picked.contains(c.peer),
            secondary: ContactAvatar(label: chatName(l, c.peer, c.name)),
            title: Text(chatName(l, c.peer, c.name)),
            onChanged: (bool? on) {
              final Set<String> next = <String>{...picked};
              if (on ?? false) {
                next.add(c.peer);
              } else {
                next.remove(c.peer);
              }
              onChanged(next);
            },
          ),
      ],
    );
  }
}

/// Makes a group: a name and people from the one-to-one chats.
class ChatNewGroupPage extends ConsumerStatefulWidget {
  const ChatNewGroupPage({super.key});

  @override
  ConsumerState<ChatNewGroupPage> createState() => _ChatNewGroupPageState();
}

class _ChatNewGroupPageState extends ConsumerState<ChatNewGroupPage> {
  final TextEditingController _name = TextEditingController();
  Set<String> _picked = <String>{};
  bool _making = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    final AppL10n l = context.l10n;
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _making = true);
    final ChatGroup? group = await ref
        .read(chatServiceProvider.notifier)
        .createGroup(_name.text, _picked);
    if (!mounted) return;
    setState(() => _making = false);
    if (group == null) {
      messenger.showSnackBar(SnackBar(content: Text(l.chatGroupCreateFailed)));
      return;
    }
    navigator.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ChatThreadPage(peer: group.peer, name: group.name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final bool ready =
        !_making &&
        _name.text.trim().isNotEmpty &&
        _picked.isNotEmpty &&
        _picked.length < ChatGroup.maxMembers;
    return Scaffold(
      appBar: AppBar(title: Text(l.chatNewGroup)),
      body: ListView(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              key: const ValueKey<String>('chat-group-name'),
              controller: _name,
              maxLength: ChatGroup.maxName,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: l.chatGroupName,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              l.chatGroupPick,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          _PeoplePicker(
            picked: _picked,
            onChanged: (Set<String> p) => setState(() => _picked = p),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              l.chatGroupHowItWorks,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            key: const ValueKey<String>('chat-group-create'),
            onPressed: ready ? _make : null,
            child: Text(l.chatGroupCreate),
          ),
        ),
      ),
    );
  }
}

/// Who is in a group: add people, take them out (the one who made it),
/// rename it, or leave.
class ChatGroupInfoPage extends ConsumerWidget {
  const ChatGroupInfoPage({super.key, required this.peer});

  final String peer;

  void _say(BuildContext context, ChatChangeOutcome outcome) {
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

  Future<void> _rename(BuildContext context, WidgetRef ref, ChatGroup g) async {
    final TextEditingController name = TextEditingController(text: g.name);
    final AppL10n l = context.l10n;
    final String? next = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(l.chatGroupRenameTitle),
        content: TextField(
          key: const ValueKey<String>('chat-group-rename-field'),
          controller: name,
          autofocus: true,
          maxLength: ChatGroup.maxName,
          onSubmitted: (String v) => Navigator.of(context).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.cancel),
          ),
          TextButton(
            key: const ValueKey<String>('chat-group-rename-save'),
            onPressed: () => Navigator.of(context).pop(name.text),
            child: Text(l.save),
          ),
        ],
      ),
    );
    name.dispose();
    if (next == null || next.trim().isEmpty || !context.mounted) return;
    final ChatChangeOutcome outcome = await ref
        .read(chatServiceProvider.notifier)
        .renameGroup(g, next);
    if (context.mounted) _say(context, outcome);
  }

  Future<void> _add(BuildContext context, WidgetRef ref, ChatGroup g) async {
    final Set<String>? people = await showModalBottomSheet<Set<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _AddPeopleSheet(except: g.members),
    );
    if (people == null || people.isEmpty || !context.mounted) return;
    final ChatChangeOutcome outcome = await ref
        .read(chatServiceProvider.notifier)
        .addToGroup(g, people);
    if (context.mounted) _say(context, outcome);
  }

  Future<void> _leave(BuildContext context, WidgetRef ref, ChatGroup g) async {
    final AppL10n l = context.l10n;
    final bool sure =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: Text(l.chatGroupLeaveTitle),
            content: Text(l.chatGroupLeaveBody),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l.cancel),
              ),
              TextButton(
                key: const ValueKey<String>('chat-group-leave-yes'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l.chatGroupLeave),
              ),
            ],
          ),
        ) ??
        false;
    if (!sure || !context.mounted) return;
    final ChatChangeOutcome outcome = await ref
        .read(chatServiceProvider.notifier)
        .leaveGroup(g);
    if (context.mounted) _say(context, outcome);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppL10n l = context.l10n;
    final ({ChatGroup group, Map<String, String> names})? about = ref
        .watch(chatGroupProvider(peer))
        .value;
    final String? me = ref.read(chatServiceProvider.notifier).me;
    if (about == null) {
      return Scaffold(appBar: AppBar(title: Text(l.chatGroupInfo)));
    }
    final ChatGroup g = about.group;
    final bool admin = g.admin == me;
    final List<String> people = g.members.toList()
      ..sort((String a, String b) {
        if (a == me) return -1;
        if (b == me) return 1;
        return chatName(
          l,
          a,
          about.names[a],
        ).compareTo(chatName(l, b, about.names[b]));
      });
    return Scaffold(
      appBar: AppBar(
        title: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          if (!g.left)
            IconButton(
              key: const ValueKey<String>('chat-group-rename'),
              tooltip: l.chatGroupRenameTitle,
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _rename(context, ref, g),
            ),
        ],
      ),
      body: ListView(
        children: <Widget>[
          ListTile(
            title: Text(
              l.peopleCount(g.members.length),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          for (final String user in people)
            ListTile(
              key: ValueKey<String>('chat-group-member-$user'),
              leading: ContactAvatar(
                label: chatMemberName(l, user, me: me, names: about.names),
              ),
              title: Text(chatMemberName(l, user, me: me, names: about.names)),
              subtitle: user == g.admin ? Text(l.chatGroupMaker) : null,
              trailing: admin && !g.left && user != me
                  ? IconButton(
                      key: ValueKey<String>('chat-group-remove-$user'),
                      tooltip: l.chatGroupRemove,
                      icon: const Icon(Icons.person_remove_outlined),
                      onPressed: () async {
                        final ChatChangeOutcome outcome = await ref
                            .read(chatServiceProvider.notifier)
                            .removeFromGroup(g, user);
                        if (context.mounted) _say(context, outcome);
                      },
                    )
                  : null,
            ),
          if (!g.left && g.members.length < ChatGroup.maxMembers)
            ListTile(
              key: const ValueKey<String>('chat-group-add'),
              leading: const Icon(Icons.person_add_alt_1_outlined),
              title: Text(l.chatGroupAdd),
              onTap: () => _add(context, ref, g),
            ),
          if (!g.left)
            ListTile(
              key: const ValueKey<String>('chat-group-leave'),
              leading: Icon(
                Icons.logout,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                l.chatGroupLeave,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              onTap: () => _leave(context, ref, g),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              l.chatGroupHowItWorks,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _AddPeopleSheet extends StatefulWidget {
  const _AddPeopleSheet({required this.except});

  final Set<String> except;

  @override
  State<_AddPeopleSheet> createState() => _AddPeopleSheetState();
}

class _AddPeopleSheetState extends State<_AddPeopleSheet> {
  Set<String> _picked = <String>{};

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: <Widget>[
          _PeoplePicker(
            picked: _picked,
            except: widget.except,
            onChanged: (Set<String> p) => setState(() => _picked = p),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              key: const ValueKey<String>('chat-group-add-done'),
              onPressed: _picked.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(_picked),
              child: Text(l.chatGroupAdd),
            ),
          ),
        ],
      ),
    );
  }
}
