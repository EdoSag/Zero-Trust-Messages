import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/backup/backup_controller.dart';
import 'package:zerotrust_messages/chat/chat_directory.dart';
import 'package:zerotrust_messages/chat/chat_finder.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_keys_controller.dart';
import 'package:zerotrust_messages/chat/chat_media.dart';
import 'package:zerotrust_messages/chat/chat_platform.dart';
import 'package:zerotrust_messages/chat/chat_relay.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';

import 'fake_chat.dart';
import 'fake_chat_finder.dart';
import 'fake_sync_backend.dart';

/// The time every test phone's chat sees; tests move it.
DateTime chatTestNow = DateTime.utc(2026, 11, 30, 9);

/// Whether a phone's vault is locked.
final NotifierProvider<ChatTestLock, bool> chatLockedProvider =
    NotifierProvider<ChatTestLock, bool>(ChatTestLock.new);

class ChatTestLock extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

/// What one phone is made of: its chat keys, the shared list and relay,
/// and its own copy of the account's items (synced through a
/// [FakeSyncBackend] per account).
class ChatPhoneParts {
  ChatPhoneParts._(
    this.user,
    this.name,
    this.platform,
    this.directory,
    this.relay,
    this.store,
    this.engine,
    this.identity,
    this.finder,
    this.mediaStore,
  );

  static Future<ChatPhoneParts> make(
    FakeChatServer server,
    Map<String, FakeSyncBackend> vaults,
    String user, {
    required String name,
    required int seed,
    int firstDeviceId = 7,
  }) async {
    final InMemoryItemStore store = InMemoryItemStore();
    return ChatPhoneParts._(
      user,
      name,
      FakeChatPlatform(name: name, firstDeviceId: firstDeviceId),
      FakeChatDirectory(server, user),
      FakeChatRelay(server, user),
      store,
      await ItemSyncEngine.fromVault(
        appId: 'messages',
        appKey: await KeyHierarchy.appKey(
          Uint8List.fromList(List<int>.filled(32, seed)),
          'messages',
        ),
        deviceId: 'device-$name',
        store: store,
        backend: vaults.putIfAbsent(user, FakeSyncBackend.new),
      ),
      await ZtIdentity.fromDek(List<int>.filled(32, seed)),
      FakeChatFinder(server, user),
      FakeChatMediaStore(server, user),
    );
  }

  final String user;
  final String name;
  final FakeChatPlatform platform;
  final FakeChatDirectory directory;
  final FakeChatRelay relay;
  final InMemoryItemStore store;
  final ItemSyncEngine engine;
  final ZtIdentity identity;
  final FakeChatFinder finder;
  final FakeChatMediaStore mediaStore;

  /// This phone's encrypted copies of pictures and voice notes.
  final InMemoryAttachmentCache mediaCache = InMemoryAttachmentCache();

  /// How many times a private message notification was shown.
  final ValueNotifier<int> notified = ValueNotifier<int>(0);

  /// How often the notification was taken down.
  int unnotified = 0;

  /// Whether the app counts as on the screen.
  bool onScreen = false;

  List<Override> get overrides => <Override>[
    chatFinderProvider.overrideWithValue(finder),
    chatPlatformProvider.overrideWithValue(platform),
    chatDirectoryProvider.overrideWithValue(directory),
    chatRelayProvider.overrideWithValue(relay),
    chatIdentityProvider.overrideWith(
      (Ref ref) => ref.watch(chatLockedProvider) ? null : identity,
    ),
    chatClockProvider.overrideWithValue(() => chatTestNow),
    chatSyncDelayProvider.overrideWithValue(Duration.zero),
    chatNotifyProvider.overrideWithValue(() async => notified.value++),
    chatUnnotifyProvider.overrideWithValue(() async => unnotified++),
    chatOnScreenProvider.overrideWithValue(() => onScreen),
    chatMediaStoreProvider.overrideWithValue(mediaStore),
    chatMediaCacheProvider.overrideWith((Ref ref) async => mediaCache),
    backupVaultProvider.overrideWith(
      (Ref ref) async => (
        store: store,
        engine: engine,
        deviceId: 'device-$name',
        userId: user,
      ),
    ),
  ];
}

/// One phone, running in its own [ProviderContainer].
class ChatPhone {
  ChatPhone(this.app, this.parts);

  final ProviderContainer app;
  final ChatPhoneParts parts;

  FakeChatPlatform get platform => parts.platform;
  FakeChatDirectory get directory => parts.directory;
  FakeChatRelay get relay => parts.relay;
  InMemoryItemStore get store => parts.store;
  ItemSyncEngine get engine => parts.engine;

  ChatService get service => app.read(chatServiceProvider.notifier);
  ChatServiceState get state => app.read(chatServiceProvider);
  ChatHistory get history => service.history!;

  Future<void> on() async {
    await app.read(chatKeysProvider.notifier).turnOn();
    await service.update();
  }

  /// Whatever waits on the relay, taken now.
  Future<void> fetch() async {
    await pumpEventQueue();
    await service.fetch();
  }

  Future<List<String>> texts(String peer) async => <String>[
    for (final ChatMessage m in await history.messages(peer)) m.body,
  ];
}

Future<ChatPhone> chatPhone(
  FakeChatServer server,
  Map<String, FakeSyncBackend> vaults,
  String user, {
  required String name,
  required int seed,
  int firstDeviceId = 7,
}) async {
  final ChatPhoneParts parts = await ChatPhoneParts.make(
    server,
    vaults,
    user,
    name: name,
    seed: seed,
    firstDeviceId: firstDeviceId,
  );
  final ProviderContainer app = ProviderContainer(overrides: parts.overrides);
  addTearDown(app.dispose);
  // Built, as the app does at start.
  app.read(chatServiceProvider);
  return ChatPhone(app, parts);
}
