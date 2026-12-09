import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/backup/backup_controller.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/contacts/vault_contacts.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'chat_content.dart';
import 'chat_directory.dart';
import 'chat_finder.dart';
import 'chat_group.dart';
import 'chat_history.dart';
import 'chat_inbox.dart';
import 'chat_invite.dart';
import 'chat_keys_controller.dart';
import 'chat_media.dart';
import 'chat_messenger.dart';
import 'chat_platform.dart';
import 'chat_relay.dart';
import 'chat_safety_number.dart';
import 'chat_wake.dart';

/// How a send ended, for the screen that asked.
enum ChatSendOutcome {
  sent,

  /// Private chat isn't running here (off, locked, or not set up).
  notRunning,

  /// The text is empty or too long.
  badText,

  /// It is kept as failed, and can be sent again (the reason is on it).
  failed,
}

/// Why an invite didn't start a chat.
enum ChatInviteProblem {
  /// Private chat isn't running here.
  notRunning,

  /// It is this account's own invite.
  own,

  /// They have no private chat on (any more).
  noPrivateChat,

  /// The server's key for them isn't the one in the invite.
  keysDiffer,

  /// No connection, or anything else.
  failed,
}

class ChatInviteException implements Exception {
  const ChatInviteException(this.problem);

  final ChatInviteProblem problem;

  @override
  String toString() => 'ChatInviteException(${problem.name})';
}

@immutable
class ChatServiceState {
  const ChatServiceState({this.running = false, this.version = 0});

  /// Messages are being received (the app is unlocked and chat is on).
  final bool running;

  /// Rises whenever a message was added or changed, for open screens to
  /// read again.
  final int version;

  ChatServiceState copyWith({bool? running, int? version}) => ChatServiceState(
    running: running ?? this.running,
    version: version ?? this.version,
  );
}

final NotifierProvider<ChatService, ChatServiceState> chatServiceProvider =
    NotifierProvider<ChatService, ChatServiceState>(ChatService.new);

/// Who is writing to this account right now (their accounts).
final NotifierProvider<ChatTyping, Set<String>> chatTypingProvider =
    NotifierProvider<ChatTyping, Set<String>>(ChatTyping.new);

/// People who said they are writing, each until a little after they last
/// said so.
class ChatTyping extends Notifier<Set<String>> {
  final Map<String, Timer> _until = <String, Timer>{};

  /// How long "writing" shows after the last word of it.
  static const Duration shows = Duration(seconds: 6);

  @override
  Set<String> build() {
    ref.onDispose(() {
      for (final Timer t in _until.values) {
        t.cancel();
      }
      _until.clear();
    });
    return const <String>{};
  }

  void saw(String peer) {
    _until.remove(peer)?.cancel();
    _until[peer] = Timer(shows, () => stopped(peer));
    if (!state.contains(peer)) state = <String>{...state, peer};
  }

  void stopped(String peer) {
    _until.remove(peer)?.cancel();
    if (state.contains(peer)) {
      state = <String>{
        for (final String p in state)
          if (p != peer) p,
      };
    }
  }
}

/// Why a change to a message didn't go.
enum ChatChangeOutcome {
  done,

  /// Private chat isn't running here.
  notRunning,

  /// The message can't be changed (not this account's, too old, gone).
  notAllowed,

  /// It couldn't be sent; nothing changed.
  failed,
}

/// Two people's keys, to compare.
@immutable
class ChatKeyCheck {
  const ChatKeyCheck({
    required this.number,
    required this.theirs,
    required this.checked,
  });

  final ChatSafetyNumber number;

  /// Their account key, as the server has it now (or as first seen, when
  /// the server can't be reached).
  final ZtPublicIdentity theirs;

  /// This very key was checked before (an invite, or comparing).
  final bool checked;
}

/// The settings for private chat, read again when anything changes.
final FutureProvider<ChatSettings> chatSettingsProvider =
    FutureProvider.autoDispose<ChatSettings>((Ref ref) async {
      ref.watch(chatServiceProvider.select((ChatServiceState s) => s.version));
      final ChatHistory? history = ref
          .read(chatServiceProvider.notifier)
          .history;
      return history == null ? const ChatSettings() : history.settings();
    });

/// Shows the notification for a private chat message: one that names
/// nobody and shows nothing of it.
final Provider<Future<void> Function()> chatNotifyProvider =
    Provider<Future<void> Function()>(
      (Ref ref) =>
          () => ref.read(smsPlatformProvider).notifyChat(),
    );

/// What "Find my ZT Contacts" found: number (E.164) to account, and how
/// many numbers are still to be looked up on the next days.
@immutable
class ChatContactsFound {
  const ChatContactsFound({
    this.found = const <String, String>{},
    this.left = 0,
  });

  final Map<String, String> found;
  final int left;
}

/// The ZT Contacts who can be written to in private chat, while "Find my
/// ZT Contacts" is on: each contact with the number that found them.
final chatContactMatchesProvider =
    FutureProvider.autoDispose<
      ({List<(Contact, String, String)> people, int left})?
    >((Ref ref) async {
      final bool running = ref.watch(
        chatServiceProvider.select((ChatServiceState s) => s.running),
      );
      final ChatSettings settings = await ref.watch(
        chatSettingsProvider.future,
      );
      if (!running || !settings.findContacts) return null;
      final List<Contact> contacts = await ref.watch(contactsProvider.future);
      final ChatContactsFound got = await ref
          .read(chatServiceProvider.notifier)
          .matchContacts(contacts);
      final List<(Contact, String, String)> people =
          <(Contact, String, String)>[];
      final Set<String> seen = <String>{};
      for (final Contact c in contacts) {
        for (final String p in c.phones) {
          final String? n = chatE164(p);
          final String? user = n == null ? null : got.found[n];
          if (n != null && user != null && seen.add('${c.id}/$user')) {
            people.add((c, n, user));
          }
        }
      }
      return (people: people, left: got.left);
    });

/// Takes the private chat notification down.
final Provider<Future<void> Function()> chatUnnotifyProvider =
    Provider<Future<void> Function()>(
      (Ref ref) =>
          () => ref.read(smsPlatformProvider).cancelChatNotification(),
    );

/// Whether the app is on the screen now.
final Provider<bool Function()> chatOnScreenProvider =
    Provider<bool Function()>(
      (Ref ref) =>
          () =>
              WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed,
    );

/// How long after a change the account's items are sent.
final Provider<Duration> chatSyncDelayProvider = Provider<Duration>(
  (Ref ref) => const Duration(seconds: 2),
);

/// Private conversations while the app is unlocked and private chat is on
/// for this phone: takes what arrives off the relay, opens it and keeps
/// it in the account's items ([ChatHistory]); sends, and copies what is
/// sent to this account's other phones.
class ChatService extends Notifier<ChatServiceState> {
  ChatHistory? _history;
  ChatMessenger? _messenger;
  ChatInbox? _inbox;
  int? _deviceId;
  Future<void> _sends = Future<void>.value();
  Future<void> _turns = Future<void>.value();
  Timer? _syncSoon;
  StreamSubscription<Set<String>>? _itemChanges;

  /// Messages that arrived and still owe their sender a "delivered".
  final Map<String, List<String>> _owed = <String, List<String>>{};

  /// Messages read here whose "read" couldn't go yet: tried again with
  /// the next fetch.
  final Map<String, List<String>> _owedRead = <String, List<String>>{};

  /// The conversation on the screen, if one is.
  String? _viewing;

  /// A message arrived that the user hasn't seen: notify after the batch.
  bool _notifyOwed = false;

  /// When this phone last started over with each of someone's phones.
  final Map<String, DateTime> _startedOver = <String, DateTime>{};

  /// How often, at most, this phone starts over with the same phone.
  static const Duration startOverEvery = Duration(minutes: 10);

  /// When this phone last said it was writing to each person.
  final Map<String, DateTime> _saidTyping = <String, DateTime>{};

  /// How long after it was written a message can be changed or deleted
  /// for everyone.
  static const Duration changeWindow = Duration(hours: 24);

  /// How often, at most, "writing" goes to the same person.
  static const Duration typingEvery = Duration(seconds: 4);

  /// "Writing" older than this (it waited on the relay) means nothing.
  static const Duration typingFresh = Duration(seconds: 20);

  ChatRelay get _relay => ref.read(chatRelayProvider);
  DateTime get _now => ref.read(chatClockProvider)();

