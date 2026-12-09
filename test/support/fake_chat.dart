import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/chat/chat_media.dart';
import 'package:zerotrust_messages/chat/chat_directory.dart';
import 'package:zerotrust_messages/chat/chat_platform.dart';
import 'package:zerotrust_messages/chat/chat_relay.dart';

/// A phone's chat keys without Signal's library: the same calls and the
/// same shapes, with made-up keys. (The real keys are tested where the
/// library runs: android/app/src/test.)
class FakeChatPlatform implements ChatPlatform {
  FakeChatPlatform({
    this.name = 'p',
    this.firstDeviceId = 7,
    this.registrationBase = 1233,
    DateTime? now,
  }) : now = now ?? DateTime(2026, 11, 29, 12);

  /// Tells this phone's keys from another's.
  final String name;
  final int firstDeviceId;

  /// Registration numbers count up from here, one per setup (Signal's
  /// library picks them at random, so two phones rarely share one).
  final int registrationBase;
  DateTime now;

  @override
  bool isSupported = true;

  /// Signal's library fails to load.
  bool broken = false;

  ChatDevice? _device;
  int _nextSigned = 0;
  int _nextKyber = 0;
  int _nextEc = 0;
  int _identities = 0;
  int _deviceIds = 0;

  /// One-time keys made, by id, and whether the server has them.
  final Map<int, bool> ec = <int, bool>{};
  final Map<int, bool> kyber = <int, bool>{};
  int resets = 0;

  static String key(String seed, int length) => seed.padRight(length, 'A');

  ChatSignedKey _signed(int id) => ChatSignedKey(
    id: id,
    key: key('${name}spk$id', 44),
    sig: key('${name}spksig$id', 86),
    at: now,
  );

  ChatSignedKey _last(int id) => ChatSignedKey(
    id: id,
    key: key('${name}pq$id', 2092),
    sig: key('${name}pqsig$id', 86),
    at: now,
  );

  void _check() {
    if (broken) throw StateError('no library');
  }

  @override
  Future<ChatDevice?> device() async {
    _check();
    return _device;
  }

  @override
  Future<ChatDevice> create(String account) async {
    _check();
    final ChatDevice? have = _device;
    if (have != null && have.account == account) return have;
    ec.clear();
    kyber.clear();
    _nextEc = 0;
    _nextSigned = 1;
    _nextKyber = 1;
    _deviceIds = 0;
    return _device = ChatDevice(
      account: account,
      deviceId: firstDeviceId,
      // A phone set up again gets another number, as with Signal's library.
      registrationId: registrationBase + ++_identities,
      identityKey: key('${name}id$_identities', 44),
      signedPreKey: _signed(1),
      kyberPreKey: _last(1),
    );
  }

  ChatDevice _with({
    int? deviceId,
    ChatSignedKey? signed,
    ChatSignedKey? last,
  }) {
    final ChatDevice d = _device!;
    return _device = ChatDevice(
      account: d.account,
      deviceId: deviceId ?? d.deviceId,
      registrationId: d.registrationId,
      identityKey: d.identityKey,
      signedPreKey: signed ?? d.signedPreKey,
      kyberPreKey: last ?? d.kyberPreKey,
    );
  }

  @override
  Future<ChatDevice> newDeviceId() async {
    _check();
    return _with(deviceId: firstDeviceId + 10 * ++_deviceIds);
  }

  @override
  Future<ChatDevice> rotate() async {
    _check();
    return _with(signed: _signed(++_nextSigned), last: _last(++_nextKyber));
  }

  @override
  Future<({List<ChatOneTimeKey> ec, List<ChatOneTimeKey> kyber})> newPreKeys({
    required int ec,
    required int kyber,
  }) async {
    _check();
    // Ones the server never confirmed are kept, like on the phone.
    final List<ChatOneTimeKey> a = <ChatOneTimeKey>[
      for (int i = 0; i < ec; i++)
        ChatOneTimeKey(id: ++_nextEc, key: key('${name}ec$_nextEc', 44)),
    ];
    final List<ChatOneTimeKey> b = <ChatOneTimeKey>[
      for (int i = 0; i < kyber; i++)
        ChatOneTimeKey(
          id: ++_nextKyber,
          key: key('${name}pq$_nextKyber', 2092),
          sig: key('${name}pqsig$_nextKyber', 86),
        ),
    ];
    for (final ChatOneTimeKey k in a) {
      this.ec[k.id] = false;
    }
    for (final ChatOneTimeKey k in b) {
      this.kyber[k.id] = false;
    }
    return (ec: a, kyber: b);
  }

