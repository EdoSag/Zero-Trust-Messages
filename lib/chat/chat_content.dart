import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// What a private message carries inside its sealing: a small JSON
/// object, versioned, so a newer app can add kinds an older one shows as
/// "needs a newer version" instead of failing.
///
/// `{"v":1,"k":"text","i":<id>,"t":<ms>,"b":<text>,"r":<id>?,"to":<user>?}`
///
/// - `i`: the message's own id, 32 hex characters, made by the sender. A
///   message sent again keeps it, so the other side keeps one copy.
/// - `t`: when the sender wrote it, by the sender's clock.
/// - `r`: the id of the message it answers.
/// - `to`: only in the copy one sends to one's own other phones: whom the
///   message was for, so they file it in the right conversation. Ignored
///   in anything that comes from someone else.
@immutable
class ChatContent {
  const ChatContent({
    required this.id,
    required this.sentAt,
    required this.kind,
    this.body = '',
    this.replyTo,
    this.to,
  });

  /// A text message.
  factory ChatContent.text(
    String body, {
    required DateTime sentAt,
    String? replyTo,
    Random? random,
  }) => ChatContent(
    id: newId(random),
    sentAt: sentAt,
    kind: textKind,
    body: body,
    replyTo: replyTo,
  );

  static const int version = 1;
  static const String textKind = 'text';

  /// The longest text a message may carry, in characters.
  static const int maxBody = 8000;

  /// The furthest time from 1970, in milliseconds, a DateTime can hold.
  static const int maxTime = 8640000000000000;

  final String id;
  final DateTime sentAt;

  /// [textKind], or a kind this version doesn't know.
  final String kind;
  final String body;
  final String? replyTo;
  final String? to;

  bool get known => kind == textKind;

  static final RegExp _id = RegExp(r'^[0-9a-f]{32}$');

  static bool isId(String? value) => value != null && _id.hasMatch(value);

  static String newId([Random? random]) {
    final Random r = random ?? Random.secure();
    const String hex = '0123456789abcdef';
    return String.fromCharCodes(<int>[
      for (int i = 0; i < 32; i++) hex.codeUnitAt(r.nextInt(16)),
    ]);
  }

  /// The copy for one's own other phones.
  ChatContent copyFor(String peer) => ChatContent(
    id: id,
    sentAt: sentAt,
    kind: kind,
    body: body,
    replyTo: replyTo,
    to: peer,
  );

  Uint8List encode() => Uint8List.fromList(
    utf8.encode(
      jsonEncode(<String, Object?>{
        'v': version,
        'k': kind,
        'i': id,
        't': sentAt.millisecondsSinceEpoch,
        if (body.isNotEmpty) 'b': body,
        'r': ?replyTo,
        'to': ?to,
      }),
    ),
  );

  /// Null when it isn't a message at all. A kind this version doesn't
  /// know comes back with [known] false.
  static ChatContent? decode(Uint8List bytes) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final Object? id = json['i'];
    final Object? kind = json['k'];
    final Object? at = json['t'];
    if (id is! String || !isId(id) || kind is! String || at is! num) {
      return null;
    }
    // DateTime can't hold more than 100,000,000 days either side of 1970;
    // a time past that isn't a message (and mustn't throw, or it would
    // stay on the relay and hold up everything after it).
    if (!at.isFinite || at.abs() > maxTime) return null;
    final Object? body = json['b'] ?? '';
    final Object? replyTo = json['r'];
    final Object? to = json['to'];
    if (body is! String || body.length > maxBody) return null;
    return ChatContent(
      id: id,
      sentAt: DateTime.fromMillisecondsSinceEpoch(at.toInt(), isUtc: true),
      kind: kind,
      body: body,
      replyTo: replyTo is String && isId(replyTo) ? replyTo : null,
      to: to is String && to.isNotEmpty ? to : null,
    );
  }
}
