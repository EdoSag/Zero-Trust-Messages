import 'package:flutter/foundation.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'chat_content.dart';
import 'chat_group.dart';
import 'chat_media.dart';
import 'chat_messenger.dart';

/// Where a private message stands.
enum ChatStatus {
  /// Written here, on its way.
  sending,

  /// The relay took it for every phone of the other person.
  sent,

  /// It couldn't be sent (see [ChatMessage.problem]); it can be sent again.
  failed,

  /// It came from the other person.
  received,

  /// It reached one of the other person's phones.
  delivered,

  /// The other person read it (only when both share read receipts).
  read;

  /// How far a message of this account's got: a receipt only moves it on.
  int get reach => switch (this) {
    ChatStatus.sent => 1,
    ChatStatus.delivered => 2,
    ChatStatus.read => 3,
    _ => 0,
  };

  /// The other side took it (sent, delivered or read).
  bool get went => reach > 0;
}

/// One private message, as the account's items keep it.
@immutable
class ChatMessage {
  const ChatMessage({
    required this.peer,
    required this.id,
    required this.mine,
    required this.at,
    required this.order,
    required this.status,
    this.kind = 'text',
    this.body = '',
    this.replyTo,
    this.fromDevice,
    this.problem,
    this.keyChanged = false,
    this.reactions = const <String, String>{},
    this.edited,
    this.gone = false,
    this.from,
  });

  /// The other person's account, or the group's conversation key
  /// (ChatGroup.peerOf).
  final String peer;

  /// In a group, who wrote it (null when this account did).
  final String? from;

  /// The message's own id (`ChatContent.id`).
  final String id;

  /// Written by this account (on this phone or another of its phones).
  final bool mine;

  /// When it was written, by the writer's clock.
  final DateTime at;

  /// Where it goes in the conversation: when it was written, or when it
  /// arrived, by this account's clock.
  final DateTime order;
  final ChatStatus status;

  /// `text`, or a kind this version can't show.
  final String kind;
  final String body;
  final String? replyTo;

  /// The other person's phone it came from.
  final int? fromDevice;

  /// Why it couldn't be sent (a [ChatSendProblem] name).
  final String? problem;

  /// It came from an account key other than the one seen first.
  final bool keyChanged;

  /// Who reacted (their account) with what.
  final Map<String, String> reactions;

  /// When its writer last changed it, by the writer's clock.
  final DateTime? edited;

  /// Its writer deleted it for everyone: only a note that it was there.
  final bool gone;

  bool get known => ChatContent.kinds.contains(kind);

  /// A picture or a voice note: [body] is where its file is, and its key.
  bool get isMedia =>
      kind == ChatContent.pictureKind || kind == ChatContent.voiceKind;

  /// The picture or voice note, when this is one.
  ChatMedia? get media => isMedia ? ChatMedia.decode(body) : null;

  /// Not a message but a line the app wrote into the conversation.
  bool get isNote =>
      kind == brokenNote || kind == resetNote || kind == groupNote;

  /// Someone changed the group (body: a ChatGroupNote).
  static const String groupNote = 'note-group';

  /// A message from them couldn't be opened here.
  static const String brokenNote = 'note-broken';

  /// Their phone couldn't open a message from this account.
  static const String resetNote = 'note-reset';

  String get itemId => ChatHistory.messageId(peer, id, mine: mine, from: from);

  ChatMessage withStatus(ChatStatus status, {String? problem}) => ChatMessage(
    peer: peer,
    id: id,
    mine: mine,
    at: at,
    order: order,
    status: status,
    kind: kind,
    body: body,
    replyTo: replyTo,
    fromDevice: fromDevice,
    problem: status == ChatStatus.failed ? problem : null,
    keyChanged: keyChanged,
    reactions: reactions,
    edited: edited,
    gone: gone,
    from: from,
  );

  /// With [user]'s reaction set to [emoji] (empty takes it away).
  ChatMessage withReaction(String user, String emoji) => _with(
    reactions: <String, String>{
      for (final MapEntry<String, String> e in reactions.entries)
        if (e.key != user) e.key: e.value,
      if (emoji.isNotEmpty) user: emoji,
    },
  );

