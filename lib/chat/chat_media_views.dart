import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/file_size.dart';

import 'chat_content.dart';
import 'chat_history.dart';
import 'chat_media.dart';
import 'chat_service.dart';

/// What a message says in one line: its words, or what kind of file it is.
String chatMessageText(AppL10n l, ChatMessage m) {
  if (m.gone) return l.chatDeleted;
  if (!m.known) return l.chatNeedsNewer;
  return switch (m.kind) {
    ChatContent.pictureKind => '📷 ${l.chatPicture}',
    ChatContent.videoKind => '🎬 ${m.media?.fileName ?? l.attachVideo}',
    ChatContent.fileKind => '📎 ${m.media?.fileName ?? l.attachFile}',
    ChatContent.voiceKind =>
      '🎤 ${l.chatVoiceNote}'
          '${_voiceLength(m.media?.millis)}',
    _ => m.body,
  };
}

String _voiceLength(int? millis) =>
    millis == null ? '' : ' (${chatDuration(Duration(milliseconds: millis))})';

/// 0:07, 12:30.
String chatDuration(Duration d) {
  final int s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// A picture or voice note in a bubble. It is opened (downloaded the first
/// time, then kept encrypted on the phone) when it shows.
class ChatMediaBody extends ConsumerStatefulWidget {
  const ChatMediaBody({
    super.key,
    required this.message,
    required this.foreground,
  });

  final ChatMessage message;
  final Color foreground;

  @override
  ConsumerState<ChatMediaBody> createState() => _ChatMediaBodyState();
}

class _ChatMediaBodyState extends ConsumerState<ChatMediaBody> {
  Uint8List? _bytes;
  ChatMediaProblem? _problem;
  bool _loading = false;

  /// While a voice note plays: when it ends.
  Timer? _playing;

  bool get _picture => widget.message.kind == ChatContent.pictureKind;

  /// A video or another file: shown as a row, opened in another app.
  bool get _file =>
      widget.message.kind == ChatContent.videoKind ||
      widget.message.kind == ChatContent.fileKind;

  bool _opening = false;

  Future<void> _openFile() async {
    if (_opening) return;
    final ChatMedia? media = widget.message.media;
    if (media == null) return;
    final String noApp = context.l10n.chatNoAppOpens;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _opening = true);
    final Uint8List? bytes = await _load();
    bool opened = true;
    if (bytes != null) {
      opened = await ref
          .read(smsPlatformProvider)
          .openChatFile(bytes, name: media.fileName ?? '', type: media.mime);
    }
    if (!mounted) return;
    setState(() => _opening = false);
    if (!opened) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(noApp)));
    }
  }

  @override
  void initState() {
    super.initState();
    // Pictures open as they show; a voice note only when played.
    if (_picture) _load();
  }

  @override
  void didUpdateWidget(ChatMediaBody old) {
    super.didUpdateWidget(old);
    if (old.message.body != widget.message.body) {
      _bytes = null;
      _problem = null;
      if (_picture) _load();
    }
  }

  @override
  void dispose() {
    if (_playing != null) {
      _playing!.cancel();
      ref.read(smsPlatformProvider).voiceStopPlaying().ignore();
    }
    super.dispose();
  }

  Future<Uint8List?> _load() async {
    final Uint8List? had = _bytes;
    if (had != null) return had;
    if (_loading) return null;
    setState(() {
      _loading = true;
      _problem = null;
    });
    try {
      final Uint8List bytes = await ref
          .read(chatServiceProvider.notifier)
          .mediaOf(widget.message);
      if (!mounted) return null;
      setState(() {
        _bytes = bytes;
        _loading = false;
      });
      return bytes;
    } on ChatMediaException catch (e) {
      if (!mounted) return null;
      setState(() {
        _problem = e.problem;
        _loading = false;
      });
    } on Object {
      if (!mounted) return null;
      setState(() {
        _problem = ChatMediaProblem.failed;
        _loading = false;
      });
    }
    return null;
  }

  Future<void> _play() async {
    final SmsPlatform sms = ref.read(smsPlatformProvider);
    if (_playing != null) {
      _playing!.cancel();
      setState(() => _playing = null);
      await sms.voiceStopPlaying();
      return;
    }
    final Uint8List? bytes = await _load();
    if (bytes == null || !mounted) return;
    final int millis = await sms.voicePlay(bytes);
    if (!mounted) return;
    if (millis < 0) {
      setState(() => _problem = ChatMediaProblem.failed);
      return;
    }
    setState(() {
      _playing = Timer(Duration(milliseconds: millis), () {
        if (mounted) setState(() => _playing = null);
      });
    });
  }

  void _open(Uint8List bytes) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ChatPicturePage(bytes: bytes)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final ChatMedia? media = widget.message.media;
    final ChatMediaProblem? problem = _problem;
    final Widget? trouble = problem == null
        ? null
        : InkWell(
            key: const ValueKey<String>('chat-media-problem'),
            onTap: problem == ChatMediaProblem.gone ? null : _load,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  problem == ChatMediaProblem.gone
                      ? Icons.hide_image_outlined
                      : Icons.refresh,
                  size: 18,
                  color: widget.foreground,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    problem == ChatMediaProblem.gone
                        ? l.chatMediaGone
                        : l.chatMediaFailed,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: widget.foreground,
                    ),
                  ),
                ),
              ],
            ),
          );
    if (_picture) {
      if (trouble != null) return trouble;
      final int? w = media?.width;
      final int? h = media?.height;
      final double ratio = w != null && h != null && w > 0 && h > 0
          ? (w / h).clamp(0.4, 2.5)
          : 1;
      final Uint8List? bytes = _bytes;
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260, maxHeight: 320),
        child: AspectRatio(
          aspectRatio: ratio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: bytes == null
                ? ColoredBox(
                    color: widget.foreground.withValues(alpha: 0.08),
                    child: const Center(
                      child: SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                : GestureDetector(
                    key: const ValueKey<String>('chat-picture'),
                    onTap: () => _open(bytes),
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      semanticLabel: l.chatPicture,
                      errorBuilder: (_, _, _) => Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: widget.foreground,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      );
    }
    if (_file) {
      final bool video = widget.message.kind == ChatContent.videoKind;
      final bool busy = _loading || _opening;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          InkWell(
            key: const ValueKey<String>('chat-file'),
            onTap: busy ? null : _openFile,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox.square(
                    dimension: 40,
                    child: busy
                        ? const Padding(
                            padding: EdgeInsets.all(10),
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            video
                                ? Icons.play_circle_outline
                                : Icons.insert_drive_file_outlined,
                            color: widget.foreground,
                            size: 32,
                          ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          media?.fileName ??
                              (video ? l.attachVideo : l.attachFile),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: widget.foreground,
                          ),
                        ),
                        if (media != null)
                          Text(
                            fileSize(media.size),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: widget.foreground.withValues(alpha: 0.8),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ),
          ?trouble,
        ],
      );
    }
    final bool playing = _playing != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              key: const ValueKey<String>('chat-voice-play'),
              tooltip: playing ? l.chatStop : l.chatPlay,
              color: widget.foreground,
              onPressed: _loading ? null : _play,
              icon: _loading
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(playing ? Icons.stop : Icons.play_arrow),
            ),
            Icon(Icons.graphic_eq, color: widget.foreground),
            const SizedBox(width: 8),
            Text(
              media?.millis == null
                  ? l.chatVoiceNote
                  : chatDuration(Duration(milliseconds: media!.millis!)),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: widget.foreground,
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        ?trouble,
      ],
    );
  }
}

