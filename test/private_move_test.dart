import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/messages_config.dart';
import 'package:zerotrust_messages/private/private_controller.dart';
import 'package:zerotrust_messages/private/private_move.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';

class _NoRefresh extends PrivateController {
  int refreshed = 0;

  @override
  Future<void> refresh() async => refreshed++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('private conversations kept without an account become the '
      'account\'s once the data moved into it', () async {
    final platform = FakeSmsPlatform();
    platform.privateLists['local'] = <String>['111'];
    platform.privateLists['user-1'] = <String>['222'];
    platform.journal.add(('local', const PrivateEntry(seq: 1, id: 'a')));
    platform.journal.add(('other', const PrivateEntry(seq: 2, id: 'b')));
    var erased = false;
    final container = ProviderContainer(
      overrides: [
        ztAppConfigProvider.overrideWithValue(messagesAppConfig),
        ztPreferencesStoreProvider.overrideWithValue(
          InMemoryPreferencesStore(),
        ),
        smsPlatformProvider.overrideWithValue(platform),
        ztSignedInUserIdProvider.overrideWithValue('user-1'),
        privateProvider.overrideWith(_NoRefresh.new),
        localStoreOpenerProvider.overrideWithValue(
          (Uint8List dek) async => LocalMoveSource(
            store: InMemoryItemStore(),
            files: null,
            close: () async {},
            erase: () async => erased = true,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(vaultControllerProvider.notifier)
        .unlock(Uint8List(32), local: false);

    final source = await container.read(messagesLocalMoveSourceProvider)(
      Uint8List(32),
    );
    // Nothing changes until the move is done.
    expect(platform.privateLists['local'], <String>['111']);
    await source.erase();

    expect(erased, isTrue);
    expect(platform.privateLists['local'], isNull);
    expect(platform.privateLists['user-1'], <String>['111', '222']);
    expect(await platform.privateJournal('user-1'), hasLength(1));
    expect(await platform.privateJournal('other'), hasLength(1));
    expect(
      (container.read(privateProvider.notifier) as _NoRefresh).refreshed,
      1,
    );
  });
}
