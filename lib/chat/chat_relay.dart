import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat_directory.dart';

/// Why the relay couldn't do what was asked.
enum ChatRelayProblem {
  /// The relay's tables aren't on the server yet.
  notSetUp,

  /// This phone isn't on the list of chat keys (any more).
  noDevice,

  /// The server refused the shape of what was sent.
  badMessage,

  /// More than the hourly number of messages.
  tooManySends,

  /// Too many messages already wait for that phone.
  queueFull,

  /// Anything else: no connection, signed out, an error.
  failed,
}

class ChatRelayException implements Exception {
  const ChatRelayException(this.problem, [this.cause]);

  final ChatRelayProblem problem;
  final Object? cause;

  @override
  String toString() =>
      'ChatRelayException(${problem.name}${cause == null ? '' : ', $cause'})';
}

/// One sealed message, for one phone of the recipient. [body] is what
/// Signal's library made of the text for that phone (base64url); nobody
/// but that phone can open it.
@immutable
class ChatOutgoing {
  const ChatOutgoing({
    required this.deviceId,
    required this.registrationId,
    required this.body,
    this.quiet = false,
  });

  final int deviceId;

  /// A note (a receipt, "typing", a copy for one's own phones) rather
  /// than a message: it doesn't wake a closed app or show a
  /// notification. The server sees this flag (it could mostly tell from
  /// the size anyway); servers without it ignore it.
  final bool quiet;

  /// The phone's registration number as the sender knows it. The server
  /// compares it, so a message sealed for a phone that was set up again
  /// since (same number, other keys) is refused instead of lost.
  final int registrationId;
  final String body;

  Map<String, Object?> toJson() => <String, Object?>{
    'device_id': deviceId,
    'registration_id': registrationId,
    'body': body,
    if (quiet) 'quiet': true,
  };
}

/// The relay's answer to a send. Either every phone of the recipient got
/// its sealed message ([ok]), or none did and the lists say how the
/// sender's picture of those phones is out of date.
@immutable
class ChatSendResult {
  const ChatSendResult({
    required this.ok,
    this.sent = 0,
    this.at,
    this.missing = const <int>[],
    this.extra = const <int>[],
    this.stale = const <int>[],
    this.gone = false,
  });

  final bool ok;
  final int sent;

  /// The server's time for the message.
  final DateTime? at;

  /// Phones of the recipient the sender left out: fetch their keys.
  final List<int> missing;

  /// Phones the recipient no longer has: forget their sessions.
  final List<int> extra;

  /// Phones that were set up again under the same number: start over
  /// with their new keys.
  final List<int> stale;

  /// The recipient has no private chat (any more).
  final bool gone;

  static List<int> _ints(Object? value) => <int>[
    if (value is List)
      for (final Object? v in value)
        if (v is num) v.toInt(),
  ];

  static ChatSendResult fromJson(Map<String, dynamic> json) => ChatSendResult(
    ok: json['ok'] == true,
    sent: (json['sent'] as num?)?.toInt() ?? 0,
    at: DateTime.tryParse(json['at'] as String? ?? '')?.toUtc(),
    missing: _ints(json['missing']),
    extra: _ints(json['extra']),
    stale: _ints(json['stale']),
    gone: json['gone'] == true,
  );
}

/// A sealed message waiting for this phone.
@immutable
class ChatIncoming {
  const ChatIncoming({
    required this.id,
    required this.fromUser,
    required this.fromDevice,
    required this.body,
    required this.at,
  });

  /// The relay's number for it: rising, so the order of [ChatRelay.waiting]
  /// is the order the messages were sent in.
  final int id;

  /// Who the server says it is from (the signed-in account that sent it).
  /// Opening the message proves it again, with that account's key.
  final String fromUser;
  final int fromDevice;
  final String body;

  /// When the relay took it (the server's clock, not the sender's).
  final DateTime at;

  static ChatIncoming? fromRow(Map<String, dynamic> row) {
    final Object? id = row['id'];
    final Object? fromUser = row['from_user'];
    final Object? fromDevice = row['from_device'];
    final Object? body = row['body'];
    final DateTime? at = DateTime.tryParse(row['created_at'] as String? ?? '');
    if (id is! num ||
        fromUser is! String ||
        fromDevice is! num ||
        body is! String ||
        at == null) {
      return null;
    }
    return ChatIncoming(
      id: id.toInt(),
      fromUser: fromUser,
      fromDevice: fromDevice.toInt(),
      body: body,
      at: at.toUtc(),
    );
  }
}

/// The relay: it carries sealed messages from one phone to another and
/// forgets each one once it was taken. It sees who writes to whom and
/// when, and never what.
abstract class ChatRelay {
  /// The signed-in account, or null.
  String? get userId;

