import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zerotrust_messages/sms/sms.dart';

/// The server's side of waking a closed app (see
/// `supabase/migrations/20261206090000_chat_wake.sql`).
abstract class ChatWakeServer {
  /// Keeps the hash of this phone's check secret, and its push address.
  Future<void> set(int device, String checkHash, String? pushUrl);

  /// Forgets this phone's row.
  Future<void> clear(int device);
}

class SupabaseChatWakeServer implements ChatWakeServer {
  SupabaseChatWakeServer(this._client);

  final SupabaseClient _client;

  @override
  Future<void> set(int device, String checkHash, String? pushUrl) =>
      _client.rpc<void>(
        'zt_chat_set_wake',
        params: <String, Object?>{
          'p_device': device,
          'p_check_hash': checkHash,
          'p_push_url': pushUrl,
        },
      );

  @override
  Future<void> clear(int device) => _client.rpc<void>(
    'zt_chat_clear_wake',
    params: <String, Object?>{'p_device': device},
  );
}

final Provider<ChatWakeServer> chatWakeServerProvider =
    Provider<ChatWakeServer>(
      (Ref ref) => SupabaseChatWakeServer(Supabase.instance.client),
    );

/// The server's public address and key, which the phone's checks use.
final Provider<({String url, String key})?> chatWakeConfigProvider =
    Provider<({String url, String key})?>((Ref ref) {
      try {
        final String? url = dotenv.env['SUPABASE_URL'];
        final String? key = dotenv.env['SUPABASE_ANON_KEY'];
        if (url == null || key == null) return null;
        return (url: url, key: key);
      } on Object {
        return null;
      }
    });

/// How waking stands on this phone.
@immutable
class ChatWakeState {
  const ChatWakeState({
    this.on = false,
    this.userOff = false,
    this.distributors = const <String>[],
    this.distributor,
    this.pushing = false,
  });

  /// The checks run while the app is closed.
  final bool on;

  /// The user turned them off.
  final bool userOff;

  /// UnifiedPush distributor apps on the phone.
  final List<String> distributors;

  /// The one in use.
  final String? distributor;

  /// The server has a push address for this phone.
  final bool pushing;
}

/// Waking the app for private chat while it is closed, without Google:
/// a check every 15 minutes or so, and UnifiedPush when the user has a
/// distributor app. The phone's secret only answers "does anything wait
/// for this phone?"; the notification names nobody.
class ChatWake {
  ChatWake(this.ref);

  final Ref ref;

  /// The server was given this phone's row since the app started.
  bool _confirmed = false;

  SmsPlatform get _phone => ref.read(smsPlatformProvider);
  ChatWakeServer get _server => ref.read(chatWakeServerProvider);

  static String hashOf(String secret) =>
      sha256.convert(utf8.encode(secret)).toString();

  static String newSecret([Random? random]) {
    final Random r = random ?? Random.secure();
    return base64Url
        .encode(List<int>.generate(32, (_) => r.nextInt(256)))
        .replaceAll('=', '');
  }

  Future<ChatWakeState> state() async {
    final Map<Object?, Object?> s =
        await _phone.wakeState() ?? const <Object?, Object?>{};
    return ChatWakeState(
      on: s['secret'] is String,
      userOff: s['userOff'] == true,
      distributors: await _phone.pushDistributors(),
      distributor: await _phone.pushDistributor(),
      pushing: s['uploaded'] is String,
    );
  }

  /// Brings the server's row in line with the phone (private chat runs
  /// on [device]): sets the checks up once, and hands over a new push
  /// address. The app was opened, so the next waiting message notifies.
  Future<void> sync(int device) async {
    final ({String url, String key})? config = ref.read(chatWakeConfigProvider);
    final Map<Object?, Object?>? s = await _phone.wakeState();
    if (config == null || s == null || s['userOff'] == true) return;
    final Object? secret = s['secret'];
    final Object? endpoint = s['endpoint'];
    final String? push = endpoint is String ? endpoint : null;
    if (secret is! String) {
      final String fresh = newSecret();
      await _server.set(device, hashOf(fresh), push);
      await _phone.wakeStart(url: config.url, key: config.key, secret: fresh);
      await _phone.wakeUploaded(push);
    } else if (s['uploaded'] != push || !_confirmed) {
      // Also once each time the app starts: the server drops the row
      // with a phone it hadn't seen for long, and the phone can't tell.
      await _server.set(device, hashOf(secret), push);
      await _phone.wakeUploaded(push);
    }
    _confirmed = true;
    await _phone.wakeSeen();
  }

  /// The app was opened: the next waiting message notifies again.
  Future<void> seen() => _phone.wakeSeen();

  /// The user turns the checks on again.
  Future<void> turnOn(int device) async {
    await _phone.wakeStop(userOff: false);
    await sync(device);
  }

  /// The user turns them off: the phone forgets its secret, the server
  /// its row.
  Future<void> turnOff(int device) async {
    await _phone.wakeStop(userOff: true);
    await _server.clear(device);
  }

  /// Private chat is off on this phone: nothing to wake for.
  Future<void> stop() => _phone.wakeStop(userOff: false);

  /// Uses [distributor] for UnifiedPush (null: none). Its address comes
  /// a moment later; it is handed to the server once it does.
  Future<void> usePush(int device, String? distributor) async {
    if (distributor == null) {
      await _phone.pushUnregister();
    } else {
      await _phone.pushRegister(distributor);
      for (int i = 0; i < 10; i++) {
        final Map<Object?, Object?>? s = await _phone.wakeState();
        if (s?['endpoint'] is String) break;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    await sync(device);
  }
}

final Provider<ChatWake> chatWakeProvider = Provider<ChatWake>(ChatWake.new);
