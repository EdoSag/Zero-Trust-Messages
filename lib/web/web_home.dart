import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';

import '../web_link/web_link_protocol.dart';
import 'web_session.dart';

/// What is open on the right: a text conversation or a private chat.
@immutable
class WebOpen {
  const WebOpen.sms(int this.threadId, this.to, this.title) : peer = null;
  const WebOpen.chat(String this.peer, this.title)
    : threadId = null,
      to = const <String>[];

  /// A text to someone with no conversation yet.
  const WebOpen.fresh(this.to, this.title) : threadId = null, peer = null;

  final int? threadId;
  final List<String> to;
  final String? peer;
  final String title;

  bool get isChat => peer != null;

  @override
  bool operator ==(Object other) =>
      other is WebOpen &&
      other.threadId == threadId &&
      other.peer == peer &&
      other.to.join(',') == to.join(',');

  @override
  int get hashCode => Object.hash(threadId, peer, to.join(','));
}

String _time(BuildContext context, int at) {
  final DateTime when = DateTime.fromMillisecondsSinceEpoch(at);
  final DateTime now = DateTime.now();
  final String locale = Localizations.localeOf(context).toLanguageTag();
  if (when.year == now.year && when.month == now.month && when.day == now.day) {
    return DateFormat.Hm(locale).format(when);
  }
  if (when.year == now.year) return DateFormat.MMMd(locale).format(when);
  return DateFormat.yMMMd(locale).format(when);
}

List<Map<String, Object?>> _maps(Object? list) => <Map<String, Object?>>[
  if (list is List)
    for (final Object? item in list)
      if (item is Map) item.cast<String, Object?>(),
];

/// The web companion once signed in: conversations on one side, the open
/// one on the other. Everything shown comes from the phone when asked,
/// and nothing is kept in the browser.
class WebHomePage extends ConsumerStatefulWidget {
  const WebHomePage({super.key});

  @override
  ConsumerState<WebHomePage> createState() => _WebHomePageState();
}

class _WebHomePageState extends ConsumerState<WebHomePage> {
  bool _chats = false;
  WebOpen? _open;

  Future<void> _newText() async {
    final AppL10n l = context.l10n;
    final TextEditingController number = TextEditingController();
    final String? to = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(l.webNewText),
        content: TextField(
          key: const ValueKey<String>('web-new-number'),
          controller: number,
          autofocus: true,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: l.webNumber),
          onSubmitted: (String v) => Navigator.of(context).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          TextButton(
            key: const ValueKey<String>('web-new-ok'),
            onPressed: () => Navigator.of(context).pop(number.text),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      ),
    );
    final String cleaned = (to ?? '').trim();
    if (cleaned.isEmpty || cleaned.length > 40 || !mounted) return;
    setState(() => _open = WebOpen.fresh(<String>[cleaned], cleaned));
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final WebSessionState session = ref.watch(webSessionProvider);
    final bool wide = MediaQuery.sizeOf(context).width >= 760;
    final WebOpen? open = _open;

