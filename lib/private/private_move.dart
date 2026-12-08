import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/private/private_controller.dart';
import 'package:zerotrust_messages/sms/sms.dart';

/// Opens the data kept without an account, as Core does by default.
/// Tests override it.
final localStoreOpenerProvider =
    Provider<Future<LocalMoveSource> Function(Uint8List dek)>((ref) {
  final String appId =
      ref.watch(ztAppConfigProvider.select((ZtAppConfig c) => c.dataAppId));
  return (Uint8List dek) async {
    final Uint8List appKey = await KeyHierarchy.appKey(dek, appId);
    try {
      final String path =
          await ZtLocalStore.pathFor(appId: appId, userId: ztLocalOwnerId);
      final store =
          await ZtLocalStore.open(appKey: appKey, path: path);
      return LocalMoveSource(
        store: store,
        files: await FileAttachmentCache.forAccount(
          appId: appId,
          userId: ztLocalOwnerId,
        ),
        close: store.close,
        erase: () async {
          await ZtLocalStore.deleteFiles(path);
          await FileAttachmentCache.deleteFor(
            appId: appId,
            userId: ztLocalOwnerId,
          );
        },
      );
    } finally {
      appKey.fillRange(0, appKey.length, 0);
    }
  };
});

/// Core's move of data kept without an account into the account, plus
/// what the phone keeps outside the items for private conversations: the
/// numbers marked private and the texts held back until the app takes
/// them in. Once the items are in the account, those become the
/// account's, so its texts stay private and reach the account. Overrides
/// `ztLocalMoveSourceProvider` in main.dart.
final messagesLocalMoveSourceProvider =
    Provider<Future<LocalMoveSource> Function(Uint8List dek)>((ref) {
  final Future<LocalMoveSource> Function(Uint8List) open = ref.watch(
    localStoreOpenerProvider,
  );
  return (Uint8List dek) async {
    final LocalMoveSource source = await open(dek);
    return LocalMoveSource(
      store: source.store,
      files: source.files,
      close: source.close,
      erase: () async {
        await source.erase();
        final VaultState vault = ref.read(vaultControllerProvider);
        final String? userId = ref.read(ztSignedInUserIdProvider);
        if (vault is! VaultUnlocked || vault.local || userId == null) return;
        await ref.read(smsPlatformProvider).adoptPrivate(ztLocalOwnerId, userId);
        ref.read(privateProvider.notifier).refresh().ignore();
      },
    );
  };
});