  @override
  ChatServiceState build() {
    ref.listen<ChatKeysState>(chatKeysProvider, (_, _) => _changed());
    ref.listen<Object?>(chatIdentityProvider, (_, _) => _changed());
    ref.onDispose(() {
      _syncSoon?.cancel();
      _itemChanges?.cancel();
      final ChatInbox? inbox = _inbox;
      _inbox = null;
      inbox?.stop().ignore();
    });
    return const ChatServiceState();
  }

  /// The conversations, once running.
  ChatHistory? get history => _history;

  /// This account, once signed in.
  String? get me => _relay.userId;

  void _changed() {
    _turns = _turns.then((_) => _update()).catchError((Object _) {});
  }

  /// Starts or stops receiving to match the keys and the lock. The app
  /// calls it after unlocking; it also follows changes on its own.
  Future<void> update() {
    _changed();
    return _turns;
  }

  Future<void> _update() async {
    final ChatKeysState keys = ref.read(chatKeysProvider);
    final bool unlocked = ref.read(chatIdentityProvider) != null;
    final int? deviceId = keys.deviceId;
    if (keys.on && keys.listed && deviceId != null && unlocked) {
      await _start(deviceId);
      // Waking the app while it is closed: set up once, kept up to date.
      unawaited(
        ref.read(chatWakeProvider).sync(deviceId).catchError((Object _) {}),
      );
    } else {
      await _stop();
      if (!keys.on && !keys.busy) {
        unawaited(ref.read(chatWakeProvider).stop().catchError((Object _) {}));
      }
    }
  }

  Future<void> _start(int deviceId) async {
    final BackupVault? vault;
    try {
      vault = await ref.read(backupVaultProvider.future);
    } on Object {
      return;
    }
    if (vault == null) return;
    if (_inbox != null &&
        _deviceId == deviceId &&
        identical(_history?.engine, vault.engine)) {
      return;
    }
    await _stop();
    final ChatHistory history = ChatHistory(
      store: vault.store,
      engine: vault.engine,
    );
    final ChatMessenger messenger = ChatMessenger(
      platform: ref.read(chatPlatformProvider),
      directory: ref.read(chatDirectoryProvider),
      relay: _relay,
      trust: VaultChatTrust(history),
      now: () => _now,
      onBroken: _broken,
    );
    final ChatInbox inbox = ChatInbox(
      _relay,
      deviceId: deviceId,
      handle: _arrived,
      onTaken: (List<int> ids) async {
        await messenger.stored(ids);
        // After the batch, without holding up what comes next.
        unawaited(_sendOwed());
        _notifyNow();
      },
    );
    _history = history;
    _messenger = messenger;
    _inbox = inbox;
    _deviceId = deviceId;
    final LocalItemStore store = vault.store;
    if (store is ZtLocalStore) {
      // Messages another device of the account kept, after a sync.
      _itemChanges = store.changes.listen((Set<String> ids) {
        if (ids.any((String id) => id.startsWith('chat-'))) {
          state = state.copyWith(version: state.version + 1);
        }
      });
    }
    state = state.copyWith(running: true, version: state.version + 1);
    await _unstick(history);
    await inbox.start();
    // Pictures and voice notes this account sent over 30 days ago.
    unawaited(sweepMedia());
  }

  /// Messages left "sending" when the app was closed mid-send: marked as
  /// failed, so they can be sent again with a tap (under the same id, so
  /// one that did go is kept once). Recent ones are left alone: another
  /// phone of the account may be sending them right now.
  Future<void> _unstick(ChatHistory history) async {
    try {
      final List<ChatMessage> stuck = await history.stuck(
        _now.toUtc().subtract(stuckAfter),
      );
      for (final ChatMessage m in stuck) {
        await history.put(
          m.withStatus(ChatStatus.failed, problem: ChatSendProblem.failed.name),
        );
      }
    } on Object {
      // Tried again on the next start.
    }
  }

  /// How long a message may say "sending" before it counts as cut short.
  static const Duration stuckAfter = Duration(minutes: 2);

  Future<void> _stop() async {
    final ChatInbox? inbox = _inbox;
    _inbox = null;
    _messenger = null;
    _history = null;
    _deviceId = null;
    _owed.clear();
    _owedRead.clear();
    _saidTyping.clear();
    _startedOver.clear();
    await _itemChanges?.cancel();
    _itemChanges = null;
    if (inbox != null) await inbox.stop();
    if (state.running) state = state.copyWith(running: false);
  }

  /// Fetches what waits now (the app was opened, or woken).
  Future<void> fetch() async {
    final ChatInbox? inbox = _inbox;
    if (inbox == null) return;
    try {
      await inbox.drain();
    } on Object {
      // Comes on the next ring or fetch.
    }
    // Receipts that couldn't go before (no connection, say).
    unawaited(_sendOwed());
  }

  void _bump() {
    state = state.copyWith(version: state.version + 1);
    _syncSoon?.cancel();
    _syncSoon = Timer(ref.read(chatSyncDelayProvider), () {
      _syncNow().ignore();
    });
  }

  Future<void> _syncNow() async {
    final BackupVault? vault = await ref.read(backupVaultProvider.future);
    await vault?.engine.sync();
  }

  /// One message from the relay: opened, and kept. Throws when it can't
  /// be kept now, so it stays on the relay.
  Future<void> _arrived(ChatIncoming incoming) async {
    final ChatMessenger? messenger = _messenger;
    final ChatHistory? history = _history;
    final String? me = _relay.userId;
    if (messenger == null || history == null || me == null) {
      throw StateError('not running');
    }
    final ChatReceived? opened = await messenger.open(incoming);
    if (opened == null) return;
    final ChatContent? content = ChatContent.decode(opened.plain);
    // Not a message at all (a broken or hostile sender): nothing to keep.
    if (content == null) return;
    if (content.control && content.kind == ChatContent.resetKind) {
      // The sender's phone started over with this one: this very note
      // came in a new conversation, which replaced the broken one here.
      // What's left is to say so (once in a while, on the phone named).
      final String from = opened.fromUser;
      if (from != me &&
          content.body == '$_deviceId' &&
          _mayStartOver('told:$from', opened.fromDevice)) {
        await _addNote(history, from, ChatMessage.resetNote);
      }
      return;
    }
    final bool mine = opened.fromUser == me;
    final String? groupId =
        content.group ?? (mine ? ChatGroup.idOf(content.to) : null);
    if (groupId != null) {
      await _arrivedInGroup(history, content, groupId, opened, me: me);
      return;
    }
    final String? peer = mine ? content.to : opened.fromUser;
    // A copy from one's own phone must say whom it was for.
    if (peer == null || peer == me) return;
    if (content.control) {
      await _note(history, content, peer: peer, from: opened.fromUser);
      return;
    }
    final bool added = await history.add(
      ChatMessage(
        peer: peer,
        id: content.id,
        mine: mine,
        at: content.sentAt,
        // In the order this phone got them, by its own clock, like what
        // it sends: the other side's clock may be off.
        order: mine ? content.sentAt : _now.toUtc(),
        status: mine ? ChatStatus.sent : ChatStatus.received,
        kind: content.kind,
        body: content.body,
        replyTo: content.replyTo,
        fromDevice: mine ? null : opened.fromDevice,
        keyChanged: !mine && opened.identityChanged,
      ),
    );
    if (!added && mine) {
      // This phone's own copy of a message another phone of the account
      // sent, which may still say "sending" here after a sync.
      final ChatMessage? had = await history.message(
        peer,
        content.id,
        mine: true,
      );
      if (had != null && !had.status.went) {
        await history.put(had.withStatus(ChatStatus.sent));
      }
    }
    if (!mine) {
      ref.read(chatTypingProvider.notifier).stopped(peer);
      if (content.known) (_owed[peer] ??= <String>[]).add(content.id);
      if (added && content.known && !_seenNow(peer)) _notifyOwed = true;
    }
    _bump();
  }