/// A picture on its own, to zoom.
class ChatPicturePage extends StatelessWidget {
  const ChatPicturePage({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey<String>('chat-picture-page'),
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(context.l10n.chatPicture),
      ),
      body: InteractiveViewer(
        maxScale: 6,
        child: Center(
          child: Image.memory(bytes, semanticLabel: context.l10n.chatPicture),
        ),
      ),
    );
  }
}

/// Shown in place of the box while a voice note records.
class ChatVoiceRecorder extends StatefulWidget {
  const ChatVoiceRecorder({
    super.key,
    required this.onCancel,
    required this.onSend,
  });

  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  State<ChatVoiceRecorder> createState() => _ChatVoiceRecorderState();
}

class _ChatVoiceRecorderState extends State<ChatVoiceRecorder> {
  final Stopwatch _watch = Stopwatch()..start();
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 8, 8),
        child: Row(
          key: const ValueKey<String>('chat-voice-recorder'),
          children: <Widget>[
            IconButton(
              key: const ValueKey<String>('chat-voice-cancel'),
              tooltip: l.chatCancelVoice,
              onPressed: widget.onCancel,
              icon: const Icon(Icons.delete_outline),
            ),
            Icon(Icons.fiber_manual_record, color: theme.colorScheme.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${l.chatRecording} ${chatDuration(_watch.elapsed)}',
                style: theme.textTheme.bodyLarge,
              ),
            ),
            IconButton.filled(
              key: const ValueKey<String>('chat-voice-send'),
              tooltip: l.chatSendVoice,
              onPressed: widget.onSend,
              icon: const Icon(Icons.send),
            ),
          ],
        ),
      ),
    );
  }
}
