import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zerotrust_messages/util/file_size.dart';
import 'package:zerotrust_messages/chat/chat_media_views.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/private_pages.dart';
import 'package:zerotrust_messages/pages/quick_replies_page.dart';
import 'package:zerotrust_messages/pages/scheduled_pages.dart';
import 'package:zerotrust_messages/pages/settings_page.dart';
import 'package:zerotrust_messages/pages/spam_pages.dart';
import 'package:zerotrust_messages/private/private_controller.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/codes.dart';
import 'package:zerotrust_messages/util/links.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';
import 'package:zerotrust_messages/util/sms_reactions.dart';
import 'package:zerotrust_messages/util/when.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';
import 'package:zerotrust_messages/widgets/linked_text.dart';
import 'package:zerotrust_messages/widgets/mms_parts.dart';

/// One conversation: its texts, oldest at the top, and the box to write
/// the next one.
class ThreadPage extends ConsumerStatefulWidget {
  const ThreadPage({
    super.key,
    this.threadId,
    required this.addresses,
    this.initialBody = '',
    this.around,
  });

  /// Null for a conversation that may not exist yet (a new message to a
  /// number): it is looked up, and made when the first text goes out.
  final int? threadId;

  /// Who it is with.
  final List<String> addresses;

  /// Text another app handed over, put in the box (never sent by itself).
  final String initialBody;

  /// A text to open the conversation at (a search result, a starred
  /// text): it shows at the bottom, marked, with the older texts above
  /// it, until the user goes to the newest ones.
  final SmsMessage? around;

  @override
  ConsumerState<ThreadPage> createState() => _ThreadPageState();
}

class _ThreadPageState extends ConsumerState<ThreadPage> {
  static const int _page = 60;

  late final SmsPlatform _platform = ref.read(smsPlatformProvider);
  late final TextEditingController _text = TextEditingController(
    text: widget.initialBody,
  );
  final ScrollController _scroll = ScrollController();
  late final AppLifecycleListener _lifecycle;

  int? _threadId;

  /// Set while the page shows the texts up to [ThreadPage.around] instead
  /// of the newest ones: only texts before this time are read.
  late DateTime? _before = widget.around?.date.add(
    const Duration(milliseconds: 1),
  );

  /// Newest first. Null until the first read.
  List<SmsMessage>? _messages;
  int _limit = _page;
  bool _hasMore = false;
  bool _loading = false;
  bool _again = false;
  bool _sending = false;

  /// The picture attached to the message being written.
  PickedPicture? _picture;

  /// A picked video may be getting smaller right now.
  bool _shrinking = false;
  bool _picking = false;

  /// A voice message is recording (sent as a picture message when done).
  bool _recording = false;

  /// The SIM picked for this conversation, on a phone with more than one
  /// ([Sim.id]). Null until the user picks: the conversation's own SIM
  /// is used.
  int? _pickedSim;

  /// The texts from senders the user doesn't know whose links were asked
  /// for ("Show link"), by their id.
  final Set<int> _linksShown = <int>{};

  /// Whether the app is on screen. A text that arrives while it isn't
  /// hasn't been seen, so it stays unread and keeps its notification.
  bool _onScreen = _isOnScreen(WidgetsBinding.instance.lifecycleState);

