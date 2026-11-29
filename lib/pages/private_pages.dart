import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/private/private_controller.dart';
import 'package:zerotrust_messages/private/private_texts.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';
import 'package:zerotrust_messages/util/when.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';

/// What to say when a conversation couldn't be made private, or not
/// private. Null when it worked.
String? privateResultText(AppL10n l, PrivateResult result) => switch (result) {
  PrivateResult.done => null,
  PrivateResult.needsDefault => l.privateNeedsDefault,
  PrivateResult.offline => l.privateOfflineNothing,
  PrivateResult.storageFull => l.privateFullNothing,
  PrivateResult.tooManyPhones => l.privateTooManyPhones,
  PrivateResult.failed => l.privateFailed,
};

/// The page for a conversation that is opened by who it is with (a new
/// message, a link from another app): the private one when that person's
/// texts are private.
Widget conversationPage(
  PrivateState private,
  List<String> addresses, {
  String initialBody = '',
}) => addresses.length == 1 && private.isPrivate(addresses.first)
    ? PrivateThreadPage(address: addresses.first, initialBody: initialBody)
    : ThreadPage(addresses: addresses, initialBody: initialBody);

/// Shown while a conversation's texts are moved in or out: it can take a
/// while for years of texts, and must not be interrupted by a tap.
class MovingTextsDialog extends ConsumerWidget {
  const MovingTextsDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int moved = ref.watch(
      privateProvider.select((PrivateState s) => s.moved),
    );
    return PopScope(
      canPop: false,
      child: AlertDialog(
        key: const ValueKey<String>('moving-texts'),
        content: Row(
          children: <Widget>[
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Text(
                moved > 0
                    ? context.l10n.movingTextsCount(moved)
                    : context.l10n.movingTexts,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Runs [work] behind [MovingTextsDialog].
Future<T> whileMovingTexts<T>(
  BuildContext context,
  Future<T> Function() work,
) async {
  final NavigatorState navigator = Navigator.of(context, rootNavigator: true);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const MovingTextsDialog(),
    ),
  );
  try {
    return await work();
  } finally {
    navigator.pop();
  }
}

/// The private conversations: the people whose texts are kept in the
/// account's encrypted items and not in Android's message store.
class PrivatePage extends ConsumerStatefulWidget {
  const PrivatePage({super.key});

  @override
  ConsumerState<PrivatePage> createState() => _PrivatePageState();
}

class _PrivatePageState extends ConsumerState<PrivatePage> {
  late final SmsPlatform _platform = ref.read(smsPlatformProvider);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _shown);
    WidgetsBinding.instance.addPostFrameCallback((_) => _shown());
  }

  /// On screen: a new private text needs no notification, and what
  /// other phones did is fetched.
  void _shown() {
    if (!mounted) return;
    _platform.setPrivateVisible(true).ignore();
    ref.read(privateProvider.notifier).refresh().ignore();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _platform.setPrivateVisible(false).ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PrivateState s = ref.watch(privateProvider);
    final NameBook names = ref.watch(nameBookProvider);
    final ThemeData theme = Theme.of(context);
    final DateTime now = DateTime.now();
    final String? problem = switch (s.problem) {
      PrivateProblem.offline => context.l10n.privateOffline,
      PrivateProblem.storageFull => context.l10n.privateStorageFull,
      PrivateProblem.failed => context.l10n.privateFailed,
      PrivateProblem.none => null,
    };
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.private)),
      body: Column(
        children: <Widget>[
          if (problem != null && s.loaded)
            Material(
              key: const ValueKey<String>('private-problem'),
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        problem,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: !s.loaded
                ? problem != null
                      ? EmptyNote(icon: Icons.cloud_off_outlined, text: problem)
                      : const Center(child: CircularProgressIndicator())
                : s.people.isEmpty
                ? const _NoPrivate()
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: s.people.length + 1,
                    itemBuilder: (BuildContext context, int i) {
                      if (i == s.people.length) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: Text(
                            context.l10n.privateLimits,
                            key: const ValueKey<String>('private-limits'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        );
                      }
                      final PrivatePerson p = s.people[i];
                      final String title =
                          names.nameOf(p.address) ?? ltr(p.address);
                      final DateTime? newest = p.newest;
                      return ListTile(
                        key: ValueKey<String>('private-${p.key}'),
                        leading: ContactAvatar(label: title),
                        title: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: p.unread
                              ? const TextStyle(fontWeight: FontWeight.w700)
                              : null,
                        ),
                        subtitle: Text(
                          p.failed
                              ? context.l10n.notSent
                              : p.preview.isEmpty
                              ? context.l10n.noPrivateTexts
                              : p.preview
                                    .replaceAll(RegExp(r'\s+'), ' ')
                                    .trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: p.failed
                              ? TextStyle(color: theme.colorScheme.error)
                              : p.unread
                              ? TextStyle(
                                  color: theme.colorScheme.onSurface,
                                  fontWeight: FontWeight.w600,
                                )
                              : null,
                        ),
                        trailing: newest == null
                            ? null
                            : Text(
                                rowLabel(context, newest, now),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  PrivateThreadPage(address: p.address),
                            ),
                          );
                          // Back on this page: still on screen.
                          _shown();
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Nobody is private yet: what it is, how to start, and what it doesn't
/// do.
class _NoPrivate extends StatelessWidget {
  const _NoPrivate();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color soft = theme.colorScheme.onSurfaceVariant;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.lock_outline, size: 48, color: soft),
            const SizedBox(height: 12),
            Text(
              context.l10n.privateEmpty,
              key: const ValueKey<String>('no-private'),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.privateEmptyBody,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: soft),
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.privateLimits,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: soft),
            ),
          ],
        ),
      ),
    );
  }
}