  /// A note about messages (see [ChatContent]) from [from], in the
  /// conversation with [peer]. Each can only touch that conversation, and
  /// an edit or deletion only its sender's own messages.
  Future<void> _note(
    ChatHistory history,
    ChatContent note, {
    required String peer,
    required String from,
  }) async {
    final bool mine = from != peer;
    switch (note.kind) {
      case ChatContent.receiptKind:
        // Only the other person says what reached them.
        if (mine) return;
        final bool read =
            note.body == 'r' && (await history.settings()).readReceipts;
        final ChatStatus now = read ? ChatStatus.read : ChatStatus.delivered;
        bool changed = false;
        for (final String id in note.ids) {
          final ChatMessage? m = await history.message(peer, id, mine: true);
          if (m == null || m.gone || m.status.reach >= now.reach) continue;
          // A receipt proves the message got there, even when the send
          // here hasn't finished yet (or came back with an error).
          await history.put(m.withStatus(now));
          changed = true;
        }
        if (changed) _bump();
      case ChatContent.typingKind:
        if (mine) return;
        final Duration age = _now.toUtc().difference(note.sentAt).abs();
        if (age > typingFresh || !(await history.settings()).typing) return;
        ref.read(chatTypingProvider.notifier).saw(peer);
      case ChatContent.reactionKind:
        final String? target = note.target;
        if (target == null || note.body.length > ChatContent.maxReaction) {
          return;
        }
        final ChatMessage? m =
            await history.message(peer, target, mine: true) ??
            await history.message(peer, target, mine: false);
        if (m == null || m.gone) return;
        final String who = mine ? (_relay.userId ?? from) : peer;
        if (m.reactions[who] == note.body) return;
        await history.put(m.withReaction(who, note.body));
        _bump();
      case ChatContent.editKind:
      case ChatContent.deleteKind:
        final String? target = note.target;
        if (target == null) return;
        // The sender's own message: on this side, theirs (or this
        // account's, in a copy from its own phone).
        final ChatMessage? m = await history.message(peer, target, mine: mine);
        if (m == null || m.gone) return;
        if (note.sentAt.difference(m.at) > changeWindow + _slack) return;
        if (note.kind == ChatContent.deleteKind) {
          await history.put(m.withGone());
        } else if (m.isMedia) {
          // A picture or voice note isn't changed, only deleted.
          return;
        } else {
          final String body = note.body.trim();
          if (body.isEmpty) return;
          if (m.edited != null && !note.sentAt.isAfter(m.edited!)) return;
          await history.put(m.withEdit(body, note.sentAt));
        }
        _bump();
      default:
        // A newer version's note: nothing this one can do with it.
        return;
    }
  }

  /// Something in the group [groupId], from [opened]'s sender (or, [me]
  /// writing, from this account's other phone). Only someone in the group
  /// can say anything in it.
  Future<void> _arrivedInGroup(
    ChatHistory history,
    ChatContent content,
    String groupId,
    ChatReceived opened, {
    required String me,
  }) async {
    final String from = opened.fromUser;
    final bool mine = from == me;
    if (content.kind == ChatContent.groupKind) {
      if (content.control) {
        await _groupChanged(history, groupId, content, from: from, me: me);
      }
      return;
    }
    final ChatGroup? group = await history.group(groupId);
    if (group == null ||
        (!mine && !group.left && !group.members.contains(from))) {
      // Its group (or its writer's joining) may not have arrived yet: a
      // note to each person goes on its own, and someone who already got
      // it may answer first. Kept until the group's next note.
      await _hold(history, groupId, opened);
      return;
    }
    if (!mine && group.left) return;
    final String peer = group.peer;
    if (content.control) {
      await _groupNote(history, peer, content, from: from, mine: mine);
      return;
    }
    final bool added = await history.add(
      ChatMessage(
        peer: peer,
        id: content.id,
        mine: mine,
        from: mine ? null : from,
        at: content.sentAt,
        order: mine ? content.sentAt : _now.toUtc(),
        status: mine ? ChatStatus.sent : ChatStatus.received,
        kind: content.kind,
        body: content.body,
        replyTo: content.replyTo,
        fromDevice: mine ? null : opened.fromDevice,
        keyChanged: !mine && opened.identityChanged,
      ),
    );
    if (!added && mine) {
      final ChatMessage? had = await history.message(
        peer,
        content.id,
        mine: true,
      );
      if (had != null && !had.status.went) {
        await history.put(had.withStatus(ChatStatus.sent));
      }
    }
    if (added && !mine && content.known && !_seenNow(peer)) {
      _notifyOwed = true;
    }
    _bump();
  }

  /// A reaction, change or deletion in a group. Receipts and "typing"
  /// aren't used in groups.
  Future<void> _groupNote(
    ChatHistory history,
    String peer,
    ChatContent note, {
    required String from,
    required bool mine,
  }) async {
    final String? target = note.target;
    if (target == null) return;
    final List<ChatMessage> all = await history.messages(peer);
    switch (note.kind) {
      case ChatContent.reactionKind:
        if (note.body.length > ChatContent.maxReaction) return;
        for (final ChatMessage m in all) {
          if (m.id != target || m.gone || m.isNote) continue;
          if (m.reactions[from] == note.body) continue;
          await history.put(m.withReaction(from, note.body));
          _bump();
        }
      case ChatContent.editKind:
      case ChatContent.deleteKind:
        // Only its writer's own message.
        final ChatMessage? m = all
            .where(
              (ChatMessage m) =>
                  m.id == target && (mine ? m.mine : m.from == from),
            )
            .firstOrNull;
        if (m == null || m.gone) return;
        if (note.sentAt.difference(m.at) > changeWindow + _slack) return;
        if (note.kind == ChatContent.deleteKind) {
          await history.put(m.withGone());
        } else {
          final String body = note.body.trim();
          if (m.isMedia || body.isEmpty) return;
          if (m.edited != null && !note.sentAt.isAfter(m.edited!)) return;
          await history.put(m.withEdit(body, note.sentAt));
        }
        _bump();
      default:
        return;
    }
  }

  /// [from] says who is in the group now and what it is called. A new
  /// group is taken when both [from] and this account are in it; a change
  /// only from someone in the group, newer than the last, and (taking
  /// others out) only from the one who made it.
  Future<void> _groupChanged(
    ChatHistory history,
    String groupId,
    ChatContent content, {
    required String from,
    required String me,
  }) async {
    await _groupChange(history, groupId, content, from: from, me: me);
    await _release(history, groupId, me: me);
  }

  /// The most messages kept per group while its note is on its way.
  static const int maxHeld = 100;

  /// How long such a message is kept.
  static const Duration heldFor = Duration(days: 14);

  static String _heldId(String groupId) => 'chat-gh-$groupId';

  Future<void> _hold(
    ChatHistory history,
    String groupId,
    ChatReceived opened,
  ) async {
    final List<Map<String, Object?>> held = await _held(history, groupId);
    held.add(<String, Object?>{
      'u': opened.fromUser,
      'd': opened.fromDevice,
      'a': opened.at.millisecondsSinceEpoch,
      'p': base64.encode(opened.plain),
      if (opened.identityChanged) 'k': true,
    });
    if (held.length > maxHeld) held.removeRange(0, held.length - maxHeld);
    await history.engine.save(_heldId(groupId), <String, Object?>{
      'kind': 'chat-group-held',
      'list': held,
    });
  }

  Future<List<Map<String, Object?>>> _held(
    ChatHistory history,
    String groupId,
  ) async {
    final Map<String, Object?>? item = await history.item(_heldId(groupId));
    final Object? list = item?['list'];
    final int oldest = _now.subtract(heldFor).millisecondsSinceEpoch;
    return <Map<String, Object?>>[
      if (list is List)
        for (final Object? e in list)
          if (e is Map && e['a'] is int && (e['a']! as int) >= oldest)
            e.cast<String, Object?>(),
    ];
  }

  /// The group's note came: what was kept for it is taken in now (or
  /// kept on, when its writer still isn't in the group).
  Future<void> _release(
    ChatHistory history,
    String groupId, {
    required String me,
  }) async {
    final List<Map<String, Object?>> held = await _held(history, groupId);
    if (held.isEmpty) return;
    await history.engine.delete(_heldId(groupId));
    for (final Map<String, Object?> e in held) {
      final Object? user = e['u'];
      final Object? device = e['d'];
      final Object? at = e['a'];
      final Object? plain = e['p'];
      if (user is! String || device is! int || at is! int || plain is! String) {
        continue;
      }
      final ChatReceived opened = ChatReceived(
        fromUser: user,
        fromDevice: device,
        at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
        plain: base64.decode(plain),
        identityChanged: e['k'] == true,
      );
      final ChatContent? content = ChatContent.decode(opened.plain);
      if (content == null || content.kind == ChatContent.groupKind) continue;
      await _arrivedInGroup(history, content, groupId, opened, me: me);
    }
  }

