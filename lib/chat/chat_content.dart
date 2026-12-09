import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// What a private message carries inside its sealing: a small JSON
/// object, versioned, so a newer app can add kinds an older one shows as
/// "needs a newer version" instead of failing.
///
/// `{"v":1,"k":"text","i":<id>,"t":<ms>,"b":<text>,"r":<id>?,"to":<user>?}`
///
/// Besides messages there are notes about them, marked `"c":1`, which a
/// version that doesn't know their kind drops instead of showing:
///
/// - `receipt`: `b` is `d` (delivered) or `r` (read), `ids` the messages.
/// - `typing`: the sender is writing now.
/// - `react`: `x` is the message, `b` the emoji (empty takes it back).
/// - `edit`: `x` is the sender's own message, `b` its new text.
/// - `delete`: `x` is the sender's own message, gone for everyone.
/// - `reset`: the sender's phone couldn't open a message from the
///   receiver's phone `b` (a device id): that phone starts over.
/// - `group`: who is in the group `g` and what it is called, as the
///   sender sees it now (`b` is a ChatGroupInfo).
///
/// Pictures, voice notes, videos and other files are messages of kinds
/// `picture`, `voice`, `video` and `file` whose `b` is the encrypted
/// file's place and key (see ChatMedia).
///
/// - `i`: the message's own id, 32 hex characters, made by the sender. A
///   message sent again keeps it, so the other side keeps one copy.
/// - `t`: when the sender wrote it, by the sender's clock.
/// - `r`: the id of the message it answers.
/// - `to`: only in the copy one sends to one's own other phones: whom the
///   message was for, so they file it in the right conversation. Ignored
///   in anything that comes from someone else.
/// - `g`: the group the message (or note) is in; each person in the
///   group gets their own copy, sealed for them (see ChatGroup).
@immutable
class ChatContent {
  const ChatContent({
    required this.id,
    required this.sentAt,
    required this.kind,
    this.body = '',
    this.replyTo,
    this.to,
    this.target,
    this.ids = const <String>[],
    this.control = false,
    this.group,
  });

  /// Who is in [group] and what it is called (a ChatGroupInfo, encoded).
  factory ChatContent.groupInfo(
    String group,
    String info, {
    required DateTime sentAt,
    Random? random,
  }) => ChatContent(
    id: newId(random),
    sentAt: sentAt,
    kind: groupKind,
    body: info,
    group: group,
    control: true,
  );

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

  /// A note about [ids]: they arrived ([read] false) or were read.
  factory ChatContent.receipt(
    List<String> ids, {
    required bool read,
    required DateTime sentAt,
    Random? random,
  }) => ChatContent(
    id: newId(random),
    sentAt: sentAt,
    kind: receiptKind,
    body: read ? 'r' : 'd',
    ids: ids,
    control: true,
  );

  /// The sender is writing.
  factory ChatContent.typing({required DateTime sentAt, Random? random}) =>
      ChatContent(
        id: newId(random),
        sentAt: sentAt,
        kind: typingKind,
        control: true,
      );

  /// [emoji] on [target]; empty takes the sender's reaction back.
  factory ChatContent.reaction(
    String target,
    String emoji, {
    required DateTime sentAt,
    Random? random,
  }) => ChatContent(
    id: newId(random),
    sentAt: sentAt,
    kind: reactionKind,
    body: emoji,
    target: target,
    control: true,
  );

  /// The sender's own message [target] now says [body].
  factory ChatContent.edit(
    String target,
    String body, {
    required DateTime sentAt,
    Random? random,
  }) => ChatContent(
    id: newId(random),
    sentAt: sentAt,
    kind: editKind,
    body: body,
    target: target,
    control: true,
  );

  /// The sender's own message [target] is gone for everyone.
  factory ChatContent.delete(
    String target, {
    required DateTime sentAt,
    Random? random,
  }) => ChatContent(
    id: newId(random),
    sentAt: sentAt,
    kind: deleteKind,
    target: target,
    control: true,
  );

  /// The sender's phone couldn't open what [device] sent it.
  factory ChatContent.reset(
    int device, {
    required DateTime sentAt,
    Random? random,
  }) => ChatContent(
    id: newId(random),
    sentAt: sentAt,
    kind: resetKind,
    body: '$device',
    control: true,
  );

  static const int version = 1;
  static const String textKind = 'text';
  static const String receiptKind = 'receipt';
  static const String typingKind = 'typing';
  static const String reactionKind = 'react';
  static const String editKind = 'edit';
  static const String deleteKind = 'delete';
  static const String resetKind = 'reset';
  static const String pictureKind = 'picture';
  static const String voiceKind = 'voice';
  static const String videoKind = 'video';
  static const String fileKind = 'file';
  static const String groupKind = 'group';

  /// The most messages one receipt names.
  static const int maxIds = 100;

  /// The longest reaction, in characters (an emoji with its modifiers).
  static const int maxReaction = 16;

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

  /// The message a reaction, edit or deletion is about.
  final String? target;

  /// The messages a receipt is about.
  final List<String> ids;

  /// Not a message by itself but a note about one (see above): a kind
  /// this version doesn't know is dropped, not shown.
  final bool control;

  /// The group it is in (its 32-hex id), or null between two people.
  final String? group;

  /// The same, in [group].
  ChatContent inGroup(String? group) => group == null
      ? this
      : ChatContent(
          id: id,
          sentAt: sentAt,
          kind: kind,
          body: body,
          replyTo: replyTo,
          to: to,
          target: target,
          ids: ids,
          control: control,
          group: group,
        );

  bool get known => kinds.contains(kind);

  /// The kinds of message this version shows (all but [textKind] carry a
  /// ChatMedia as their body).
  static const Set<String> kinds = <String>{
    textKind,
    pictureKind,
    voiceKind,
    videoKind,
    fileKind,
  };

  /// The kinds whose body is a ChatMedia.
  static const Set<String> mediaKinds = <String>{
    pictureKind,
    voiceKind,
    videoKind,
    fileKind,
  };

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
    target: target,
    ids: ids,
    control: control,
    group: group,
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
        'x': ?target,
        if (ids.isNotEmpty) 'ids': ids,
        if (control) 'c': 1,
        'g': ?group,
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
    final Object? target = json['x'];
    final Object? ids = json['ids'];
    final List<String> named = <String>[
      if (ids is List)
        for (final Object? i in ids.take(maxIds))
          if (i is String && isId(i)) i,
    ];
    final Object? control = json['c'];
    final Object? group = json['g'];
    // A group id that isn't one: not something this version can file.
    if (group != null && (group is! String || !isId(group))) return null;
    return ChatContent(
      id: id,
      sentAt: DateTime.fromMillisecondsSinceEpoch(at.toInt(), isUtc: true),
      kind: kind,
      body: body,
      replyTo: replyTo is String && isId(replyTo) ? replyTo : null,
      to: to is String && to.isNotEmpty ? to : null,
      target: target is String && isId(target) ? target : null,
      ids: named,
      control: control == 1 || control == true,
      group: group as String?,
    );
  }
}