  /// Changed by its writer to say [text].
  ChatMessage withEdit(String text, DateTime when) =>
      _with(body: text, edited: when);

  /// Deleted for everyone by its writer.
  ChatMessage withGone() => ChatMessage(
    peer: peer,
    id: id,
    mine: mine,
    at: at,
    order: order,
    status: status,
    kind: kind,
    fromDevice: fromDevice,
    keyChanged: keyChanged,
    gone: true,
    from: from,
  );

  ChatMessage _with({
    String? body,
    DateTime? edited,
    Map<String, String>? reactions,
  }) => ChatMessage(
    peer: peer,
    id: id,
    mine: mine,
    at: at,
    order: order,
    status: status,
    kind: kind,
    body: body ?? this.body,
    replyTo: replyTo,
    fromDevice: fromDevice,
    problem: problem,
    keyChanged: keyChanged,
    reactions: reactions ?? this.reactions,
    edited: edited ?? this.edited,
    gone: gone,
    from: from,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': ChatHistory.messageKind,
    'peer': peer,
    'id': id,
    'mine': mine,
    'at': at.millisecondsSinceEpoch,
    'order': order.millisecondsSinceEpoch,
    'status': status.name,
    if (kind != 'text') 'type': kind,
    if (body.isNotEmpty) 'body': body,
    'reply': ?replyTo,
    'device': ?fromDevice,
    'problem': ?problem,
    if (keyChanged) 'keyChanged': true,
    if (reactions.isNotEmpty) 'reactions': reactions,
    if (edited != null) 'edited': edited!.millisecondsSinceEpoch,
    if (gone) 'gone': true,
    'from': ?from,
  };

  static DateTime _time(Object? ms) => DateTime.fromMillisecondsSinceEpoch(
    ms is num ? ms.toInt() : 0,
    isUtc: true,
  );

  static ChatMessage? fromJson(Map<String, Object?>? json) {
    if (json == null || json['kind'] != ChatHistory.messageKind) return null;
    final Object? peer = json['peer'];
    final Object? id = json['id'];
    final Object? mine = json['mine'];
    if (peer is! String || id is! String || mine is! bool) return null;
    ChatStatus status = mine ? ChatStatus.sent : ChatStatus.received;
    for (final ChatStatus s in ChatStatus.values) {
      if (s.name == json['status']) status = s;
    }
    final Object? body = json['body'];
    final Object? type = json['type'];
    final Object? reply = json['reply'];
    final Object? device = json['device'];
    final Object? problem = json['problem'];
    final Object? reactions = json['reactions'];
    final Object? edited = json['edited'];
    final Object? from = json['from'];
    return ChatMessage(
      peer: peer,
      id: id,
      mine: mine,
      at: _time(json['at']),
      order: _time(json['order'] ?? json['at']),
      status: status,
      kind: type is String ? type : 'text',
      body: body is String ? body : '',
      replyTo: reply is String ? reply : null,
      fromDevice: device is num ? device.toInt() : null,
      problem: problem is String ? problem : null,
      keyChanged: json['keyChanged'] == true,
      reactions: <String, String>{
        if (reactions is Map)
          for (final MapEntry<Object?, Object?> e in reactions.entries)
            if (e.key is String && e.value is String)
              e.key! as String: e.value! as String,
      },
      edited: edited is num ? _time(edited) : null,
      gone: json['gone'] == true,
      from: from is String && !mine ? from : null,
    );
  }
}

/// How private chat behaves for the account (on all its phones).
@immutable
class ChatSettings {
  const ChatSettings({
    this.readReceipts = true,
    this.typing = true,
    this.findContacts = false,
  });

  /// Tell people when their messages were read, and see when they read
  /// one's own (only when both have it on).
  final bool readReceipts;

  /// Show people when one is writing, and see when they are.
  final bool typing;

  /// Look the numbers in ZT Contacts up (hashed) among people who let
  /// others find them. Off unless turned on.
  final bool findContacts;