    final Widget list = Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: SegmentedButton<bool>(
            key: const ValueKey<String>('web-tabs'),
            showSelectedIcon: false,
            segments: <ButtonSegment<bool>>[
              ButtonSegment<bool>(
                value: false,
                icon: const Icon(Icons.sms_outlined),
                label: Text(l.webTexts),
              ),
              ButtonSegment<bool>(
                value: true,
                icon: const Icon(Icons.lock_outline),
                label: Text(l.webChats),
              ),
            ],
            selected: <bool>{_chats},
            onSelectionChanged: (Set<bool> v) =>
                setState(() => _chats = v.first),
          ),
        ),
        Expanded(
          child: _ConversationList(
            key: ValueKey<bool>(_chats),
            chats: _chats,
            open: open,
            onOpen: (WebOpen o) => setState(() => _open = o),
          ),
        ),
      ],
    );

    final Widget? thread = open == null
        ? null
        : _Thread(
            key: ValueKey<WebOpen>(open),
            open: open,
            onBack: wide ? null : () => setState(() => _open = null),
            onThread: (int id) =>
                setState(() => _open = WebOpen.sms(id, open.to, open.title)),
          );

    return Scaffold(
      appBar: AppBar(
        title: const Text('ZT Messages'),
        actions: <Widget>[
          if (!_chats && session.link == WebPhoneLink.there)
            IconButton(
              key: const ValueKey<String>('web-new-text'),
              tooltip: l.webNewText,
              icon: const Icon(Icons.edit_outlined),
              onPressed: _newText,
            ),
          IconButton(
            key: const ValueKey<String>('web-settings'),
            tooltip: l.webSettings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const _WebSettings()),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          _PhoneBar(session: session),
          Expanded(
            child: wide
                ? Row(
                    children: <Widget>[
                      SizedBox(width: 340, child: list),
                      const VerticalDivider(width: 1),
                      Expanded(
                        child:
                            thread ??
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Text(
                                      l.webPick,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 8),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 420,
                                      ),
                                      child: Text(
                                        l.webThroughPhone,
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      ),
                    ],
                  )
                : thread ?? list,
          ),
        ],
      ),
    );
  }
}

class _WebSettings extends StatelessWidget {
  const _WebSettings();

  @override
  Widget build(BuildContext context) => ZtSettingsPage(
    showSyncStatus: false,
    showOtherApps: false,
    onSignedOut: () =>
        Navigator.of(context).popUntil((Route<dynamic> r) => r.isFirst),
    privacyPolicyUrl: Uri.parse('https://zerotrust.bz/privacy/'),
    termsUrl: Uri.parse('https://zerotrust.bz/terms/'),
    supportUrl: Uri.parse('https://zerotrust.bz/support/'),
  );
}

/// Says whether the phone answers, and what to do when it doesn't.
class _PhoneBar extends ConsumerWidget {
  const _PhoneBar({required this.session});

