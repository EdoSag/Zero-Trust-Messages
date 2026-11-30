import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/chat/chat_platform.dart';

/// Why the list of chat keys said no.
enum ChatDirectoryProblem {
  /// The account's database has no chat tables yet.
  notSetUp,

  /// Five phones of this account have private chat on already.
  tooManyDevices,

  /// The device number is taken by another phone of the account.
  deviceIdTaken,

  /// Too many key requests today.
  tooManyFetches,

  /// The server couldn't be reached, or anything else.
  failed,
}

class ChatDirectoryException implements Exception {
  const ChatDirectoryException(this.problem, [this.detail]);

  final ChatDirectoryProblem problem;
  final Object? detail;

  @override
  String toString() => 'ChatDirectoryException(${problem.name}, $detail)';
}

/// What the account signs to say "this phone is mine": who, which phone,
/// and the phone's identity key. A signature made for one phone or one
/// account is worth nothing for another.
List<int> chatDeviceStatement({
  required String userId,
  required int deviceId,
  required int registrationId,
  required String identityKey,
}) => utf8.encode(
  'zt/chat-device/v1|$userId|$deviceId|$registrationId|$identityKey',
);

/// This phone's row in the list, as the server has it.
@immutable
class ChatPublishedDevice {
  const ChatPublishedDevice({
    required this.identityKey,
    required this.signedPreKeyId,
    required this.kyberPreKeyId,
  });

  final String identityKey;
  final int signedPreKeyId;
  final int kyberPreKeyId;
}

/// One phone of someone else, as fetched. Trust it only after
/// [ChatPeerKeys.checked].
@immutable
class ChatPeerDevice {
  const ChatPeerDevice({
    required this.deviceId,
    required this.registrationId,
    required this.identityKey,
    required this.identitySig,
    this.signedPreKey,
    this.kyberPreKey,
    this.preKey,
  });

  factory ChatPeerDevice.fromJson(Map<String, Object?> json) {
    ChatSignedKey? signed(Object? value) => value is Map
        ? ChatSignedKey.fromMap(value.cast<Object?, Object?>())
        : null;
    final Object? one = json['prekey'];
    return ChatPeerDevice(
      deviceId: (json['device_id']! as num).toInt(),
      registrationId: (json['registration_id']! as num).toInt(),
      identityKey: json['identity_key']! as String,
      identitySig: json['identity_sig']! as String,
      signedPreKey: signed(json['signed_prekey']),
      kyberPreKey: signed(json['kyber_prekey']),
      preKey: one is Map
          ? ChatOneTimeKey.fromMap(one.cast<Object?, Object?>())
          : null,
    );
  }

  final int deviceId;
  final int registrationId;
  final String identityKey;

  /// The account's signature over [chatDeviceStatement].
  final String identitySig;

  /// What a first message is built on; null when only identities were asked.
  final ChatSignedKey? signedPreKey;
  final ChatSignedKey? kyberPreKey;
  final ChatOneTimeKey? preKey;
}

/// Someone's chat keys, as the server gave them.
@immutable
class ChatPeerKeys {
  const ChatPeerKeys({
    required this.userId,
    required this.identity,
    required this.devices,
  });

  factory ChatPeerKeys.fromJson(Map<String, Object?> json) => ChatPeerKeys(
    userId: json['user_id']! as String,
    identity: ZtPublicIdentity.fromJson(
      (json['identity']! as Map<Object?, Object?>).cast<String, Object?>(),
    ),
    devices: <ChatPeerDevice>[
      for (final Object? d in json['devices']! as List<Object?>)
        ChatPeerDevice.fromJson((d! as Map<Object?, Object?>).cast()),
    ],
  );

  final String userId;

  /// The account's public identity. Whether it is the right person's is
  /// for the two people to compare; everything below hangs on it.
  final ZtPublicIdentity identity;
  final List<ChatPeerDevice> devices;

  /// The same keys with only the phones the account really signed: a
  /// phone the server made up, or moved here from another account, is
  /// dropped. Never write to a phone that isn't in this list.
  Future<ChatPeerKeys> checked() async {
    final List<ChatPeerDevice> good = <ChatPeerDevice>[];
    for (final ChatPeerDevice d in devices) {
      bool ok = false;
      try {
        ok = await Signing.verify(
          chatDeviceStatement(
            userId: userId,
            deviceId: d.deviceId,
            registrationId: d.registrationId,
            identityKey: d.identityKey,
          ),
          signature: ZtBase64.decode(d.identitySig),
          publicKey: identity.signPublic,
        );
      } on Object {
        // A signature that isn't even one.
      }
      if (ok) good.add(d);
    }
    return ChatPeerKeys(userId: userId, identity: identity, devices: good);
  }
}