  ChatSettings copyWith({
    bool? readReceipts,
    bool? typing,
    bool? findContacts,
  }) => ChatSettings(
    readReceipts: readReceipts ?? this.readReceipts,
    typing: typing ?? this.typing,
    findContacts: findContacts ?? this.findContacts,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': ChatHistory.settingsKind,
    'readReceipts': readReceipts,
    'typing': typing,
    if (findContacts) 'findContacts': true,
  };

  static ChatSettings fromJson(Map<String, Object?>? json) => ChatSettings(
    readReceipts: json?['readReceipts'] != false,
    typing: json?['typing'] != false,
    findContacts: json?['findContacts'] == true,
  );
}

/// Which ZT Contacts numbers were looked up, when, and who they found:
/// one item for the account, so its phones share the day's lookups.
@immutable
class ChatContactMatches {
  const ChatContactMatches({
    this.found = const <String, String>{},
    this.checked = const <String, int>{},
    this.day = '',
    this.used = 0,
  });

  /// Number (E.164) to the account it found.
  final Map<String, String> found;

  /// Number to when it was last looked up (ms since 1970).
  final Map<String, int> checked;

  /// The day [used] counts for (yyyy-mm-dd, UTC).
  final String day;
  final int used;

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': ChatHistory.matchesKind,
    'found': found,
    'checked': checked,
    'day': day,
    'used': used,
  };

  static ChatContactMatches fromJson(Map<String, Object?>? json) {
    final Object? found = json?['found'];
    final Object? checked = json?['checked'];
    final Object? day = json?['day'];
    final Object? used = json?['used'];
    return ChatContactMatches(
      found: <String, String>{
        if (found is Map)
          for (final MapEntry<Object?, Object?> e in found.entries)
            if (e.key is String && e.value is String)
              e.key! as String: e.value! as String,
      },
      checked: <String, int>{
        if (checked is Map)
          for (final MapEntry<Object?, Object?> e in checked.entries)
            if (e.key is String && e.value is num)
              e.key! as String: (e.value! as num).toInt(),
      },
      day: day is String ? day : '',
      used: used is num ? used.toInt() : 0,
    );
  }
}

/// What the account keeps about one person it chats with.
@immutable
class ChatPeer {
  const ChatPeer({
    required this.userId,
    this.identity,
    this.name,
    this.read,
    this.verified = false,
  });

  final String userId;

  /// Their account key as first seen (see [ChatTrust]).
  final ZtPublicIdentity? identity;

  /// What they are called here, until they are linked to a contact.
  final String? name;

  /// Everything they sent up to here was read.
  final DateTime? read;

  /// [identity] came with their invite (or was compared), not only from
  /// the server.
  final bool verified;

  ChatPeer copyWith({
    ZtPublicIdentity? identity,
    String? name,
    DateTime? read,
    bool? verified,
  }) => ChatPeer(
    userId: userId,
    identity: identity ?? this.identity,
    name: name ?? this.name,
    read: read ?? this.read,
    verified: verified ?? this.verified,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': ChatHistory.peerKind,
    'peer': userId,
    if (identity != null) 'identity': identity!.toJson(),
    'name': ?name,
    if (read != null) 'read': read!.millisecondsSinceEpoch,
    if (verified) 'verified': true,
  };

  static ChatPeer? fromJson(Map<String, Object?>? json) {
    if (json == null || json['kind'] != ChatHistory.peerKind) return null;
    final Object? userId = json['peer'];
    if (userId is! String) return null;
    ZtPublicIdentity? identity;
    final Object? id = json['identity'];
    if (id is Map) {
      try {
        identity = ZtPublicIdentity.fromJson(Map<String, dynamic>.from(id));
      } on Object {
        identity = null;
      }
    }
    final Object? name = json['name'];
    final Object? read = json['read'];
    return ChatPeer(
      userId: userId,
      identity: identity,
      name: name is String && name.isNotEmpty ? name : null,
      read: read is num
          ? DateTime.fromMillisecondsSinceEpoch(read.toInt(), isUtc: true)
          : null,
      verified: identity != null && json['verified'] == true,
    );
  }
}

