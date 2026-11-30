import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:zerotrust_messages/util/links.dart';

/// A text's words with its web links underlined; tapping one calls
/// [onOpen]. With [active] false the links are words like the rest.
class LinkedText extends StatefulWidget {
  const LinkedText({
    super.key,
    required this.text,
    required this.onOpen,
    this.style,
    this.active = true,
  });

  final String text;
  final TextStyle? style;
  final bool active;
  final void Function(Uri uri) onOpen;

  @override
  State<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<LinkedText> {
  final List<TapGestureRecognizer> _taps = <TapGestureRecognizer>[];

  void _drop() {
    for (final TapGestureRecognizer t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _drop();
    final List<FoundLink> links = widget.active
        ? Links.find(widget.text)
        : const <FoundLink>[];
    if (links.isEmpty) return Text(widget.text, style: widget.style);
    final List<InlineSpan> spans = <InlineSpan>[];
    int at = 0;
    for (final FoundLink link in links) {
      if (link.start > at) {
        spans.add(TextSpan(text: widget.text.substring(at, link.start)));
      }
      final TapGestureRecognizer tap = TapGestureRecognizer()
        ..onTap = () => widget.onOpen(link.uri);
      _taps.add(tap);
      spans.add(
        TextSpan(
          text: widget.text.substring(link.start, link.end),
          style: const TextStyle(decoration: TextDecoration.underline),
          recognizer: tap,
        ),
      );
      at = link.end;
    }
    if (at < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(at)));
    }
    return Text.rich(TextSpan(children: spans), style: widget.style);
  }
}