/// One private conversation: its texts from the account's encrypted
/// items, oldest at the top, and the box to write the next one.
class PrivateThreadPage extends ConsumerStatefulWidget {
  const PrivateThreadPage({
    super.key,
    required this.address,
    this.initialBody = '',
  });

  /// Who it is with.
  final String address;

  /// Text another app handed over, put in the box (never sent by itself).
  final String initialBody;

  @override
  ConsumerState<PrivateThreadPage> createState() => _PrivateThreadPageState();
}

class _PrivateThreadPageState extends ConsumerState<PrivateThreadPage> {
  /// A text handed to the phone that long ago without an answer didn't
  /// go out.
  static const Duration _giveUp = Duration(minutes: 10);

  late final SmsPlatform _platform = ref.read(smsPlatformProvider);
  late final TextEditingController _text = TextEditingController(
    text: widget.initialBody,
  );
  late final AppLifecycleListener _lifecycle;
  late final String _key = PhoneNumbers.lookupKey(widget.address);

  /// Oldest first. Null until the first read.
  List<PrivateText>? _texts;
  bool _sending = false;
  bool _loading = false;
  bool _again = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _shown);
    WidgetsBinding.instance.addPostFrameCallback((_) => _shown());
  }

  void _shown() {
    if (!mounted) return;
    _platform.setPrivateVisible(true).ignore();
    // The phone may have become the default Messages app, or stopped
    // being it, in Android's settings.
    ref.invalidate(defaultSmsAppProvider);
    _load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _text.dispose();
    _platform.setPrivateVisible(false).ignore();
    super.dispose();
  }

  /// Reads the texts again. One read at a time: a change that comes
  /// during a read is taken by another read right after it.
  Future<void> _load() async {
    if (_loading) {
      _again = true;
      return;
    }
    _loading = true;
    try {
      do {
        _again = false;
        final PrivateController controller = ref.read(privateProvider.notifier);
        final List<PrivateText> texts = await controller.texts(_key);
        if (!mounted) return;
        setState(() => _texts = texts);
        // On screen: read.
        controller.markRead(_key).ignore();
      } while (_again && mounted);
    } finally {
      _loading = false;
    }
  }

  void _say(String words) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(words)));
  }

  Future<void> _send() async {
    final String body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    _text.clear();
    final bool ok = await _platform.send(widget.address, body);
    if (!mounted) return;
    setState(() => _sending = false);
    if (!ok) {
      // Not handed to the phone: the words go back in the box.
      if (_text.text.isEmpty) _text.text = body;
      _say(context.l10n.couldntSend);
    }
  }

  Future<void> _copy(PrivateText t) async {
    final bool? copy = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.copy_outlined),
          title: Text(sheet.l10n.copy),
          onTap: () => Navigator.of(sheet).pop(true),
        ),
      ),
    );
    if (copy != true || !mounted) return;
    await Clipboard.setData(ClipboardData(text: t.body));
    if (mounted) _say(context.l10n.copied);
  }

  Future<bool> _ask(String title, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (BuildContext d) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(d).pop(false),
              child: Text(d.l10n.cancel),
            ),
            TextButton(
              key: const ValueKey<String>('private-yes'),
              onPressed: () => Navigator.of(d).pop(true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _makeOpen(String title) async {
    if (!await _platform.isDefaultSmsApp()) {
      if (mounted) showNeedsDefault(context, ref);
      return;
    }
    if (!mounted) return;
    final AppL10n l = context.l10n;
    if (!await _ask(
      l.makeNotPrivateQuestion(title),
      l.makeNotPrivateBody,
      l.makeNotPrivate,
    )) {
      return;
    }
    if (!mounted) return;
    final PrivateResult result = await whileMovingTexts(
      context,
      () => ref.read(privateProvider.notifier).makeOpen(_key),
    );
    if (!mounted) return;
    final String? problem = privateResultText(l, result);
    if (problem != null) {
      _say(problem);
      return;
    }
    // It is an ordinary conversation again.
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ThreadPage(addresses: <String>[widget.address]),
      ),
    );
  }

  Future<void> _delete(String title) async {
    final AppL10n l = context.l10n;
    if (!await _ask(
      l.deleteConversationQuestion(title),
      l.deletePrivateBody,
      l.delete,
    )) {
      return;
    }
    final bool ok = await ref.read(privateProvider.notifier).clear(_key);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      _say(l.privateFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(
      privateProvider.select((PrivateState s) => s.version),
      (_, _) => _load(),
    );
    final NameBook names = ref.watch(nameBookProvider);
    final String? name = names.nameOf(widget.address);
    final String title = name ?? ltr(widget.address);
    final ThemeData theme = Theme.of(context);
    final List<PrivateText>? texts = _texts;
    final bool isDefault = ref.watch(defaultSmsAppProvider).value ?? true;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.lock_outline,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (name != null)
              Text(
                ltr(widget.address),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: context.l10n.call,
            icon: const Icon(Icons.call_outlined),
            onPressed: () => launchUrl(
              Uri(scheme: 'tel', path: widget.address),
              mode: LaunchMode.externalApplication,
            ),
          ),
          PopupMenuButton<String>(
            key: const ValueKey<String>('private-menu'),
            onSelected: (String picked) =>
                picked == 'open' ? _makeOpen(title) : _delete(title),
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'open',
                child: Text(context.l10n.makeNotPrivate),
              ),
              PopupMenuItem<String>(
                value: 'delete',
                child: Text(context.l10n.deleteConversation),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: texts == null
                ? const Center(child: CircularProgressIndicator())
                : texts.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        context.l10n.noPrivateTexts,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : _list(texts),
          ),
          if (isDefault)
            MessageComposer(controller: _text, sending: _sending, onSend: _send)
          else
            Material(
              key: const ValueKey<String>('private-needs-default'),
              color: theme.colorScheme.surfaceContainerHighest,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: 16,
                    end: 8,
                    top: 4,
                    bottom: 4,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          context.l10n.privateWriteNeedsDefault,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => becomeDefault(ref),
                        child: Text(context.l10n.setAsDefault),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _list(List<PrivateText> texts) {
    final DateTime now = DateTime.now();
    return ListView.builder(
      // Newest at the bottom, where the box to write is.
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: texts.length,
      itemBuilder: (BuildContext context, int at) {
        final int i = texts.length - 1 - at;
        final PrivateText t = texts[i];
        final DateTime date = DateTime.fromMillisecondsSinceEpoch(t.date);
        final DateTime? older = i > 0
            ? DateTime.fromMillisecondsSinceEpoch(texts[i - 1].date)
            : null;
        // Handed to the phone long ago and never answered: it didn't go.
        final int type = t.type == 4 && now.difference(date) > _giveUp
            ? 5
            : t.type;
        return Column(
          key: ValueKey<String>('private-text-${t.same}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (older == null || !_sameDay(older, date))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  dayLabel(date, now),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            MessageBubble(
              message: SmsMessage(
                id: i,
                threadId: 0,
                address: t.address,
                body: t.body,
                date: date,
                box: SmsBox.fromAndroid(type),
              ),
              onCopyCode: (String code) => copyCode(context, ref, code),
              onLongPress: () => _copy(t),
            ),
          ],
        );
      },
    );
  }
}