  final WebSessionState session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppL10n l = context.l10n;
    final ColorScheme colors = Theme.of(context).colorScheme;
    switch (session.link) {
      case WebPhoneLink.there:
        return Container(
          key: const ValueKey<String>('web-phone-there'),
          width: double.infinity,
          color: colors.surfaceContainerHighest,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: <Widget>[
              Icon(Icons.smartphone, size: 16, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  session.name.isEmpty
                      ? l.webPhoneThereNoName
                      : l.webPhoneThere(session.name),
                  style: Theme.of(context).textTheme.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
      case WebPhoneLink.connecting:
        return Container(
          key: const ValueKey<String>('web-phone-connecting'),
          width: double.infinity,
          color: colors.surfaceContainerHighest,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Text(
            l.webPhoneConnecting,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        );
      case WebPhoneLink.away:
        return Container(
          key: const ValueKey<String>('web-phone-away'),
          width: double.infinity,
          color: colors.errorContainer,
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: <Widget>[
              Icon(Icons.phonelink_erase, color: colors.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l.webPhoneAway,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                    Text(
                      l.webPhoneAwayHelp,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const ValueKey<String>('web-try-again'),
                onPressed: () => ref.read(webSessionProvider.notifier).hello(),
                child: Text(l.webTryAgain),
              ),
            ],
          ),
        );
    }
  }
}

class _ConversationList extends ConsumerStatefulWidget {
  const _ConversationList({
    super.key,
    required this.chats,
    required this.open,
    required this.onOpen,
  });

  final bool chats;
  final WebOpen? open;
  final ValueChanged<WebOpen> onOpen;

  @override
  ConsumerState<_ConversationList> createState() => _ConversationListState();
}

class _ConversationListState extends ConsumerState<_ConversationList> {
  List<Map<String, Object?>>? _items;
  String? _problem;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final int asked = ++_asked;
    final AppL10n l = context.l10n;
    try {
      final Map<String, Object?> r = await ref
          .read(webSessionProvider.notifier)
          .ask(widget.chats ? WebLinkOps.chatList : WebLinkOps.smsList);
      if (!mounted || asked != _asked) return;
      setState(() {
        _items = _maps(r['items']);
        _problem = null;
      });
    } on WebLinkRefused catch (e) {
      if (!mounted || asked != _asked) return;
      setState(() {
        _items = const <Map<String, Object?>>[];
        _problem = e.why == WebLinkErrors.noChat
            ? l.webNoChat
            : l.webCouldntLoad;
      });
    } on WebLinkNoAnswer {
      // The bar at the top says the phone is away.
    }
  }

  String _chatLine(AppL10n l, Map<String, Object?> last) {
    if (last['gone'] == true) return l.webDeleted;
    return switch (last['kind']) {
      'picture' => l.webPicture,
      'video' => l.webVideo,
      'voice' => l.webVoice,
      'file' => l.webFile,
      'unknown' => '',
      _ => '${last['text'] ?? ''}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    ref.listen(
      webSessionProvider.select(
        (WebSessionState s) => widget.chats ? s.chats : s.sms,
      ),
      (_, _) => _load(),
    );
    final WebSessionState session = ref.watch(webSessionProvider);
    final List<Map<String, Object?>>? items = _items;
    if (items == null) {
      return session.link == WebPhoneLink.away
          ? const SizedBox.shrink()
          : const Center(child: CircularProgressIndicator());
    }
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _problem ??
                (widget.chats
                    ? l.webNoChats
                    : session.canRead
                    ? l.webNoTexts
                    : l.webNeedsRead),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (BuildContext context, int i) {
        final Map<String, Object?> item = items[i];
        final String title;
        final String line;
        final int at;
        final WebOpen target;
        if (widget.chats) {
          final Map<String, Object?> last = item['last'] is Map
              ? (item['last']! as Map).cast<String, Object?>()
              : const <String, Object?>{};
          title = '${item['name'] ?? ''}';
          line = _chatLine(l, last);
          at = last['at'] is int ? last['at']! as int : 0;
          target = WebOpen.chat('${item['peer']}', title);
        } else {
          final List<String> to = <String>[
            if (item['to'] is List)
              for (final Object? a in item['to']! as List) '$a',
          ];
          final List<Object?> names = item['names'] is List
              ? item['names']! as List<Object?>
              : const <Object?>[];
          title = <String>[
            for (int n = 0; n < to.length; n++)
              n < names.length && names[n] is String
                  ? names[n]! as String
                  : to[n],
          ].join(', ');
          line = '${item['text'] ?? ''}';
          at = item['at'] is int ? item['at']! as int : 0;
          target = WebOpen.sms(item['id']! as int, to, title);
        }
        final int unread = item['unread'] is int ? item['unread']! as int : 0;
        return ListTile(
          key: ValueKey<String>(
            widget.chats ? 'web-chat-${item['peer']}' : 'web-sms-${item['id']}',
          ),
          selected: widget.open == target,
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: unread > 0
                ? const TextStyle(fontWeight: FontWeight.w700)
                : null,
          ),
          subtitle: Text(line, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              if (at > 0)
                Text(
                  _time(context, at),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (unread > 0) Badge(label: Text('$unread')),
            ],
          ),
          onTap: () => widget.onOpen(target),
        );
      },
    );
  }
}

class _Thread extends ConsumerStatefulWidget {
  const _Thread({
    super.key,
    required this.open,
    required this.onBack,
    required this.onThread,
  });

  final WebOpen open;
  final VoidCallback? onBack;

  /// A first text made the conversation: this is its id.
  final ValueChanged<int> onThread;

  @override
  ConsumerState<_Thread> createState() => _ThreadState();
}

class _ThreadState extends ConsumerState<_Thread> {
  final TextEditingController _words = TextEditingController();
  final ScrollController _scroll = ScrollController();
  List<Map<String, Object?>>? _items;
  bool _more = false;
  bool _sending = false;
  bool _failed = false;
  int _asked = 0;

  /// The newest message from the other side that was marked read.
  Object? _readUpTo;

