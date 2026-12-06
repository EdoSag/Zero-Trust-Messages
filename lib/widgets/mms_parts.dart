import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/sms/sms.dart';

/// A picture of a picture message, inside its bubble. The box has its
/// size before the picture is read, so the list doesn't jump. A tap opens
/// it full screen.
class MmsPicture extends ConsumerStatefulWidget {
  const MmsPicture({super.key, required this.file});

  final MmsAttachment file;

  static const double width = 220;
  static const double height = 180;

  @override
  ConsumerState<MmsPicture> createState() => _MmsPictureState();
}

class _MmsPictureState extends ConsumerState<MmsPicture> {
  late Future<Uint8List?> _picture = ref
      .read(pictureCacheProvider)
      .get(widget.file.partId);

  @override
  void didUpdateWidget(MmsPicture old) {
    super.didUpdateWidget(old);
    if (old.file.partId != widget.file.partId) {
      _picture = ref.read(pictureCacheProvider).get(widget.file.partId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: MmsPicture.width,
      height: MmsPicture.height,
      child: FutureBuilder<Uint8List?>(
        future: _picture,
        builder: (BuildContext context, AsyncSnapshot<Uint8List?> read) {
          final Uint8List? bytes = read.data;
          if (bytes == null) {
            return ColoredBox(
              color: scheme.surfaceContainerHigh,
              child: Center(
                child: read.connectionState == ConnectionState.done
                    ? Icon(
                        Icons.broken_image_outlined,
                        color: scheme.onSurfaceVariant,
                        semanticLabel: context.l10n.pictureCantShow,
                      )
                    : const SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
              ),
            );
          }
          return Semantics(
            label: context.l10n.picture,
            button: true,
            child: GestureDetector(
              key: ValueKey<String>('picture-${widget.file.partId}'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PicturePage(file: widget.file),
                ),
              ),
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: scheme.surfaceContainerHigh,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One picture on the whole screen, to pinch and move.
class PicturePage extends ConsumerWidget {
  const PicturePage({super.key, required this.file});

  final MmsAttachment file;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(context.l10n.picture),
      ),
      body: FutureBuilder<Uint8List?>(
        future: ref.read(pictureCacheProvider).get(file.partId, maxSide: 2048),
        builder: (BuildContext context, AsyncSnapshot<Uint8List?> read) {
          final Uint8List? bytes = read.data;
          if (bytes == null) {
            return Center(
              child: read.connectionState == ConnectionState.done
                  ? Text(
                      context.l10n.pictureCantShow,
                      style: const TextStyle(color: Colors.white),
                    )
                  : const CircularProgressIndicator(),
            );
          }
          return InteractiveViewer(
            maxScale: 5,
            child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
          );
        },
      ),
    );
  }
}

/// A file of a picture message that isn't a picture (a video, a sound, a
/// contact card): what it is and its name. A tap hands it to an app that
/// can open it.
class MmsFileChip extends ConsumerWidget {
  const MmsFileChip({super.key, required this.file, required this.color});

  final MmsAttachment file;

  /// The colour of the bubble's words.
  final Color color;

  static String kindOf(AppL10n l, MmsAttachment file) => file.isVideo
      ? l.video
      : file.isSound
      ? l.sound
      : file.isContactCard
      ? l.contactCard
      : l.file;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (file.isSound) return MmsSoundChip(file: file, color: color);
    final AppL10n l = context.l10n;
    final String kind = kindOf(l, file);
    return InkWell(
      key: ValueKey<String>('file-${file.partId}'),
      onTap: () async {
        final bool opened = await ref
            .read(smsPlatformProvider)
            .openAttachment(file);
        if (opened || !context.mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l.noAppToOpen)));
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              file.isVideo
                  ? Icons.videocam_outlined
                  : file.isSound
                  ? Icons.audiotrack_outlined
                  : file.isContactCard
                  ? Icons.contact_page_outlined
                  : Icons.insert_drive_file_outlined,
              color: color,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                file.name.isEmpty ? kind : '$kind · ${file.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A sound of a picture message (a voice message): a tap plays it here,
/// and a second tap stops it. One the phone can't play is handed to an
/// app that can.
class MmsSoundChip extends ConsumerStatefulWidget {
  const MmsSoundChip({super.key, required this.file, required this.color});

  final MmsAttachment file;
  final Color color;

  @override
  ConsumerState<MmsSoundChip> createState() => _MmsSoundChipState();
}

class _MmsSoundChipState extends ConsumerState<MmsSoundChip> {
  late final SmsPlatform _sms = ref.read(smsPlatformProvider);
  bool _playing = false;
  Duration? _length;
  Timer? _done;

  @override
  void dispose() {
    _done?.cancel();
    if (_playing) _sms.voiceStopPlaying().ignore();
    super.dispose();
  }

  Future<void> _tap() async {
    final AppL10n l = context.l10n;
    if (_playing) {
      _done?.cancel();
      setState(() => _playing = false);
      await _sms.voiceStopPlaying();
      return;
    }
    final int millis = await _sms.playMmsSound(widget.file);
    if (!mounted) return;
    if (millis < 0) {
      final bool opened = await _sms.openAttachment(widget.file);
      if (opened || !mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.noAppToOpen)));
      return;
    }
    _done?.cancel();
    setState(() {
      _playing = true;
      if (millis > 0) _length = Duration(milliseconds: millis);
    });
    _done = Timer(Duration(milliseconds: millis > 0 ? millis + 200 : 1000), () {
      if (mounted) setState(() => _playing = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final Duration? length = _length;
    return InkWell(
      key: ValueKey<String>('file-${widget.file.partId}'),
      onTap: _tap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              _playing ? Icons.stop_circle_outlined : Icons.play_circle_outline,
              key: ValueKey<String>(_playing ? 'sound-stop' : 'sound-play'),
              color: widget.color,
              size: 32,
              semanticLabel: _playing ? l.stopSound : l.playSound,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                length == null
                    ? l.sound
                    : '${l.sound} · ${length.inMinutes}:${(length.inSeconds % 60).toString().padLeft(2, '0')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: widget.color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
