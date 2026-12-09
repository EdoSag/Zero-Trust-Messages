import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'web_link_protocol.dart';

/// Frames over a Supabase Realtime broadcast: handed from one connected
/// client to the others and kept nowhere.
class SupabaseWebLinkChannel implements WebLinkChannel {
  SupabaseWebLinkChannel(this._client, this.topic);

  final SupabaseClient _client;
  final String topic;

  static const String _event = 'f';

  final StreamController<String> _frames = StreamController<String>.broadcast();
  RealtimeChannel? _channel;

  @override
  Stream<String> get frames => _frames.stream;

  @override
  Future<void> open() {
    final Completer<void> joined = Completer<void>();
    _channel = _client
        .channel(topic, opts: const RealtimeChannelConfig(self: false))
        .onBroadcast(
          event: _event,
          callback: (Map<String, dynamic> payload) {
            // Realtime hands over the frame alone, or wrapped with its
            // event's name, by version.
            final Object? inner = payload['payload'];
            final Object? frame = inner is Map ? inner['d'] : payload['d'];
            if (frame is String && !_frames.isClosed) _frames.add(frame);
          },
        )
        .subscribe((RealtimeSubscribeStatus status, Object? error) {
          if (joined.isCompleted) return;
          if (status == RealtimeSubscribeStatus.subscribed) {
            joined.complete();
          } else if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut) {
            joined.completeError(error ?? StateError(status.name));
          }
        });
    return joined.future;
  }

  @override
  Future<void> send(String frame) async {
    final RealtimeChannel? channel = _channel;
    if (channel == null) throw StateError('not open');
    await channel.sendBroadcastMessage(
      event: _event,
      payload: <String, dynamic>{'d': frame},
    );
  }

  @override
  Future<void> close() async {
    final RealtimeChannel? channel = _channel;
    _channel = null;
    if (channel != null) await _client.removeChannel(channel);
    await _frames.close();
  }
}

/// Makes the channel for a meeting place. Tests give one in memory.
final Provider<WebLinkChannel Function(String topic)> webLinkChannelProvider =
    Provider<WebLinkChannel Function(String topic)>(
      (Ref ref) =>
          (String topic) =>
              SupabaseWebLinkChannel(Supabase.instance.client, topic),
    );