/// A conversation, as the list of them shows it.
@immutable
class ChatConversation {
  const ChatConversation({
    required this.peer,
    required this.newest,
    required this.unread,
    this.name,
    this.group,
    this.names = const <String, String>{},
  });

  final String peer;
  final String? name;

  /// The group, when it is one.
  final ChatGroup? group;

  /// In a group: what its people are called here.
  final Map<String, String> names;
  final ChatMessage newest;

  /// Messages from them after the last one read.
  final int unread;
}

/// Private conversations in the account's encrypted items, so they reach
/// the account's other devices (and a new phone) like everything else.
///
/// One item per message (`chat-m-<peer>-<o|i>-<id>`), named by who it is
/// with, whether it was written by this account, and the message's own
/// id. Every phone of the account receives each message itself and
/// writes the same item, so the copies agree; a message that comes again
/// is kept once. The other person can only ever name items of their own
/// messages in their own conversation.
///
/// One item per person (`chat-p-<peer>`): their account key as first
/// seen, the name they go by here, and how far their messages were read.
class ChatHistory {
  ChatHistory({required this.store, required this.engine});

  final LocalItemStore store;
  final ItemSyncEngine engine;

  static const String messageKind = 'chat-message';
  static const String peerKind = 'chat-peer';
  static const String settingsKind = 'chat-settings';
  static const String settingsId = 'chat-settings';
  static const String uploadsKind = 'chat-media-uploads';
  static const String uploadsId = 'chat-media-uploads';
  static const String matchesKind = 'chat-contact-matches';
  static const String matchesId = 'chat-contact-matches';

  /// In a group, a message from someone else is named by its writer too,
  /// so nobody can write over another's.
  static String messageId(
    String peer,
    String id, {
    required bool mine,
    String? from,
  }) => mine || from == null
      ? 'chat-m-$peer-${mine ? 'o' : 'i'}-$id'
      : 'chat-m-$peer-i-$from-$id';

  static String peerId(String peer) => 'chat-p-$peer';

  Future<Map<String, Object?>?> _json(String itemId) async {
    final LocalItem? item = await store.get(itemId);
    if (item == null || item.deleted) return null;
    return item.json;
  }

  /// Any item of private chat by its id, null when it isn't there.
  Future<Map<String, Object?>?> item(String itemId) => _json(itemId);

  /// Keeps [message] unless it is there already. False when it was.
  /// A message deleted here ("Delete for me") stays deleted: one the relay
  /// brings again doesn't come back.
  Future<bool> add(ChatMessage message) async {
    if (await store.get(message.itemId) != null) return false;
    await engine.save(message.itemId, message.toJson());
    return true;
  }

  Future<ChatMessage?> message(
    String peer,
    String id, {
    required bool mine,
    String? from,
  }) => _json(
    messageId(peer, id, mine: mine, from: from),
  ).then(ChatMessage.fromJson);

  Future<ChatGroup?> group(String id) =>
      _json(ChatGroup.itemId(id)).then(ChatGroup.fromJson);

  Future<void> saveGroup(ChatGroup group) =>
      engine.save(ChatGroup.itemId(group.id), group.toJson());

  /// Writes [message] over what is there.
  Future<void> put(ChatMessage message) =>
      engine.save(message.itemId, message.toJson());

  /// Takes [message] away on this account's phones only.
  Future<void> remove(ChatMessage message) => engine.delete(message.itemId);

  Future<ChatSettings> settings() async =>
      ChatSettings.fromJson(await _json(settingsId));

  Future<void> saveSettings(ChatSettings settings) =>
      engine.save(settingsId, settings.toJson());

  Future<ChatMediaUploads> uploads() async =>
      ChatMediaUploads.fromJson(await _json(uploadsId));

  Future<void> saveUploads(ChatMediaUploads uploads) =>
      engine.save(uploadsId, uploads.toJson(uploadsKind));

  Future<ChatContactMatches> matches() async =>
      ChatContactMatches.fromJson(await _json(matchesId));

  Future<void> saveMatches(ChatContactMatches matches) =>
      engine.save(matchesId, matches.toJson());

