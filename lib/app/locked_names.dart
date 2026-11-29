import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// "Names on notifications while locked". On by default: a text mostly
/// arrives while ZT Messages is locked or closed, and should still say who
/// it's from. The names from ZT Contacts are then also kept on this phone,
/// encrypted with a key in Android's Keystore (see Names.kt). Off: nothing
/// of the address book stays readable while locked. On this phone only.
final lockedNamesProvider = NotifierProvider<LockedNames, bool>(
  LockedNames.new,
);

class LockedNames extends Notifier<bool> {
  static const String key = 'names_while_locked';
  late Future<void> loaded;

  @override
  bool build() {
    loaded = _load();
    return true;
  }

  Future<void> _load() async {
    try {
      state = await ref.read(ztPreferencesStoreProvider).read(key) != 'off';
    } on Object {
      // Unreadable: stays on.
    }
  }

  Future<void> set(bool on) async {
    await loaded;
    state = on;
    await ref.read(ztPreferencesStoreProvider).write(key, on ? 'on' : 'off');
  }
}