/// The list of public chat keys on the server (supabase/migrations/ in
/// this repository). It can hand out keys; it can't read a message, and
/// a phone checks every key it gets ([ChatPeerKeys.checked]).
abstract class ChatDirectory {
  /// The signed-in account, or null.
  String? get userId;

  /// Makes sure the account's public identity is listed.
  Future<void> publishAccount(ZtPublicIdentity identity);

  /// This account's phone number [deviceId], or null when not listed.
  Future<ChatPublishedDevice?> device(int deviceId);

  /// Lists a new phone, with the account's signature on its identity key.
  Future<void> addDevice(ChatDevice device, String identitySig);

  /// The phone's signed and post-quantum keys changed.
  Future<void> updateKeys(ChatDevice device);

  /// "This phone is still here": phones silent for weeks are left out.
  Future<void> checkIn(int deviceId);

  /// The numbers of the phone's one-time keys that are on the list,
  /// waiting to be used.
  Future<({List<int> ec, List<int> kyber})> keyIds(int deviceId);

  Future<void> addPreKeys(
    int deviceId, {
    required List<ChatOneTimeKey> ec,
    required List<ChatOneTimeKey> kyber,
  });

  /// Takes the phone off the list, and the account too when it was its
  /// last phone.
  Future<void> removeDevice(int deviceId);

  /// Someone's identity keys, or null when they have no private chat.
  Future<ChatPeerKeys?> identityOf(String userId);

  /// Someone's keys for a first message. Uses up one-time keys.
  Future<ChatPeerKeys?> fetchKeys(String userId);
}

/// The chat tables and functions. They are this repository's own
/// (supabase/migrations/), not the core's yet, so the shared release
/// checks, which read table names off `.from('...')` calls, don't know
/// them; they are built and tested by the "Chat database" step of the
/// build instead (tool/chat_database_check.dart).
abstract final class ChatTables {
  static const String accounts = 'zt_chat_accounts';
  static const String devices = 'zt_chat_devices';
  static const String preKeys = 'zt_chat_prekeys';
  static const String identityOf = 'zt_chat_identity';
  static const String fetchKeys = 'zt_chat_fetch_keys';

  // The relay (chat_relay.dart).
  static const String queue = 'zt_chat_queue';
  static const String bells = 'zt_chat_bells';
  static const String send = 'zt_chat_send';
}

class SupabaseChatDirectory implements ChatDirectory {
  SupabaseChatDirectory(this._client);

  final SupabaseClient _client;

  @override
  String? get userId => _client.auth.currentUser?.id;

  String get _me {
    final String? id = userId;
    if (id == null) {
      throw const ChatDirectoryException(
        ChatDirectoryProblem.failed,
        'signed out',
      );
    }
    return id;
  }