  Future<List<ChatMessage>> _all() async => <ChatMessage>[
    for (final LocalItem item in await store.all())
      if (!item.deleted) ?ChatMessage.fromJson(item.json),
  ];

  static int _byOrder(ChatMessage a, ChatMessage b) {
    final int c = a.order.compareTo(b.order);
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  /// This account's messages that still say "sending" and were written
  /// before [before]: their send was cut short (the app was closed).
  Future<List<ChatMessage>> stuck(DateTime before) async => <ChatMessage>[
    for (final ChatMessage m in await _all())
      if (m.mine && m.status == ChatStatus.sending && m.order.isBefore(before))
        m,
  ];

  /// The conversation with [peer], oldest first.
  Future<List<ChatMessage>> messages(String peer) async => <ChatMessage>[
    for (final ChatMessage m in await _all())
      if (m.peer == peer) m,
  ]..sort(_byOrder);

  /// Every conversation, newest first.
  Future<List<ChatConversation>> conversations() async {
    final Map<String, List<ChatMessage>> byPeer = <String, List<ChatMessage>>{};
    for (final ChatMessage m in await _all()) {
      (byPeer[m.peer] ??= <ChatMessage>[]).add(m);
    }
    final List<ChatConversation> out = <ChatConversation>[];
    for (final MapEntry<String, List<ChatMessage>> e in byPeer.entries) {
      e.value.sort(_byOrder);
      final ChatPeer? p = await peer(e.key);
      final DateTime? read = p?.read;
      final String? groupId = ChatGroup.idOf(e.key);
      final ChatGroup? group = groupId == null
          ? null
          : await this.group(groupId);
      out.add(
        ChatConversation(
          peer: e.key,
          name: group == null ? p?.name : group.name,
          group: group,
          names: group == null ? const <String, String>{} : await names(group),
          newest: e.value.last,
          unread: e.value
              .where(
                (ChatMessage m) =>
                    !m.mine &&
                    !m.isNote &&
                    (read == null || m.order.isAfter(read)),
              )
              .length,
        ),
      );
    }
    return out..sort(
      (ChatConversation a, ChatConversation b) => _byOrder(b.newest, a.newest),
    );
  }

  /// What [group]'s people are called here: the name this account gave
  /// them, or else the one the group passed on.
  Future<Map<String, String>> names(ChatGroup group) async {
    final Map<String, String> out = <String, String>{...group.names};
    for (final String user in group.members) {
      final String? name = (await peer(user))?.name;
      if (name != null && name.isNotEmpty) out[user] = name;
    }
    return out;
  }

  Future<ChatPeer?> peer(String userId) =>
      _json(peerId(userId)).then(ChatPeer.fromJson);

  Future<void> savePeer(ChatPeer peer) =>
      engine.save(peerId(peer.userId), peer.toJson());

  /// Everything [peer] sent up to [upTo] was read.
  Future<void> markRead(String peer, DateTime upTo) async {
    final ChatPeer known = await this.peer(peer) ?? ChatPeer(userId: peer);
    final DateTime? read = known.read;
    if (read != null && !upTo.isAfter(read)) return;
    await savePeer(known.copyWith(read: upTo));
  }
}

/// [ChatTrust] in the account's items: the account key first seen for a
/// person is kept with them, on every device of the account.
class VaultChatTrust implements ChatTrust {
  VaultChatTrust(this.history);

  final ChatHistory history;

  @override
  Future<ZtPublicIdentity?> seen(String user) async =>
      (await history.peer(user))?.identity;

  @override
  Future<void> remember(String user, ZtPublicIdentity identity) async {
    final ChatPeer known = await history.peer(user) ?? ChatPeer(userId: user);
    await history.savePeer(known.copyWith(identity: identity, verified: false));
  }

  /// The user compared keys, or opened their invite, and takes this one.
  Future<void> accept(String user, ZtPublicIdentity identity) async {
    final ChatPeer known = await history.peer(user) ?? ChatPeer(userId: user);
    await history.savePeer(known.copyWith(identity: identity, verified: true));
  }
}
