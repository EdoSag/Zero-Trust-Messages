import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/backup/backup_controller.dart';
import 'package:zerotrust_messages/private/private_texts.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

/// Why the private conversations may be behind.
enum PrivateProblem {
  none,

  /// The account can't be reached: texts wait on this phone.
  offline,

  /// The account's storage is full: texts wait on this phone.
  storageFull,

  /// Something else went wrong; tried again on the next run.
  failed,
}

/// How making a conversation private, or not private, ended.
enum PrivateResult {
  done,

  /// ZT Messages has to be the default Messages app for it.
  needsDefault,

  /// The account couldn't be reached. Nothing has changed.
  offline,

  /// The account's storage is full. Nothing has changed.
  storageFull,

  /// The account has private conversations on too many phones.
  tooManyPhones,
  failed,
}

class PrivateState {
  const PrivateState({
    this.people = const <PrivatePerson>[],
    this.loaded = false,
    this.busy = false,
    this.moved = 0,
    this.problem = PrivateProblem.none,
    this.version = 0,
  });

  /// The private conversations, newest first.
  final List<PrivatePerson> people;

  /// False until they were read once since the app was unlocked.
  final bool loaded;

  /// A conversation is being moved in or out.
  final bool busy;

  /// How many texts the move has done so far.
  final int moved;
  final PrivateProblem problem;

  /// Rises whenever a private text was added or changed, for an open
  /// conversation to read again.
  final int version;

  bool isPrivate(String address) {
    final String key = PhoneNumbers.lookupKey(address);
    return key.isNotEmpty && people.any((PrivatePerson p) => p.key == key);
  }

  PrivateState copyWith({
    List<PrivatePerson>? people,
    bool? loaded,
    bool? busy,
    int? moved,
    PrivateProblem? problem,
    int? version,
  }) => PrivateState(
    people: people ?? this.people,
    loaded: loaded ?? this.loaded,
    busy: busy ?? this.busy,
    moved: moved ?? this.moved,
    problem: problem ?? this.problem,
    version: version ?? this.version,
  );
}

/// How long after unlocking a phone that holds nothing private looks
/// whether another phone of the account made someone private. Not at
/// once: opening the app comes first.
final privateLookDelayProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 3),
);

final privateProvider = NotifierProvider<PrivateController, PrivateState>(
  PrivateController.new,
);

/// Keeps the private conversations while the app is unlocked: moves the
/// texts the phone held back while it was locked into the account's
/// items, tells the phone which numbers are private, and follows what
/// the account's other phones did.
class PrivateController extends Notifier<PrivateState> {
  PrivateTexts? _texts;
  bool _unlocked = false;

  /// This phone's copy of the account's items can be believed: it was
  /// fetched at least once.
  bool _trusted = false;

  /// A sync brought something down from another device that the screens
  /// haven't been told of yet.
  bool _news = false;
  Future<void> _serial = Future<void>.value();
  Timer? _soon;
  Timer? _look;

  SmsPlatform get _platform => ref.read(smsPlatformProvider);

  @override
  PrivateState build() {
    final SmsPlatform platform = ref.watch(smsPlatformProvider);
    platform.privateChanges.addListener(_journalChanged);
    platform.changes.addListener(_storeChanged);
    ref.onDispose(() {
      platform.privateChanges.removeListener(_journalChanged);
      platform.changes.removeListener(_storeChanged);
      _soon?.cancel();
      _look?.cancel();
    });
    return const PrivateState();
  }

  /// A private text arrived, went out or failed while the app is open.
  void _journalChanged() {
    if (!_unlocked) return;
    _queue(() => _run(quick: true)).ignore();
  }

  /// Android's message store changed: a text of a private number may
  /// have got in (ZT Messages wasn't the default app, or a backup was
  /// put back).
  void _storeChanged() {
    if (!_unlocked || state.people.isEmpty) return;
    _soon?.cancel();
    _soon = Timer(ref.read(backupQuietProvider), () => _queue(_run).ignore());
  }