  Future<void> _groupChange(
    ChatHistory history,
    String groupId,
    ChatContent content, {
    required String from,
    required String me,
  }) async {
    final ChatGroupInfo? info = ChatGroupInfo.decode(content.body);
    if (info == null) return;
    final bool mine = from == me;
    final ChatGroup? had = await history.group(groupId);
    if (had == null) {
      if (!mine &&
          !(info.members.contains(me) && info.members.contains(from))) {
        return;
      }
      final ChatGroup group = ChatGroup(
        id: groupId,
        name: info.name,
        members: info.members,
        admin: info.admin,
        at: content.sentAt,
        made: info.made,
        names: info.names,
        left: !info.members.contains(me),
      );
      await history.saveGroup(group);
      final bool making = info.made == content.sentAt;
      await _groupLine(
        history,
        group,
        ChatGroupNote(
          by: from,
          what: making ? ChatGroupChange.made : ChatGroupChange.added,
          who: <String>[if (!making) me],
          name: info.name,
        ),
        at: content.sentAt,
        mine: mine,
      );
      return;
    }
    if (!mine && !had.members.contains(from)) return;
    if (!content.sentAt.isAfter(had.at)) return;
    final Set<String> removed = had.members.difference(info.members);
    final Set<String> added = info.members.difference(had.members);
    if (!mine && from != had.admin && removed.any((String u) => u != from)) {
      return;
    }
    final ChatGroup now = had.copyWith(
      name: info.name,
      members: info.members,
      at: content.sentAt,
      names: <String, String>{...had.names, ...info.names},
      left: !info.members.contains(me),
    );
    await history.saveGroup(now);
    final List<ChatGroupNote> lines = <ChatGroupNote>[
      if (now.name != had.name)
        ChatGroupNote(by: from, what: ChatGroupChange.renamed, name: now.name),
      if (added.isNotEmpty)
        ChatGroupNote(
          by: from,
          what: ChatGroupChange.added,
          who: added.toList()..sort(),
        ),
      if (removed.contains(from))
        ChatGroupNote(by: from, what: ChatGroupChange.left),
      if (removed.any((String u) => u != from))
        ChatGroupNote(
          by: from,
          what: ChatGroupChange.removed,
          who: removed.where((String u) => u != from).toList()..sort(),
        ),
    ];
    for (final ChatGroupNote line in lines) {
      await _groupLine(history, now, line, at: content.sentAt, mine: mine);
    }
  }

  /// A line in [group]'s conversation saying what changed. Named by the
  /// change itself, so every phone of the account writes the same one.
  Future<void> _groupLine(
    ChatHistory history,
    ChatGroup group,
    ChatGroupNote note, {
    required DateTime at,
    required bool mine,
  }) async {
    final String key =
        '${group.id}|${at.millisecondsSinceEpoch}|${note.encode()}';
    await history.add(
      ChatMessage(
        peer: group.peer,
        id: _lineId(key),
        mine: false,
        at: at,
        order: mine ? at : _now.toUtc(),
        status: ChatStatus.received,
        kind: ChatMessage.groupNote,
        body: note.encode(),
      ),
    );
    _bump();
  }

  static String _lineId(String key) {
    // A stable 32-hex name for the line (not a secret: FNV-1a, twice).
    int a = 0x811c9dc5;
    int b = 0x01000193;
    for (final int c in key.codeUnits) {
      a = ((a ^ c) * 0x01000193) & 0xffffffff;
      b = ((b ^ c) * 0x811c9dc5 + 0x9e3779b9) & 0xffffffff;
    }
    String hex(int v) => v.toRadixString(16).padLeft(8, '0');
    return '${hex(a)}${hex(b)}${hex(a ^ 0x5bd1e995)}${hex(b ^ 0x27d4eb2f)}';
  }

  /// Makes a group called [name] with this account and [people], and
  /// tells them. Null while private chat isn't running, or when nobody
  /// could be told.
  Future<ChatGroup?> createGroup(String name, Iterable<String> people) async {
    final ChatHistory? history = _history;
    final String? me = _relay.userId;
    final String clean = name.trim();
    if (history == null || _messenger == null || me == null) return null;
    final Set<String> members = <String>{
      me,
      for (final String p in people)
        if (ChatGroupInfo.isAccount(p)) p,
    };
    if (members.length < 2 ||
        members.length > ChatGroup.maxMembers ||
        clean.isEmpty ||
        clean.length > ChatGroup.maxName) {
      return null;
    }
    final ChatGroup group = ChatGroup(
      id: ChatContent.newId(),
      name: clean,
      members: members,
      admin: me,
      at: _now.toUtc(),
      names: await _namesOf(history, members, me),
    );
    await history.saveGroup(group);
    await _groupLine(
      history,
      group,
      ChatGroupNote(by: me, what: ChatGroupChange.made, name: clean),
      at: group.at,
      mine: true,
    );
    await _told(history, group, group.members);
    return group;
  }

  /// The names this account has for [people], to pass on in the group.
  Future<Map<String, String>> _namesOf(
    ChatHistory history,
    Set<String> people,
    String me,
  ) async {
    final String myName = await this.myName();
    return <String, String>{
      for (final String p in people)
        if (p == me && myName.isNotEmpty)
          p: myName
        else if ((await history.peer(p))?.name case final String n
            when n.isNotEmpty)
          p: n,
    };
  }

  /// Sends [group] as it is now to [people] (and this account's other
  /// phones). False when it reached none of them.
  Future<bool> _tellGroup(ChatGroup group, Set<String> people) async {
    final ChatContent note = ChatContent.groupInfo(
      group.id,
      ChatGroupInfo.of(group).encode(),
      sentAt: group.at,
    );
    final ChatSendOutcome outcome = await _queue(() async {
      final ChatMessenger? messenger = _messenger;
      final String? me = _relay.userId;
      if (!ref.mounted || messenger == null || me == null) {
        return ChatSendOutcome.notRunning;
      }
      ChatSendOutcome out = ChatSendOutcome.sent;
      try {
        await _sendToPeople(messenger, people, note, quiet: true);
      } on ChatSendException {
        out = ChatSendOutcome.failed;
      }
      await _copy(messenger, me, group.peer, note);
      return out;
    });
    return outcome == ChatSendOutcome.sent;
  }

  /// Some group had people left untold: set when telling fails, so the
  /// next fetch looks for them (and once at start).
  bool _groupsOwed = true;

  /// Tells [people] of [group] as it is now. Those it couldn't reach are
  /// kept on the group, to be told again after the next fetch.
  Future<bool> _told(
    ChatHistory history,
    ChatGroup group,
    Set<String> people,
  ) async {
    final bool told = await _tellGroup(group, people);
    final ChatGroup? now = await history.group(group.id);
    // Changed again meanwhile: that change tells everyone anyway.
    if (now == null || now.at != group.at) return told;
    final Set<String> owed = told ? const <String>{} : people;
    if (!setEquals(now.owed, owed)) {
      await history.saveGroup(now.copyWith(owed: owed));
    }
    if (!told) _groupsOwed = true;
    return told;
  }

  /// Tells again the groups' people that couldn't be told before.
  Future<void> _tellOwedGroups() async {
    final ChatHistory? history = _history;
    if (!_groupsOwed || history == null || _messenger == null) return;
    _groupsOwed = false;
    for (final ChatConversation c in await history.conversations()) {
      final ChatGroup? group = c.group;
      if (group == null || group.owed.isEmpty) continue;
      if (!ref.mounted || _messenger == null) return;
      await _told(history, group, group.owed);
    }
  }

  Future<ChatChangeOutcome> _changeGroup(
    ChatGroup group,
    ChatGroup Function(ChatGroup group, String me) change,
  ) async {
    final ChatHistory? history = _history;
    final String? me = _relay.userId;
    if (history == null || _messenger == null || me == null) {
      return ChatChangeOutcome.notRunning;
    }
    final ChatGroup? had = await history.group(group.id);
    if (had == null || had.left) return ChatChangeOutcome.notAllowed;
    DateTime at = _now.toUtc();
    if (!at.isAfter(had.at)) at = had.at.add(const Duration(milliseconds: 1));
    final ChatGroup now = change(had, me).copyWith(at: at);
    if (now.members.length > ChatGroup.maxMembers ||
        now.name.isEmpty ||
        now.name.length > ChatGroup.maxName) {
      return ChatChangeOutcome.notAllowed;
    }
    // Those taken out (or leaving) hear of it too.
    final Set<String> tell = <String>{
      ...had.members,
      ...now.members,
      ...had.owed,
    };
    final ChatGroup saved = now.copyWith(
      left: !now.members.contains(me),
      names: <String, String>{
        ...now.names,
        ...await _namesOf(history, now.members.difference(had.members), me),
      },
    );
    await history.saveGroup(saved);
    final Set<String> removed = had.members.difference(saved.members);
    final Set<String> added = saved.members.difference(had.members);
    for (final ChatGroupNote line in <ChatGroupNote>[
      if (saved.name != had.name)
        ChatGroupNote(by: me, what: ChatGroupChange.renamed, name: saved.name),
      if (added.isNotEmpty)
        ChatGroupNote(
          by: me,
          what: ChatGroupChange.added,
          who: added.toList()..sort(),
        ),
      if (removed.contains(me))
        ChatGroupNote(by: me, what: ChatGroupChange.left),
      if (removed.any((String u) => u != me))
        ChatGroupNote(
          by: me,
          what: ChatGroupChange.removed,
          who: removed.where((String u) => u != me).toList()..sort(),
        ),
    ]) {
      await _groupLine(history, saved, line, at: at, mine: true);
    }
    return await _told(history, saved, tell)
        ? ChatChangeOutcome.done
        : ChatChangeOutcome.failed;
  }