  static bool _isOnScreen(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  String get _address =>
      widget.addresses.length == 1 ? widget.addresses.first : '';

  bool get _isGroup => widget.addresses.length > 1;

  /// A text can go to a number, and a group message to several numbers;
  /// not to a sender name ("MyBank").
  bool get _canSend =>
      widget.addresses.isNotEmpty &&
      widget.addresses.every(
        (String a) => a.isNotEmpty && !PhoneNumbers.isName(a),
      );

  @override
  void initState() {
    super.initState();
    _threadId = widget.threadId;
    _platform.changes.addListener(_load);
    _scroll.addListener(_onScroll);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _onScreen = true;
        _tellVisible();
        // A SIM may have been put in, taken out or switched off meanwhile.
        ref.invalidate(simsProvider);
        // Texts that arrived meanwhile are seen now.
        _load();
      },
      onHide: () => _onScreen = false,
      onPause: () {
        _onScreen = false;
        _platform.setVisibleThread(null).ignore();
      },
    );
    _open();
  }

  Future<void> _open() async {
    if (_threadId == null && _canSend) {
      _threadId = await _platform.threadIdFor(widget.addresses);
    }
    if (!mounted) return;
    _tellVisible();
    await _load();
  }

  /// Tells Android which conversation is on show, so a text that arrives
  /// in it gets no notification. While older texts are on show a new one
  /// wouldn't be in the list, so then it keeps its notification.
  void _tellVisible() {
    _platform.setVisibleThread(_before == null ? _threadId : null).ignore();
  }

  @override
  void dispose() {
    _platform.changes.removeListener(_load);
    _platform.setVisibleThread(null).ignore();
    // A picture attached but never sent isn't kept.
    final PickedPicture? left = _picture;
    if (left != null) _platform.discardPicture(left).ignore();
    if (_recording) _platform.voiceCancel().ignore();
    _lifecycle.dispose();
    _scroll.dispose();
    _text.dispose();
    super.dispose();
  }

  /// Reads the texts again. One read runs at a time; a change that
  /// arrives during a read is taken in the next one.
  Future<void> _load() async {
    final int? threadId = _threadId;
    if (threadId == null) {
      if (mounted && _messages == null) {
        setState(() => _messages = const <SmsMessage>[]);
      }
      return;
    }
    if (_loading) {
      _again = true;
      return;
    }
    _loading = true;
    try {
      do {
        _again = false;
        final List<SmsMessage> messages = await _read(threadId);
        if (!mounted) return;
        setState(() {
          _messages = messages;
          _hasMore = messages.length >= _limit;
        });
        // Seeing a text is reading it, so only while this conversation is
        // really on screen (checked after the read, which takes a moment).
        // Android refuses when ZT Messages isn't the default app; the
        // texts then stay unread. While older texts are on show, the
        // newest ones haven't been seen.
        if (_seen &&
            _before == null &&
            messages.any((SmsMessage m) => !m.mine && !m.read)) {
          await _platform.markThreadRead(threadId);
        }
      } while (_again && mounted);
    } on Object {
      if (mounted && _messages == null) {
        setState(() => _messages = const <SmsMessage>[]);
      }
    } finally {
      _loading = false;
    }
  }

  /// The app is on screen and this conversation is the page on top.
  bool get _seen =>
      mounted && _onScreen && (ModalRoute.of(context)?.isCurrent ?? true);

  /// The newest [_limit] texts. Android hands over a limited number per
  /// read, so a long conversation is read in parts.
  Future<List<SmsMessage>> _read(int threadId) async {
    final List<SmsMessage> out = <SmsMessage>[];
    final Set<int> ids = <int>{};
    int offset = 0;
    while (out.length < _limit) {
      final int want = math.min(
        SmsPlatform.maxMessagesPerRead,
        _limit - out.length,
      );
      final List<SmsMessage> part = await _platform.messages(
        threadId,
        limit: want,
        offset: offset,
        before: _before,
        group: widget.addresses.length > 1,
      );
      offset += part.length;
      // A text that arrives between two parts shifts the rest by one.
      for (final SmsMessage m in part) {
        if (ids.add(m.id)) out.add(m);
      }
      if (part.length < want) break;
    }
    return out;
  }

  /// Near the oldest text on show: read further back.
  void _onScroll() {
    if (!_hasMore || _loading || !_scroll.hasClients) return;
    final ScrollPosition p = _scroll.position;
    if (p.pixels >= p.maxScrollExtent - 600) {
      _limit += _page;
      _load();
    }
  }

  /// From the older texts a search opened, back to the newest ones.
  void _showLatest() {
    if (_before == null) return;
    setState(() {
      _before = null;
      _limit = _page;
    });
    _tellVisible();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load();
  }

  /// The SIM the next text goes out from, on a phone with more than one:
  /// the one picked here, else the one this conversation's newest text
  /// used, else the one Android uses for texts. Null with a single SIM,
  /// where there is nothing to choose.
  Sim? _simToUse(List<Sim> sims) {
    if (sims.length < 2) return null;
    Sim? byId(int? id) {
      for (final Sim s in sims) {
        if (s.id == id) return s;
      }
      return null;
    }

    final Sim? picked = byId(_pickedSim);
    if (picked != null) return picked;
    for (final SmsMessage m in _messages ?? const <SmsMessage>[]) {
      final Sim? used = byId(m.simId);
      if (used != null) return used;
    }
    for (final Sim s in sims) {
      if (s.isDefault) return s;
    }
    return sims.first;
  }

  void _say(String words) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(words)));
  }

  /// Lets the user pick a picture, a video or another file to send with
  /// the next message. It takes the place of one picked before.
  Future<void> _attach() async {
    if (_picking || _sending) return;
    // Only the default Messages app can save a picture message.
    if (!await _platform.isDefaultSmsApp()) {
      if (mounted) _say(context.l10n.pictureNeedsDefault);
      return;
    }
    if (!mounted) return;
    final AttachKind? kind = await pickAttachKind(context);
    if (kind == null || !mounted || _picking || _sending) return;
    final Sim? sim = _simToUse(ref.read(simsProvider).value ?? const <Sim>[]);
    setState(() {
      _picking = true;
      // Making a video smaller takes a while: say so.
      _shrinking = kind == AttachKind.video;
    });
    PickedPicture? picked;
    bool unreadable = false;
    FileTooBig? tooBig;
    try {
      picked = kind == AttachKind.picture
          ? await _platform.pickPicture(sim: sim?.id)
          : await _platform.pickFile(
              sim: sim?.id,
              video: kind == AttachKind.video,
            );
    } on FileTooBig catch (e) {
      tooBig = e;
    } on UnreadablePicture {
      unreadable = true;
    } on Object {
      unreadable = true;
    }
    if (!mounted) {
      if (picked != null) _platform.discardPicture(picked).ignore();
      return;
    }
    final PickedPicture? before = _picture;
    setState(() {
      _picking = false;
      _shrinking = false;
      if (picked != null) _picture = picked;
    });
    if (picked != null && before != null) {
      _platform.discardPicture(before).ignore();
    }
    if (tooBig != null) {
      final String most = fileSize(tooBig.limit);
      final int? seconds = tooBig.seconds;
      _say(
        seconds != null
            ? context.l10n.videoTooLong(seconds)
            : kind == AttachKind.video
            ? context.l10n.videoTooBig(most)
            : context.l10n.fileTooBig(most),
      );
    } else if (unreadable) {
      _say(
        kind == AttachKind.picture
            ? context.l10n.pictureUnreadable
            : context.l10n.fileUnreadable,
      );
    }
  }

  void _removePicture() {
    final PickedPicture? picture = _picture;
    if (picture == null) return;
    setState(() => _picture = null);
    _platform.discardPicture(picture).ignore();
  }

  /// Starts recording a voice message. It goes out as a picture message
  /// (MMS), which only the default Messages app can send.
  Future<void> _record() async {
    if (_recording || _sending || _picking || !_canSend) return;
    final AppL10n l = context.l10n;
    if (!await _platform.isDefaultSmsApp()) {
      if (mounted) _say(l.voiceNeedsDefault);
      return;
    }
    if (!await _platform.askMic() || !mounted) {
      if (mounted) _say(l.chatMicNeeded);
      return;
    }
    final Sim? sim = _simToUse(ref.read(simsProvider).value ?? const <Sim>[]);
    if (!await _platform.voiceStartMms(sim: sim?.id)) {
      if (mounted) _say(l.chatMicNeeded);
      return;
    }
    if (!mounted) {
      _platform.voiceCancel().ignore();
      return;
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() => _recording = true);
  }

  /// Ends the recording: throws it away, or sends it at once.
  Future<void> _stopRecording({required bool send}) async {
    if (!_recording) return;
    setState(() => _recording = false);
    if (!send) {
      await _platform.voiceCancel();
      return;
    }
    final PickedVoice? voice = await _platform.voiceStopMms();
    if (voice == null || !mounted) return;
    final Sim? sim = _simToUse(ref.read(simsProvider).value ?? const <Sim>[]);
    setState(() {
      _sending = true;
      _before = null;
    });
    _tellVisible();
    final bool ok = await _platform.sendToGroup(
      widget.addresses,
      '',
      voice: voice,
      sim: sim?.id,
    );
    if (!ok) _platform.discardVoice(voice).ignore();
    if (!mounted) return;
    setState(() => _sending = false);
    if (!ok) _say(context.l10n.couldntSendVoice);
    if (_threadId == null) {
      _threadId = await _platform.threadIdFor(widget.addresses);
      if (!mounted) return;
      _tellVisible();
    }
    await _load();
  }

  /// Sends what is in the box (with the picked picture), or else
  /// [words] alone, leaving the box as it is.
  Future<void> _send({String? words}) async {
    final String body = words ?? _text.text.trim();
    final PickedPicture? picture = words == null ? _picture : null;
    if ((body.isEmpty && picture == null) || _sending || !_canSend) return;
    // A message to a group is a picture message even without a picture,
    // and only the default Messages app can save one.
    if (_isGroup && !await _platform.isDefaultSmsApp()) {
      if (mounted) _say(context.l10n.groupNeedsDefault);
      return;
    }
    if (!mounted || _sending) return;
    final Sim? sim = _simToUse(ref.read(simsProvider).value ?? const <Sim>[]);
    setState(() {
      _sending = true;
      // The text just written shows at the bottom, with the newest ones.
      _before = null;
    });
    _tellVisible();
    if (words == null) _text.clear();
    final bool ok = _isGroup
        ? await _platform.sendToGroup(
            widget.addresses,
            body,
            picture: picture,
            sim: sim?.id,
          )
        : picture == null
        ? await _platform.send(_address, body, sim: sim?.id)
        : await _platform.sendPicture(_address, body, picture, sim: sim?.id);
    if (!mounted) return;
    setState(() {
      _sending = false;
      // Handed to the phone: the picture is on its way with the words.
      if (ok && identical(_picture, picture)) _picture = null;
    });
    if (ok &&
        picture == null &&
        !_isGroup &&
        ref.read(privateProvider).isPrivate(_address)) {
      // A text to a private conversation isn't kept here: it shows where
      // that conversation is.
      await _openPrivate();
      return;
    }
    if (!ok) {
      // Not handed to the phone at all: the words go back in the box, and
      // the picture stays attached.
      if (words == null && _text.text.isEmpty) _text.text = body;
      _say(
        picture == null
            ? context.l10n.couldntSend
            : context.l10n.couldntSendPicture,
      );
    }
    if (_threadId == null) {
      _threadId = await _platform.threadIdFor(widget.addresses);
      if (!mounted) return;
      _tellVisible();
    }
    await _load();
  }

  /// Keeps what is written in the box to go out later, at a time the
  /// user picks.
  Future<void> _schedule() async {
    final String body = _text.text.trim();
    if (_sending || _picking || !_canSend) return;
    if (body.isEmpty) {
      _say(context.l10n.scheduleWriteFirst);
      return;
    }
    if (_picture != null) {
      _say(context.l10n.scheduleNoPictures);
      return;
    }
    // A message to a group is a picture message, which only the default
    // Messages app can send.
    if (_isGroup && !await _platform.isDefaultSmsApp()) {
      if (mounted) _say(context.l10n.groupNeedsDefault);
      return;
    }
    if (!mounted) return;
    final DateTime? at = await pickSendTime(context, ref);
    if (at == null || !mounted) return;
    final Sim? sim = _simToUse(ref.read(simsProvider).value ?? const <Sim>[]);
    String? id;
    try {
      id = await _platform.schedule(widget.addresses, body, at, sim: sim?.id);
    } on Object {
      id = null;
    }
    if (!mounted) return;
    if (id == null) {
      _say(context.l10n.couldntSchedule);
      return;
    }
    // Words typed while the time was being picked stay in the box.
    if (_text.text.trim() == body) _text.clear();
    setState(() => _before = null);
    _tellVisible();
    // It shows after the newest text, with its time: nothing more to say.
    ref.invalidate(scheduledProvider);
  }

  /// What can be done with a message waiting to go out.
  Future<void> _scheduledActions(ScheduledMessage m) async {
    final ScheduledAction? picked = await pickScheduledAction(context);
    if (picked == null || !mounted) return;
    switch (picked) {
      case ScheduledAction.sendNow:
        final bool ok = await _platform.sendScheduledNow(m.id);
        if (!mounted) return;
        if (!ok) _say(context.l10n.couldntSend);
        if (_threadId == null) {
          _threadId = await _platform.threadIdFor(widget.addresses);
          if (!mounted) return;
          _tellVisible();
        }
      case ScheduledAction.changeTime:
        final DateTime? at = await pickSendTime(context, ref);
        if (at == null || !mounted) return;
        await _platform.setScheduledTime(m.id, at);
      case ScheduledAction.editText:
        // Back into the box, to change and send or schedule again.
        if (!await _platform.removeScheduled(m.id)) break;
        if (!mounted) return;
        final String waiting = _text.text.trim();
        _text.text = waiting.isEmpty ? m.body : '$waiting\n${m.body}';
      case ScheduledAction.delete:
        await _platform.removeScheduled(m.id);
    }
    if (!mounted) return;
    ref.invalidate(scheduledProvider);
    await _load();
  }

  /// Who is in a group: each person opens the conversation with them alone.
  void _showPeople(NameBook names) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 16,
                end: 16,
                bottom: 8,
              ),
              child: Text(
                sheet.l10n.groupPeople,
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
            ),
            for (final String a in widget.addresses)
              ListTile(
                key: ValueKey<String>('person-$a'),
                leading: ContactAvatar(label: names.nameOf(a) ?? a),
                title: Text(
                  names.nameOf(a) ?? ltr(a),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: names.nameOf(a) == null ? null : Text(ltr(a)),
                onTap: () {
                  Navigator.of(sheet).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ThreadPage(addresses: <String>[a]),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Fetches a picture message the network still holds. The list changes
  /// by itself when it arrives, or when it couldn't be fetched.
  Future<void> _download(SmsMessage m) async {
    final bool started = await _platform.downloadMms(m);
    if (!mounted) return;
    if (!started) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.l10n.downloadFailed)));
    }
    await _load();
  }

  Future<void> _quickReply() async {
    final String? reply = await pickQuickReply(context, ref);
    if (reply != null && mounted) insertQuickReply(_text, reply);
  }

  /// Sends [emoji] about [m] as a text, in the words iPhones show as a
  /// reaction ("Liked “…”").
  Future<void> _react(SmsMessage m, String emoji) async {
    final bool picture =
        m.body.trim().isEmpty &&
        m.attachments.any((MmsAttachment a) => a.isPicture);
    if (m.body.trim().isEmpty && !picture) return;
    await _send(words: SmsReaction.compose(emoji, picture ? '' : m.body));
  }

  Future<void> _messageActions(SmsMessage m) async {
    final bool canReact =
        _canSend &&
        (m.body.trim().isNotEmpty ||
            m.attachments.any((MmsAttachment a) => a.isPicture));
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (canReact)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 4,
                  children: <Widget>[
                    for (final String emoji in smsQuickReactions)
                      IconButton(
                        key: ValueKey<String>('sms-react-$emoji'),
                        tooltip: sheet.l10n.smsReactHint,
                        onPressed: () =>
                            Navigator.of(sheet).pop('react:$emoji'),
                        icon: Text(emoji, style: const TextStyle(fontSize: 26)),
                      ),
                  ],
                ),
              ),
            if (canReact)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  sheet.l10n.smsReactHint,
                  textAlign: TextAlign.center,
                  style: Theme.of(sheet).textTheme.bodySmall,
                ),
              ),
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: Text(sheet.l10n.copy),
              onTap: () => Navigator.of(sheet).pop('copy'),
            ),
            ListTile(
              leading: Icon(m.starred ? Icons.star : Icons.star_outline),
              title: Text(m.starred ? sheet.l10n.unstar : sheet.l10n.star),
              onTap: () => Navigator.of(sheet).pop('star'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(sheet.l10n.delete),
              onTap: () => Navigator.of(sheet).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked.startsWith('react:')) {
      await _react(m, picked.substring(6));
      return;
    }
    if (picked == 'copy') {
      await Clipboard.setData(ClipboardData(text: m.body));
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.l10n.copied)));
      return;
    }
    if (picked == 'star') {
      await _platform.setStarred(m, !m.starred);
      // Reads the texts again here, and on the Starred page.
      _platform.changes.value++;
      return;
    }
    if (!await _platform.isDefaultSmsApp()) {
      if (mounted) showNeedsDefault(context, ref);
      return;
    }
    if (!mounted) return;
    final bool sure =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext d) => AlertDialog(
            title: Text(d.l10n.deleteMessageQuestion),
            content: Text(d.l10n.deleteMessageBody),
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
    if (!sure) return;
    await _platform.deleteMessage(m.id);
    await _load();
  }

  /// The private conversation with this person, in place of this page.
  Future<void> _openPrivate() => Navigator.of(context).pushReplacement(
    MaterialPageRoute<void>(
      builder: (_) => PrivateThreadPage(address: _address),
    ),
  );

  /// Moves this person's texts out of the phone's message store into the
  /// account, after saying what that means.
  Future<void> _makePrivate(String title) async {
    if (!await _platform.isDefaultSmsApp()) {
      if (mounted) showNeedsDefault(context, ref);
      return;
    }
    if (!mounted) return;
    final AppL10n l = context.l10n;
    final bool sure =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext d) => AlertDialog(
            title: Text(d.l10n.makePrivateQuestion(title)),
            content: SingleChildScrollView(child: Text(d.l10n.makePrivateBody)),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(d).pop(false),
                child: Text(d.l10n.cancel),
              ),
              TextButton(
                key: const ValueKey<String>('make-private-yes'),
                onPressed: () => Navigator.of(d).pop(true),
                child: Text(d.l10n.makePrivate),
              ),
            ],
          ),
        ) ??
        false;
    if (!sure || !mounted) return;
    final PrivateResult result = await whileMovingTexts(
      context,
      () => ref.read(privateProvider.notifier).makePrivate(_address),
    );
    if (!mounted) return;
    final String? problem = privateResultText(l, result);
    if (problem != null) {
      _say(problem);
      return;
    }
    await _openPrivate();
  }

  Future<void> _deleteConversation(String title) async {
    final int? threadId = _threadId;
    if (threadId == null) return;
    if (!await _platform.isDefaultSmsApp()) {
      if (mounted) showNeedsDefault(context, ref);
      return;
    }
    if (!mounted || !await confirmDeleteConversation(context, title)) return;
    await _platform.deleteThread(threadId);
    _platform.changes.value++;
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final NameBook names = ref.watch(nameBookProvider);
    final String title = conversationTitle(
      context.l10n,
      names,
      widget.addresses,
    );
    final bool named = _address.isNotEmpty && names.nameOf(_address) != null;
    final List<SmsMessage>? messages = _messages;
    final ThemeData theme = Theme.of(context);
    final List<Sim> sims = ref.watch(simsProvider).value ?? const <Sim>[];
    // In a group, answers find their way back here only when the phone
    // knows its own number.
    final List<OwnNumber>? own = _isGroup
        ? ref.watch(ownNumbersProvider).value
        : null;
    final bool numberMissing =
        own != null && (own.isEmpty || own.any((OwnNumber n) => !n.known));
    // Messages waiting to go out to these people, the last one first
    // (the list runs from the bottom). Hidden while older texts are on
    // show: they belong after the newest ones.
    final List<ScheduledMessage> scheduled = _before != null
        ? const <ScheduledMessage>[]
        : <ScheduledMessage>[
            for (final ScheduledMessage s
                in ref.watch(scheduledProvider).value ??
                    const <ScheduledMessage>[])
              if (s.isFor(widget.addresses)) s,
          ].reversed.toList();
    // The conversation as the list has it, for its marks. Null for one
    // that has no text yet.
    Conversation? conversation;
    for (final Conversation c
        in ref.watch(conversationsProvider).value ?? const <Conversation>[]) {
      if (c.threadId == _threadId) conversation = c;
    }

    // This person's texts are private: only picture messages are here.
    final bool private =
        !_isGroup &&
        ref.watch(
          privateProvider.select((PrivateState s) => s.isPrivate(_address)),
        );

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          key: const ValueKey<String>('thread-title'),
          onTap: _isGroup ? () => _showPeople(names) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (named)
                Text(
                  ltr(_address),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              if (_isGroup)
                Text(
                  context.l10n.peopleCount(widget.addresses.length),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        actions: <Widget>[
          if (_canSend && !_isGroup)
            IconButton(
              tooltip: context.l10n.call,
              icon: const Icon(Icons.call_outlined),
              onPressed: () => launchUrl(
                Uri(scheme: 'tel', path: _address),
                mode: LaunchMode.externalApplication,
              ),
            ),
          if (_threadId != null)
            PopupMenuButton<String>(
              key: const ValueKey<String>('thread-menu'),
              onSelected: (String picked) {
                if (picked == 'delete') {
                  _deleteConversation(title);
                } else if (picked == 'block') {
                  setSenderBlocked(
                    context,
                    ref,
                    address: _address,
                    title: title,
                    on: !(conversation?.blocked ?? false),
                    threadId: _threadId,
                    onDeleted: () {
                      if (mounted) Navigator.of(context).pop();
                    },
                  );
                } else if (picked == 'private') {
                  _makePrivate(title);
                } else if (conversation != null) {
                  setConversationMark(_platform, conversation, picked);
                }
              },
              itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                if (conversation != null) ...<PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'pin',
                    child: Text(
                      conversation.pinned
                          ? context.l10n.unpin
                          : context.l10n.pin,
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'mute',
                    child: Text(
                      conversation.muted
                          ? context.l10n.unmute
                          : context.l10n.mute,
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'archive',
                    child: Text(
                      conversation.archived
                          ? context.l10n.unarchive
                          : context.l10n.archive,
                    ),
                  ),
                ],
                // One person's texts can be kept out of the phone's
                // message store.
                if (_canSend && !_isGroup && !private)
                  PopupMenuItem<String>(
                    value: 'private',
                    child: Text(context.l10n.makePrivate),
                  ),
                // One sender, a number or a name, can be blocked.
                if (_address.isNotEmpty && !private)
                  PopupMenuItem<String>(
                    value: 'block',
                    child: Text(
                      conversation?.blocked ?? false
                          ? context.l10n.unblock
                          : context.l10n.block,
                    ),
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
          if (private)
            Material(
              key: const ValueKey<String>('private-banner'),
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.lock_outline,
                      size: 18,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        context.l10n.privateBanner,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey<String>('open-private'),
                      onPressed: _openPrivate,
                      child: Text(context.l10n.openPrivate),
                    ),
                  ],
                ),
              ),
            ),
          if (conversation != null && conversation.junk)
            JunkBanner(conversation: conversation, title: title),
          Expanded(
            child: messages == null
                ? const Center(child: CircularProgressIndicator())
                : messages.isEmpty && scheduled.isEmpty
                ? _Note(text: context.l10n.noTextsHere)
                : _list(messages, scheduled, sims, names),
          ),
          if (_before != null)
            Material(
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        context.l10n.showingOlder,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey<String>('show-latest'),
                      onPressed: _showLatest,
                      child: Text(context.l10n.latest),
                    ),
                  ],
                ),
              ),
            ),
          if (_canSend && numberMissing)
            Material(
              key: const ValueKey<String>('group-needs-number'),
              color: theme.colorScheme.surfaceContainerHighest,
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
                        context.l10n.groupNeedsNumber,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey<String>('group-number-settings'),
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const MessagesSettingsPage(),
                          ),
                        );
                        ref.invalidate(ownNumbersProvider);
                      },
                      child: Text(context.l10n.settings),
                    ),
                  ],
                ),
              ),
            ),
          if (_shrinking)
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
                  Expanded(child: Text(context.l10n.makingVideoSmaller)),
                ],
              ),
            ),
          if (_canSend && _recording)
            ChatVoiceRecorder(
              onCancel: () => _stopRecording(send: false),
              onSend: () => _stopRecording(send: true),
            )
          else if (_canSend)
            MessageComposer(
              controller: _text,
              sending: _sending || _picking,
              onSend: _send,
              onQuickReply: _quickReply,
              onSchedule: _schedule,
              picture: _picture,
              onAttach: _attach,
              onRemovePicture: _removePicture,
              onRecord: _picture == null ? _record : null,
              recordTooltip: context.l10n.recordVoiceMessage,
              sims: sims,
              sim: _simToUse(sims),
              onPickSim: (Sim s) => setState(() => _pickedSim = s.id),
            )
          else
            _Footer(text: context.l10n.cantReplyToSender),
        ],
      ),
    );
  }

  Widget _list(
    List<SmsMessage> messages,
    List<ScheduledMessage> scheduled,
    List<Sim> sims,
    NameBook names,
  ) {
    final bool group = _isGroup;
    final DateTime now = DateTime.now();
    // Reactions that came as texts ("Liked …") show on what they name.
    final SmsReactions reactions = SmsReactions.of(messages);
    if (reactions.hidden.isNotEmpty) {
      messages = <SmsMessage>[
        for (final SmsMessage m in messages)
          if (!reactions.hidden.contains(m.id)) m,
      ];
    }
    // Someone the user wrote to here is someone they know.
    final bool answered = messages.any((SmsMessage m) => m.mine);
    // With one SIM, saying which SIM a text used tells nothing.
    final Map<int, Sim> simById = <int, Sim>{
      if (sims.length > 1)
        for (final Sim s in sims) s.id: s,
    };
    return ListView.builder(
      controller: _scroll,
      // Newest at the bottom, where the box to write is.
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: scheduled.length + messages.length,
      itemBuilder: (BuildContext context, int at) {
        // Messages waiting to go out come after the newest text.
        if (at < scheduled.length) {
          final ScheduledMessage s = scheduled[at];
          return ScheduledBubble(
            key: ValueKey<String>('scheduled-bubble-${s.id}'),
            message: s,
            now: now,
            onTap: () => _scheduledActions(s),
          );
        }
        final int i = at - scheduled.length;
        final SmsMessage m = messages[i];
        final SmsMessage? older = i + 1 < messages.length
            ? messages[i + 1]
            : null;
        final bool newDay = older == null || !_sameDay(older.date, m.date);
        return Column(
          key: ValueKey<int>(m.id),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (newDay)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  dayLabel(m.date, now),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            MessageBubble(
              message: m,
              sim: simById[m.simId],
              marked: _before != null && m.id == widget.around?.id,
              // In a group, each received message says who wrote it.
              sender: group && !m.mine && m.address.isNotEmpty
                  ? names.nameOf(m.address) ??
                        (PhoneNumbers.isName(m.address)
                            ? m.address
                            : ltr(m.address))
                  : null,
              // A link from someone the user doesn't know (not in the
              // contacts, and never written to here) can't be tapped
              // until it is asked for.
              linksHidden:
                  !m.mine &&
                  !answered &&
                  names.nameOf(m.address) == null &&
                  !_linksShown.contains(m.id),
              onShowLinks: () => setState(() => _linksShown.add(m.id)),
              onCopyCode: (String code) => copyCode(context, ref, code),
              onLongPress: () => _messageActions(m),
              reactions: reactions.on[m.id] ?? const <String, String>{},
              reactorName: (String address) =>
                  names.nameOf(address) ?? ltr(address),
              onDownload: m.notDownloaded && !m.downloading
                  ? () => _download(m)
                  : null,
              onRetry: m.box == SmsBox.failed
                  ? () async {
                      final String couldnt = context.l10n.couldntSendPicture;
                      final bool again = await _platform.resend(m.id);
                      if (!mounted) return;
                      if (!again && m.mms) _say(couldnt);
                      await _load();
                    }
                  : null,
            ),
          ],
        );
      },
    );
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

