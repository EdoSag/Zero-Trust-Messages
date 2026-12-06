import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'chat_directory.dart';
import 'chat_platform.dart';
import 'chat_relay.dart';

/// Why a message couldn't be sent.
enum ChatSendProblem {
  /// Private chat is off on this phone, or it isn't on the list.
  notOn,

  /// The other person has no private chat (any more).
  noPrivateChat,

  /// The other person's account key is not the one seen before: what to
  /// do is for the user to decide (compare keys) before anything is sent.
  identityChanged,

  /// The relay's hourly limit, or too many messages wait for that person.
  tooMany,

  /// No connection, or the other side's phones kept changing.
  failed,
}

class ChatSendException implements Exception {
  const ChatSendException(this.problem, [this.cause]);

  final ChatSendProblem problem;
  final Object? cause;

  @override
  String toString() =>
      'ChatSendException(${problem.name}${cause == null ? '' : ', $cause'})';
}

/// A message that arrived and was opened.
@immutable
class ChatReceived {
  const ChatReceived({
    required this.fromUser,
    required this.fromDevice,
    required this.at,
    required this.plain,
    this.identityChanged = false,
  });

  final String fromUser;
  final int fromDevice;

  /// When the relay took it.
  final DateTime at;
  final Uint8List plain;

  /// The sender's account key is not the one seen before. The message is
  /// theirs (their account signed the phone it came from), but the user
  /// should be told, and compare keys.
  final bool identityChanged;
}

/// The account keys of the people one has written with, as first seen.
/// A change means another key now speaks for that account.
abstract class ChatTrust {
  Future<ZtPublicIdentity?> seen(String user);
  Future<void> remember(String user, ZtPublicIdentity identity);
}

/// [ChatTrust] for as long as the app runs.
class MemoryChatTrust implements ChatTrust {
  final Map<String, ZtPublicIdentity> _seen = <String, ZtPublicIdentity>{};

  @override
  Future<ZtPublicIdentity?> seen(String user) async => _seen[user];

  @override
  Future<void> remember(String user, ZtPublicIdentity identity) async {
    _seen[user] = identity;
  }
}

/// Signal's padding: a sealed message shows its length to the relay, so
/// the text is padded to a multiple of 160 bytes first (0x80, then zeros).
abstract final class ChatPadding {
  static const int block = 160;

  static Uint8List pad(Uint8List plain) {
    final int size = ((plain.length + 1 + block - 1) ~/ block) * block;
    return Uint8List(size)
      ..setRange(0, plain.length, plain)
      ..[plain.length] = 0x80;
  }

  /// Null when it isn't padded that way.
  static Uint8List? unpad(Uint8List padded) {
    int end = padded.length - 1;
    while (end >= 0 && padded[end] == 0) {
      end--;
    }
    if (end < 0 || padded[end] != 0x80) return null;
    return Uint8List.sublistView(padded, 0, end);
  }
}

/// Sends and opens private messages: Signal's library on this phone
/// ([ChatPlatform]), the list of keys ([ChatDirectory]) and the relay
/// ([ChatRelay]) put together.
///
/// A message goes to every phone of the other person, each sealed on its
/// own; the relay takes all of them or none. When this phone's picture of
/// those phones is out of date, it is brought up to date and the message
/// goes again: nobody's phone is skipped without the sender knowing.
///
/// Only phones the person's account signed are written to or believed
/// ([ChatPeerKeys.checked]).
class ChatMessenger {
  ChatMessenger({
    required ChatPlatform platform,
    required ChatDirectory directory,
    required ChatRelay relay,
    required ChatTrust trust,
    DateTime Function()? now,
    this.onBroken,
  }) : _platform = platform,
       _directory = directory,
       _relay = relay,
       _trust = trust,
       _now = now ?? DateTime.now;

  final ChatPlatform _platform;
  final ChatDirectory _directory;
  final ChatRelay _relay;
  final ChatTrust _trust;
  final DateTime Function() _now;

  /// Told when a message from a signed phone of [user] can never be
  /// opened because the two phones' conversation broke (this phone was
  /// set up again, or theirs lost its place): [startOver] mends it.
  final Future<void> Function(String user, int device)? onBroken;

  /// Forgets the conversation with one phone of [user]: the next message
  /// to it starts a new one.
  Future<void> startOver(String user, int device) =>
      _guard(() => _platform.dropSession(user, device));

  /// Someone's phones are looked up again after this long.
  static const Duration fresh = Duration(hours: 1);

  /// How often a send is tried again after the picture was fixed.
  static const int attempts = 4;

  final Map<String, ({ChatPeerKeys keys, DateTime at})> _peers =
      <String, ({ChatPeerKeys keys, DateTime at})>{};