  Future<ChatChangeOutcome> renameGroup(ChatGroup group, String name) =>
      _changeGroup(group, (ChatGroup g, _) => g.copyWith(name: name.trim()));

  Future<ChatChangeOutcome> addToGroup(
    ChatGroup group,
    Iterable<String> people,
  ) => _changeGroup(
    group,
    (ChatGroup g, _) => g.copyWith(
      members: <String>{
        ...g.members,
        for (final String p in people)
          if (ChatGroupInfo.isAccount(p)) p,
      },
    ),
  );

  /// Takes [user] out of [group]: only the one who made it may.
  Future<ChatChangeOutcome> removeFromGroup(ChatGroup group, String user) {
    if (group.admin != _relay.userId || user == group.admin) {
      return Future<ChatChangeOutcome>.value(ChatChangeOutcome.notAllowed);
    }
    return _changeGroup(
      group,
      (ChatGroup g, _) =>
          g.copyWith(members: <String>{...g.members}..remove(user)),
    );
  }

  Future<ChatChangeOutcome> leaveGroup(ChatGroup group) => _changeGroup(
    group,
    (ChatGroup g, String me) =>
        g.copyWith(members: <String>{...g.members}..remove(me)),
  );

  /// [peer]'s group, when it is one.
  Future<ChatGroup?> group(String peer) async {
    final String? id = ChatGroup.idOf(peer);
    if (id == null) return null;
    return _history?.group(id);
  }

  bool _mayStartOver(String user, int device) {
    final String key = '$user/$device';
    final DateTime now = _now.toUtc();
    final DateTime? last = _startedOver[key];
    if (last != null && now.difference(last).abs() < startOverEvery) {
      return false;
    }
    _startedOver[key] = now;
    return true;
  }

  Future<void> _addNote(ChatHistory history, String peer, String kind) async {
    final DateTime now = _now.toUtc();
    await history.add(
      ChatMessage(
        peer: peer,
        id: ChatContent.newId(),
        mine: false,
        at: now,
        order: now,
        status: ChatStatus.received,
        kind: kind,
      ),
    );
    _bump();
  }

  /// A message from [device] of [user] can never be opened: this phone
  /// forgets its conversation with that phone, and asks it to start over
  /// too, so the next messages open. The conversation says so.
  Future<void> _broken(String user, int device) async {
    final ChatHistory? history = _history;
    final ChatMessenger? messenger = _messenger;
    final String? me = _relay.userId;
    if (history == null || messenger == null || me == null) return;
    if (!_mayStartOver(user, device)) return;
    await messenger.startOver(user, device);
    if (user != me) await _addNote(history, user, ChatMessage.brokenNote);
    unawaited(
      _sendNote(
        user,
        ChatContent.reset(device, sentAt: _now.toUtc()),
        copy: false,
      ),
    );
  }

  /// Clocks differ a little between phones.
  static const Duration _slack = Duration(hours: 1);

  bool _seenNow(String peer) {
    if (_viewing != peer) return false;
    try {
      return ref.read(chatOnScreenProvider)();
    } on Object {
      return false;
    }
  }

  void _notifyNow() {
    if (!_notifyOwed) return;
    _notifyOwed = false;
    ref.read(chatNotifyProvider)().catchError((Object _) {});
  }

  /// [peer]'s conversation is on the screen (null: none is). Its messages
  /// don't notify while the app is on the screen.
  void viewing(String? peer) => _viewing = peer;

  /// How many private chat screens are open (the list, a conversation).
  int _screens = 0;

  /// A private chat screen opened ([open]) or closed.
  void screen({required bool open}) =>
      _screens = max(0, _screens + (open ? 1 : -1));

  /// The app came back to the screen: when it shows the private chats,
  /// their notification comes down.
  void resumed() {
    // The app was opened: a message that waits now notifies again, even
    // after the last one's notification was gone without a look.
    if (_running) {
      ref.read(chatWakeProvider).seen().catchError((Object _) {});
    }
    if (_screens > 0) seen();
  }

  bool get _running => _messenger != null;

  Future<bool> _readReceiptsOn() async {
    final ChatHistory? history = _history;
    return history != null && (await history.settings()).readReceipts;
  }

  /// The private chats were looked at: their notification comes down.
  void seen() {
    _notifyOwed = false;
    ref.read(chatUnnotifyProvider)().catchError((Object _) {});
  }

  /// Tells senders their messages arrived (once per batch), and sends
  /// the receipts that couldn't go before. What fails now stays owed.
  Future<void> _sendOwed() async {
    await _tellOwedGroups();
    for (final bool read in <bool>[false, true]) {
      final Map<String, List<String>> list = read ? _owedRead : _owed;
      if (list.isEmpty) continue;
      // Turned off meanwhile (maybe on another phone): they don't go.
      if (read && !await _readReceiptsOn()) {
        list.clear();
        continue;
      }
      final Map<String, List<String>> owed = Map<String, List<String>>.of(list);
      list.clear();
      for (final MapEntry<String, List<String>> e in owed.entries) {
        await _receipt(e.key, e.value, read: read);
      }
    }
  }

  /// At most this many receipts wait per conversation: older ones go.
  static const int maxOwed = 500;

  Future<void> _receipt(
    String peer,
    List<String> ids, {
    required bool read,
  }) async {
    for (int i = 0; i < ids.length; i += ChatContent.maxIds) {
      // The app (or a test) may have closed meanwhile.
      if (!ref.mounted || _messenger == null) return;
      final List<String> part = ids.sublist(
        i,
        min(i + ChatContent.maxIds, ids.length),
      );
      final bool went = await _sendNote(
        peer,
        ChatContent.receipt(part, read: read, sentAt: _now.toUtc()),
        copy: false,
      );
      if (!went && _messenger != null) {
        final List<String> owed = ((read ? _owedRead : _owed)[peer] ??=
            <String>[]);
        owed.addAll(part);
        if (owed.length > maxOwed) owed.removeRange(0, owed.length - maxOwed);
      }
    }
  }

  /// Sends [note] to [peer] (and, with [copy], to this account's other
  /// phones). False when it couldn't go to [peer].
  Future<bool> _sendNote(
    String peer,
    ChatContent note, {
    bool copy = true,
  }) async {
    final ChatSendOutcome outcome = await _queue(() async {
      final ChatMessenger? messenger = _messenger;
      // Gone with the app (a receipt left over at closing).
      if (!ref.mounted || messenger == null) {
        return ChatSendOutcome.notRunning;
      }
      final String? me = _relay.userId;
      if (me == null) return ChatSendOutcome.notRunning;
      try {
        await _sendIn(messenger, peer, note, quiet: true);
      } on ChatSendException {
        return ChatSendOutcome.failed;
      }
      if (copy) await _copy(messenger, me, peer, note);
      return ChatSendOutcome.sent;
    });
    return outcome == ChatSendOutcome.sent;
  }

  /// Says this phone is writing to [peer] (at most every few seconds, and
  /// only when the account shares that).
  Future<void> typing(String peer) async {
    final ChatHistory? history = _history;
    if (history == null || ChatGroup.isGroup(peer)) return;
    final DateTime now = _now.toUtc();
    final DateTime? last = _saidTyping[peer];
    if (last != null && now.difference(last).abs() < typingEvery) return;
    _saidTyping[peer] = now;
    if (!(await history.settings()).typing) return;
    await _sendNote(peer, ChatContent.typing(sentAt: now), copy: false);
  }

  /// Whether this account can still change or delete [m] for everyone.
  bool canChange(ChatMessage m) =>
      m.mine &&
      m.known &&
      !m.gone &&
      m.status.went &&
      _now.toUtc().difference(m.at) < changeWindow;

