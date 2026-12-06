import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'chat_content.dart';

/// A group in private chat. There is no group key and nothing about the
/// group on the server: each message is sealed for each person in it on
/// its own (as a one-to-one message carrying the group's id), so the
/// relay can't tell a group message from any other. Who is in the group
/// travels in `group` notes between the people in it; each phone keeps
/// its own view, in the account's item `chat-g-<id>`.
///
/// Anyone in the group may rename it or add people; only the person who
/// made it may take others out; anyone may leave. A change is taken only
/// from someone in the group, and only when newer (by its sender's clock)
/// than the last one seen.
@immutable
class ChatGroup {
  const ChatGroup({
    required this.id,
    required this.name,
    required this.members,
    required this.admin,
    required this.at,
    DateTime? made,
    this.names = const <String, String>{},
    this.left = false,
    this.owed = const <String>{},
  }) : made = made ?? at;

  /// 32 hex characters, made by the phone that made the group.
  final String id;
  final String name;

  /// The accounts in the group, this one included while it is in it.
  final Set<String> members;

  /// The account that made the group: the only one that may take others
  /// out.
  final String admin;

  /// When the group last changed, by the clock of whoever changed it.
  final DateTime at;

  /// When it was made, by its maker's clock.
  final DateTime made;

  /// The names the people who changed the group know the others by, for
  /// those this account has no name for.
  final Map<String, String> names;

  /// This account is no longer in the group (it left, or was taken out):
  /// what was said stays, nothing more can be sent.
  final bool left;

  /// The people not yet told of the group as it is now (the relay or
  /// their phones couldn't be reached): told again until they are.
  final Set<String> owed;

  /// The most people in a group (each message is sealed for each).
  static const int maxMembers = 32;

  /// The longest group name, in characters.
  static const int maxName = 60;

  static const String itemKind = 'chat-group';

  /// The conversation key of the group with [id].
  static String peerOf(String id) => 'group-$id';

  static final RegExp _peer = RegExp(r'^group-([0-9a-f]{32})$');

  /// The group id in a conversation key, or null for a person's.
  static String? idOf(String? peer) =>
      peer == null ? null : _peer.firstMatch(peer)?.group(1);

  static bool isGroup(String? peer) => idOf(peer) != null;

  String get peer => peerOf(id);

  static String itemId(String id) => 'chat-g-$id';

  ChatGroup copyWith({
    String? name,
    Set<String>? members,
    DateTime? at,
    Map<String, String>? names,
    bool? left,
    Set<String>? owed,
  }) => ChatGroup(
    id: id,
    name: name ?? this.name,
    members: members ?? this.members,
    admin: admin,
    at: at ?? this.at,
    made: made,
    names: names ?? this.names,
    left: left ?? this.left,
    owed: owed ?? this.owed,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': itemKind,
    'id': id,
    'name': name,
    'members': members.toList()..sort(),
    'admin': admin,
    'at': at.millisecondsSinceEpoch,
    'made': made.millisecondsSinceEpoch,
    if (names.isNotEmpty) 'names': names,
    if (left) 'left': true,
    if (owed.isNotEmpty) 'owed': owed.toList()..sort(),
  };

  static ChatGroup? fromJson(Map<String, Object?>? json) {
    if (json == null || json['kind'] != itemKind) return null;
    final Object? id = json['id'];
    final Object? name = json['name'];
    final Object? members = json['members'];
    final Object? admin = json['admin'];
    final Object? at = json['at'];
    final Object? names = json['names'];
    final Object? made = json['made'];
    final Object? owed = json['owed'];
    if (id is! String ||
        !ChatContent.isId(id) ||
        name is! String ||
        members is! List ||
        admin is! String ||
        at is! int) {
      return null;
    }
    return ChatGroup(
      id: id,
      name: name,
      members: <String>{
        for (final Object? m in members)
          if (m is String) m,
      },
      admin: admin,
      at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      made: made is int
          ? DateTime.fromMillisecondsSinceEpoch(made, isUtc: true)
          : null,
      names: <String, String>{
        if (names is Map)
          for (final MapEntry<Object?, Object?> e in names.entries)
            if (e.key is String && e.value is String)
              e.key! as String: e.value! as String,
      },
      left: json['left'] == true,
      owed: <String>{
        if (owed is List)
          for (final Object? o in owed)
            if (o is String) o,
      },
    );
  }
}

