import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'chat_finder.dart';
import 'chat_history.dart';
import 'chat_invite_pages.dart';
import 'chat_keys_controller.dart';
import 'chat_pages.dart';
import 'chat_service.dart';

/// Why finding by number said no, in words.
String chatFindProblemText(AppL10n l, ChatFindProblem p) => switch (p) {
  ChatFindProblem.notSetUp => l.chatFindNotSetUp,
  ChatFindProblem.badNumber => l.chatFindBadNumber,
  ChatFindProblem.notAllowed => l.chatFindNotAllowed,
  ChatFindProblem.tooMany => l.chatFindTooMany,
  ChatFindProblem.wrongCode => l.chatFindWrongCode,
  ChatFindProblem.noPrivateChat => l.chatNotRunning,
  ChatFindProblem.failed => l.chatFindFailed,
};

/// Whether this account can be found by its number (null while unknown).
/// Read again whenever the screen comes back, the account changes, or
/// private chat goes off or on (turning it off on the last phone deletes
/// the listing on the server).
final FutureProvider<bool?> chatFindMeProvider =
    FutureProvider.autoDispose<bool?>((Ref ref) async {
      ref.watch(chatIdentityProvider);
      ref.watch(chatKeysProvider.select((ChatKeysState s) => (s.on, s.listed)));
      try {
        return await ref.read(chatFinderProvider).listed();
      } on ChatFindException {
        return null;
      }
    });

/// The row on private chat's settings that leads to [ChatFindMePage].
class ChatFindMeTile extends ConsumerWidget {
  const ChatFindMeTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppL10n l = context.l10n;
    final bool? on = ref.watch(chatFindMeProvider).value;
    return ListTile(
      key: const ValueKey<String>('chat-find-me'),
      leading: const Icon(Icons.person_search_outlined),
      title: Text(l.chatFindMe),
      subtitle: Text(on == true ? l.chatFindMeOn : l.chatFindMeOff),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ChatFindMePage())),
    );
  }
}

/// "Let people find me by my phone number": proving the number with a
/// one-time code, or stopping.
class ChatFindMePage extends ConsumerStatefulWidget {
  const ChatFindMePage({super.key});

  @override
  ConsumerState<ChatFindMePage> createState() => _ChatFindMePageState();
}

class _ChatFindMePageState extends ConsumerState<ChatFindMePage> {
  final TextEditingController _number = TextEditingController();
  final TextEditingController _code = TextEditingController();

  /// The number a code went to; null before one was sent.
  String? _sentTo;
  bool _busy = false;
  String? _error;

  ChatFinder get _finder => ref.read(chatFinderProvider);

  @override
  void initState() {
    super.initState();
    // The SIM's own number, when it gives one.
    ref
        .read(ownNumbersProvider.future)
        .then((List<OwnNumber> own) {
          if (!mounted || _number.text.isNotEmpty) return;
          for (final OwnNumber n in own) {
            if (n.number.isNotEmpty) {
              _number.text = n.number;
              break;
            }
          }
        })
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    _number.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on ChatFindException catch (e) {
      if (mounted) {
        setState(() => _error = chatFindProblemText(context.l10n, e.problem));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(() async {
    final String? number = chatE164(_number.text);
    if (number == null) {
      throw const ChatFindException(ChatFindProblem.badNumber);
    }
    await _finder.sendCode(number);
    if (mounted) setState(() => _sentTo = number);
  });

  Future<void> _check() => _run(() async {
    final String? number = _sentTo;
    final String code = _code.text.trim();
    if (number == null) return;
    if (code.isEmpty) throw const ChatFindException(ChatFindProblem.wrongCode);
    await _finder.checkCode(number, code);
    ref.invalidate(chatFindMeProvider);
    if (mounted) {
      setState(() {
        _sentTo = null;
        _code.clear();
      });
    }
  });

  Future<void> _stop() => _run(() async {
    await _finder.remove();
    ref.invalidate(chatFindMeProvider);
  });

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final AsyncValue<bool?> listed = ref.watch(chatFindMeProvider);
    final String? error = _error;
    final String? sentTo = _sentTo;
    final List<Widget> errorText = <Widget>[
      if (error != null) ...<Widget>[
        const SizedBox(height: 12),
        Text(
          error,
          key: const ValueKey<String>('chat-find-error'),
          style: TextStyle(color: theme.colorScheme.error),
        ),
      ],
    ];
    final List<Widget> body;
    if (listed.isLoading && !listed.hasValue) {
      body = <Widget>[const Center(child: CircularProgressIndicator())];
    } else if (listed.value == true) {
      body = <Widget>[
        Text(
          l.chatFindMeListed,
          key: const ValueKey<String>('chat-find-me-listed'),
        ),
        const SizedBox(height: 24),
        OutlinedButton(
          key: const ValueKey<String>('chat-find-me-stop'),
          onPressed: _busy ? null : _stop,
          child: Text(l.chatFindMeStop),
        ),
        ...errorText,
      ];
    } else {
      body = <Widget>[
        Text(l.chatFindMeIntro),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey<String>('chat-find-me-number'),
          controller: _number,
          enabled: sentTo == null,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: l.chatFindMeNumber),
        ),
        if (sentTo == null) ...<Widget>[
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey<String>('chat-find-me-send'),
            onPressed: _busy ? null : _send,
            child: Text(l.chatFindMeSend),
          ),
        ] else ...<Widget>[
          const SizedBox(height: 16),
          Text(l.chatFindMeCodeSent(sentTo)),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey<String>('chat-find-me-code'),
            controller: _code,
            keyboardType: TextInputType.number,
            autofillHints: const <String>[AutofillHints.oneTimeCode],
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l.chatFindMeCode),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey<String>('chat-find-me-check'),
            onPressed: _busy ? null : _check,
            child: Text(l.chatFindMeCheck),
          ),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _sentTo = null),
            child: Text(l.chatFindMeOtherNumber),
          ),
        ],
        ...errorText,
        const SizedBox(height: 24),
        Text(l.chatFindMeLimits, style: theme.textTheme.bodySmall),
      ];
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.chatFindMe)),
      body: ZtReadableListView(
        padding: const EdgeInsets.all(16),
        children: body,
      ),
    );
  }
}