/// Puts a one-time code on the clipboard, and says so unless Android
/// does. The code is marked as sensitive there, so Android doesn't show
/// it in its own "copied" preview.
Future<void> copyCode(BuildContext context, WidgetRef ref, String code) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final String words = context.l10n.codeCopied;
  ({bool copied, bool said}) done = (copied: false, said: false);
  try {
    done = await ref.read(smsPlatformProvider).copyCode(code);
  } on Object {
    // Copied the plain way below.
  }
  if (!done.copied) await Clipboard.setData(ClipboardData(text: code));
  if (done.copied && done.said) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(words)));
}

/// One text: on the far side when written here, on the near side when
/// received, with its time and, for a text written here, how it's doing.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    this.sim,
    this.marked = false,
    this.sender,
    this.linksHidden = false,
    this.onShowLinks,
    this.onCopyCode,
    this.onLongPress,
    this.onRetry,
    this.onDownload,
    this.reactions = const <String, String>{},
    this.reactorName,
  });

  final SmsMessage message;

  /// Reactions that came as texts ("Liked …"): who (empty for this
  /// phone) with what.
  final Map<String, String> reactions;

  /// What someone who reacted is called.
  final String Function(String address)? reactorName;

  /// Set where a one-time code can be copied: a received text with one
  /// ("Your code is 482913") gets a button under it that hands the code
  /// here.
  final void Function(String code)? onCopyCode;

  /// The web links in its words are shown as words, with a note and a
  /// "Show link" button ([onShowLinks]): the text is from a sender the
  /// user doesn't know.
  final bool linksHidden;
  final VoidCallback? onShowLinks;

  /// The text the conversation was opened at, from a search or the
  /// Starred page: it gets an outline.
  final bool marked;

  /// Who wrote it, shown above a received message in a group.
  final String? sender;

  /// The SIM the text used, shown on a phone with more than one.
  final Sim? sim;
  final VoidCallback? onLongPress;

  /// Set for a text that didn't go out: tapping it sends it again.
  final VoidCallback? onRetry;

  /// Set for a picture message the network still holds: its Download
  /// button fetches it.
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool mine = message.mine;
    final bool failed = message.box == SmsBox.failed;
    final Color background = failed
        ? scheme.errorContainer
        : mine
        ? scheme.primaryContainer
        : scheme.surfaceContainerHighest;
    final Color foreground = failed
        ? scheme.onErrorContainer
        : mine
        ? scheme.onPrimaryContainer
        : scheme.onSurface;
    final AppL10n l = context.l10n;
    final bool notDelivered =
        message.box == SmsBox.sent && message.delivery == Delivery.failed;
    final String status = <String>[
      switch (message.box) {
        SmsBox.sending => l.sending,
        SmsBox.failed => onRetry == null ? l.notSent : l.notSentTapToRetry,
        _ => timeLabel(context, message.date),
      },
      if (sim != null) l.simNumber(sim!.slot),
      if (message.box == SmsBox.sent && message.delivery == Delivery.delivered)
        l.delivered,
      if (notDelivered) l.notDelivered,
    ].join(' · ');
    final String? code = !mine && onCopyCode != null
        ? Codes.find(message.body)
        : null;
    const Radius round = Radius.circular(18);
    const Radius tail = Radius.circular(4);
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (sender != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 2),
                  child: Text(
                    sender!,
                    key: ValueKey<String>('sender-${message.id}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                ),
              Material(
                color: background,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadiusDirectional.only(
                    topStart: round,
                    topEnd: round,
                    bottomStart: mine ? round : tail,
                    bottomEnd: mine ? tail : round,
                  ),
                  side: marked
                      ? BorderSide(color: scheme.primary, width: 2)
                      : BorderSide.none,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey<String>('bubble-${message.id}'),
                  onTap: onRetry,
                  onLongPress: onLongPress,
                  child: _content(context, foreground),
                ),
              ),
              if (reactions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Wrap(
                    spacing: 4,
                    children: <Widget>[
                      for (final MapEntry<String, List<String>> r
                          in _byEmoji().entries)
                        Tooltip(
                          message: r.value
                              .map(
                                (String who) => who.isEmpty
                                    ? l.chatYouName
                                    : reactorName?.call(who) ?? who,
                              )
                              .join(', '),
                          child: Chip(
                            key: ValueKey<String>(
                              'sms-reaction-${message.id}-${r.key}',
                            ),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            backgroundColor: r.value.contains('')
                                ? scheme.primaryContainer
                                : null,
                            label: Text(
                              r.value.length > 1
                                  ? '${r.key} ${r.value.length}'
                                  : r.key,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              if (code != null)
                TextButton.icon(
                  key: ValueKey<String>('copy-code-${message.id}'),
                  onPressed: () => onCopyCode!(code),
                  icon: const Icon(Icons.copy_outlined, size: 16),
                  label: Text(l.copyCode(code)),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 2, 6, 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (message.starred)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 4),
                        child: Icon(
                          Icons.star,
                          key: ValueKey<String>('star-${message.id}'),
                          size: 12,
                          color: scheme.onSurfaceVariant,
                          semanticLabel: l.starredText,
                        ),
                      ),
                    Flexible(
                      child: Text(
                        status,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: failed || notDelivered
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

extension on MessageBubble {
  /// Each reaction, and who gave it.
  Map<String, List<String>> _byEmoji() {
    final Map<String, List<String>> out = <String, List<String>>{};
    for (final MapEntry<String, String> e in reactions.entries) {
      (out[e.value] ??= <String>[]).add(e.key);
    }
    return out;
  }

  /// What the bubble holds: for a text, its words. For a picture message,
  /// its pictures and other files first, then its subject and words.
  Widget _content(BuildContext context, Color foreground) {
    final ThemeData theme = Theme.of(context);
    final AppL10n l = context.l10n;
    final TextStyle? style = theme.textTheme.bodyLarge?.copyWith(
      color: foreground,
    );
    if (message.notDownloaded) {
      return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 9, 14, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              message.downloadFailed && !message.downloading
                  ? l.downloadFailed
                  : l.notDownloaded,
              style: style?.copyWith(fontStyle: FontStyle.italic),
            ),
            if (message.downloading)
              Padding(
                key: ValueKey<String>('downloading-${message.id}'),
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Flexible(child: Text(l.downloading, style: style)),
                  ],
                ),
              )
            else if (onDownload != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: ValueKey<String>('download-${message.id}'),
                  onPressed: onDownload,
                  icon: const Icon(Icons.download_outlined),
                  label: Text(l.download),
                ),
              )
            else
              const SizedBox(height: 5),
          ],
        ),
      );
    }
    final bool empty =
        message.body.isEmpty &&
        message.subject.isEmpty &&
        message.attachments.isEmpty;
    // The words, with their web links to tap. Nothing is fetched for a
    // link: it opens in the browser when tapped, and not before.
    Widget body() => LinkedText(
      text: message.body,
      style: style,
      active: !linksHidden,
      onOpen: (Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
    );
    final Widget? words = message.mms && empty
        ? Text(
            l.pictureOrGroupMessage,
            style: style?.copyWith(fontStyle: FontStyle.italic),
          )
        : message.subject.isNotEmpty
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                message.subject,
                style: style?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (message.body.isNotEmpty) body(),
            ],
          )
        : message.body.isNotEmpty || !message.mms
        ? body()
        : null;
    final bool warn = linksHidden && Links.has(message.body);
    final Widget? padded = words == null
        ? null
        : Padding(
            padding: EdgeInsets.fromLTRB(14, 9, 14, warn ? 0 : 9),
            child: words,
          );
    final Widget? shown = !warn
        ? padded
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ?padded,
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 14, end: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.link_off, size: 16, color: foreground),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        l.linkFromUnknown,
                        key: ValueKey<String>('link-warning-${message.id}'),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: foreground,
                        ),
                      ),
                    ),
                    TextButton(
                      key: ValueKey<String>('show-link-${message.id}'),
                      onPressed: onShowLinks,
                      child: Text(l.showLink),
                    ),
                  ],
                ),
              ),
            ],
          );
    if (message.attachments.isEmpty) return shown ?? const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final MmsAttachment file in message.attachments)
          if (file.isPicture)
            MmsPicture(file: file)
          else
            MmsFileChip(file: file, color: foreground),
        ?shown,
      ],
    );
  }
}