  /// Sets this account's reaction to [m] to [emoji]; the same one again,
  /// or empty, takes it back.
  Future<ChatChangeOutcome> react(ChatMessage m, String emoji) async {
    final ChatHistory? history = _history;
    final String? me = _relay.userId;
    if (history == null || me == null) return ChatChangeOutcome.notRunning;
    if (m.gone || !m.known || emoji.length > ChatContent.maxReaction) {
      return ChatChangeOutcome.notAllowed;
    }
    final String set = m.reactions[me] == emoji ? '' : emoji;
    if (!await _sendNote(
      m.peer,
      ChatContent.reaction(m.id, set, sentAt: _now.toUtc()),
    )) {
      return ChatChangeOutcome.failed;
    }
    final ChatMessage? now = await history.message(
      m.peer,
      m.id,
      mine: m.mine,
      from: m.from,
    );
    if (now != null) await history.put(now.withReaction(me, set));
    _bump();
    return ChatChangeOutcome.done;
  }

  /// Changes this account's message [m] to say [text], for everyone.
  Future<ChatChangeOutcome> edit(ChatMessage m, String text) async {
    final ChatHistory? history = _history;
    final String body = text.trim();
    if (history == null) return ChatChangeOutcome.notRunning;
    if (!canChange(m) ||
        m.isMedia ||
        body.isEmpty ||
        body.length > ChatContent.maxBody) {
      return ChatChangeOutcome.notAllowed;
    }
    if (body == m.body) return ChatChangeOutcome.done;
    final DateTime now = _now.toUtc();
    if (!await _sendNote(m.peer, ChatContent.edit(m.id, body, sentAt: now))) {
      return ChatChangeOutcome.failed;
    }
    final ChatMessage? had = await history.message(m.peer, m.id, mine: true);
    if (had != null) await history.put(had.withEdit(body, now));
    _bump();
    return ChatChangeOutcome.done;
  }

  /// Deletes this account's message [m] for everyone: a note that it was
  /// there stays.
  Future<ChatChangeOutcome> deleteForEveryone(ChatMessage m) async {
    final ChatHistory? history = _history;
    if (history == null) return ChatChangeOutcome.notRunning;
    if (!canChange(m)) return ChatChangeOutcome.notAllowed;
    if (!await _sendNote(
      m.peer,
      ChatContent.delete(m.id, sentAt: _now.toUtc()),
    )) {
      return ChatChangeOutcome.failed;
    }
    final ChatMessage? had = await history.message(m.peer, m.id, mine: true);
    if (had != null) await history.put(had.withGone());
    // A picture or voice note taken back: its file leaves the server too
    // (the monthly clean-up takes it if this doesn't get through).
    final ChatMedia? media = m.media;
    if (media != null) {
      unawaited(
        ref
            .read(chatMediaStoreProvider)
            .delete(<String>[media.name])
            .catchError((Object _) {}),
      );
    }
    _bump();
    return ChatChangeOutcome.done;
  }

  /// Takes [m] away on this account's phones; the other person keeps it.
  Future<ChatChangeOutcome> deleteForMe(ChatMessage m) async {
    final ChatHistory? history = _history;
    if (history == null) return ChatChangeOutcome.notRunning;
    await history.remove(m);
    _bump();
    return ChatChangeOutcome.done;
  }

  /// Turns read receipts or "writing" on or off for the account.
  Future<void> saveSettings(ChatSettings settings) async {
    final ChatHistory? history = _history;
    if (history == null) return;
    await history.saveSettings(settings);
    // Read receipts turned off: those that couldn't go before don't go.
    if (!settings.readReceipts) _owedRead.clear();
    _bump();
  }

  /// Sends [text] to [peer]. The message is kept at once (as "sending"),
  /// so it shows before it went; a failure stays on it.
  Future<ChatSendOutcome> send(
    String peer,
    String text, {
    String? replyTo,
  }) async {
    final ChatHistory? history = _history;
    final String body = text.trim();
    if (history == null || _messenger == null) {
      return ChatSendOutcome.notRunning;
    }
    if (body.isEmpty || body.length > ChatContent.maxBody) {
      return ChatSendOutcome.badText;
    }
    final DateTime now = _now.toUtc();
    final ChatContent content = ChatContent.text(
      body,
      sentAt: now,
      replyTo: replyTo,
    );
    final ChatMessage message = ChatMessage(
      peer: peer,
      id: content.id,
      mine: true,
      at: now,
      order: now,
      status: ChatStatus.sending,
      body: body,
      replyTo: replyTo,
    );
    await history.put(message);
    _bump();
    return _queue(() => _deliver(history, message, content));
  }

  /// Sends a picture, voice note, video or file ([kind] is one of
  /// ChatContent.mediaKinds): encrypted here, put on the server for [peer] and this
  /// account's other phones, then sent like a message. The encrypted copy
  /// stays on this phone, so it shows at once and can be sent again.
  Future<ChatSendOutcome> sendMedia(
    String peer,
    Uint8List plain, {
    required String kind,
    required String mime,
    int? width,
    int? height,
    int? millis,
    String? fileName,
    String? replyTo,
  }) async {
    final ChatHistory? history = _history;
    final String? me = _relay.userId;
    if (history == null || _messenger == null || me == null) {
      return ChatSendOutcome.notRunning;
    }
    if (plain.isEmpty ||
        plain.length > ChatMedia.maxBytes ||
        !ChatContent.mediaKinds.contains(kind)) {
      return ChatSendOutcome.badText;
    }
    final (ChatMedia media, Uint8List sealed) = await ChatMedia.seal(
      plain,
      owner: me,
      mime: mime,
      width: width,
      height: height,
      millis: millis,
      fileName: fileName,
    );
    final AttachmentCache cache = await ref.read(chatMediaCacheProvider.future);
    await cache.write(chatMediaCacheId(media), sealed);
    final DateTime now = _now.toUtc();
    final ChatContent content = ChatContent(
      id: ChatContent.newId(),
      sentAt: now,
      kind: kind,
      body: media.encode(),
      replyTo: replyTo,
    );
    final ChatMessage message = ChatMessage(
      peer: peer,
      id: content.id,
      mine: true,
      at: now,
      order: now,
      status: ChatStatus.sending,
      kind: kind,
      body: content.body,
      replyTo: replyTo,
    );
    await history.put(message);
    _bump();
    return _queue(() => _deliverMedia(history, message, content, media));
  }

  /// Puts [media]'s file on the server for [message]'s conversation, then
  /// sends the message.
  Future<ChatSendOutcome> _deliverMedia(
    ChatHistory history,
    ChatMessage message,
    ChatContent content,
    ChatMedia media,
  ) async {
    final String? me = _relay.userId;
    try {
      final AttachmentCache cache = await ref.read(
        chatMediaCacheProvider.future,
      );
      final Uint8List? sealed = await cache.read(chatMediaCacheId(media));
      if (sealed == null || me == null) {
        throw const ChatMediaException(ChatMediaProblem.failed);
      }
      final ChatMediaStore store = ref.read(chatMediaStoreProvider);
      await store.upload(media.name, sealed);
      final String? groupId = ChatGroup.idOf(message.peer);
      final ChatGroup? group = groupId == null
          ? null
          : await history.group(groupId);
      await store.grant(
        media.name,
        <String>{
          ...?group?.members,
          if (group == null) message.peer,
          me,
        }.toList(),
      );
      await _noteUpload(history, media);
    } on ChatMediaException catch (e) {
      // Deleted ("Delete for me") while it was uploading: it stays deleted.
      if (await _current(history, message) == null) {
        return ChatSendOutcome.failed;
      }
      await history.put(
        message.withStatus(
          ChatStatus.failed,
          problem: switch (e.problem) {
            ChatMediaProblem.notSetUp => 'mediaNotSetUp',
            ChatMediaProblem.full => 'mediaFull',
            _ => ChatSendProblem.failed.name,
          },
        ),
      );
      _bump();
      return ChatSendOutcome.failed;
    }
    return _deliver(history, message, content);
  }

  /// Files this account put on the server, so it can delete them after
  /// [ChatMediaUploads.keep].
  Future<void> _noteUpload(ChatHistory history, ChatMedia media) async {
    final ChatMediaUploads had = await history.uploads();
    await history.saveUploads(
      had.with_(media.name, _now.toUtc().millisecondsSinceEpoch),
    );
  }

  bool _sweeping = false;

  /// Deletes this account's files on the server that are older than
  /// [ChatMediaUploads.keep] (the relay keeps messages that long too).
  Future<void> sweepMedia() async {
    final ChatHistory? history = _history;
    if (history == null || _sweeping) return;
    _sweeping = true;
    try {
      final ChatMediaUploads had = await history.uploads();
      final int before = _now
          .toUtc()
          .subtract(ChatMediaUploads.keep)
          .millisecondsSinceEpoch;
      final List<String> old = <String>[
        for (final MapEntry<String, int> e in had.at.entries)
          if (e.value < before) e.key,
      ];
      if (old.isEmpty) return;
      for (int i = 0; i < old.length; i += 100) {
        final List<String> part = old.sublist(i, min(i + 100, old.length));
        await ref.read(chatMediaStoreProvider).delete(part);
      }
      final ChatMediaUploads now = await history.uploads();
      await history.saveUploads(now.without(old));
    } on Object {
      // Tried again next time.
    } finally {
      _sweeping = false;
    }
  }