/// "Find by phone number": looks someone up among people who let others
/// find them, and starts the chat.
class ChatFindNumberPage extends ConsumerStatefulWidget {
  const ChatFindNumberPage({super.key, this.number});

  /// A number another app (ZT Contacts' "Message securely") handed over:
  /// it is filled in and looked up at once.
  final String? number;

  @override
  ConsumerState<ChatFindNumberPage> createState() => _ChatFindNumberPageState();
}

class _ChatFindNumberPageState extends ConsumerState<ChatFindNumberPage> {
  final TextEditingController _number = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _notFound = false;

  @override
  void initState() {
    super.initState();
    final String? given = widget.number;
    if (given != null && given.trim().isNotEmpty) {
      _number.text = given.trim();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _find();
      });
    }
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final AppL10n l = context.l10n;
    final String? number = chatE164(_number.text);
    setState(() {
      _error = null;
      _notFound = false;
    });
    if (number == null) {
      setState(() => _error = l.chatFindBadNumber);
      return;
    }
    setState(() => _busy = true);
    try {
      final ChatService service = ref.read(chatServiceProvider.notifier);
      final String? name = ref.read(nameBookProvider).nameOf(number);
      // Found before through ZT Contacts: no lookup needed.
      final String? known = await service.knownNumber(number);
      final ChatPeer? peer = known != null
          ? await service.meet(known, name: name)
          : await service.findByNumber(number, name: name);
      if (!mounted) return;
      if (peer == null) {
        setState(() => _notFound = true);
        return;
      }
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ChatThreadPage(peer: peer.userId, name: peer.name),
        ),
      );
    } on ChatFindException catch (e) {
      if (mounted) setState(() => _error = chatFindProblemText(l, e.problem));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final String? error = _error;
    return Scaffold(
      appBar: AppBar(title: Text(l.chatFindNumber)),
      body: ZtReadableListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(l.chatFindNumberIntro),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey<String>('chat-find-number'),
            controller: _number,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l.chatFindMeNumber),
            onSubmitted: (_) => _find(),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey<String>('chat-find-number-go'),
            onPressed: _busy ? null : _find,
            child: Text(l.chatFindNumberGo),
          ),
          if (_notFound) ...<Widget>[
            const SizedBox(height: 16),
            Text(
              l.chatFindNumberNone,
              key: const ValueKey<String>('chat-find-none'),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey<String>('chat-find-invite'),
                onPressed: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => const ChatMyInvitePage(),
                  ),
                ),
                icon: const Icon(Icons.qr_code),
                label: Text(l.chatMyInvite),
              ),
            ),
          ],
          if (error != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              error,
              key: const ValueKey<String>('chat-find-error'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}