/// The box to write a text, and the send button.
class MessageComposer extends StatelessWidget {
  const MessageComposer({
    super.key,
    required this.controller,
    required this.sending,
    required this.onSend,
    this.onSchedule,
    this.sims = const <Sim>[],
    this.sim,
    this.onPickSim,
    this.picture,
    this.onAttach,
    this.onRemovePicture,
    this.onRecord,
    this.recordTooltip,
    this.onQuickReply,
    this.hint,
  });

  final TextEditingController controller;

  /// What the empty box says; "Text message" when not given.
  final String? hint;
  final bool sending;
  final VoidCallback onSend;

  /// Keeps what is written to go out later.
  final VoidCallback? onSchedule;

  /// The picture that goes out with the next message, shown above the box.
  final PickedPicture? picture;
  final VoidCallback? onAttach;
  final VoidCallback? onRemovePicture;

  /// Starts a voice note.
  final VoidCallback? onRecord;
  final String? recordTooltip;

  /// Offers the user's quick replies.
  final VoidCallback? onQuickReply;

  /// The phone's SIMs, and the one the next text goes out from. The
  /// picker shows only when there is more than one.
  final List<Sim> sims;
  final Sim? sim;
  final ValueChanged<Sim>? onPickSim;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Widget row = _row(context);
    final PickedPicture? attached = picture;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 8, 8),
        child: attached == null
            ? row
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 0, 8),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        if (attached.showsAsPicture)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(
                              attached.preview,
                              key: const ValueKey<String>('attached-picture'),
                              width: 96,
                              height: 96,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              semanticLabel: context.l10n.picture,
                              errorBuilder: (_, _, _) => Container(
                                width: 96,
                                height: 96,
                                color: scheme.surfaceContainerHigh,
                                child: Icon(
                                  Icons.image_outlined,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          )
                        else
                          _AttachedFile(file: attached),
                        PositionedDirectional(
                          top: -8,
                          end: -8,
                          child: IconButton.filledTonal(
                            key: const ValueKey<String>('remove-picture'),
                            tooltip: context.l10n.removePicture,
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            onPressed: sending ? null : onRemovePicture,
                            icon: const Icon(Icons.close),
                          ),
                        ),
                      ],
                    ),
                  ),
                  row,
                ],
              ),
      ),
    );
  }

  Widget _row(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        if (onAttach != null)
          IconButton(
            key: const ValueKey<String>('attach-picture'),
            tooltip: context.l10n.attachPicture,
            onPressed: sending ? null : onAttach,
            icon: const Icon(Icons.add_circle_outline),
          )
        else
          const SizedBox(width: 8),
        if (onRecord != null)
          IconButton(
            key: const ValueKey<String>('chat-record-voice'),
            tooltip: recordTooltip ?? context.l10n.chatRecordVoice,
            onPressed: sending ? null : onRecord,
            icon: const Icon(Icons.mic_none),
          ),
        if (sims.length > 1 && sim != null) ...<Widget>[
          _SimPicker(sims: sims, sim: sim!, onPick: onPickSim),
          const SizedBox(width: 4),
        ],
        Expanded(
          child: TextField(
            key: const ValueKey<String>('message-box'),
            controller: controller,
            minLines: 1,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            keyboardType: TextInputType.multiline,
            decoration: InputDecoration(
              hintText: hint ?? context.l10n.textMessage,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              prefixIcon: onQuickReply == null
                  ? null
                  : IconButton(
                      key: const ValueKey<String>('quick-reply'),
                      tooltip: context.l10n.quickReplyPick,
                      onPressed: sending ? null : onQuickReply,
                      icon: const Icon(Icons.quickreply_outlined),
                    ),
              suffixIcon: onSchedule == null
                  ? null
                  : IconButton(
                      key: const ValueKey<String>('schedule-send'),
                      tooltip: context.l10n.scheduleSend,
                      onPressed: sending ? null : onSchedule,
                      icon: const Icon(Icons.schedule_outlined),
                    ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (BuildContext context, TextEditingValue v, _) =>
              IconButton.filled(
                key: const ValueKey<String>('send'),
                tooltip: context.l10n.send,
                onPressed: (v.text.trim().isEmpty && picture == null) || sending
                    ? null
                    : onSend,
                icon: const Icon(Icons.send),
              ),
        ),
      ],
    );
  }
}

