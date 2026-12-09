import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../web_link/web_link_channel.dart';
import '../web_link/web_link_client.dart';
import '../web_link/web_link_protocol.dart';

/// Whether the phone answers.
enum WebPhoneLink { connecting, there, away }

@immutable
class WebSessionState {
  const WebSessionState({
    this.link = WebPhoneLink.connecting,
    this.name = '',
    this.canRead = false,
    this.canSend = false,
    this.chat = false,
    this.sms = 0,
    this.chats = 0,
  });

  final WebPhoneLink link;

  /// The phone's name, as it gave it.
  final String name;

  /// The phone lets ZT Messages read texts.
  final bool canRead;

  /// ZT Messages is the phone's SMS app, so it can send.
  final bool canSend;

  /// Private chat is running on the phone.
  final bool chat;

  /// Rise when the texts, or the private chats, changed on the phone.
  final int sms;
  final int chats;

  WebSessionState copyWith({
    WebPhoneLink? link,
    String? name,
    bool? canRead,
    bool? canSend,
    bool? chat,
    int? sms,
    int? chats,
  }) => WebSessionState(
    link: link ?? this.link,
    name: name ?? this.name,
    canRead: canRead ?? this.canRead,
    canSend: canSend ?? this.canSend,
    chat: chat ?? this.chat,
    sms: sms ?? this.sms,
    chats: chats ?? this.chats,
  );
}

/// The Messages app key while the account's vault is unlocked in this
/// browser. The phone holds the same one, which is all the two need.
final Provider<Uint8List?> webSessionKeyProvider = Provider<Uint8List?>((
  Ref ref,
) {
  final VaultState vault = ref.watch(vaultControllerProvider);
  return vault is VaultUnlocked && !vault.local ? vault.appKey : null;
});

/// How often the browser says it is still there. The phone forgets a tab
/// after a minute of silence.
final Provider<Duration> webSessionBeatProvider = Provider<Duration>(
  (Ref ref) => const Duration(seconds: 25),
);

final NotifierProvider<WebSession, WebSessionState> webSessionProvider =
    NotifierProvider<WebSession, WebSessionState>(WebSession.new);

/// The browser's connection to the phone: finds it, keeps saying it is
/// there, and passes on what the pages ask.
class WebSession extends Notifier<WebSessionState> {
  WebLinkClient? _client;
  StreamSubscription<String>? _news;
  Timer? _beat;
  int _generation = 0;
  bool _disposed = false;
  late WebLinkChannel Function(String topic) _channels;
  late Duration _every;

  @override
  WebSessionState build() {
    _channels = ref.watch(webLinkChannelProvider);
    _every = ref.watch(webSessionBeatProvider);
    _disposed = false;
    ref.listen(webSessionKeyProvider, (_, _) => _restart());
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      _stop();
    });
    Future<void>.microtask(_restart);
    return const WebSessionState();
  }

  void _set(WebSessionState next) {
    if (!_disposed) state = next;
  }

  Future<void> _stop() async {
    _beat?.cancel();
    _beat = null;
    final StreamSubscription<String>? news = _news;
    final WebLinkClient? client = _client;
    _news = null;
    _client = null;
    await news?.cancel();
    try {
      await client?.close();
    } on Object {
      // Closing anyway.
    }
  }

  Future<void> _restart() async {
    final int generation = ++_generation;
    await _stop();
    if (_disposed || generation != _generation) return;
    final Uint8List? appKey = ref.read(webSessionKeyProvider);
    _set(const WebSessionState());
    if (appKey == null) return;
    final WebLinkKeys keys = await WebLinkKeys.derive(appKey);
    if (_disposed || generation != _generation) return;
    final WebLinkClient client = WebLinkClient(
      channel: _channels(keys.topic),
      keys: keys,
    );
    try {
      await client.open();
    } on Object {
      // No connection: tried again at the next beat.
      if (_disposed || generation != _generation) return;
      _set(state.copyWith(link: WebPhoneLink.away));
      _beat = Timer(_every, _restart);
      return;
    }
    if (_disposed || generation != _generation) {
      await client.close();
      return;
    }
    _client = client;
    _news = client.changes.listen((String what) {
      if (what == 'chat') {
        _set(state.copyWith(chats: state.chats + 1));
      } else {
        _set(state.copyWith(sms: state.sms + 1));
      }
    });
    _beat = Timer.periodic(_every, (_) => hello());
    await hello();
  }

  /// Asks the phone whether it is there and what it can do.
  Future<void> hello() async {
    final int generation = _generation;
    try {
      final Map<String, Object?> r = await ask(WebLinkOps.hello);
      if (_disposed || generation != _generation) return;
      final Object? name = r['name'];
      _set(
        state.copyWith(
          name: name is String ? name : '',
          canRead: r['read'] == true,
          canSend: r['send'] == true,
          chat: r['chat'] == true,
        ),
      );
    } on Object {
      // Shown as "can't reach your phone" by [ask].
    }
  }

  /// Asks the phone. Throws [WebLinkNoAnswer] when it doesn't answer and
  /// [WebLinkRefused] when it says no.
  Future<Map<String, Object?>> ask(
    String op, [
    Map<String, Object?>? args,
    Duration timeout = WebLinkClient.patience,
  ]) async {
    final WebLinkClient? client = _client;
    final int generation = _generation;
    if (client == null) throw const WebLinkNoAnswer();
    try {
      final Map<String, Object?> answer = await client.ask(op, args, timeout);
      _heard(generation);
      return answer;
    } on WebLinkRefused {
      // It said no, so it is there.
      _heard(generation);
      rethrow;
    } on WebLinkNoAnswer {
      if (!_disposed && generation == _generation) {
        _set(state.copyWith(link: WebPhoneLink.away));
      }
      rethrow;
    }
  }

  void _heard(int generation) {
    if (_disposed || generation != _generation) return;
    if (state.link == WebPhoneLink.there) return;
    // Back after being away: the pages ask for everything again.
    _set(
      state.copyWith(
        link: WebPhoneLink.there,
        sms: state.sms + 1,
        chats: state.chats + 1,
      ),
    );
  }
}