  /// Sends one sealed message to each phone of [to], all or none.
  /// Writing to oneself reaches one's own other phones.
  Future<ChatSendResult> send({
    required String to,
    required int fromDevice,
    required List<ChatOutgoing> messages,
  });

  /// The messages waiting for this phone, oldest first, at most [limit].
  Future<List<ChatIncoming>> waiting(int deviceId, {int limit = 100});

  /// This phone has these messages safely: the relay deletes them.
  Future<void> taken(List<int> ids);

  /// Calls [onBell] whenever something new waits for this account, for
  /// as long as the app is open and connected, and each time listening
  /// (re)connects, since a bell may have rung while it wasn't. Returns
  /// what stops it.
  Future<void> Function() listen(void Function() onBell);
}

class SupabaseChatRelay implements ChatRelay {
  SupabaseChatRelay(this._client);

  final SupabaseClient _client;

  @override
  String? get userId => _client.auth.currentUser?.id;

  String get _me {
    final String? id = userId;
    if (id == null) {
      throw const ChatRelayException(ChatRelayProblem.failed, 'signed out');
    }
    return id;
  }

  Future<T> _guard<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on ChatRelayException {
      rethrow;
    } on PostgrestException catch (e) {
      throw ChatRelayException(problemOf(e.code, e.message), e);
    } on Object catch (e) {
      throw ChatRelayException(ChatRelayProblem.failed, e);
    }
  }

  /// What a database error means here.
  @visibleForTesting
  static ChatRelayProblem problemOf(String? code, String message) {
    // No such table or function: the relay's SQL hasn't been run yet.
    if (code == 'PGRST205' ||
        code == 'PGRST202' ||
        code == '42P01' ||
        code == '42883') {
      return ChatRelayProblem.notSetUp;
    }
    if (message.contains('zt_chat_no_device')) return ChatRelayProblem.noDevice;
    if (message.contains('zt_chat_bad_message')) {
      return ChatRelayProblem.badMessage;
    }
    if (message.contains('zt_chat_too_many_sends')) {
      return ChatRelayProblem.tooManySends;
    }
    if (message.contains('zt_chat_queue_full')) {
      return ChatRelayProblem.queueFull;
    }
    return ChatRelayProblem.failed;
  }

  @override
  Future<ChatSendResult> send({
    required String to,
    required int fromDevice,
    required List<ChatOutgoing> messages,
  }) => _guard(() async {
    _me;
    final Object? answer = await _client.rpc<Object?>(
      ChatTables.send,
      params: <String, Object?>{
        'p_to': to,
        'p_from_device': fromDevice,
        'p_messages': <Map<String, Object?>>[
          for (final ChatOutgoing m in messages) m.toJson(),
        ],
      },
    );
    if (answer is! Map) {
      throw const ChatRelayException(ChatRelayProblem.failed, 'no answer');
    }
    return ChatSendResult.fromJson(Map<String, dynamic>.from(answer));
  });

  @override
  Future<List<ChatIncoming>> waiting(int deviceId, {int limit = 100}) => _guard(
    () async {
      final List<Map<String, dynamic>> rows = await _client
          .from(ChatTables.queue)
          .select('id, from_user, from_device, body, created_at')
          .eq('to_user', _me)
          .eq('to_device', deviceId)
          .order('id', ascending: true)
          .limit(limit);
      return <ChatIncoming>[
        for (final Map<String, dynamic> row in rows) ?ChatIncoming.fromRow(row),
      ];
    },
  );

  @override
  Future<void> taken(List<int> ids) => _guard(() async {
    if (ids.isEmpty) return;
    await _client
        .from(ChatTables.queue)
        .delete()
        .eq('to_user', _me)
        .inFilter('id', ids);
  });

  @override
  Future<void> Function() listen(void Function() onBell) {
    final String me = _me;
    final RealtimeChannel channel = _client
        .channel('${ChatTables.bells}:$me')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: ChatTables.bells,
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: me,
          ),
          // Only that it rang matters; what waits is asked for afterwards.
          callback: (PostgresChangePayload _) => onBell(),
        )
        .subscribe((RealtimeSubscribeStatus status, Object? _) {
          // Connected, the first time or again after a drop: a bell may
          // have rung while nobody was listening, so look now.
          if (status == RealtimeSubscribeStatus.subscribed) onBell();
        });
    return () async {
      await _client.removeChannel(channel);
    };
  }
}

final Provider<ChatRelay> chatRelayProvider = Provider<ChatRelay>(
  (Ref ref) => SupabaseChatRelay(Supabase.instance.client),
);
