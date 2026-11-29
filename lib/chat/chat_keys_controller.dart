import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/chat/chat_directory.dart';
import 'package:zerotrust_messages/chat/chat_platform.dart';

/// Why private chat isn't ready on this phone.
enum ChatKeysProblem {
  none,

  /// The account couldn't be reached; the next try may work.
  offline,

  /// The account's database has no private chat yet.
  notSetUp,

  /// Five phones of the account have it on already.
  tooManyDevices,

  /// Signal's library didn't run on this phone.
  phone,
}

@immutable
class ChatKeysState {
  const ChatKeysState({
    this.supported = false,
    this.on = false,
    this.busy = false,
    this.listed = false,
    this.deviceId,
    this.oneTimeKeys = 0,
    this.problem = ChatKeysProblem.none,
  });

  /// False where private chat can't run (anything but Android).
  final bool supported;

  /// This phone has chat keys for the account signed in.
  final bool on;
  final bool busy;

  /// The public halves are in the account's list, as of the last check.
  final bool listed;

  /// This phone's number among the account's phones.
  final int? deviceId;

  /// One-time keys of this phone waiting on the server.
  final int oneTimeKeys;
  final ChatKeysProblem problem;

  ChatKeysState copyWith({
    bool? on,
    bool? busy,
    bool? listed,
    int? Function()? deviceId,
    int? oneTimeKeys,
    ChatKeysProblem? problem,
  }) => ChatKeysState(
    supported: supported,
    on: on ?? this.on,
    busy: busy ?? this.busy,
    listed: listed ?? this.listed,
    deviceId: deviceId == null ? this.deviceId : deviceId(),
    oneTimeKeys: oneTimeKeys ?? this.oneTimeKeys,
    problem: problem ?? this.problem,
  );
}

/// The account's identity: its Ed25519 key signs each phone's chat key.
/// The same on every device of the account, and only there while the
/// vault is unlocked.
final Provider<ZtIdentity?> chatIdentityProvider = Provider<ZtIdentity?>((
  Ref ref,
) {
  final VaultState vault = ref.watch(vaultControllerProvider);
  return vault is VaultUnlocked ? vault.identity : null;
});

/// The current time; tests move it.
final Provider<DateTime Function()> chatClockProvider =
    Provider<DateTime Function()>((Ref ref) => DateTime.now);

/// Keeps this phone's chat keys and the account's list of them in step.
///
/// The phone makes its own keys ([ChatPlatform]); the account's key, which
/// only the unlocked vault holds, signs the phone's identity key; the
/// public halves go to the list on the server ([ChatDirectory]). After
/// that, each unlock checks in: the phone says it is still here, replaces
/// its lasting keys once a week and tops up its one-time keys.
///
/// Nothing here sends or reads a message yet.
class ChatKeysController extends Notifier<ChatKeysState> {
  /// One-time keys of each kind are topped up to this many...
  static const int full = 50;

  /// ...once fewer than this many are left.
  static const int low = 20;

  /// The signed and the lasting post-quantum key are replaced this often.
  static const Duration rotateAfter = Duration(days: 7);

  /// An unlock within this long of the last check doesn't ask again.
  static const Duration checkEvery = Duration(hours: 6);

  DateTime? _checked;
  Future<void>? _running;

  ChatPlatform get _platform => ref.read(chatPlatformProvider);
  ChatDirectory get _directory => ref.read(chatDirectoryProvider);
  DateTime get _now => ref.read(chatClockProvider)();

  @override
  ChatKeysState build() =>
      ChatKeysState(supported: ref.read(chatPlatformProvider).isSupported);

  /// The vault was unlocked: see what this phone has, and check in.
  Future<void> unlocked() async {
    if (!state.supported) return;
    final String? userId = _directory.userId;
    if (userId == null) return;
    ChatDevice? device;
    try {
      device = await _platform.device();
      if (device != null && device.account != userId) {
        // Another account's keys: private chat was never turned on for
        // this one, here.
        await _platform.reset();
        device = null;
      }
    } on Object {
      state = state.copyWith(on: false, problem: ChatKeysProblem.phone);
      return;
    }
    if (device == null) {
      state = ChatKeysState(supported: state.supported);
      return;
    }
    state = state.copyWith(on: true, deviceId: () => device!.deviceId);
    final DateTime? checked = _checked;
    if (state.listed &&
        checked != null &&
        _now.difference(checked) < checkEvery) {
      return;
    }
    await check();
  }

  /// Turns private chat on for this phone: makes its keys and lists them.
  Future<void> turnOn() async {
    if (!state.supported || state.busy) return;
    final String? userId = _directory.userId;
    if (userId == null) return;
    state = state.copyWith(busy: true, problem: ChatKeysProblem.none);
    try {
      final ChatDevice device = await _platform.create(userId);
      state = state.copyWith(on: true, deviceId: () => device.deviceId);
    } on Object {
      state = state.copyWith(busy: false, problem: ChatKeysProblem.phone);
      return;
    }
    state = state.copyWith(busy: false);
    await check();
    // Nothing a later try would change: the keys would only sit here
    // unused, so they go again. Offline is different; that one is retried.
    if (state.problem == ChatKeysProblem.notSetUp ||
        state.problem == ChatKeysProblem.tooManyDevices) {
      try {
        await _platform.reset();
      } on Object {
        // They stay; turning on again reuses them.
      }
      state = state.copyWith(on: false, listed: false, deviceId: () => null);
    }
  }