  /// Someone's phones, checked. Null when they have no private chat.
  Future<ChatPeerKeys?> _peer(String user, {bool again = false}) async {
    final ({ChatPeerKeys keys, DateTime at})? known = _peers[user];
    if (!again && known != null && _now().difference(known.at) < fresh) {
      return known.keys;
    }
    final ChatPeerKeys? found = await _directory.identityOf(user);
    if (found == null) {
      _peers.remove(user);
      return null;
    }
    final ChatPeerKeys keys = await found.checked();
    _peers[user] = (keys: keys, at: _now());
    return keys;
  }

  /// Drops what this knows about [user]'s phones: the next send fetches
  /// them again (their key was just checked anew, say).
  void forget(String user) => _peers.remove(user);

  static bool _same(ZtPublicIdentity a, ZtPublicIdentity b) =>
      jsonEncode(a.toJson()) == jsonEncode(b.toJson());

  /// Whether [identity] is the one seen before for [user] (remembered
  /// when it is the first).
  Future<bool> _known(String user, ZtPublicIdentity identity) async {
    final ZtPublicIdentity? seen = await _trust.seen(user);
    if (seen == null) {
      await _trust.remember(user, identity);
      return true;
    }
    return _same(seen, identity);
  }

  /// Sends [plain] to every phone of [to]. Writing to oneself reaches
  /// one's own other phones (and is fine when there are none). A [quiet]
  /// one doesn't wake their closed app (see [ChatOutgoing.quiet]).
  Future<ChatSendResult> send(
    String to,
    Uint8List plain, {
    bool quiet = false,
  }) async {
    final String? me = _relay.userId;
    final ChatDevice? mine = await _guard(_platform.device);
    if (me == null || mine == null || mine.account != me) {
      throw const ChatSendException(ChatSendProblem.notOn);
    }
    final Uint8List padded = ChatPadding.pad(plain);
    bool again = false;
    for (int attempt = 0; attempt < attempts; attempt++) {
      final ChatPeerKeys? peer = await _guard(() => _peer(to, again: again));
      again = true;
      if (peer == null) {
        if (to == me) throw const ChatSendException(ChatSendProblem.notOn);
        throw const ChatSendException(ChatSendProblem.noPrivateChat);
      }
      if (!await _known(to, peer.identity)) {
        throw const ChatSendException(ChatSendProblem.identityChanged);
      }
      final List<ChatPeerDevice> devices = <ChatPeerDevice>[
        for (final ChatPeerDevice d in peer.devices)
          if (!(to == me && d.deviceId == mine.deviceId)) d,
      ];
      if (devices.isEmpty) {
        if (to != me) {
          throw const ChatSendException(ChatSendProblem.noPrivateChat);
        }
        // No other phone of one's own: nothing to copy to.
        return const ChatSendResult(ok: true);
      }

      // A conversation with each phone; the new ones start from the list.
      final List<ChatPeerDevice> start = <ChatPeerDevice>[
        for (final ChatPeerDevice d in devices)
          if (!await _guard(() => _platform.hasSession(to, d.deviceId))) d,
      ];
      if (start.isNotEmpty && !await _start(to, start)) continue;

      final List<ChatOutgoing> sealed = <ChatOutgoing>[];
      bool changed = false;
      for (final ChatPeerDevice d in devices) {
        try {
          sealed.add(
            ChatOutgoing(
              deviceId: d.deviceId,
              registrationId: d.registrationId,
              quiet: quiet,
              body: await _platform.encrypt(
                to,
                d.deviceId,
                identityKey: d.identityKey,
                plain: padded,
              ),
            ),
          );
        } on ChatSessionException catch (e) {
          if (e.problem == ChatSessionProblem.untrusted ||
              e.problem == ChatSessionProblem.noSession) {
            // The phone was set up again since: start over with it.
            await _guard(() => _platform.dropSession(to, d.deviceId));
            changed = true;
          } else if (e.problem == ChatSessionProblem.noKeys) {
            throw ChatSendException(ChatSendProblem.notOn, e);
          } else {
            throw ChatSendException(ChatSendProblem.failed, e);
          }
        }
      }
      if (changed) continue;

      final ChatSendResult result;
      try {
        result = await _relay.send(
          to: to,
          fromDevice: mine.deviceId,
          messages: sealed,
        );
      } on ChatRelayException catch (e) {
        throw ChatSendException(switch (e.problem) {
          ChatRelayProblem.noDevice ||
          ChatRelayProblem.notSetUp => ChatSendProblem.notOn,
          ChatRelayProblem.tooManySends ||
          ChatRelayProblem.queueFull => ChatSendProblem.tooMany,
          _ => ChatSendProblem.failed,
        }, e);
      }
      if (result.ok) return result;
      if (result.gone) {
        throw const ChatSendException(ChatSendProblem.noPrivateChat);
      }
      // Phones that are gone or were set up again: their conversations
      // are of no use. Phones left out are found when looking again.
      for (final int id in <int>[...result.extra, ...result.stale]) {
        await _guard(() => _platform.dropSession(to, id));
      }
    }
    throw const ChatSendException(
      ChatSendProblem.failed,
      'phones kept changing',
    );
  }

