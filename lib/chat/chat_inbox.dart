import 'dart:async';

import 'chat_relay.dart';

/// What the app does with one sealed message that arrived.
///
/// Returning means the message is dealt with for good: it is opened and
/// stored on this phone, or it can never be opened and that was noted.
/// The relay then deletes it. Throwing means "not now" (storage failed,
/// the app is closing): the message stays on the relay and comes again.
///
/// The same message can come twice: when the relay couldn't be told it
/// was taken, or when the handler threw after opening it. Opening it
/// again gives the same text (`ChatMessenger.open` keeps it until
/// [ChatInbox.onTaken] says it is gone from the relay).
typedef ChatIncomingHandler = Future<void> Function(ChatIncoming message);

/// Takes this phone's waiting messages off the relay, in the order they
/// were sent, one at a time: each one is handed to [handle] and deleted
/// on the relay only after that returned.
///
/// While [start]ed it fetches whenever the relay rings (the app is open
/// and connected). A ring can be missed, so [drain] is also called when
/// the app is opened or woken.
class ChatInbox {
  ChatInbox(
    this._relay, {
    required this.deviceId,
    required this.handle,
    this.onTaken,
    this.batch = 100,
  });

  final ChatRelay _relay;

  /// This phone's device number on the list of chat keys.
  final int deviceId;
  final ChatIncomingHandler handle;

  /// Called with the messages the relay deleted, once it did
  /// (`ChatMessenger.stored`). A failure here is left alone: the phone
  /// forgets what it kept for them later on its own.
  final Future<void> Function(List<int> ids)? onTaken;

  /// How many messages are asked for at a time.
  final int batch;

  Future<void> Function()? _stopListening;
  Future<int>? _running;
  bool _again = false;
  bool _stopped = false;

  /// Dealt with, but the relay doesn't know yet (telling it failed): not
  /// handed to [handle] a second time.
  final Set<int> _dealtWith = <int>{};

  bool get isListening => _stopListening != null;

  /// Listens for the relay's bell and fetches what waits now. Problems
  /// with the relay are left for the next ring or [drain].
  Future<void> start() async {
    _stopped = false;
    _stopListening ??= _relay.listen(() => unawaited(_quietDrain()));
    await _quietDrain();
  }

  Future<void> stop() async {
    _stopped = true;
    final Future<void> Function()? stopListening = _stopListening;
    _stopListening = null;
    if (stopListening != null) {
      try {
        await stopListening();
      } on Object {
        // The connection is gone anyway.
      }
    }
    try {
      await _running;
    } on Object {
      // Whoever called drain() hears of it.
    }
  }

  Future<void> _quietDrain() async {
    try {
      await drain();
    } on Object {
      // Stays on the relay; the next ring or drain() takes it.
    }
  }

  /// Fetches until nothing waits, and returns how many messages were
  /// dealt with. One fetch runs at a time: a call (or a ring) during a
  /// fetch makes it go round once more, and gets the same answer.
  ///
  /// Throws [ChatRelayException] when the relay can't be reached. A
  /// message [handle] refused ends the fetch without an error: it and
  /// everything after it stay for the next one, so the order holds.
  Future<int> drain() {
    final Future<int>? running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    final Future<int> run = _drain().whenComplete(() => _running = null);
    _running = run;
    return run;
  }

  Future<int> _drain() async {
    int dealtWith = 0;
    do {
      _again = false;
      while (!_stopped) {
        final List<ChatIncoming> waiting = await _relay.waiting(
          deviceId,
          limit: batch,
        );
        if (waiting.isEmpty) break;
        final List<int> done = <int>[];
        bool refused = false;
        for (final ChatIncoming message in waiting) {
          if (_stopped) {
            refused = true;
            break;
          }
          if (!_dealtWith.contains(message.id)) {
            try {
              await handle(message);
            } on Object {
              refused = true;
              break;
            }
            _dealtWith.add(message.id);
            dealtWith++;
          }
          done.add(message.id);
        }
        if (done.isNotEmpty) {
          // When this fails the messages come again, and are known.
          await _relay.taken(done);
          _dealtWith.removeAll(done);
          try {
            await onTaken?.call(done);
          } on Object {
            // Kept texts go after 30 days anyway.
          }
        }
        if (refused || waiting.length < batch) break;
      }
    } while (_again && !_stopped);
    return dealtWith;
  }
}