  /// Turns private chat off for this phone: its keys leave the list and
  /// are deleted. Returns false when the list couldn't be reached, in
  /// which case nothing changed (a phone left on the list would be
  /// written to and never answer).
  Future<bool> turnOff() async {
    if (state.busy) return false;
    state = state.copyWith(busy: true, problem: ChatKeysProblem.none);
    try {
      final ChatDevice? device = await _platform.device();
      if (device != null && device.account == _directory.userId) {
        try {
          await _directory.removeDevice(device.deviceId);
        } on ChatDirectoryException catch (e) {
          if (e.problem != ChatDirectoryProblem.notSetUp) {
            state = state.copyWith(
              busy: false,
              problem: ChatKeysProblem.offline,
            );
            return false;
          }
        }
      }
      await _platform.reset();
    } on Object {
      state = state.copyWith(busy: false, problem: ChatKeysProblem.phone);
      return false;
    }
    _checked = null;
    state = ChatKeysState(supported: state.supported);
    return true;
  }

  /// Brings the list in step with this phone. Runs once at a time.
  Future<void> check() {
    final Future<void>? running = _running;
    if (running != null) return running;
    final Future<void> run = _check().whenComplete(() => _running = null);
    _running = run;
    return run;
  }

  Future<void> _check() async {
    final ZtIdentity? identity = ref.read(chatIdentityProvider);
    final String? userId = _directory.userId;
    if (identity == null || userId == null) return;
    state = state.copyWith(busy: true, problem: ChatKeysProblem.none);
    try {
      ChatDevice? device = await _platform.device();
      if (device == null || device.account != userId) {
        state = ChatKeysState(supported: state.supported);
        return;
      }
      await _directory.publishAccount(identity.public);

      // Replacing the lasting keys comes before the phone's row is looked
      // at, so whatever the row ends up with (a new row for a phone that
      // dropped off the list, or the old one) is what the phone holds.
      final DateTime? madeAt = device.signedPreKey.at;
      if (madeAt != null && _now.difference(madeAt) >= rotateAfter) {
        device = await _platform.rotate();
      }

      // Find this phone's row, or make it under a free device number.
      ChatPublishedDevice? row;
      bool placed = false;
      for (int attempt = 0; attempt < 6 && !placed; attempt++) {
        row = await _directory.device(device!.deviceId);
        if (row == null) {
          final String sig = ZtBase64.encode(
            await identity.sign(
              chatDeviceStatement(
                userId: userId,
                deviceId: device.deviceId,
                registrationId: device.registrationId,
                identityKey: device.identityKey,
              ),
            ),
          );
          try {
            await _directory.addDevice(device, sig);
            placed = true;
          } on ChatDirectoryException catch (e) {
            if (e.problem != ChatDirectoryProblem.deviceIdTaken) rethrow;
            device = await _platform.newDeviceId();
          }
        } else if (row.identityKey != device.identityKey) {
          // Another phone of this account has the number.
          row = null;
          device = await _platform.newDeviceId();
        } else {
          placed = true;
        }
      }
      if (!placed) {
        throw const ChatDirectoryException(ChatDirectoryProblem.failed);
      }

      // A row that was there already: bring it up to the phone's keys
      // (replaced just now, or earlier when the list couldn't be reached).
      if (row != null) {
        if (row.signedPreKeyId != device!.signedPreKey.id ||
            row.kyberPreKeyId != device.kyberPreKey.id) {
          await _directory.updateKeys(device);
        } else {
          await _directory.checkIn(device.deviceId);
        }
      }

      // What the list holds is the truth about one-time keys: an upload
      // whose answer was lost on the way back shows up here, and the
      // phone learns that those keys are in use.
      final ({List<int> ec, List<int> kyber}) listed = await _directory.keyIds(
        device!.deviceId,
      );
      await _platform.markUploaded(ec: listed.ec, kyber: listed.kyber);
      final ({int ec, int kyber}) have = (
        ec: listed.ec.length,
        kyber: listed.kyber.length,
      );
      final int moreEc = have.ec < low ? full - have.ec : 0;
      final int moreKyber = have.kyber < low ? full - have.kyber : 0;
      if (moreEc > 0 || moreKyber > 0) {
        final ({List<ChatOneTimeKey> ec, List<ChatOneTimeKey> kyber}) fresh =
            await _platform.newPreKeys(ec: moreEc, kyber: moreKyber);
        await _directory.addPreKeys(
          device.deviceId,
          ec: fresh.ec,
          kyber: fresh.kyber,
        );
        await _platform.markUploaded(
          ec: <int>[for (final ChatOneTimeKey k in fresh.ec) k.id],
          kyber: <int>[for (final ChatOneTimeKey k in fresh.kyber) k.id],
        );
      }

      _checked = _now;
      final int deviceId = device.deviceId;
      state = state.copyWith(
        on: true,
        listed: true,
        deviceId: () => deviceId,
        oneTimeKeys: have.ec + moreEc,
      );
    } on ChatDirectoryException catch (e) {
      state = state.copyWith(
        listed: false,
        problem: switch (e.problem) {
          ChatDirectoryProblem.notSetUp => ChatKeysProblem.notSetUp,
          ChatDirectoryProblem.tooManyDevices => ChatKeysProblem.tooManyDevices,
          _ => ChatKeysProblem.offline,
        },
      );
    } on Object {
      state = state.copyWith(listed: false, problem: ChatKeysProblem.phone);
    } finally {
      state = state.copyWith(busy: false);
    }
  }
}

final NotifierProvider<ChatKeysController, ChatKeysState> chatKeysProvider =
    NotifierProvider<ChatKeysController, ChatKeysState>(ChatKeysController.new);