  WebSession get _session => ref.read(webSessionProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(read: true));
  }

  @override
  void dispose() {
    _words.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<Map<String, Object?>> _page({int? before, int? skip}) {
    final WebOpen open = widget.open;
    return open.isChat
        ? _session.ask(WebLinkOps.chatThread, <String, Object?>{
            'peer': open.peer,
            'skip': ?skip,
          })
        : _session.ask(WebLinkOps.smsThread, <String, Object?>{
            'id': open.threadId,
            'before': ?before,
          });
  }

  Future<void> _load({bool read = false}) async {
    final WebOpen open = widget.open;
    if (!mounted) return;
    if (!open.isChat && open.threadId == null) {
      setState(() => _items = const <Map<String, Object?>>[]);
      return;
    }
    final int asked = ++_asked;
    try {
      final Map<String, Object?> r = await _page();
      if (!mounted || asked != _asked) return;
      final List<Map<String, Object?>> newest = _maps(r['items']);
      // Only the newest page is kept: an earlier one shown before may
      // hold a message that was changed or deleted since.
      setState(() {
        _items = newest;
        _more = r['more'] == true;
        _failed = false;
      });
      // What is on screen has been read: said once for each new arrival,
      // so the phone's own news of it doesn't start a loop.
      Object? arrived;
      for (final Map<String, Object?> m in newest) {
        if (m['mine'] != true) arrived = m['id'];
      }
      if (read || (arrived != null && arrived != _readUpTo)) {
        _readUpTo = arrived;
        _session
            .ask(
              open.isChat ? WebLinkOps.chatRead : WebLinkOps.smsRead,
              open.isChat
                  ? <String, Object?>{'peer': open.peer}
                  : <String, Object?>{'id': open.threadId},
            )
            .then((_) {}, onError: (Object _) {});
      }
    } on WebLinkRefused {
      if (!mounted || asked != _asked) return;
      setState(() {
        _items ??= const <Map<String, Object?>>[];
        _failed = true;
      });
    } on WebLinkNoAnswer {
      // The bar at the top says the phone is away.
    }
  }

  Future<void> _earlier() async {
    final List<Map<String, Object?>> shown = _items ?? const [];
    if (shown.isEmpty) return;
    try {
      final Map<String, Object?> r = widget.open.isChat
          ? await _page(skip: shown.length)
          : await _page(before: shown.first['at']! as int);
      if (!mounted) return;
      final Set<Object?> ids = <Object?>{
        for (final Map<String, Object?> m in shown) m['id'],
      };
      setState(() {
        _items = <Map<String, Object?>>[
          for (final Map<String, Object?> m in _maps(r['items']))
            if (!ids.contains(m['id'])) m,
          ...?_items,
        ];
        _more = r['more'] == true;
      });
    } on Object {
      // Stays as it is; the button can be pressed again.
    }
  }

  Future<void> _send() async {
    final String text = _words.text.trim();
    if (text.isEmpty || _sending) return;
    final WebOpen open = widget.open;
    final AppL10n l = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    try {
      if (open.isChat) {
        await _session.ask(WebLinkOps.chatSend, <String, Object?>{
          'peer': open.peer,
          'text': text,
        });
      } else {
        final Map<String, Object?> r = await _session.ask(
          WebLinkOps.smsSend,
          <String, Object?>{'to': open.to, 'text': text},
          const Duration(seconds: 30),
        );
        if (open.threadId == null && r['id'] is int) {
          _words.clear();
          widget.onThread(r['id']! as int);
          return;
        }
      }
      if (!mounted) return;
      _words.clear();
      await _load();
    } on WebLinkRefused catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              e.why == WebLinkErrors.notDefault
                  ? l.webNotDefault
                  : e.why == WebLinkErrors.noChat
                  ? l.webNoChat
                  : l.webCouldntSend,
            ),
          ),
        );
    } on WebLinkNoAnswer {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.webCouldntSend)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final WebOpen open = widget.open;
    ref.listen(
      webSessionProvider.select(
        (WebSessionState s) => open.isChat ? s.chats : s.sms,
      ),
      (_, _) => _load(),
    );
    final WebSessionState session = ref.watch(webSessionProvider);
    final List<Map<String, Object?>>? items = _items;
    final bool canWrite =
        session.link == WebPhoneLink.there && (open.isChat || session.canSend);
    return Column(
      children: <Widget>[
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: ListTile(
            leading: widget.onBack == null
                ? null
                : IconButton(
                    key: const ValueKey<String>('web-back'),
                    tooltip: l.webBack,
                    icon: const BackButtonIcon(),
                    onPressed: widget.onBack,
                  ),
            title: Text(
              open.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: open.isChat || open.to.join(', ') == open.title
                ? null
                : Text(open.to.join(', '), textDirection: TextDirection.ltr),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: items == null
              ? const Center(child: CircularProgressIndicator())
              : _failed && items.isEmpty
              ? Center(child: Text(l.webCouldntLoad))
              : ListView.builder(
                  controller: _scroll,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  itemCount: items.length + (_more ? 1 : 0),
                  itemBuilder: (BuildContext context, int i) {
                    if (i == items.length) {
                      return Center(
                        child: TextButton(
                          key: const ValueKey<String>('web-earlier'),
                          onPressed: _earlier,
                          child: Text(l.webEarlier),
                        ),
                      );
                    }
                    return _Bubble(
                      message: items[items.length - 1 - i],
                      open: open,
                    );
                  },
                ),
        ),
        if (!open.isChat &&
            session.link == WebPhoneLink.there &&
            !session.canSend)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              l.webNotDefault,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('web-words'),
                  controller: _words,
                  enabled: canWrite,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 4000,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: l.webWrite,
                    counterText: '',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                key: const ValueKey<String>('web-send'),
                tooltip: l.webSend,
                onPressed: canWrite && !_sending ? _send : null,
                icon: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.open});

  final Map<String, Object?> message;
  final WebOpen open;

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool mine = message['mine'] == true;
    final Color ink = mine ? colors.onPrimaryContainer : colors.onSurface;
    final String text = '${message['text'] ?? ''}';
    final String state = '${message['state'] ?? ''}';
    final Object? from = open.isChat ? message['from'] : message['name'];
    final String who = from is String && from.isNotEmpty
        ? from
        : (!open.isChat && message['from'] is String
              ? message['from']! as String
              : '');
    final List<Widget> inside = <Widget>[
      if (!mine && who.isNotEmpty)
        Text(
          who,
          style: theme.textTheme.labelSmall?.copyWith(color: colors.primary),
        ),
      if (message['subject'] is String)
        Text(
          message['subject']! as String,
          style: theme.textTheme.titleSmall?.copyWith(color: ink),
        ),
    ];
    if (message['gone'] == true) {
      inside.add(
        Text(
          l.webDeleted,
          style: TextStyle(color: ink, fontStyle: FontStyle.italic),
        ),
      );
    } else if (message['kind'] == 'unknown') {
      inside.add(
        Text(
          l.webNewer,
          style: TextStyle(color: ink, fontStyle: FontStyle.italic),
        ),
      );
    } else {
      if (message['waiting'] == true) {
        inside.add(Text(l.webWaiting, style: TextStyle(color: ink)));
      }
      for (final Map<String, Object?> file in _maps(message['files'])) {
        inside.add(
          _WebFile(
            key: ValueKey<String>('web-part-${file['part']}'),
            type: '${file['type'] ?? ''}',
            name: '${file['name'] ?? ''}',
            ink: ink,
            ask: <String, Object?>{'part': file['part']},
            op: WebLinkOps.smsPicture,
          ),
        );
      }
      if (message['file'] is Map) {
        final Map<String, Object?> file = (message['file']! as Map)
            .cast<String, Object?>();
        inside.add(
          _WebFile(
            key: ValueKey<String>('web-media-${message['id']}'),
            type: '${file['mime'] ?? ''}',
            name: '${file['name'] ?? ''}',
            kind: '${message['kind']}',
            ink: ink,
            ask: <String, Object?>{'peer': open.peer, 'id': message['id']},
            op: WebLinkOps.chatMedia,
          ),
        );
      }
      if (text.isNotEmpty) {
        inside.add(SelectableText(text, style: TextStyle(color: ink)));
      }
    }
    final List<Object?> reactions = message['reactions'] is List
        ? message['reactions']! as List<Object?>
        : const <Object?>[];
    final int at = message['at'] is int ? message['at']! as int : 0;
    final String status = state == 'failed'
        ? l.webNotSent
        : state == 'sending'
        ? l.webSending
        : '';
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: mine
                      ? colors.primaryContainer
                      : colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: inside,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  <String>[
                    if (reactions.isNotEmpty) reactions.join(' '),
                    if (at > 0) _time(context, at),
                    if (message['edited'] == true) '✎',
                    if (status.isNotEmpty) status,
                  ].join('  '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: state == 'failed' ? colors.error : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A picture or another file in a message. A picture is fetched from the
/// phone when asked for; anything else is named, to be opened on the
/// phone.
class _WebFile extends ConsumerStatefulWidget {
  const _WebFile({
    super.key,
    required this.type,
    required this.name,
    required this.ink,
    required this.ask,
    required this.op,
    this.kind,
  });

  final String type;
  final String name;
  final String? kind;
  final Color ink;
  final String op;
  final Map<String, Object?> ask;

  @override
  ConsumerState<_WebFile> createState() => _WebFileState();
}

class _WebFileState extends ConsumerState<_WebFile> {
  Uint8List? _bytes;
  bool _loading = false;
  String? _problem;

  bool get _isPicture =>
      widget.kind == 'picture' ||
      (widget.kind == null && widget.type.startsWith('image/'));

  Future<void> _show() async {
    final AppL10n l = context.l10n;
    setState(() {
      _loading = true;
      _problem = null;
    });
    try {
      final Map<String, Object?> r = await ref
          .read(webSessionProvider.notifier)
          .ask(widget.op, widget.ask, const Duration(seconds: 40));
      final Uint8List bytes = base64.decode('${r['data']}');
      if (mounted) setState(() => _bytes = bytes);
    } on WebLinkRefused catch (e) {
      if (mounted) {
        setState(
          () => _problem = e.why == WebLinkErrors.tooBig
              ? l.webTooBig
              : l.webCouldntLoad,
        );
      }
    } on Object {
      if (mounted) setState(() => _problem = l.webCouldntLoad);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final Uint8List? bytes = _bytes;
    if (bytes != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.memory(
            bytes,
            width: 360,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) =>
                Text(l.webCouldntLoad, style: TextStyle(color: widget.ink)),
          ),
        ),
      );
    }
    final String label = switch (widget.kind) {
      'video' => l.webVideo,
      'voice' => l.webVoice,
      'file' => l.webFile,
      'picture' => l.webPicture,
      _ =>
        widget.type.startsWith('image/')
            ? l.webPicture
            : widget.type.startsWith('video/')
            ? l.webVideo
            : widget.type.startsWith('audio/')
            ? l.webVoice
            : l.webFile,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            _isPicture ? Icons.image_outlined : Icons.attach_file,
            color: widget.ink,
            size: 20,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  widget.name.isEmpty || _isPicture
                      ? label
                      : '$label: ${widget.name}',
                  style: TextStyle(color: widget.ink),
                ),
                if (_problem != null)
                  Text(
                    _problem!,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: widget.ink),
                  )
                else if (!_isPicture)
                  Text(
                    l.webOnPhone,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: widget.ink),
                  ),
              ],
            ),
          ),
          if (_isPicture) ...<Widget>[
            const SizedBox(width: 8),
            _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(onPressed: _show, child: Text(l.webShowPicture)),
          ],
        ],
      ),
    );
  }
}
