import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'web_link_backend.dart';
import 'web_link_channel.dart';
import 'web_link_protocol.dart';

@immutable
class WebLinkHostState {
  const WebLinkHostState({
    this.on = false,
    this.running = false,
    this.browsers = 0,
    this.failed = false,
  });

  /// The switch in Settings (kept on this phone only).
  final bool on;

  /// Listening for a browser now (on, and the vault is unlocked).
  final bool running;

  /// Browser tabs that asked for something in the last minute.
  final int browsers;

  /// Couldn't start listening (no connection); it tries again.
  final bool failed;

  WebLinkHostState copyWith({
    bool? on,
    bool? running,
    int? browsers,
    bool? failed,
  }) => WebLinkHostState(
    on: on ?? this.on,
    running: running ?? this.running,
    browsers: browsers ?? this.browsers,
    failed: failed ?? this.failed,
  );
}

/// The current time; tests move it.
final Provider<DateTime Function()> webLinkClockProvider =
    Provider<DateTime Function()>((Ref ref) => DateTime.now);

/// The Messages app key while the vault of an account is unlocked; null
/// while locked, and for data kept on the phone with no account (there
/// is nothing for a browser to sign in to then).
final Provider<Uint8List?> webLinkAppKeyProvider = Provider<Uint8List?>((
  Ref ref,
) {
  final VaultState vault = ref.watch(vaultControllerProvider);
  return vault is VaultUnlocked && !vault.local ? vault.appKey : null;
});

/// Counts as using the app, for auto-lock: a browser asking through the
/// phone keeps the vault open like a touch does.
final Provider<void Function()> webLinkTouchProvider =
    Provider<void Function()>(
      (Ref ref) =>
          () => ref.read(vaultControllerProvider.notifier).touch(),
    );

final NotifierProvider<WebLinkHost, WebLinkHostState> webLinkHostProvider =
    NotifierProvider<WebLinkHost, WebLinkHostState>(WebLinkHost.new);

/// The phone's side of the web companion: while the switch is on and the
/// vault unlocked, it listens at the link's meeting place and answers
/// what a browser signed in to the same account asks (see
/// [WebLinkProtocol]). Off by default.
class WebLinkHost extends Notifier<WebLinkHostState> {
  /// A browser that asked nothing for this long counts as gone.
  static const Duration browserGone = Duration(seconds: 60);

  /// After a failed start, the next try.
  static const Duration retry = Duration(seconds: 20);

  WebLinkChannel? _channel;
  StreamSubscription<String>? _frames;
  WebLinkKeys? _keys;
  Timer? _tick;
  Timer? _retry;
  int _generation = 0;

  /// This phone's name on the link, new each time the app starts. A
  /// browser learns it from "hello" and puts it on what it asks next, so
  /// that with two phones on one account only the one it talks to
  /// answers, and a text is never sent twice.
  final String _id = WebLinkProtocol.newId();

  /// When this app started listening for the first time. Nothing written
  /// before it is taken: what was taken then is no longer remembered.
  DateTime? _born;

  /// Requests taken, by session and id, with when: none is taken twice.
  /// Kept while the link is down (locked, switched off and on), so a
  /// recorded request can't be played again after it comes back.
  final Map<String, DateTime> _taken = <String, DateTime>{};

  /// When each browser tab last asked.
  final Map<String, DateTime> _seen = <String, DateTime>{};

  /// One answer at a time, in the order asked.
  Future<void> _line = Future<void>.value();

  DateTime get _now => ref.read(webLinkClockProvider)();
  late WebLinkBackend _backend;
  bool _disposed = false;