/// Which SIM the next text goes out from: a small button with the SIM's
/// number, opening the list of SIMs.
class _SimPicker extends StatelessWidget {
  const _SimPicker({required this.sims, required this.sim, this.onPick});

  final List<Sim> sims;
  final Sim sim;
  final ValueChanged<Sim>? onPick;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppL10n l = context.l10n;
    return PopupMenuButton<Sim>(
      key: const ValueKey<String>('sim-picker'),
      tooltip: l.sendFrom(l.simNumber(sim.slot)),
      onSelected: onPick,
      itemBuilder: (BuildContext context) => <PopupMenuEntry<Sim>>[
        PopupMenuItem<Sim>(
          enabled: false,
          height: 32,
          child: Text(l.sendFromTitle, style: theme.textTheme.labelMedium),
        ),
        for (final Sim s in sims)
          CheckedPopupMenuItem<Sim>(
            key: ValueKey<String>('sim-${s.slot}'),
            value: s,
            checked: s.id == sim.id,
            child: Text(
              <String>[
                l.simNumber(s.slot),
                if (s.name.isNotEmpty) s.name else s.carrier,
              ].where((String t) => t.isNotEmpty).join(' · '),
            ),
          ),
      ],
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.sim_card_outlined,
              size: 18,
              color: theme.colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 2),
            Text(
              '${sim.slot}',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why there is no box to write in.
class _Footer extends StatelessWidget {
  const _Footer({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// What the attach button offers.
enum AttachKind { picture, video, file }

/// Asks what to attach: a picture, a video or a file. In a text
/// conversation it says how little fits a picture message; with
/// [forChat], how much private chat takes.
Future<AttachKind?> pickAttachKind(
  BuildContext context, {
  bool forChat = false,
}) => showModalBottomSheet<AttachKind>(
  context: context,
  showDragHandle: true,
  builder: (BuildContext context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ListTile(
          key: const ValueKey<String>('attach-kind-picture'),
          leading: const Icon(Icons.image_outlined),
          title: Text(context.l10n.picture),
          onTap: () => Navigator.pop(context, AttachKind.picture),
        ),
        ListTile(
          key: const ValueKey<String>('attach-kind-video'),
          leading: const Icon(Icons.videocam_outlined),
          title: Text(context.l10n.attachVideo),
          subtitle: Text(
            forChat
                ? context.l10n.chatAttachVideoHint
                : context.l10n.attachVideoHint,
          ),
          onTap: () => Navigator.pop(context, AttachKind.video),
        ),
        ListTile(
          key: const ValueKey<String>('attach-kind-file'),
          leading: const Icon(Icons.attach_file),
          title: Text(context.l10n.attachFile),
          subtitle: Text(
            forChat
                ? context.l10n.chatAttachFileHint
                : context.l10n.attachFileHint,
          ),
          onTap: () => Navigator.pop(context, AttachKind.file),
        ),
      ],
    ),
  ),
);

/// A video or another file that goes out with the next message, shown
/// above the box: its first picture when it is a video, its name and how
/// much it weighs.
class _AttachedFile extends StatelessWidget {
  const _AttachedFile({required this.file});

  final PickedPicture file;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey<String>('attached-file'),
      constraints: const BoxConstraints(maxWidth: 260),
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 16, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (file.preview.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(
                file.preview,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(Icons.videocam_outlined),
                ),
              ),
            )
          else
            SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                file.isVideo
                    ? Icons.videocam_outlined
                    : Icons.insert_drive_file_outlined,
                color: scheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                ),
                Text(
                  fileSize(file.bytes),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
