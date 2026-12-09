import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/chat/chat_find_pages.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_keys_controller.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';
import 'package:zerotrust_messages/chat/chat_wake.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';

/// The Settings row that opens [ChatSettingsPage]. Nothing where private
/// chat can't run.
class ChatTile extends ConsumerWidget {
  const ChatTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ChatKeysState chat = ref.watch(chatKeysProvider);
    if (!chat.supported) return const SizedBox.shrink();
    final AppL10n l = context.l10n;
    // Private chat goes through the account.
    if (ref.watch(ztLocalVaultOpenProvider)) {
      return ListTile(
        key: const ValueKey<String>('chat-row'),
        leading: const Icon(Icons.lock_outline),
        title: Text(l.privateChat),
        subtitle: Text(ZtL10n.of(context).errNeedsAccount),
        enabled: false,
      );
    }
    return ListTile(
      key: const ValueKey<String>('chat-row'),
      leading: const Icon(Icons.lock_outline),
      title: Text(l.privateChat),
      subtitle: Text(chat.on ? l.privateChatOn : l.privateChatOff),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ChatSettingsPage())),
    );
  }
}

/// Private chat on this phone: on or off, and how its keys stand.
class ChatSettingsPage extends ConsumerWidget {
  const ChatSettingsPage({super.key});

  Future<void> _turnOff(BuildContext context, WidgetRef ref) async {
    final AppL10n l = context.l10n;
    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(l.chatTurnOffTitle),
        content: Text(l.chatTurnOffBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
          TextButton(
            key: const ValueKey<String>('chat-turn-off'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.chatTurnOff),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await ref.read(chatKeysProvider.notifier).turnOff();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final ChatKeysState chat = ref.watch(chatKeysProvider);
    final ChatKeysController controller = ref.read(chatKeysProvider.notifier);
    Widget note(String text, {Color? color, Key? key}) => Padding(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: color ?? theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final String? problem = switch (chat.problem) {
      ChatKeysProblem.none => null,
      ChatKeysProblem.offline => l.chatProblemOffline,
      ChatKeysProblem.notSetUp => l.chatProblemNotSetUp,
      ChatKeysProblem.tooManyDevices => l.chatProblemTooManyDevices,
      ChatKeysProblem.phone => l.chatProblemPhone,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l.privateChat)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: <Widget>[
          note(l.privateChatIntro),
          SwitchListTile(
            key: const ValueKey<String>('chat-on'),
            secondary: const Icon(Icons.lock_outline),
            title: Text(l.privateChatSwitch),
            subtitle: Text(l.privateChatSwitchBody),
            value: chat.on,
            onChanged: chat.busy
                ? null
                : (bool on) =>
                      on ? controller.turnOn() : _turnOff(context, ref),
          ),
          if (chat.busy) const LinearProgressIndicator(),
          if (problem != null)
            note(
              problem,
              color: theme.colorScheme.error,
              key: const ValueKey<String>('chat-problem'),
            ),
          if (chat.on && chat.listed)
            note(
              l.chatKeysListed(chat.oneTimeKeys),
              key: const ValueKey<String>('chat-listed'),
            ),
          if (chat.on && chat.listed) const ChatFindMeTile(),
          if (chat.on && chat.listed) const _ChatPrivacySwitches(),
          if (chat.on && chat.listed && chat.deviceId != null)
            _ChatWakeTiles(device: chat.deviceId!),
          if (chat.on && !chat.listed && !chat.busy)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l.chatKeysNotListed,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  TextButton(
                    key: const ValueKey<String>('chat-try-again'),
                    onPressed: controller.check,
                    child: Text(l.chatTryAgain),
                  ),
                ],
              ),
            ),
          const Divider(height: 32),
          note(l.chatWhatServerKeeps),
        ],
      ),
    );
  }
}

/// Read receipts and "typing", for the whole account.
class _ChatPrivacySwitches extends ConsumerWidget {
  const _ChatPrivacySwitches();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppL10n l = context.l10n;
    final bool running = ref.watch(
      chatServiceProvider.select((ChatServiceState s) => s.running),
    );
    final ChatSettings? settings = ref.watch(chatSettingsProvider).value;
    if (!running || settings == null) return const SizedBox.shrink();
    final ChatService service = ref.read(chatServiceProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SwitchListTile(
          key: const ValueKey<String>('chat-read-receipts'),
          secondary: const Icon(Icons.done_all),
          title: Text(l.chatReadReceipts),
          subtitle: Text(l.chatReadReceiptsBody),
          value: settings.readReceipts,
          onChanged: (bool on) =>
              service.saveSettings(settings.copyWith(readReceipts: on)),
        ),
        SwitchListTile(
          key: const ValueKey<String>('chat-typing-setting'),
          secondary: const Icon(Icons.keyboard_outlined),
          title: Text(l.chatTypingSetting),
          subtitle: Text(l.chatTypingSettingBody),
          value: settings.typing,
          onChanged: (bool on) =>
              service.saveSettings(settings.copyWith(typing: on)),
        ),
        SwitchListTile(
          key: const ValueKey<String>('chat-find-contacts'),
          secondary: const Icon(Icons.contacts_outlined),
          title: Text(l.chatFindContacts),
          subtitle: Text(l.chatFindContactsBody),
          value: settings.findContacts,
          onChanged: (bool on) =>
              service.saveSettings(settings.copyWith(findContacts: on)),
        ),
      ],
    );
  }
}

/// Waking the app while it is closed: the periodic check and UnifiedPush.
class _ChatWakeTiles extends ConsumerStatefulWidget {
  const _ChatWakeTiles({required this.device});

  final int device;

  @override
  ConsumerState<_ChatWakeTiles> createState() => _ChatWakeTilesState();
}

class _ChatWakeTilesState extends ConsumerState<_ChatWakeTiles> {
  ChatWakeState? _state;
  bool _busy = false;

  ChatWake get _wake => ref.read(chatWakeProvider);

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final ChatWakeState s = await _wake.state();
      if (mounted) setState(() => _state = s);
    } on Object {
      // Shown as off.
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() => _busy = true);
    try {
      await work();
    } on Object {
      // The next start tries again.
    }
    await _read();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pickPush(ChatWakeState s) async {
    final AppL10n l = context.l10n;
    final String? picked = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: Text(l.chatPush),
        children: <Widget>[
          for (final String d in s.distributors)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(d),
              child: Text(d),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(''),
            child: Text(l.chatPushOff),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    await _run(
      () => _wake.usePush(widget.device, picked.isEmpty ? null : picked),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ChatWakeState s = _state ?? const ChatWakeState();
    final String? using = s.distributor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SwitchListTile(
          key: const ValueKey<String>('chat-wake'),
          secondary: const Icon(Icons.notifications_active_outlined),
          title: Text(l.chatWake),
          subtitle: Text(l.chatWakeBody),
          value: s.on,
          onChanged: _busy || _state == null
              ? null
              : (bool on) => _run(
                  () => on
                      ? _wake.turnOn(widget.device)
                      : _wake.turnOff(widget.device),
                ),
        ),
        ListTile(
          key: const ValueKey<String>('chat-push'),
          leading: const Icon(Icons.bolt_outlined),
          title: Text(l.chatPush),
          subtitle: Text(
            s.distributors.isEmpty
                ? l.chatPushNone
                : using != null && using.isNotEmpty
                ? l.chatPushUsing(using)
                : l.chatPushPick,
          ),
          enabled: s.on && s.distributors.isNotEmpty && !_busy,
          onTap: () => _pickPush(s),
        ),
      ],
    );
  }
}