  @override
  Future<void> markUploaded({
    required List<int> ec,
    required List<int> kyber,
  }) async {
    for (final int id in ec) {
      if (this.ec.containsKey(id)) this.ec[id] = true;
    }
    for (final int id in kyber) {
      if (this.kyber.containsKey(id)) this.kyber[id] = true;
    }
  }

  @override
  Future<void> reset() async {
    _check();
    resets++;
    _device = null;
    ec.clear();
    kyber.clear();
    sessions.clear();
    _opened.clear();
    keptOpened.clear();
  }

  // Conversations, without Signal's library: a "sealed" message is a
  // readable note of who sealed it for whom, with which key. The rules
  // are the library's: no conversation, no sealing; a following message
  // needs a conversation; a message from another key than the checked
  // one is refused; none is opened twice.

  /// Running conversations: "user.device" to the other phone's identity key.
  final Map<String, String> sessions = <String, String>{};
  final Set<String> _opened = <String>{};
  int _sealed = 0;

  /// Bundles conversations were started from, in order.
  final List<ChatBundle> started = <ChatBundle>[];

  ChatDevice _own() {
    final ChatDevice? d = _device;
    if (d == null) throw const ChatSessionException(ChatSessionProblem.noKeys);
    return d;
  }

  @override
  Future<bool> hasSession(String user, int device) async {
    _check();
    return sessions.containsKey('$user.$device');
  }

  @override
  Future<List<int>> sessionDevices(String user) async => <int>[
    for (final String k in sessions.keys)
      if (k.startsWith('$user.')) int.parse(k.substring(user.length + 1)),
  ];

  @override
  Future<void> startSession(
    String user,
    int device, {
    required String identityKey,
    required ChatBundle bundle,
  }) async {
    _check();
    _own();
    // The phone's own keys are made from its name (FakeChatPlatform.key):
    // a bundle that isn't that phone's doesn't hold.
    final String name = identityKey.replaceAll(RegExp(r'id\d*A*$'), '');
    if (!bundle.signedPreKey.key.startsWith('${name}spk')) {
      throw const ChatSessionException(ChatSessionProblem.invalid);
    }
    started.add(bundle);
    sessions['$user.$device'] = identityKey;
  }

  @override
  Future<String> encrypt(
    String user,
    int device, {
    required String identityKey,
    required Uint8List plain,
  }) async {
    _check();
    final ChatDevice me = _own();
    final String? known = sessions['$user.$device'];
    if (known == null) {
      throw const ChatSessionException(ChatSessionProblem.noSession);
    }
    if (known != identityKey) {
      throw const ChatSessionException(ChatSessionProblem.untrusted);
    }
    final String note = jsonEncode(<String, Object?>{
      'first': !_answered.contains('$user.$device'),
      'from': me.account,
      'fromDevice': me.deviceId,
      'key': me.identityKey,
      'to': user,
      'toDevice': device,
      'n': ++_sealed,
      'plain': base64Url.encode(plain),
    });
    return base64Url.encode(utf8.encode(note)).replaceAll('=', '');
  }

  /// Conversations the other phone has answered in (its messages came).
  final Set<String> _answered = <String>{};

  @override
  Future<Uint8List> decrypt(
    String user,
    int device, {
    required String identityKey,
    required String body,
    int? messageId,
  }) async {
    _check();
    final ChatDevice me = _own();
    final ({String from, Uint8List plain})? kept = keptOpened[messageId];
    if (kept != null) {
      if (kept.from != '$user.$device') {
        throw const ChatSessionException(ChatSessionProblem.invalid);
      }
      return kept.plain;
    }
    final Map<String, Object?> note;
    try {
      note =
          jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(body))))
              as Map<String, Object?>;
    } on Object {
      throw const ChatSessionException(ChatSessionProblem.invalid);
    }
    if (note['to'] != me.account || note['toDevice'] != me.deviceId) {
      throw const ChatSessionException(ChatSessionProblem.unknownKey);
    }
    if (note['key'] != identityKey) {
      throw const ChatSessionException(ChatSessionProblem.untrusted);
    }
    // Each phone counts its own messages; a phone set up again starts
    // counting over, under its new key.
    final String id = '$user.$device.${note['key']}.${note['n']}';
    if (_opened.contains(id)) {
      throw const ChatSessionException(ChatSessionProblem.duplicate);
    }
    final String session = '$user.$device';
    if (!sessions.containsKey(session) && note['first'] != true) {
      throw const ChatSessionException(ChatSessionProblem.noSession);
    }
    sessions[session] = identityKey;
    _answered.add(session);
    _opened.add(id);
    final Uint8List plain = base64Url.decode(note['plain']! as String);
    if (messageId != null) {
      keptOpened[messageId] = (from: session, plain: plain);
    }
    return plain;
  }

  /// Opened messages the app hasn't confirmed storing, by relay number.
  final Map<int?, ({String from, Uint8List plain})> keptOpened =
      <int?, ({String from, Uint8List plain})>{};

  @override
  Future<void> forgetOpened(List<int> messageIds) async {
    _check();
    messageIds.forEach(keptOpened.remove);
  }

  @override
  Future<void> dropSession(String user, int device) async {
    sessions.remove('$user.$device');
    _answered.remove('$user.$device');
  }
}