  /// [m]'s picture or voice note, opened: from this phone's encrypted
  /// copy, or downloaded (and kept encrypted) the first time.
  Future<Uint8List> mediaOf(ChatMessage m) async {
    final ChatMedia? media = m.media;
    if (media == null) throw const ChatMediaException(ChatMediaProblem.gone);
    final AttachmentCache cache = await ref.read(chatMediaCacheProvider.future);
    final String id = chatMediaCacheId(media);
    Uint8List? sealed = await cache.read(id);
    if (sealed == null) {
      sealed = await ref.read(chatMediaStoreProvider).download(media.name);
      await cache.write(id, sealed);
    }
    try {
      return await media.open(sealed);
    } on AttachmentCorrupt catch (e) {
      await cache.remove(id);
      throw ChatMediaException(ChatMediaProblem.failed, e);
    }
  }

  /// Sends a message that failed again, under the same id.
  Future<ChatSendOutcome> resend(String peer, String id) async {
    final ChatHistory? history = _history;
    if (history == null || _messenger == null) {
      return ChatSendOutcome.notRunning;
    }
    final ChatMessage? had = await history.message(peer, id, mine: true);
    if (had == null || had.status.went || !had.known || had.gone) {
      return ChatSendOutcome.badText;
    }
    final ChatMessage message = had.withStatus(ChatStatus.sending);
    await history.put(message);
    _bump();
    final ChatContent content = ChatContent(
      id: had.id,
      sentAt: had.at,
      kind: had.kind,
      body: had.body,
      replyTo: had.replyTo,
    );
    final ChatMedia? media = had.media;
    if (had.isMedia && media != null) {
      return _queue(() => _deliverMedia(history, message, content, media));
    }
    return _queue(() => _deliver(history, message, content));
  }