  /// Starts conversations with [devices] of [to] from keys the list hands
  /// out (using up a one-time key of each). False when the list's
  /// phones are not the ones expected: look again.
  Future<bool> _start(String to, List<ChatPeerDevice> devices) async {
    final ChatPeerKeys? fetched;
    try {
      fetched = await _directory.fetchKeys(to);
    } on ChatDirectoryException catch (e) {
      throw ChatSendException(
        e.problem == ChatDirectoryProblem.tooManyFetches
            ? ChatSendProblem.tooMany
            : ChatSendProblem.failed,
        e,
      );
    }
    if (fetched == null) {
      throw const ChatSendException(ChatSendProblem.noPrivateChat);
    }
    final ChatPeerKeys keys = await fetched.checked();
    final ({ChatPeerKeys keys, DateTime at})? known = _peers[to];
    if (known != null && !_same(known.keys.identity, keys.identity)) {
      return false;
    }
    bool allThere = true;
    for (final ChatPeerDevice want in devices) {
      ChatPeerDevice? got;
      for (final ChatPeerDevice d in keys.devices) {
        if (d.deviceId == want.deviceId) got = d;
      }
      final ChatSignedKey? signed = got?.signedPreKey;
      final ChatSignedKey? kyber = got?.kyberPreKey;
      if (got == null ||
          got.identityKey != want.identityKey ||
          got.registrationId != want.registrationId ||
          signed == null ||
          kyber == null) {
        allThere = false;
        continue;
      }
      try {
        await _platform.startSession(
          to,
          got.deviceId,
          identityKey: got.identityKey,
          bundle: ChatBundle(
            registrationId: got.registrationId,
            signedPreKey: signed,
            kyberPreKey: kyber,
            preKey: got.preKey,
          ),
        );
      } on ChatSessionException catch (e) {
        if (e.problem == ChatSessionProblem.noKeys) {
          throw ChatSendException(ChatSendProblem.notOn, e);
        }
        // Keys that don't hold (the phone's own signature on them): the
        // phone is left out, and the relay will say so.
        allThere = false;
      }
    }
    return allThere;
  }

  /// Opens a message that arrived ([ChatInbox] hands them over). Null
  /// when it can never be opened: not from a phone the sender's account
  /// signed, opened before, or built on keys that are gone; the relay
  /// can then forget it. Throws when it can't be opened now (the phone's
  /// library or its store failed, no connection to look the sender up):
  /// it stays on the relay and comes again.
  ///
  /// The opened text is kept on the phone until [stored] is called for
  /// the message, so a message whose storing failed opens again.
  Future<ChatReceived?> open(ChatIncoming message) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      final ChatPeerKeys? peer = await _peer(
        message.fromUser,
        again: attempt > 0,
      );
      if (peer == null) return null;
      ChatPeerDevice? device;
      for (final ChatPeerDevice d in peer.devices) {
        if (d.deviceId == message.fromDevice) device = d;
      }
      if (device == null) {
        // A phone this one hasn't heard of yet: look again, once.
        continue;
      }
      try {
        final Uint8List padded = await _platform.decrypt(
          message.fromUser,
          message.fromDevice,
          identityKey: device.identityKey,
          body: message.body,
          messageId: message.id,
        );
        final Uint8List? plain = ChatPadding.unpad(padded);
        if (plain == null) return null;
        return ChatReceived(
          fromUser: message.fromUser,
          fromDevice: message.fromDevice,
          at: message.at,
          plain: plain,
          identityChanged: !await _known(message.fromUser, peer.identity),
        );
      } on ChatSessionException catch (e) {
        switch (e.problem) {
          case ChatSessionProblem.untrusted:
            // Perhaps the phone was set up again: look again, once.
            continue;
          case ChatSessionProblem.duplicate:
            return null;
          case ChatSessionProblem.unknownKey:
          case ChatSessionProblem.invalid:
          case ChatSessionProblem.noSession:
            try {
              await onBroken?.call(message.fromUser, message.fromDevice);
            } on Object {
              // The message is lost either way; the next one tries again.
            }
            return null;
          case ChatSessionProblem.noKeys:
          case ChatSessionProblem.failed:
            rethrow;
        }
      }
    }
    return null;
  }

  /// The app stored these messages (and the relay deleted them): the
  /// texts kept for them on the phone go. [ChatInbox.onTaken] calls it.
  Future<void> stored(List<int> messageIds) =>
      _platform.forgetOpened(messageIds);

  /// Runs a call to the list or the phone, turning failures into
  /// [ChatSendException].
  static Future<T> _guard<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on ChatSendException {
      rethrow;
    } on ChatSessionException catch (e) {
      throw ChatSendException(
        e.problem == ChatSessionProblem.noKeys
            ? ChatSendProblem.notOn
            : ChatSendProblem.failed,
        e,
      );
    } on Object catch (e) {
      throw ChatSendException(ChatSendProblem.failed, e);
    }
  }
}