/// One phone's row on the fake server.
class FakeChatRow {
  FakeChatRow(this.device, this.identitySig);

  ChatDevice device;
  final String identitySig;
  int checkIns = 0;
  final List<ChatOneTimeKey> ec = <ChatOneTimeKey>[];
  final List<ChatOneTimeKey> kyber = <ChatOneTimeKey>[];
}

/// The server's list of chat keys, shared by every [FakeChatDirectory]
/// (one per signed-in phone). It follows the rules of the real one
/// (supabase/migrations/): a phone needs its account, a device number is
/// one phone's, five phones an account, a one-time key is handed out once.
class FakeChatServer {
  final Map<String, ZtPublicIdentity> accounts = <String, ZtPublicIdentity>{};

  /// Who can be found by which number (chat-find's table, unhashed here).
  final Map<String, String> numbers = <String, String>{};
  final Map<String, Map<int, FakeChatRow>> devices =
      <String, Map<int, FakeChatRow>>{};

  /// What every call fails with, when set.
  ChatDirectoryProblem? failing;

  /// The next upload of one-time keys is stored, but its answer never
  /// reaches the phone (the connection drops on the way back).
  bool loseNextUploadAnswer = false;
  int calls = 0;

  /// The relay: sealed messages waiting, and who listens for the bell.
  final List<FakeQueued> queue = <FakeQueued>[];

  /// Everything ever put on the relay, taken or not.
  final List<FakeQueued> everQueued = <FakeQueued>[];
  final Map<String, List<void Function()>> listeners =
      <String, List<void Function()>>{};
  int _nextMessage = 0;

  /// What the relay's calls fail with, when set (the key list goes on).
  ChatRelayProblem? relayFailing;

  /// What sending fails with, when set (fetching goes on).
  ChatRelayProblem? sendFailing;

  /// When set, sending waits for it (a slow connection).
  Completer<void>? sendGate;

  /// The media bucket: file name to its encrypted bytes, and who may
  /// read each.
  final Map<String, Uint8List> media = <String, Uint8List>{};
  final Map<String, Set<String>> mediaReaders = <String, Set<String>>{};

  /// What the media calls fail with, when set.
  ChatMediaProblem? mediaFailing;

  /// While set and not completed, an upload waits.
  Completer<void>? mediaHold;

  /// The next "taken" is lost on the way: the messages stay.
  bool loseNextTaken = false;
  DateTime now = DateTime.utc(2026, 11, 29, 12);

  void use() {
    calls++;
    final ChatDirectoryProblem? problem = failing;
    if (problem != null) throw ChatDirectoryException(problem);
  }
}

class FakeChatDirectory implements ChatDirectory {
  FakeChatDirectory(this.server, this.userId);

  final FakeChatServer server;

  @override
  String? userId;

  Map<int, FakeChatRow> get _mine =>
      server.devices.putIfAbsent(userId!, () => <int, FakeChatRow>{});

  @override
  Future<void> publishAccount(ZtPublicIdentity identity) async {
    server.use();
    if (server.accounts[userId!] != identity) server.devices.remove(userId!);
    server.accounts[userId!] = identity;
  }

  @override
  Future<ChatPublishedDevice?> device(int deviceId) async {
    server.use();
    final ChatDevice? d = _mine[deviceId]?.device;
    if (d == null) return null;
    return ChatPublishedDevice(
      identityKey: d.identityKey,
      signedPreKeyId: d.signedPreKey.id,
      kyberPreKeyId: d.kyberPreKey.id,
    );
  }

  @override
  Future<void> addDevice(ChatDevice device, String identitySig) async {
    server.use();
    if (!server.accounts.containsKey(userId)) {
      throw const ChatDirectoryException(ChatDirectoryProblem.failed);
    }
    if (_mine.length >= 5) {
      throw const ChatDirectoryException(ChatDirectoryProblem.tooManyDevices);
    }
    if (_mine.containsKey(device.deviceId)) {
      throw const ChatDirectoryException(ChatDirectoryProblem.deviceIdTaken);
    }
    _mine[device.deviceId] = FakeChatRow(device, identitySig);
  }