  /// One piece of work at a time: each reads this phone's list, changes
  /// it and saves it.
  Future<T> _queue<T>(Future<T> Function() work) {
    final Future<T> run = _serial.then((_) => work());
    _serial = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// The account was unlocked. A phone that holds private numbers or
  /// texts catches up at once. Any other looks a moment later whether
  /// another phone of the account made someone private meanwhile, so
  /// that this one starts keeping their texts back too.
  Future<void> unlocked() async {
    _unlocked = true;
    _texts = null;
    _trusted = false;
    _look?.cancel();
    state = const PrivateState();
    final String? userId = ref.read(backupAccountProvider);
    if (userId == null) return;
    bool holds = false;
    try {
      holds =
          (await _platform.privateNumbers(userId)).isNotEmpty ||
          (await _platform.privateJournal(userId)).isNotEmpty;
    } on Object {
      // Asked again on the next unlock.
    }
    if (holds) {
      await refresh();
    } else {
      _look = Timer(ref.read(privateLookDelayProvider), () {
        if (_unlocked) refresh().ignore();
      });
    }
  }

  /// The account was locked: its key is gone. The phone goes on holding
  /// private texts back by itself.
  void locked() {
    _unlocked = false;
    _texts = null;
    _trusted = false;
    _soon?.cancel();
    _look?.cancel();
    state = const PrivateState();
  }

  Future<PrivateTexts?> _open() async {
    if (!_unlocked) return null;
    final BackupVault? vault;
    try {
      vault = await ref.read(backupVaultProvider.future);
    } on Object {
      return null;
    }
    if (vault == null) return null;
    final PrivateTexts? open = _texts;
    if (open != null && identical(open.engine, vault.engine)) return open;
    return _texts = PrivateTexts(
      platform: _platform,
      store: vault.store,
      engine: vault.engine,
      deviceId: vault.deviceId,
      userId: vault.userId,
    );
  }

  /// Sends what was saved and fetches what other devices did.
  Future<PrivateProblem> _sync(PrivateTexts texts) async {
    try {
      final SyncResult result = await texts.engine.sync();
      // Another phone's texts, or its deleting some: nothing is written
      // here for those, and an open conversation must still read again.
      if (result.applied > 0) _news = true;
      return result.storageFull
          ? PrivateProblem.storageFull
          : PrivateProblem.none;
    } on Object {
      return PrivateProblem.offline;
    }
  }

  /// Reads the private conversations again, after catching up with the
  /// account and with what the phone held back.
  Future<void> refresh() => _queue(_run);

  Future<void> _run({bool quick = false}) async {
    final PrivateTexts? texts = await _open();
    if (texts == null) return;
    PrivateProblem problem = PrivateProblem.none;
    bool changed = false;
    try {
      if (quick && _trusted) {
        // A text just arrived or went out: shown first, sent to the
        // account after.
        changed = await texts.drain();
        if (changed) await _show(texts, changed: true);
        if (changed) problem = await _sync(texts);
      } else {
        problem = await _sync(texts);
        _trusted = _trusted || await texts.everFetched();
        if (!_trusted) {
          // Nothing is known of the account yet: the phone goes on
          // holding private texts back as it was told before.
          if (_unlocked) state = state.copyWith(problem: problem);
          return;
        }
        await _platform.setPrivateNumbers(texts.userId, await texts.numbers());
        changed = await texts.settle();
        changed = await texts.drain() || changed;
        final ({int moved, bool complete}) swept = await texts.sweep(
          // A text leaves Android's store once the account has it.
          kept: () async {
            problem = await _sync(texts);
            return problem == PrivateProblem.none;
          },
        );
        changed = swept.moved > 0 || changed;
        if (changed) {
          await _platform.setPrivateNumbers(
            texts.userId,
            await texts.numbers(),
          );
          problem = await _sync(texts);
        }
      }
    } on Object {
      problem = problem == PrivateProblem.none
          ? PrivateProblem.failed
          : problem;
    }
    if (!_unlocked) return;
    await _show(texts, changed: changed, problem: problem);
  }

  Future<void> _show(
    PrivateTexts texts, {
    required bool changed,
    PrivateProblem? problem,
  }) async {
    List<PrivatePerson> people = state.people;
    try {
      people = await texts.people();
    } on Object {
      // Locked meanwhile.
    }
    if (!_unlocked) return;
    final bool again = changed || _news;
    _news = false;
    state = state.copyWith(
      people: people,
      loaded: true,
      problem: problem,
      version: again ? state.version + 1 : null,
    );
  }

  /// A private conversation's texts, oldest first.
  Future<List<PrivateText>> texts(String key) => _queue(() async {
    final PrivateTexts? texts = await _open();
    if (texts == null) return const <PrivateText>[];
    return texts.texts(key);
  });

  /// The conversation is on screen: its texts are read.
  Future<void> markRead(String key) => _queue(() async {
    final PrivateTexts? texts = await _open();
    if (texts == null) return;
    try {
      await texts.markRead(key);
      await _show(texts, changed: false);
    } on Object {
      // Locked meanwhile.
    }
  });

  /// Makes the conversation with [address] private: its texts move from
  /// Android's message store into the account, and new ones never get
  /// into that store.
  ///
  /// Needs the default Messages app role (only that app may take texts
  /// out of the store) and the account within reach, so that nothing is
  /// taken out of the store before the account is known to be there.
  Future<PrivateResult> makePrivate(String address) => _queue(() async {
    final PrivateTexts? texts = await _open();
    if (texts == null) return PrivateResult.failed;
    if (!await _platform.isDefaultSmsApp()) return PrivateResult.needsDefault;
    state = state.copyWith(busy: true, moved: 0);
    try {
      PrivateProblem problem = await _sync(texts);
      if (problem == PrivateProblem.offline || !await texts.everFetched()) {
        return PrivateResult.offline;
      }
      _trusted = true;
      final String key = await texts.add(address);
      await _platform.setPrivateNumbers(texts.userId, await texts.numbers());
      await texts.drain();
      final ({int moved, bool complete}) swept = await texts.sweep(
        // A text leaves Android's store once the account has it.
        kept: () async {
          problem = await _sync(texts);
          return problem == PrivateProblem.none;
        },
        progress: (int moved) {
          if (_unlocked) state = state.copyWith(moved: moved);
        },
      );
      if (!swept.complete) {
        // Not all of it could be moved: all of it goes back, and the
        // conversation is as it was.
        final PrivateProblem why = problem;
        await texts.release(key);
        await _sync(texts);
        await _show(texts, changed: true);
        _platform.changes.value++;
        return switch (why) {
          PrivateProblem.storageFull => PrivateResult.storageFull,
          PrivateProblem.offline => PrivateResult.offline,
          _ => PrivateResult.failed,
        };
      }
      problem = await _sync(texts);
      await _show(texts, changed: true, problem: problem);
      // The conversations list reads Android's store again.
      _platform.changes.value++;
      return PrivateResult.done;
    } on PrivateTooManyPhones {
      return PrivateResult.tooManyPhones;
    } on Object {
      return PrivateResult.failed;
    } finally {
      if (_unlocked) state = state.copyWith(busy: false);
    }
  });

  /// Takes the conversation out of the private ones: its texts go back
  /// into Android's message store on this phone.
  Future<PrivateResult> makeOpen(String key) => _queue(() async {
    final PrivateTexts? texts = await _open();
    if (texts == null) return PrivateResult.failed;
    state = state.copyWith(busy: true, moved: 0);
    try {
      // What other phones hold for it is fetched first, to put it back
      // too. Without a connection, what this phone knows goes back.
      await _sync(texts);
      await texts.release(key);
      final PrivateProblem problem = await _sync(texts);
      await _show(texts, changed: true, problem: problem);
      // The conversations list reads Android's store again.
      _platform.changes.value++;
      return PrivateResult.done;
    } on PrivateNeedsDefault {
      return PrivateResult.needsDefault;
    } on Object {
      return PrivateResult.failed;
    } finally {
      if (_unlocked) state = state.copyWith(busy: false);
    }
  });

  /// Deletes a private conversation's texts for good. The number stays
  /// private.
  Future<bool> clear(String key) => _queue(() async {
    final PrivateTexts? texts = await _open();
    if (texts == null) return false;
    try {
      await texts.drain();
      await texts.clear(key);
      final PrivateProblem problem = await _sync(texts);
      await _show(texts, changed: true, problem: problem);
      return true;
    } on Object {
      return false;
    }
  });
}