/// What a `group` note says: the group as its sender sees it now.
@immutable
class ChatGroupInfo {
  const ChatGroupInfo({
    required this.name,
    required this.members,
    required this.admin,
    this.names = const <String, String>{},
    this.made,
  });

  factory ChatGroupInfo.of(ChatGroup group) => ChatGroupInfo(
    name: group.name,
    members: group.members,
    admin: group.admin,
    names: group.names,
    made: group.made,
  );

  final String name;
  final Set<String> members;
  final String admin;
  final Map<String, String> names;

  /// When the group was made: a note sent then is the making of it.
  final DateTime? made;

  static final RegExp _account = RegExp(r'^[0-9a-f-]{36}$');

  static bool isAccount(String value) => _account.hasMatch(value);

  String encode() => jsonEncode(<String, Object?>{
    'n': name,
    'm': members.toList()..sort(),
    'a': admin,
    if (names.isNotEmpty) 'nm': names,
    if (made != null) 'c': made!.millisecondsSinceEpoch,
  });

  /// Null when [body] isn't one (or names too many people).
  static ChatGroupInfo? decode(String body) {
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final Object? name = json['n'];
    final Object? members = json['m'];
    final Object? admin = json['a'];
    final Object? names = json['nm'];
    final Object? made = json['c'];
    if (name is! String ||
        name.length > ChatGroup.maxName ||
        members is! List ||
        members.length > ChatGroup.maxMembers ||
        admin is! String ||
        !isAccount(admin)) {
      return null;
    }
    final Set<String> people = <String>{
      for (final Object? m in members)
        if (m is String && isAccount(m)) m,
    };
    if (people.length != members.length) return null;
    return ChatGroupInfo(
      name: name.trim(),
      members: people,
      admin: admin,
      made: made is int && made.abs() <= ChatContent.maxTime
          ? DateTime.fromMillisecondsSinceEpoch(made, isUtc: true)
          : null,
      names: <String, String>{
        if (names is Map)
          for (final MapEntry<Object?, Object?> e in names.entries)
            if (e.key is String &&
                people.contains(e.key) &&
                e.value is String &&
                (e.value! as String).length <= ChatGroup.maxName)
              e.key! as String: (e.value! as String).trim(),
      },
    );
  }
}

/// A line in a group's conversation saying what changed: its body says
/// who did what to whom.
@immutable
class ChatGroupNote {
  const ChatGroupNote({
    required this.by,
    required this.what,
    this.who = const <String>[],
    this.name,
  });

  /// The account that made the change.
  final String by;
  final ChatGroupChange what;

  /// Who was added or taken out.
  final List<String> who;

  /// The new name, when renamed (or made).
  final String? name;

  String encode() => jsonEncode(<String, Object?>{
    'by': by,
    'w': what.name,
    if (who.isNotEmpty) 'who': who,
    'n': ?name,
  });

  static ChatGroupNote? decode(String body) {
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final Object? by = json['by'];
    final Object? what = json['w'];
    final Object? who = json['who'];
    final Object? name = json['n'];
    if (by is! String || what is! String) return null;
    final ChatGroupChange? change = ChatGroupChange.values
        .where((ChatGroupChange c) => c.name == what)
        .firstOrNull;
    if (change == null) return null;
    return ChatGroupNote(
      by: by,
      what: change,
      who: <String>[
        if (who is List)
          for (final Object? w in who)
            if (w is String) w,
      ],
      name: name is String ? name : null,
    );
  }
}

enum ChatGroupChange { made, added, removed, left, renamed }
