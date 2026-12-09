import 'dart:async';

import 'package:zerotrust_messages/web_link/web_link_backend.dart';
import 'package:zerotrust_messages/web_link/web_link_protocol.dart';

/// Meeting places in memory: what one channel sends, the others at the
/// same place get.
class MemoryWebLinkHub {
  final Map<String, List<MemoryWebLinkChannel>> _places =
      <String, List<MemoryWebLinkChannel>>{};

  /// Every frame that passed, as the server would see it.
  final List<String> sent = <String>[];

  /// No connection: joining fails.
  bool down = false;

  WebLinkChannel channel(String topic) => MemoryWebLinkChannel(this, topic);
}

class MemoryWebLinkChannel implements WebLinkChannel {
  MemoryWebLinkChannel(this.hub, this.topic);

  final MemoryWebLinkHub hub;
  final String topic;
  final StreamController<String> _frames = StreamController<String>.broadcast();
  bool _open = false;

  @override
  Stream<String> get frames => _frames.stream;

  @override
  Future<void> open() async {
    if (hub.down) throw StateError('no connection');
    _open = true;
    (hub._places[topic] ??= <MemoryWebLinkChannel>[]).add(this);
  }

  @override
  Future<void> send(String frame) async {
    if (!_open) throw StateError('not open');
    hub.sent.add(frame);
    for (final MemoryWebLinkChannel other in List<MemoryWebLinkChannel>.of(
      hub._places[topic] ?? const [],
    )) {
      if (!identical(other, this) && !other._frames.isClosed) {
        other._frames.add(frame);
      }
    }
  }

  @override
  Future<void> close() async {
    _open = false;
    hub._places[topic]?.remove(this);
    await _frames.close();
  }
}

class FakeWebLinkBackend implements WebLinkBackend {
  FakeWebLinkBackend({this.on = true});

  bool on;
  final List<(String, Map<String, Object?>)> asked =
      <(String, Map<String, Object?>)>[];
  final List<int> browserCounts = <int>[];
  final Map<String, Map<String, Object?>> answers =
      <String, Map<String, Object?>>{
        WebLinkOps.hello: <String, Object?>{
          'name': 'Test phone',
          'read': true,
          'send': true,
          'chat': true,
        },
        WebLinkOps.smsSend: <String, Object?>{'id': 1},
      };
  final Map<String, String> refuse = <String, String>{};

  @override
  Future<bool> isOn() async => on;

  @override
  Future<void> setOn(bool value) async => on = value;

  @override
  Future<void> browsersChanged(int count) async => browserCounts.add(count);

  @override
  Future<Map<String, Object?>> answer(
    String op,
    Map<String, Object?> args,
  ) async {
    final String? no = refuse[op];
    if (no != null) throw WebLinkRefused(no);
    final Map<String, Object?>? yes = answers[op];
    if (yes == null) throw const WebLinkRefused(WebLinkErrors.unknown);
    asked.add((op, args));
    return yes;
  }
}