  @override
  WebLinkHostState build() {
    ref.listen(webLinkAppKeyProvider, (_, _) => _update());
    // A text came or went, a chat message changed: browsers ask again.
    ref.listen(smsChangesProvider, (_, _) => changed('sms'));
    ref.listen(
      chatServiceProvider.select((ChatServiceState s) => s.version),
      (_, _) => changed('chat'),
    );
    _backend = ref.watch(webLinkBackendProvider);
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      _stop();
    });
    Future<void>.microtask(_load);
    return const WebLinkHostState();
  }

  Future<void> _load() async {
    final bool on = await _backend.isOn();
    if (_disposed) return;
    state = state.copyWith(on: on);
    await _update();
  }

  /// Turns the web companion on or off on this phone.
  Future<void> setOn(bool on) async {
    await _backend.setOn(on);
    state = state.copyWith(on: on);
    await _update();
  }

  /// Something changed on the phone (a text came, a chat message): every
  /// browser is told to ask again.
  void changed(String what) {
    if (_channel == null || _seen.isEmpty) return;
    _say(<String, Object?>{
      'v': WebLinkProtocol.version,
      'f': WebLinkProtocol.fromPhone,
      's': WebLinkProtocol.everyone,
      'i': WebLinkProtocol.newId(),
      't': _now.millisecondsSinceEpoch,
      'o': WebLinkOps.changed,
      'a': <String, Object?>{'what': what},
    });
  }

  Future<void> _update() async {
    final Uint8List? appKey = ref.read(webLinkAppKeyProvider);
    if (!state.on || appKey == null) {
      _generation++;
      await _stop();
      return;
    }
    if (_channel != null) return;
    final int generation = ++_generation;
    final WebLinkKeys keys = await WebLinkKeys.derive(appKey);
    if (generation != _generation) return;
    final WebLinkChannel channel = ref.read(webLinkChannelProvider)(keys.topic);
    try {
      await channel.open();
    } on Object {
      await channel.close().catchError((Object _) {});
      if (generation != _generation) return;
      state = state.copyWith(running: false, failed: true);
      _retry?.cancel();
      _retry = Timer(retry, _update);
      return;
    }
    if (generation != _generation) {
      await channel.close().catchError((Object _) {});
      return;
    }
    _keys = keys;
    _channel = channel;
    _born ??= _now;
    _frames = channel.frames.listen(_incoming);
    _tick = Timer.periodic(const Duration(seconds: 15), (_) => _sweep());
    state = state.copyWith(running: true, failed: false);
  }

  Future<void> _stop() async {
    _retry?.cancel();
    _retry = null;
    _tick?.cancel();
    _tick = null;
    await _frames?.cancel();
    _frames = null;
    final WebLinkChannel? channel = _channel;
    _channel = null;
    _keys = null;
    final bool had = _seen.isNotEmpty;
    _seen.clear();
    if (had) _backend.browsersChanged(0).ignore();
    await channel?.close().catchError((Object _) {});
    if (_disposed) return;
    if (state.running || state.browsers != 0 || state.failed) {
      state = state.copyWith(running: false, browsers: 0, failed: false);
    }
  }

  void _sweep() {
    final DateTime now = _now;
    _taken.removeWhere(
      (_, DateTime at) => now.difference(at).abs() > WebLinkProtocol.maxAge * 2,
    );
    final int before = _seen.length;
    _seen.removeWhere(
      (_, DateTime at) => now.difference(at).abs() > browserGone,
    );
    if (_seen.length != before) _browsers();
  }

  void _browsers() {
    if (state.browsers == _seen.length) return;
    state = state.copyWith(browsers: _seen.length);
    _backend.browsersChanged(_seen.length).ignore();
  }

  void _incoming(String sealed) {
    _line = _line.then((_) => _take(sealed)).catchError((Object _) {});
  }

  Future<void> _take(String sealed) async {
    final WebLinkKeys? keys = _keys;
    if (keys == null) return;
    final Map<String, Object?>? frame = await WebLinkProtocol.open(
      sealed,
      keys.key,
    );
    if (frame == null || frame['f'] != WebLinkProtocol.fromWeb) return;
    final String session = frame['s']! as String;
    final String id = frame['i']! as String;
    final Object? op = frame['o'];
    if (op is! String || session == WebLinkProtocol.everyone) return;
    if (session.length > 64 || id.length > 64) return;
    final DateTime now = _now;
    final DateTime at = DateTime.fromMillisecondsSinceEpoch(frame['t']! as int);
    // Too old, too new, or taken before: not answered at all, so a
    // recorded request can't be played again.
    if (now.difference(at).abs() > WebLinkProtocol.maxAge) return;
    final DateTime? born = _born;
    if (born != null && at.isBefore(born)) return;
    // Meant for another phone of this account.
    final Object? host = frame['h'];
    if (host != null && host != _id) return;
    final String name = '$session/$id';
    if (_taken.containsKey(name)) return;
    _taken[name] = now;

    if (op == WebLinkOps.bye) {
      if (_seen.remove(session) != null) _browsers();
      return;
    }
    _seen[session] = now;
    _browsers();
    // Someone is using the vault, through the browser.
    ref.read(webLinkTouchProvider)();

    final Object? rawArgs = frame['a'];
    final Map<String, Object?> args = rawArgs is Map<String, Object?>
        ? rawArgs
        : const <String, Object?>{};
    Map<String, Object?> answer;
    try {
      // Everything but "hello" must name this phone.
      if (op != WebLinkOps.hello && host != _id) {
        throw const WebLinkRefused(WebLinkErrors.noHost);
      }
      answer = <String, Object?>{
        'ok': true,
        'r': <String, Object?>{
          ...await _backend.answer(op, args),
          if (op == WebLinkOps.hello) 'host': _id,
        },
      };
    } on WebLinkRefused catch (e) {
      answer = <String, Object?>{'ok': false, 'e': e.why};
    } on Object {
      answer = <String, Object?>{'ok': false, 'e': WebLinkErrors.failed};
    }
    List<String> parts = WebLinkProtocol.pieces(jsonEncode(answer));
    if (parts.length > WebLinkProtocol.maxParts) {
      parts = <String>[
        jsonEncode(<String, Object?>{'ok': false, 'e': WebLinkErrors.tooBig}),
      ];
    }
    for (int p = 0; p < parts.length; p++) {
      await _say(<String, Object?>{
        'v': WebLinkProtocol.version,
        'f': WebLinkProtocol.fromPhone,
        's': session,
        'i': id,
        't': _now.millisecondsSinceEpoch,
        'p': p,
        'n': parts.length,
        'c': parts[p],
      });
    }
  }

  Future<void> _say(Map<String, Object?> frame) async {
    final WebLinkChannel? channel = _channel;
    final WebLinkKeys? keys = _keys;
    if (channel == null || keys == null) return;
    try {
      await channel.send(await WebLinkProtocol.seal(frame, keys.key));
    } on Object {
      // The browser asks again when no answer comes.
    }
  }
}