  /// Runs [work], turning the server's errors into [ChatDirectoryException].
  Future<T> _guard<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on ChatDirectoryException {
      rethrow;
    } on PostgrestException catch (e) {
      throw ChatDirectoryException(problemOf(e.code, e.message), e);
    } on Object catch (e) {
      throw ChatDirectoryException(ChatDirectoryProblem.failed, e);
    }
  }

  /// What a database error means here.
  @visibleForTesting
  static ChatDirectoryProblem problemOf(String? code, String message) {
    // No such table or function: the chat SQL hasn't been run yet.
    if (code == 'PGRST205' ||
        code == 'PGRST202' ||
        code == '42P01' ||
        code == '42883') {
      return ChatDirectoryProblem.notSetUp;
    }
    if (message.contains('zt_chat_too_many_devices')) {
      return ChatDirectoryProblem.tooManyDevices;
    }
    if (message.contains('zt_chat_too_many_fetches')) {
      return ChatDirectoryProblem.tooManyFetches;
    }
    // A row with this account and device number is there already.
    if (code == '23505') return ChatDirectoryProblem.deviceIdTaken;
    return ChatDirectoryProblem.failed;
  }

  @override
  Future<void> publishAccount(ZtPublicIdentity identity) => _guard(() async {
    final Map<String, Object?> mine = identity.toJson();
    final Map<String, dynamic>? row = await _client
        .from(ChatTables.accounts)
        .select('dh, sign')
        .eq('user_id', _me)
        .maybeSingle();
    if (row != null && row['dh'] == mine['dh'] && row['sign'] == mine['sign']) {
      return;
    }
    if (row != null) {
      // Not this account's keys (they come from the account key and never
      // change): the row and the phones listed under it are not ours.
      await _client.from(ChatTables.accounts).delete().eq('user_id', _me);
    }
    await _client.from(ChatTables.accounts).insert(<String, Object?>{
      'user_id': _me,
      'dh': mine['dh'],
      'sign': mine['sign'],
    });
  });

  @override
  Future<ChatPublishedDevice?> device(int deviceId) => _guard(() async {
    final Map<String, dynamic>? row = await _client
        .from(ChatTables.devices)
        .select('identity_key, signed_prekey_id, kyber_prekey_id')
        .eq('user_id', _me)
        .eq('device_id', deviceId)
        .maybeSingle();
    if (row == null) return null;
    return ChatPublishedDevice(
      identityKey: row['identity_key'] as String,
      signedPreKeyId: (row['signed_prekey_id'] as num).toInt(),
      kyberPreKeyId: (row['kyber_prekey_id'] as num).toInt(),
    );
  });

  Map<String, Object?> _keys(ChatDevice d) => <String, Object?>{
    'signed_prekey_id': d.signedPreKey.id,
    'signed_prekey': d.signedPreKey.key,
    'signed_prekey_sig': d.signedPreKey.sig,
    'kyber_prekey_id': d.kyberPreKey.id,
    'kyber_prekey': d.kyberPreKey.key,
    'kyber_prekey_sig': d.kyberPreKey.sig,
  };

  @override
  Future<void> addDevice(ChatDevice device, String identitySig) => _guard(
    () => _client.from(ChatTables.devices).insert(<String, Object?>{
      'user_id': _me,
      'device_id': device.deviceId,
      'registration_id': device.registrationId,
      'identity_key': device.identityKey,
      'identity_sig': identitySig,
      ..._keys(device),
    }),
  );

  @override
  Future<void> updateKeys(ChatDevice device) => _guard(
    () => _client
        .from(ChatTables.devices)
        .update(_keys(device))
        .eq('user_id', _me)
        .eq('device_id', device.deviceId),
  );

  @override
  Future<void> checkIn(int deviceId) => _guard(
    // Any update sets the time on the server; the value sent is ignored.
    () => _client
        .from(ChatTables.devices)
        .update(<String, Object?>{
          'seen_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('user_id', _me)
        .eq('device_id', deviceId),
  );

  @override
  Future<({List<int> ec, List<int> kyber})> keyIds(int deviceId) =>
      _guard(() async {
        // At most 100 of each kind (the database's cap).
        final List<Map<String, dynamic>> rows = await _client
            .from(ChatTables.preKeys)
            .select('kind, key_id')
            .eq('user_id', _me)
            .eq('device_id', deviceId);
        final List<int> ec = <int>[];
        final List<int> kyber = <int>[];
        for (final Map<String, dynamic> r in rows) {
          final Object? id = r['key_id'];
          if (id is! num) continue;
          (r['kind'] == 'ec' ? ec : kyber).add(id.toInt());
        }
        return (ec: ec, kyber: kyber);
      });

  @override
  Future<void> addPreKeys(
    int deviceId, {
    required List<ChatOneTimeKey> ec,
    required List<ChatOneTimeKey> kyber,
  }) => _guard(() async {
    final List<Map<String, Object?>> rows = <Map<String, Object?>>[
      for (final ChatOneTimeKey k in ec)
        <String, Object?>{
          'user_id': _me,
          'device_id': deviceId,
          'kind': 'ec',
          'key_id': k.id,
          'public_key': k.key,
          'signature': null,
        },
      for (final ChatOneTimeKey k in kyber)
        <String, Object?>{
          'user_id': _me,
          'device_id': deviceId,
          'kind': 'kyber',
          'key_id': k.id,
          'public_key': k.key,
          'signature': k.sig,
        },
    ];
    if (rows.isEmpty) return;
    await _client.from(ChatTables.preKeys).insert(rows);
  });

  @override
  Future<void> removeDevice(int deviceId) => _guard(() async {
    await _client
        .from(ChatTables.devices)
        .delete()
        .eq('user_id', _me)
        .eq('device_id', deviceId);
    final List<Map<String, dynamic>> left = await _client
        .from(ChatTables.devices)
        .select('device_id')
        .eq('user_id', _me)
        .limit(1);
    if (left.isEmpty) {
      await _client.from(ChatTables.accounts).delete().eq('user_id', _me);
    }
  });

  Future<ChatPeerKeys?> _peer(String function, String userId) =>
      _guard(() async {
        final Object? json = await _client.rpc<Object?>(
          function,
          params: <String, Object?>{'p_user': userId},
        );
        if (json is! Map) return null;
        return ChatPeerKeys.fromJson(json.cast<String, Object?>());
      });

  @override
  Future<ChatPeerKeys?> identityOf(String userId) =>
      _peer(ChatTables.identityOf, userId);

  @override
  Future<ChatPeerKeys?> fetchKeys(String userId) =>
      _peer(ChatTables.fetchKeys, userId);
}

final Provider<ChatDirectory> chatDirectoryProvider = Provider<ChatDirectory>(
  (Ref ref) => SupabaseChatDirectory(Supabase.instance.client),
);