  @override
  Future<void> updateKeys(ChatDevice device) async {
    server.use();
    _mine[device.deviceId]!.device = device;
  }

  @override
  Future<void> checkIn(int deviceId) async {
    server.use();
    _mine[deviceId]!.checkIns++;
  }

  @override
  Future<({List<int> ec, List<int> kyber})> keyIds(int deviceId) async {
    server.use();
    final FakeChatRow row = _mine[deviceId]!;
    return (
      ec: <int>[for (final ChatOneTimeKey k in row.ec) k.id],
      kyber: <int>[for (final ChatOneTimeKey k in row.kyber) k.id],
    );
  }

  @override
  Future<void> addPreKeys(
    int deviceId, {
    required List<ChatOneTimeKey> ec,
    required List<ChatOneTimeKey> kyber,
  }) async {
    server.use();
    final FakeChatRow row = _mine[deviceId]!;
    row.ec.addAll(ec);
    row.kyber.addAll(kyber);
    if (server.loseNextUploadAnswer) {
      server.loseNextUploadAnswer = false;
      throw const ChatDirectoryException(ChatDirectoryProblem.failed);
    }
  }

  @override
  Future<void> removeDevice(int deviceId) async {
    server.use();
    _mine.remove(deviceId);
    if (_mine.isEmpty) {
      server.accounts.remove(userId);
      // The number listing goes with the account row (on delete cascade).
      server.numbers.removeWhere((_, String u) => u == userId);
      server.devices.remove(userId);
    }
  }

  ChatPeerKeys? _peer(String user, {required bool take}) {
    server.use();
    final ZtPublicIdentity? identity = server.accounts[user];
    if (identity == null) return null;
    final List<FakeChatRow> rows =
        (server.devices[user] ?? <int, FakeChatRow>{}).values.toList()..sort(
          (FakeChatRow a, FakeChatRow b) =>
              a.device.deviceId.compareTo(b.device.deviceId),
        );
    return ChatPeerKeys(
      userId: user,
      identity: identity,
      devices: <ChatPeerDevice>[
        for (final FakeChatRow r in rows)
          ChatPeerDevice(
            deviceId: r.device.deviceId,
            registrationId: r.device.registrationId,
            identityKey: r.device.identityKey,
            identitySig: r.identitySig,
            signedPreKey: take ? r.device.signedPreKey : null,
            kyberPreKey: !take
                ? null
                : r.kyber.isEmpty
                ? r.device.kyberPreKey
                : ChatSignedKey(
                    id: r.kyber.first.id,
                    key: r.kyber.first.key,
                    sig: r.kyber.removeAt(0).sig!,
                  ),
            preKey: take && r.ec.isNotEmpty ? r.ec.removeAt(0) : null,
          ),
      ],
    );
  }

  @override
  Future<ChatPeerKeys?> identityOf(String userId) async =>
      _peer(userId, take: false);

  @override
  Future<ChatPeerKeys?> fetchKeys(String userId) async =>
      _peer(userId, take: true);
}

/// One sealed message waiting on the fake relay.
class FakeQueued {
  FakeQueued(this.toUser, this.toDevice, this.message, {this.quiet = false});

  final String toUser;
  final int toDevice;
  final ChatIncoming message;

  /// A note: it doesn't wake a closed app.
  final bool quiet;
}

/// The relay, on the same [FakeChatServer] as the key list. It follows
/// the rules of the real one (supabase/migrations/): only a listed phone
/// sends, every phone of the recipient gets its message or none does,
/// only the recipient reads and takes.
class FakeChatRelay implements ChatRelay {
  FakeChatRelay(this.server, this.userId);

  final FakeChatServer server;

  @override
  String? userId;

  void _use() {
    final ChatRelayProblem? problem = server.relayFailing;
    if (problem != null) throw ChatRelayException(problem);
  }

