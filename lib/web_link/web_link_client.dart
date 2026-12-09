import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'web_link_protocol.dart';

/// The browser's side of the link: asks the phone and waits for its
/// answer (see [WebLinkProtocol]).
class WebLinkClient {
  WebLinkClient({
    required this.channel,
    required this.keys,
    DateTime Function()? now,
    String? session,
  }) : _now = now ?? DateTime.now,
       session = session ?? WebLinkProtocol.newId();

  final WebLinkChannel channel;
  final WebLinkKeys keys;
  final DateTime Function() _now;

  /// This tab's own name.
  final String session;

  /// How long the phone gets to answer.
  static const Duration patience = Duration(seconds: 12);

  /// A big answer (a picture) may take longer: this long since its last
  /// part.
  static const Duration partPatience = Duration(seconds: 20);

  final Map<String, _Waiting> _waiting = <String, _Waiting>{};
  final StreamController<String> _changes =
      StreamController<String>.broadcast();
  StreamSubscription<String>? _frames;
  Future<void> _line = Future<void>.value();

  /// The phone this tab talks to, learned from its "hello". With two
  /// phones on one account only that one answers.
  String? host;

  /// News from the phone: what changed ("sms", "chat").
  Stream<String> get changes => _changes.stream;

  Future<void> open() async {
    await channel.open();
    _frames = channel.frames.listen((String sealed) {
      _line = _line.then((_) => _take(sealed)).catchError((Object _) {});
    });
  }

  Future<void> close() async {
    // The phone may forget this tab at once.
    try {
      await _send(WebLinkOps.bye, WebLinkProtocol.newId(), null);
    } on Object {
      // It forgets by itself after a minute.
    }
    await _frames?.cancel();
    _frames = null;
    for (final _Waiting w in _waiting.values) {
      w.timer.cancel();
      if (!w.done.isCompleted) w.done.completeError(const WebLinkNoAnswer());
    }
    _waiting.clear();
    await _changes.close();
    await channel.close();
  }

  /// Asks the phone for [op]. Throws [WebLinkNoAnswer] when it doesn't
  /// answer and [WebLinkRefused] when it says no.
  Future<Map<String, Object?>> ask(
    String op, [
    Map<String, Object?>? args,
    Duration timeout = patience,
  ]) async {
    if (op != WebLinkOps.hello && host == null) {
      // Not met yet: the first phone to say hello is the one.
      await ask(WebLinkOps.hello, null, timeout);
    }
    final String id = WebLinkProtocol.newId();
    final Completer<Map<String, Object?>> done =
        Completer<Map<String, Object?>>();
    final _Waiting waiting = _Waiting(done);
    waiting.timer = Timer(timeout, () => _giveUp(id));
    _waiting[id] = waiting;
    try {
      await _send(op, id, args);
    } on Object {
      _giveUp(id);
    }
    try {
      final Map<String, Object?> answer = await done.future;
      if (op == WebLinkOps.hello && answer['host'] is String) {
        host = answer['host']! as String;
      }
      return answer;
    } on WebLinkNoAnswer {
      // Gone, or the app started again under a new name: meet again.
      host = null;
      rethrow;
    } on WebLinkRefused catch (e) {
      if (e.why == WebLinkErrors.noHost) host = null;
      rethrow;
    }
  }

  Future<void> _send(String op, String id, Map<String, Object?>? args) async {
    await channel.send(
      await WebLinkProtocol.seal(<String, Object?>{
        'v': WebLinkProtocol.version,
        'f': WebLinkProtocol.fromWeb,
        's': session,
        'i': id,
        't': _now().millisecondsSinceEpoch,
        'o': op,
        'h': ?host,
        'a': ?args,
      }, keys.key),
    );
  }

  void _giveUp(String id) {
    final _Waiting? w = _waiting.remove(id);
    if (w == null) return;
    w.timer.cancel();
    if (!w.done.isCompleted) w.done.completeError(const WebLinkNoAnswer());
  }

  Future<void> _take(String sealed) async {
    final Map<String, Object?>? frame = await WebLinkProtocol.open(
      sealed,
      keys.key,
    );
    if (frame == null || frame['f'] != WebLinkProtocol.fromPhone) return;
    final String to = frame['s']! as String;
    if (to == WebLinkProtocol.everyone) {
      if (frame['o'] == WebLinkOps.changed && !_changes.isClosed) {
        final Object? a = frame['a'];
        final Object? what = a is Map ? a['what'] : null;
        _changes.add(what is String ? what : '');
      }
      return;
    }
    if (to != session) return;
    final String id = frame['i']! as String;
    final _Waiting? w = _waiting[id];
    if (w == null) return;
    final Object? part = frame['p'];
    final Object? parts = frame['n'];
    final Object? piece = frame['c'];
    if (part is! int || parts is! int || piece is! String) return;
    if (parts < 1 || parts > WebLinkProtocol.maxParts) return;
    if (part < 0 || part >= parts) return;
    w.parts ??= List<String?>.filled(parts, null);
    if (w.parts!.length != parts) return;
    w.parts![part] = piece;
    if (w.parts!.contains(null)) {
      // More is coming: wait from now.
      w.timer.cancel();
      w.timer = Timer(partPatience, () => _giveUp(id));
      return;
    }
    _waiting.remove(id);
    w.timer.cancel();
    try {
      final Object? answer = jsonDecode(w.parts!.join());
      if (answer is! Map<String, Object?>) throw const FormatException();
      if (answer['ok'] == true) {
        final Object? r = answer['r'];
        w.done.complete(
          r is Map<String, Object?> ? r : const <String, Object?>{},
        );
      } else {
        final Object? why = answer['e'];
        w.done.completeError(
          WebLinkRefused(why is String ? why : WebLinkErrors.failed),
        );
      }
    } on FormatException {
      w.done.completeError(const WebLinkRefused(WebLinkErrors.failed));
    }
  }

  @visibleForTesting
  int get waiting => _waiting.length;
}

class _Waiting {
  _Waiting(this.done);

  final Completer<Map<String, Object?>> done;
  late Timer timer;
  List<String?>? parts;
}