  /// One send at a time: conversations with a phone are started in turn.
  Future<ChatSendOutcome> _queue(Future<ChatSendOutcome> Function() work) {
    final Future<ChatSendOutcome> run = _sends.then((_) => work());
    _sends = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  Future<ChatSendOutcome> _deliver(
    ChatHistory history,
    ChatMessage message,
    ChatContent content,
  ) async {
    final ChatMessenger? messenger = _messenger;
    final String? me = _relay.userId;
    if (messenger == null || me == null || !identical(history, _history)) {
      await history.put(
        message.withStatus(
          ChatStatus.failed,
          problem: ChatSendProblem.notOn.name,
        ),
      );
      _bump();
      return ChatSendOutcome.failed;
    }
    try {
      await _sendIn(messenger, message.peer, content);
    } on ChatSendException catch (e) {
      final ChatMessage? now = await _current(history, message);
      // Deleted ("Delete for me") while it was going: it stays deleted.
      if (now == null) return ChatSendOutcome.failed;
      // A receipt may have come in while this was sending: it got there.
      if (now.status.reach > ChatStatus.sent.reach) {
        return ChatSendOutcome.sent;
      }
      await history.put(
        message.withStatus(ChatStatus.failed, problem: e.problem.name),
      );
      _bump();
      return ChatSendOutcome.failed;
    }
    final ChatMessage? now = await _current(history, message);
    // Deleted while it was going: not brought back, nor copied to this
    // account's other phones.
    if (now == null) return ChatSendOutcome.sent;
    if (now.status.reach <= ChatStatus.sent.reach) {
      await history.put(message.withStatus(ChatStatus.sent));
    }
    _bump();
    await _copy(messenger, me, message.peer, content);
    return ChatSendOutcome.sent;
  }

  /// Sends [content] in [peer]'s conversation: to the person, or to each
  /// person in the group, sealed for each on its own. In a group, someone
  /// without private chat (any more) is passed over; any other problem
  /// is thrown once the rest got it, so sending again reaches the ones
  /// left (the others keep one copy).
  Future<void> _sendIn(
    ChatMessenger messenger,
    String peer,
    ChatContent content, {
    bool quiet = false,
  }) async {
    final String? groupId = ChatGroup.idOf(peer);
    if (groupId == null) {
      await messenger.send(peer, content.encode(), quiet: quiet);
      return;
    }
    final ChatGroup? group = await _history?.group(groupId);
    final String? me = _relay.userId;
    if (group == null || group.left || me == null) {
      throw const ChatSendException(ChatSendProblem.notOn);
    }
    await _sendToPeople(
      messenger,
      group.members,
      content.inGroup(groupId),
      quiet: quiet,
    );
  }

  Future<void> _sendToPeople(
    ChatMessenger messenger,
    Iterable<String> people,
    ChatContent content, {
    bool quiet = false,
  }) async {
    final String? me = _relay.userId;
    final Uint8List plain = content.encode();
    ChatSendException? first;
    for (final String user in people) {
      if (user == me) continue;
      try {
        await messenger.send(user, plain, quiet: quiet);
      } on ChatSendException catch (e) {
        if (e.problem == ChatSendProblem.noPrivateChat) continue;
        first ??= e;
      }
    }
    if (first != null) throw first;
  }

  /// A copy of [content] for this account's other phones. When it can't
  /// go, they still get it through the account's items.
  Future<void> _copy(
    ChatMessenger messenger,
    String me,
    String peer,
    ChatContent content,
  ) async {
    try {
      await messenger.send(
        me,
        content.inGroup(ChatGroup.idOf(peer)).copyFor(peer).encode(),
        quiet: true,
      );
    } on ChatSendException {
      // See above.
    }
  }

  /// Whether a receipt already moved [message] past "sent" here.
  /// [message] as it is kept now; null once it was deleted.
  Future<ChatMessage?> _current(ChatHistory history, ChatMessage message) =>
      history.message(message.peer, message.id, mine: true);

  /// The item that holds the name this account goes by in what it shares:
  /// the same one zt_sharing_ui uses, so it stays one name.
  static const String sharingNameId = 'zt.sharing-name';
  static const String sharingNameKind = 'zt.sharing_name';

  /// The name this account last put in an invite (or a shared space).
  Future<String> myName() async {
    final ChatHistory? history = _history;
    if (history == null) return '';
    final LocalItem? item = await history.store.get(sharingNameId);
    if (item == null || item.deleted) return '';
    final Object? name = item.json?['name'];
    return name is String ? name : '';
  }

  Future<void> saveMyName(String name) async {
    final ChatHistory? history = _history;
    final String clean = ChatInviteLink.cleanName(name) ?? '';
    if (history == null || clean == await myName()) return;
    await history.engine.save(sharingNameId, <String, Object?>{
      'kind': sharingNameKind,
      'name': clean,
    });
  }

  /// This account's invite: anyone who opens it can write to it. Null
  /// while private chat isn't running (the account's key may not be on
  /// the list yet, and the invite would lead nowhere).
  Future<ChatInviteLink?> myInvite({String? name}) async {
    final ZtIdentity? identity = ref.read(chatIdentityProvider);
    final String? me = _relay.userId;
    if (_history == null || identity == null || me == null) return null;
    return ChatInviteLink(
      userId: me,
      fingerprint: await identity.public.fingerprint(),
      name: name,
    );
  }

  /// Opens someone's invite: checks that the key the server has for them
  /// is the one in the invite, and keeps it as theirs (checked), with the
  /// name in the invite unless they have one here already. Nothing is
  /// sent. Throws [ChatInviteException].
  Future<ChatPeer> acceptInvite(ChatInviteLink link) async {
    final ChatHistory? history = _history;
    final ChatMessenger? messenger = _messenger;
    final String? me = _relay.userId;
    if (history == null || messenger == null || me == null) {
      throw const ChatInviteException(ChatInviteProblem.notRunning);
    }
    if (link.userId == me) {
      throw const ChatInviteException(ChatInviteProblem.own);
    }
    final ChatPeerKeys? keys;
    try {
      keys = await ref.read(chatDirectoryProvider).identityOf(link.userId);
    } on Object {
      throw const ChatInviteException(ChatInviteProblem.failed);
    }
    if (keys == null || keys.userId != link.userId) {
      throw const ChatInviteException(ChatInviteProblem.noPrivateChat);
    }
    if (!sameBytes(await keys.identity.fingerprint(), link.fingerprint)) {
      throw const ChatInviteException(ChatInviteProblem.keysDiffer);
    }
    if (!identical(history, _history)) {
      throw const ChatInviteException(ChatInviteProblem.notRunning);
    }
    final ChatPeer had =
        await history.peer(link.userId) ?? ChatPeer(userId: link.userId);
    final ChatPeer peer = had.copyWith(
      identity: keys.identity,
      name: had.name ?? link.name,
      verified: true,
    );
    await history.savePeer(peer);
    _bump();
    return peer;
  }

  /// Looks [e164] up among people who let others find them by number.
  /// Their chat, ready to write in (named [name], or the number, unless
  /// they have a name here already), or null when nobody was found.
  /// Their key is taken as the server gives it, as with any first
  /// message; an invite or comparing keys checks it. Throws
  /// [ChatFindException].
  Future<ChatPeer?> findByNumber(String e164, {String? name}) async {
    final ChatHistory? history = _history;
    if (history == null || _messenger == null) {
      throw const ChatFindException(ChatFindProblem.noPrivateChat);
    }
    final String? user = (await ref.read(chatFinderProvider).lookup(<String>[
      e164,
    ]))[e164];
    if (user == null || user == _relay.userId) return null;
    if (!identical(history, _history)) {
      throw const ChatFindException(ChatFindProblem.noPrivateChat);
    }
    final ChatPeer had = await history.peer(user) ?? ChatPeer(userId: user);
    final ChatPeer peer = had.name != null
        ? had
        : had.copyWith(name: ChatInviteLink.cleanName(name) ?? e164);
    await history.savePeer(peer);
    _bump();
    return peer;
  }

  /// The safety number with [peer], or null when they have no key (or
  /// private chat isn't running). Uses their key as the server has it
  /// now, so comparing also clears a changed key.
  Future<ChatKeyCheck?> keyCheck(String peer) async {
    final ChatHistory? history = _history;
    final ZtIdentity? identity = ref.read(chatIdentityProvider);
    final String? me = _relay.userId;
    if (history == null || identity == null || me == null) return null;
    final ChatPeer? known = await history.peer(peer);
    ZtPublicIdentity? theirs;
    try {
      final ChatPeerKeys? keys = await ref
          .read(chatDirectoryProvider)
          .identityOf(peer);
      if (keys != null && keys.userId == peer) theirs = keys.identity;
    } on Object {
      // Offline: the key first seen still compares.
    }
    theirs ??= known?.identity;
    if (theirs == null) return null;
    final List<int> theirKey = await theirs.fingerprint();
    final ZtPublicIdentity? seen = known?.identity;
    final bool checked =
        (known?.verified ?? false) &&
        seen != null &&
        sameBytes(await seen.fingerprint(), theirKey);
    return ChatKeyCheck(
      number: ChatSafetyNumber.of(
        me: me,
        myKey: await identity.public.fingerprint(),
        them: peer,
        theirKey: theirKey,
      ),
      theirs: theirs,
      checked: checked,
    );
  }

  /// The user compared keys with [peer] and they matched: [theirs] is
  /// kept as their key, checked.
  Future<void> keysMatched(String peer, ZtPublicIdentity theirs) async {
    final ChatHistory? history = _history;
    if (history == null) return;
    await VaultChatTrust(history).accept(peer, theirs);
    // The messenger may still hold their old key: it fetches anew.
    _messenger?.forget(peer);
    _bump();
  }

  /// How many ZT Contacts numbers may be looked up a day (the server
  /// allows 200 lookups; the rest stay for typing a number).
  static const int contactLookupsADay = 150;

  /// A number is looked up again after this long.
  static const Duration contactRecheck = Duration(days: 7);

  Future<ChatContactsFound>? _matching;

  /// The numbers of [contacts] (E.164) that belong to someone on private
  /// chat, and whose: looked up, hashed, in batches, within the day's
  /// share of lookups, only while "Find my ZT Contacts" is on. Numbers
  /// looked up in the last week aren't looked up again.
  Future<ChatContactsFound> matchContacts(Iterable<Contact> contacts) {
    final Future<ChatContactsFound>? running = _matching;
    if (running != null) return running;
    final Future<ChatContactsFound> run = _matchContacts(
      contacts,
    ).whenComplete(() => _matching = null);
    _matching = run;
    return run;
  }

  Future<ChatContactsFound> _matchContacts(Iterable<Contact> contacts) async {
    final ChatHistory? history = _history;
    final String? me = _relay.userId;
    if (history == null || me == null) return const ChatContactsFound();
    if (!(await history.settings()).findContacts) {
      return const ChatContactsFound();
    }
    final Set<String> numbers = <String>{
      for (final Contact c in contacts)
        for (final String p in c.phones) ?chatE164(p),
    };
    final ChatContactMatches had = await history.matches();
    final DateTime now = _now.toUtc();
    final String today = now.toIso8601String().substring(0, 10);
    int used = had.day == today ? had.used : 0;
    final Map<String, String> found = Map<String, String>.of(had.found);
    final Map<String, int> checked = Map<String, int>.of(had.checked);
    final int stale = now.subtract(contactRecheck).millisecondsSinceEpoch;
    final List<String> due = <String>[
      for (final String n in numbers)
        if ((checked[n] ?? 0) < stale) n,
    ]..sort();
    final int room = max(0, contactLookupsADay - used);
    final List<String> ask = due.take(room).toList();
    bool changed = false;
    for (int i = 0; i < ask.length; i += 50) {
      final List<String> part = ask.sublist(i, min(i + 50, ask.length));
      final Map<String, String> got;
      try {
        got = await ref.read(chatFinderProvider).lookup(part);
      } on ChatFindException {
        break;
      }
      used += part.length;
      changed = true;
      for (final String n in part) {
        checked[n] = now.millisecondsSinceEpoch;
        final String? user = got[n];
        if (user == null || user == me) {
          found.remove(n);
        } else {
          found[n] = user;
        }
      }
    }
    if (changed && identical(history, _history)) {
      await history.saveMatches(
        ChatContactMatches(
          found: found,
          checked: checked,
          day: today,
          used: used,
        ),
      );
    }
    final int stillStale = now.subtract(contactRecheck).millisecondsSinceEpoch;
    return ChatContactsFound(
      found: <String, String>{
        for (final String n in numbers)
          if (found[n] != null) n: found[n]!,
      },
      left: <String>[
        for (final String n in numbers)
          if ((checked[n] ?? 0) < stillStale) n,
      ].length,
    );
  }

  /// Who [e164] belongs to, as an earlier ZT Contacts lookup found it
  /// (no lookup now). Null when it wasn't found, or not looked up.
  Future<String?> knownNumber(String e164) async {
    final ChatHistory? history = _history;
    if (history == null) return null;
    return (await history.matches()).found[e164];
  }

  /// Starts a chat with [user], found through ZT Contacts: called [name]
  /// unless they have a name here already.
  Future<ChatPeer?> meet(String user, {String? name}) async {
    final ChatHistory? history = _history;
    if (history == null || user == _relay.userId) return null;
    final ChatPeer had = await history.peer(user) ?? ChatPeer(userId: user);
    final ChatPeer peer = had.name != null
        ? had
        : had.copyWith(name: ChatInviteLink.cleanName(name));
    await history.savePeer(peer);
    _bump();
    return peer;
  }

  /// What [peer] is called here; null clears it.
  Future<void> rename(String peer, String? name) async {
    final ChatHistory? history = _history;
    if (history == null) return;
    final ChatPeer had = await history.peer(peer) ?? ChatPeer(userId: peer);
    await history.savePeer(
      ChatPeer(
        userId: had.userId,
        identity: had.identity,
        name: ChatInviteLink.cleanName(name),
        read: had.read,
        verified: had.verified,
      ),
    );
    _bump();
  }

  /// The conversation with [peer] was looked at, up to its newest message.
  Future<void> markRead(String peer) async {
    final ChatHistory? history = _history;
    if (history == null) return;
    final List<ChatMessage> all = await history.messages(peer);
    final List<ChatMessage> theirs = <ChatMessage>[
      for (final ChatMessage m in all)
        if (!m.mine) m,
    ];
    if (theirs.isEmpty) return;
    final DateTime? before = (await history.peer(peer))?.read;
    await history.markRead(peer, theirs.last.order);
    _bump();
    // A group has no read receipts: who read what is nobody's business.
    if (ChatGroup.isGroup(peer)) return;
    if (!(await history.settings()).readReceipts) return;
    final List<String> fresh = <String>[
      for (final ChatMessage m in theirs)
        if (m.known && !m.gone && (before == null || m.order.isAfter(before)))
          m.id,
    ];
    if (fresh.isNotEmpty) await _receipt(peer, fresh, read: true);
  }
}