  @override
  Future<ChatSendResult> send({
    required String to,
    required int fromDevice,
    required List<ChatOutgoing> messages,
  }) async {
    _use();
    await server.sendGate?.future;
    final ChatRelayProblem? sendProblem = server.sendFailing;
    if (sendProblem != null) throw ChatRelayException(sendProblem);
    final String me = userId!;
    if (!(server.devices[me]?.containsKey(fromDevice) ?? false)) {
      throw const ChatRelayException(ChatRelayProblem.noDevice);
    }
    final Map<int, FakeChatRow> theirs = <int, FakeChatRow>{
      ...?server.devices[to],
    };
    if (to == me) theirs.remove(fromDevice);
    final Set<int> given = <int>{
      for (final ChatOutgoing m in messages) m.deviceId,
    };
    final List<int> missing = <int>[
      for (final int id in theirs.keys)
        if (!given.contains(id)) id,
    ]..sort();
    final List<int> extra = <int>[
      for (final int id in given)
        if (!theirs.containsKey(id)) id,
    ]..sort();
    final List<int> stale = <int>[
      for (final ChatOutgoing m in messages)
        if (theirs[m.deviceId] case final FakeChatRow row
            when row.device.registrationId != m.registrationId)
          m.deviceId,
    ]..sort();
    if (missing.isNotEmpty || extra.isNotEmpty || stale.isNotEmpty) {
      return ChatSendResult(
        ok: false,
        missing: missing,
        extra: extra,
        stale: stale,
        gone: !server.accounts.containsKey(to),
      );
    }
    for (final ChatOutgoing m in messages) {
      server.queue.add(
        FakeQueued(
          to,
          m.deviceId,
          ChatIncoming(
            id: ++server._nextMessage,
            fromUser: me,
            fromDevice: fromDevice,
            body: m.body,
            at: server.now,
          ),
          quiet: m.quiet,
        ),
      );
      server.everQueued.add(server.queue.last);
    }
    if (messages.isNotEmpty) {
      for (final void Function() ring in <void Function()>[
        ...?server.listeners[to],
      ]) {
        ring();
      }
    }
    return ChatSendResult(ok: true, sent: messages.length, at: server.now);
  }

  @override
  Future<List<ChatIncoming>> waiting(int deviceId, {int limit = 100}) async {
    _use();
    return <ChatIncoming>[
      for (final FakeQueued q in server.queue)
        if (q.toUser == userId && q.toDevice == deviceId) q.message,
    ].take(limit).toList();
  }

  @override
  Future<void> taken(List<int> ids) async {
    _use();
    if (server.loseNextTaken) {
      server.loseNextTaken = false;
      throw const ChatRelayException(ChatRelayProblem.failed);
    }
    server.queue.removeWhere(
      (FakeQueued q) => q.toUser == userId && ids.contains(q.message.id),
    );
  }

  @override
  Future<void> Function() listen(void Function() onBell) {
    final List<void Function()> mine = server.listeners.putIfAbsent(
      userId!,
      () => <void Function()>[],
    );
    mine.add(onBell);
    // Connected: the real relay rings once when listening starts.
    scheduleMicrotask(() {
      if (mine.contains(onBell)) onBell();
    });
    return () async {
      mine.remove(onBell);
    };
  }

  /// The connection dropped and came back: like the real relay, the
  /// listeners are rung once.
  void reconnect() {
    for (final void Function() ring in <void Function()>[
      ...?server.listeners[userId],
    ]) {
      ring();
    }
  }
}

/// One account's view of [FakeChatServer.media], with the server's rules:
/// files only under the account's own folder, read only when granted.
class FakeChatMediaStore implements ChatMediaStore {
  FakeChatMediaStore(this.server, this.user);

  final FakeChatServer server;
  final String user;
  int uploads = 0;

  void _check() {
    final ChatMediaProblem? failing = server.mediaFailing;
    if (failing != null) throw ChatMediaException(failing);
  }

  @override
  Future<void> upload(String name, Uint8List sealed) async {
    await server.mediaHold?.future;
    _check();
    if (!name.startsWith('$user/')) {
      throw const ChatMediaException(ChatMediaProblem.failed);
    }
    uploads++;
    server.media[name] = Uint8List.fromList(sealed);
  }

  @override
  Future<void> grant(String name, List<String> users) async {
    _check();
    if (!name.startsWith('$user/') || !server.media.containsKey(name)) {
      throw const ChatMediaException(ChatMediaProblem.failed);
    }
    (server.mediaReaders[name] ??= <String>{}).addAll(users);
  }

  @override
  Future<Uint8List> download(String name) async {
    _check();
    final Uint8List? bytes = server.media[name];
    if (bytes == null ||
        !(name.startsWith('$user/') ||
            (server.mediaReaders[name]?.contains(user) ?? false))) {
      throw const ChatMediaException(ChatMediaProblem.gone);
    }
    return bytes;
  }

  @override
  Future<void> delete(List<String> names) async {
    _check();
    for (final String name in names) {
      if (!name.startsWith('$user/')) continue;
      server.media.remove(name);
      server.mediaReaders.remove(name);
    }
  }
}
