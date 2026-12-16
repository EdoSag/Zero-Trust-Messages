import 'package:zero_trust_core/testing.dart' as core;
import 'package:zero_trust_core/zero_trust_core.dart';

/// The core's in-memory `vault_items` (with the server's stale-write guard
/// and `synced_at` stamping), plus two switches these tests use.
class FakeSyncBackend extends core.FakeSyncBackend {
  /// The server can't be reached.
  bool offline = false;

  /// The account's storage is full: nothing new is taken, deletes are.
  bool full = false;

  @override
  Future<List<RemoteItem>> pull(String app, {DateTime? since}) async {
    if (offline) throw StateError('offline');
    return super.pull(app, since: since);
  }

  @override
  Future<Set<String>> pushAll(String app, List<RemoteItem> items) async {
    if (offline) throw StateError('offline');
    if (full && items.any((RemoteItem i) => !i.deleted)) {
      throw const StorageLimitExceeded();
    }
    return super.pushAll(app, items);
  }
}
