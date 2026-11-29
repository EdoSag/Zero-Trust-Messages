import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A key the phone's identity key signed: the signed key and the lasting
/// post-quantum key every first message is built on.
@immutable
class ChatSignedKey {
  const ChatSignedKey({
    required this.id,
    required this.key,
    required this.sig,
    this.at,
  });

  factory ChatSignedKey.fromMap(Map<Object?, Object?> map) => ChatSignedKey(
    id: (map['id']! as num).toInt(),
    key: map['key']! as String,
    sig: map['sig']! as String,
    at: map['at'] is num
        ? DateTime.fromMillisecondsSinceEpoch((map['at']! as num).toInt())
        : null,
  );

  final int id;

  /// The public key and its signature, base64url without padding.
  final String key;
  final String sig;

  /// When the phone made it.
  final DateTime? at;
}

/// A one-time key: used for one first message, then gone. The
/// post-quantum ones are signed by the phone's identity key.
@immutable
class ChatOneTimeKey {
  const ChatOneTimeKey({required this.id, required this.key, this.sig});

  factory ChatOneTimeKey.fromMap(Map<Object?, Object?> map) => ChatOneTimeKey(
    id: (map['id']! as num).toInt(),
    key: map['key']! as String,
    sig: map['sig'] as String?,
  );

  final int id;
  final String key;
  final String? sig;
}

/// The public halves of this phone's lasting chat keys.
@immutable
class ChatDevice {
  const ChatDevice({
    required this.account,
    required this.deviceId,
    required this.registrationId,
    required this.identityKey,
    required this.signedPreKey,
    required this.kyberPreKey,
  });

  factory ChatDevice.fromMap(Map<Object?, Object?> map) => ChatDevice(
    account: map['account']! as String,
    deviceId: (map['deviceId']! as num).toInt(),
    registrationId: (map['registrationId']! as num).toInt(),
    identityKey: map['identityKey']! as String,
    signedPreKey: ChatSignedKey.fromMap(
      map['signedPreKey']! as Map<Object?, Object?>,
    ),
    kyberPreKey: ChatSignedKey.fromMap(
      map['kyberPreKey']! as Map<Object?, Object?>,
    ),
  );

  /// The account the keys were made for.
  final String account;

  /// This phone's number among the account's phones (1 to 127).
  final int deviceId;
  final int registrationId;

  /// The phone's own identity key in the Signal protocol.
  final String identityKey;
  final ChatSignedKey signedPreKey;
  final ChatSignedKey kyberPreKey;
}

/// The phone's side of private chat: Signal's library, which makes and
/// keeps the keys (android/.../chat/). Only public halves come back.
abstract class ChatPlatform {
  /// False where there is no such library (anything but Android).
  bool get isSupported;

  /// This phone's keys, or null when it has none.
  Future<ChatDevice?> device();

  /// Makes the keys for [account]; ones it already has for it are kept.
  Future<ChatDevice> create(String account);

  /// Another device number: the one picked is taken on this account.
  Future<ChatDevice> newDeviceId();

  /// Replaces the signed key and the lasting post-quantum key.
  Future<ChatDevice> rotate();

  /// Makes new one-time keys, to publish.
  Future<({List<ChatOneTimeKey> ec, List<ChatOneTimeKey> kyber})> newPreKeys({
    required int ec,
    required int kyber,
  });

  /// The server has these one-time keys now.
  Future<void> markUploaded({required List<int> ec, required List<int> kyber});

  /// Forgets every chat key on this phone.
  Future<void> reset();
}

class MethodChannelChatPlatform implements ChatPlatform {
  static const MethodChannel _channel = MethodChannel('zt_messages/chat');

  @override
  bool get isSupported => !kIsWeb && Platform.isAndroid;

  Future<ChatDevice> _device(
    String method, [
    Map<String, Object?>? args,
  ]) async => ChatDevice.fromMap(
    (await _channel.invokeMethod<Map<Object?, Object?>>(method, args))!,
  );

  @override
  Future<ChatDevice?> device() async {
    if (!isSupported) return null;
    final Map<Object?, Object?>? map = await _channel
        .invokeMethod<Map<Object?, Object?>>('device');
    return map == null ? null : ChatDevice.fromMap(map);
  }

  @override
  Future<ChatDevice> create(String account) =>
      _device('create', <String, Object?>{'account': account});

  @override
  Future<ChatDevice> newDeviceId() => _device('newDeviceId');

  @override
  Future<ChatDevice> rotate() => _device('rotate');

  @override
  Future<({List<ChatOneTimeKey> ec, List<ChatOneTimeKey> kyber})> newPreKeys({
    required int ec,
    required int kyber,
  }) async {
    final Map<Object?, Object?> map = (await _channel
        .invokeMethod<Map<Object?, Object?>>('newPreKeys', <String, Object?>{
          'ec': ec,
          'kyber': kyber,
        }))!;
    List<ChatOneTimeKey> keys(String name) => <ChatOneTimeKey>[
      for (final Object? k in map[name]! as List<Object?>)
        ChatOneTimeKey.fromMap(k! as Map<Object?, Object?>),
    ];
    return (ec: keys('ec'), kyber: keys('kyber'));
  }

  @override
  Future<void> markUploaded({
    required List<int> ec,
    required List<int> kyber,
  }) => _channel.invokeMethod<void>('markUploaded', <String, Object?>{
    'ec': ec,
    'kyber': kyber,
  });

  @override
  Future<void> reset() async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('reset');
  }
}

final Provider<ChatPlatform> chatPlatformProvider = Provider<ChatPlatform>(
  (Ref ref) => MethodChannelChatPlatform(),
);
