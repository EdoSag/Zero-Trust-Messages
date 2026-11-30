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

/// Why a message couldn't be sealed or opened on this phone.
enum ChatSessionProblem {
  /// Private chat is off here: no keys.
  noKeys,

  /// No conversation with that phone yet (or any more).
  noSession,

  /// The phone holds another key than the one the account signed.
  untrusted,

  /// Opened before: the same message came twice.
  duplicate,

  /// Built on a key of this phone that is gone (used, or too old).
  unknownKey,

  /// Not a sealed message, or one that doesn't hold.
  invalid,

  /// Anything else: the library failed.
  failed,
}

class ChatSessionException implements Exception {
  const ChatSessionException(this.problem, [this.message]);

  final ChatSessionProblem problem;
  final String? message;

  static ChatSessionProblem problemOf(String code) => switch (code) {
    'no_keys' => ChatSessionProblem.noKeys,
    'no_session' => ChatSessionProblem.noSession,
    'untrusted' => ChatSessionProblem.untrusted,
    'duplicate' => ChatSessionProblem.duplicate,
    'unknown_key' => ChatSessionProblem.unknownKey,
    'invalid' => ChatSessionProblem.invalid,
    _ => ChatSessionProblem.failed,
  };

  @override
  String toString() =>
      'ChatSessionException(${problem.name}${message == null ? '' : ', $message'})';
}

/// What a first message to a phone is built on, as the list hands it out.
@immutable
class ChatBundle {
  const ChatBundle({
    required this.registrationId,
    required this.signedPreKey,
    required this.kyberPreKey,
    this.preKey,
  });

  final int registrationId;
  final ChatSignedKey signedPreKey;
  final ChatSignedKey kyberPreKey;
  final ChatOneTimeKey? preKey;

  Map<String, Object?> toMap() => <String, Object?>{
    'registrationId': registrationId,
    'signedPreKey': <String, Object?>{
      'id': signedPreKey.id,
      'key': signedPreKey.key,
      'sig': signedPreKey.sig,
    },
    'kyberPreKey': <String, Object?>{
      'id': kyberPreKey.id,
      'key': kyberPreKey.key,
      'sig': kyberPreKey.sig,
    },
    'prekey': preKey == null
        ? null
        : <String, Object?>{'id': preKey!.id, 'key': preKey!.key},
  };
}

/// The phone's side of private chat: Signal's library, which makes and
/// keeps the keys and the conversations with other phones
/// (android/.../chat/). Only public halves and sealed messages come back.
///
/// The session calls take the identity key of the other phone, which the
/// caller has checked against the account's signature; they fail with
/// [ChatSessionException].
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

  /// Forgets every chat key, and every conversation, on this phone.
  Future<void> reset();

  /// Whether a conversation with that phone of [user] is running here.
  Future<bool> hasSession(String user, int device);

  /// The phones of [user] this phone has a conversation with.
  Future<List<int>> sessionDevices(String user);

  /// Starts (or starts over) the conversation with that phone.
  Future<void> startSession(
    String user,
    int device, {
    required String identityKey,
    required ChatBundle bundle,
  });

  /// Seals [plain] for that phone; base64url.
  Future<String> encrypt(
    String user,
    int device, {
    required String identityKey,
    required Uint8List plain,
  });

  /// Opens a message from that phone. Opening moves the conversation on,
  /// so a message opens once; with the relay's number for it
  /// ([messageId]) the text is kept until [forgetOpened], and the same
  /// message coming again under that number gives it back.
  Future<Uint8List> decrypt(
    String user,
    int device, {
    required String identityKey,
    required String body,
    int? messageId,
  });

  /// The app stored these messages: what was kept for them goes.
  Future<void> forgetOpened(List<int> messageIds);

  /// Forgets the conversation with that phone.
  Future<void> dropSession(String user, int device);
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

  /// Runs a session call, turning the library's refusals into
  /// [ChatSessionException].
  Future<T> _session<T>(String method, Map<String, Object?> args) async {
    try {
      return (await _channel.invokeMethod<T>(method, args)) as T;
    } on PlatformException catch (e) {
      throw ChatSessionException(
        ChatSessionException.problemOf(e.code),
        e.message,
      );
    }
  }

  @override
  Future<bool> hasSession(String user, int device) async =>
      await _session<bool?>('hasSession', <String, Object?>{
        'user': user,
        'device': device,
      }) ??
      false;

  @override
  Future<List<int>> sessionDevices(String user) async => <int>[
    for (final Object? d
        in await _session<List<Object?>?>('sessionDevices', <String, Object?>{
              'user': user,
            }) ??
            <Object?>[])
      (d! as num).toInt(),
  ];

  @override
  Future<void> startSession(
    String user,
    int device, {
    required String identityKey,
    required ChatBundle bundle,
  }) => _session<void>('startSession', <String, Object?>{
    'user': user,
    'device': device,
    'identityKey': identityKey,
    'bundle': bundle.toMap(),
  });

  @override
  Future<String> encrypt(
    String user,
    int device, {
    required String identityKey,
    required Uint8List plain,
  }) async => (await _session<String?>('encrypt', <String, Object?>{
    'user': user,
    'device': device,
    'identityKey': identityKey,
    'plain': plain,
  }))!;

  @override
  Future<Uint8List> decrypt(
    String user,
    int device, {
    required String identityKey,
    required String body,
    int? messageId,
  }) async => (await _session<Uint8List?>('decrypt', <String, Object?>{
    'user': user,
    'device': device,
    'identityKey': identityKey,
    'body': body,
    'messageId': ?messageId,
  }))!;

  @override
  Future<void> forgetOpened(List<int> messageIds) =>
      _session<void>('forgetOpened', <String, Object?>{'ids': messageIds});

  @override
  Future<void> dropSession(String user, int device) => _session<void>(
    'dropSession',
    <String, Object?>{'user': user, 'device': device},
  );
}

final Provider<ChatPlatform> chatPlatformProvider = Provider<ChatPlatform>(
  (Ref ref) => MethodChannelChatPlatform(),
);
