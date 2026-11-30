import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/backup/text_backup.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';
import 'support/fake_sync_backend.dart';

final Uint8List _dek = Uint8List.fromList(List<int>.generate(32, (i) => i));

/// One phone signed in to the account: its texts, its own encrypted
/// items, and its backup.
class _Phone {
  _Phone._(this.platform, this.store, this.engine, this.backup);

  static Future<_Phone> make(
    FakeSyncBackend server,
    String deviceId, {
    FakeSmsPlatform? platform,
    int chunkTexts = 4,
    int chunkChars = 200000,
    int seed = 1,
    int places = TextBackup.listPlaces,
  }) async {
    final FakeSmsPlatform p = platform ?? FakeSmsPlatform();
    final InMemoryItemStore store = InMemoryItemStore();
    final ItemSyncEngine engine = await ItemSyncEngine.fromVault(
      appId: 'messages',
      appKey: await KeyHierarchy.appKey(_dek, 'messages'),
      deviceId: deviceId,
      store: store,
      backend: server,
    );
    return _Phone._(
      p,
      store,
      engine,
      TextBackup(
        platform: p,
        store: store,
        engine: engine,
        deviceId: deviceId,
        random: Random(seed),
        clock: () => DateTime.utc(2026, 11, 29, 12),
        chunkTexts: chunkTexts,
        chunkChars: chunkChars,
        places: places,
      ),
    );
  }

  final FakeSmsPlatform platform;
  final InMemoryItemStore store;
  final ItemSyncEngine engine;
  final TextBackup backup;
  String? setId;

  /// One full round: fetch, bring the backup up to date, send.
  Future<BackupOutcome> backUp() async {
    await engine.sync();
    setId ??= await backup.start();
    final BackupOutcome outcome = await backup.run(
      setId: setId!,
      name: platform.phone,
    );
    await engine.sync();
    return outcome;
  }

  /// The items that aren't deleted, by kind.
  Future<Map<String, int>> kinds() async {
    final Map<String, int> kinds = <String, int>{};
    for (final LocalItem item in await store.all()) {
      if (item.deleted) continue;
      final String kind = item.json!['kind']! as String;
      kinds[kind] = (kinds[kind] ?? 0) + 1;
    }
    return kinds;
  }
}

Conversation _conversation(int threadId, String address) => Conversation(
  threadId: threadId,
  addresses: <String>[address],
  snippet: '',
  date: DateTime(2026, 11, 29),
);

const String _ada = '+447700900123';
const String _bob = '+15550111';

/// A phone with two conversations: ten texts with Ada, two with Bob.
FakeSmsPlatform _phoneWithTexts() => FakeSmsPlatform(
  conversations: <Conversation>[_conversation(1, _ada), _conversation(2, _bob)],
  messages: <int, List<SmsMessage>>{
    1: <SmsMessage>[
      for (int i = 10; i >= 1; i--)
        text(i, 'Ada $i', box: i.isEven ? SmsBox.sent : SmsBox.received),
    ],
    2: <SmsMessage>[
      text(21, 'Bob 2', threadId: 2, address: _bob),
      text(20, 'Bob 1', threadId: 2, address: _bob),
    ],
  },
);

/// Every text of a phone as (conversation's person, words, kind, time),
/// sorted, to compare two phones.
List<String> _everything(FakeSmsPlatform p) => <String>[
  for (final MapEntry<int, List<SmsMessage>> e in p.texts.entries)
    for (final SmsMessage m in e.value)
      '${m.address}|${m.body}|${m.box.name}|${m.date.toIso8601String()}',
]..sort();

void main() {
  test('a backup holds every text, in small items with opaque ids', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );

    final BackupOutcome outcome = await phone.backUp();

    expect(outcome.texts, 12);
    expect(outcome.conversations, 2);
    expect(outcome.changed, isTrue);
    // Ada's ten texts: two full items of four, two left in her own item.
    expect(await phone.kinds(), <String, int>{
      'backups': 1,
      'backup-set': 1,
      'backup-conversation': 2,
      'backup-texts': 2,
    });
    final BackupSet set = (await phone.backup.sets()).single;
    expect(set.name, 'Test Phone');
    expect(set.texts, 12);
    expect(set.conversations, 2);
    expect(set.deviceId, 'phone-a');

    // On the server: sealed rows, and nothing of a number or a word in an
    // id.
    expect(server.rows.length, 6);
    for (final MapEntry<String, RemoteItem> row in server.rows.entries) {
      final String id = row.key.substring('messages/'.length);
      expect(
        RegExp(r'^(backups-\d\d|[0-9a-f]{32})$').hasMatch(id),
        isTrue,
        reason: id,
      );
      final String blob = String.fromCharCodes(row.value.dataBlob!);
      expect(blob.contains('Ada'), isFalse);
      expect(blob.contains('7700'), isFalse);
    }
  });

  test('a new phone gets every text back, and only once', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone old = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await old.backUp();

    final _Phone fresh = await _Phone.make(server, 'phone-b', seed: 2);
    await fresh.engine.sync();
    final BackupSet set = (await fresh.backup.sets()).single;
    final List<(int, int)> steps = <(int, int)>[];
    final int added = await fresh.backup.restore(
      set.id,
      progress: (int done, int total) => steps.add((done, total)),
    );

    expect(added, 12);
    expect(steps.last, (2, 2));
    expect(_everything(fresh.platform), _everything(old.platform));

    // Again: everything is there already.
    expect(await fresh.backup.restore(set.id), 0);
    expect(_everything(fresh.platform), _everything(old.platform));
  });

  test('restoring needs the default Messages app', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone old = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await old.backUp();
    final _Phone fresh = await _Phone.make(
      server,
      'phone-b',
      platform: FakeSmsPlatform(isDefault: false),
    );
    await fresh.engine.sync();
    final String id = (await fresh.backup.sets()).single.id;

    await expectLater(fresh.backup.restore(id), throwsA(isA<RestoreRefused>()));
    await expectLater(
      fresh.backup.restore('nothing'),
      throwsA(isA<BackupNotFound>()),
    );
  });

  test('a run with nothing new reads no text and saves nothing', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.backUp();
    phone.platform.backupReads.clear();
    final Map<String, DateTime> before = <String, DateTime>{
      for (final MapEntry<String, RemoteItem> e in server.rows.entries)
        e.key: e.value.updatedAt,
    };

    final BackupOutcome outcome = await phone.backUp();

    expect(outcome.changed, isFalse);
    expect(outcome.texts, 12);
    expect(phone.platform.backupReads, isEmpty);
    expect(<String, DateTime>{
      for (final MapEntry<String, RemoteItem> e in server.rows.entries)
        e.key: e.value.updatedAt,
    }, before);
  });

  test('a new text only writes its conversation again', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.backUp();
    phone.platform.backupReads.clear();
    final Map<String, DateTime> before = <String, DateTime>{
      for (final MapEntry<String, RemoteItem> e in server.rows.entries)
        e.key: e.value.updatedAt,
    };

    phone.platform.texts[1] = <SmsMessage>[
      text(11, 'Ada 11'),
      ...phone.platform.texts[1]!,
    ];
    final BackupOutcome outcome = await phone.backUp();

    expect(outcome.changed, isTrue);
    expect(outcome.texts, 13);
    // Only the texts after Ada's two full items were read: 9, 10, 11.
    expect(phone.platform.backupReads, <(int, int, int)>[(1, 9, 11)]);
    // Her own item and the list of backups were written; her older texts
    // and Bob's conversation weren't touched.
    final List<String> written = <String>[
      for (final MapEntry<String, RemoteItem> e in server.rows.entries)
        if (before[e.key] != e.value.updatedAt) e.key,
    ];
    expect(written.length, 2);
    expect(
      written.where((String id) => id.startsWith('messages/backups-')).length,
      1,
    );
    expect((await phone.backup.sets()).single.texts, 13);
  });

  test('the newest texts become a full item when there are enough', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.backUp();

    phone.platform.texts[1] = <SmsMessage>[
      text(12, 'Ada 12'),
      text(11, 'Ada 11'),
      ...phone.platform.texts[1]!,
    ];
    await phone.backUp();

    expect((await phone.kinds())['backup-texts'], 3);
    final _Phone fresh = await _Phone.make(server, 'phone-b', seed: 2);
    await fresh.engine.sync();
    expect(
      await fresh.backup.restore((await fresh.backup.sets()).single.id),
      14,
    );
    expect(_everything(fresh.platform), _everything(phone.platform));
  });

  test('deleted texts and conversations leave the backup', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.backUp();

    // One old text of Ada's goes, and all of Bob's conversation.
    phone.platform.texts[1] = <SmsMessage>[
      for (final SmsMessage m in phone.platform.texts[1]!)
        if (m.id != 2) m,
    ];
    phone.platform.texts.remove(2);
    phone.platform.backupReads.clear();
    final BackupOutcome outcome = await phone.backUp();

    expect(outcome.texts, 9);
    expect(outcome.conversations, 1);
    // Only the item the deleted text was in is read again (ids 1 to 4),
    // and the newest texts, which stay in the conversation's own item.
    expect(phone.platform.backupReads, <(int, int, int)>[
      (1, 1, 4),
      (1, 9, 10),
    ]);
    expect(await phone.kinds(), <String, int>{
      'backups': 1,
      'backup-set': 1,
      'backup-conversation': 1,
      'backup-texts': 2,
    });

    final _Phone fresh = await _Phone.make(server, 'phone-b', seed: 2);
    await fresh.engine.sync();
    await fresh.backup.restore((await fresh.backup.sets()).single.id);
    expect(_everything(fresh.platform), _everything(phone.platform));
  });

  test('an item whose texts are all deleted is deleted too', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.backUp();

    phone.platform.texts[1] = <SmsMessage>[
      for (final SmsMessage m in phone.platform.texts[1]!)
        if (m.id > 4) m,
    ];
    await phone.backUp();

    expect((await phone.kinds())['backup-texts'], 1);
    final _Phone fresh = await _Phone.make(server, 'phone-b', seed: 2);
    await fresh.engine.sync();
    expect(
      await fresh.backup.restore((await fresh.backup.sets()).single.id),
      8,
    );
  });

  test('a text that failed and then went out is written again', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: <Conversation>[_conversation(1, _ada)],
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[text(1, 'On my way', box: SmsBox.failed)],
      },
    );
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: platform,
    );
    await phone.backUp();

    platform.texts[1] = <SmsMessage>[text(1, 'On my way', box: SmsBox.sent)];
    expect((await phone.backUp()).changed, isTrue);

    final _Phone fresh = await _Phone.make(server, 'phone-b', seed: 2);
    await fresh.engine.sync();
    await fresh.backup.restore((await fresh.backup.sets()).single.id);
    expect(fresh.platform.texts.values.single.single.box, SmsBox.sent);
  });

  test('drafts, texts on their way and picture messages stay out', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: <Conversation>[_conversation(1, _ada)],
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[
          pictureMessage(5, body: 'A picture'),
          text(4, 'Going out', box: SmsBox.sending),
          text(3, 'Half written', box: SmsBox.draft),
          text(2, 'Hello', box: SmsBox.sent),
        ],
      },
    );
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: platform,
    );

    expect((await phone.backUp()).texts, 1);

    final _Phone fresh = await _Phone.make(server, 'phone-b', seed: 2);
    await fresh.engine.sync();
    await fresh.backup.restore((await fresh.backup.sets()).single.id);
    expect(fresh.platform.texts.values.single.single.body, 'Hello');
  });

  test('very long texts are spread over more items', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: <Conversation>[_conversation(1, _ada)],
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[for (int i = 4; i >= 1; i--) text(i, 'x' * 60 + '$i')],
      },
    );
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: platform,
      chunkChars: 130,
    );
    await phone.backUp();

    // Four texts of 61 letters, at most 130 letters an item: two items.
    expect((await phone.kinds())['backup-texts'], 2);
    final _Phone fresh = await _Phone.make(server, 'phone-b', seed: 2);
    await fresh.engine.sync();
    expect(
      await fresh.backup.restore((await fresh.backup.sets()).single.id),
      4,
    );
    expect(_everything(fresh.platform), _everything(platform));

    // And nothing is written again when nothing changed.
    platform.backupReads.clear();
    expect((await phone.backUp()).changed, isFalse);
    expect(platform.backupReads, isEmpty);
  });

  test('a run that is cut short goes on where it stopped', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.engine.sync();
    phone.setId = await phone.backup.start();

    // The app is closed after the first conversation.
    int asked = 0;
    final BackupOutcome first = await phone.backup.run(
      setId: phone.setId!,
      name: 'Test Phone',
      stop: () => asked++ > 0,
    );
    expect(first.finished, isFalse);
    // Not listed as a backup until a run has finished.
    expect(await phone.backup.sets(), isEmpty);
    await phone.engine.sync();

    // The app opens again: a new backup object, the same items.
    final _Phone again = await _Phone.make(
      server,
      'phone-a',
      platform: phone.platform,
      seed: 3,
    );
    again.setId = phone.setId;
    again.platform.backupReads.clear();
    final BackupOutcome second = await again.backUp();

    expect(second.finished, isTrue);
    expect(second.texts, 12);
    // Ada's texts were done: only Bob's are read.
    expect(again.platform.backupReads, <(int, int, int)>[(2, 20, 21)]);
    expect((await again.kinds())['backup-conversation'], 2);
  });

  test('two phones keep their own backups side by side', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone a = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await a.backUp();
    final _Phone b = await _Phone.make(
      server,
      'phone-b',
      seed: 2,
      platform: FakeSmsPlatform(
        conversations: <Conversation>[_conversation(7, _bob)],
        messages: <int, List<SmsMessage>>{
          7: <SmsMessage>[
            text(1, 'From the other phone', threadId: 7, address: _bob),
          ],
        },
      )..phone = 'Other Phone',
    );
    await b.backUp();
    await a.engine.sync();

    // Each phone sees both, its own first.
    expect(
      <String>[for (final BackupSet s in await a.backup.sets()) s.name],
      <String>['Test Phone', 'Other Phone'],
    );
    expect(
      <String>[for (final BackupSet s in await b.backup.sets()) s.name],
      <String>['Other Phone', 'Test Phone'],
    );
    expect((await a.backup.own())!.texts, 12);
    expect((await b.backup.own())!.texts, 1);

    // A run on one phone leaves the other's backup alone.
    expect((await a.backUp()).changed, isFalse);
    expect((await a.backup.sets()).length, 2);
  });

  test('two phones listing at once keep both lines', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone a = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    final _Phone b = await _Phone.make(
      server,
      'phone-b',
      seed: 2,
      platform: FakeSmsPlatform(
        conversations: <Conversation>[_conversation(7, _bob)],
        messages: <int, List<SmsMessage>>{
          7: <SmsMessage>[text(1, 'Hi', threadId: 7, address: _bob)],
        },
      )..phone = 'Other Phone',
    );

    // Each runs without having seen the other, then both send.
    a.setId = await a.backup.start();
    b.setId = await b.backup.start();
    expect(
      TextBackup.firstPlace(a.setId!),
      isNot(TextBackup.firstPlace(b.setId!)),
    );
    await a.backup.run(setId: a.setId!, name: 'Test Phone');
    await b.backup.run(setId: b.setId!, name: 'Other Phone');
    await a.engine.sync();
    await b.engine.sync();
    await a.engine.sync();

    // Each wrote its own line, in its own item: nothing was written over.
    for (final _Phone phone in <_Phone>[a, b]) {
      expect(
        <String>{for (final BackupSet s in await phone.backup.sets()) s.name},
        <String>{'Test Phone', 'Other Phone'},
      );
    }
  });

  test('two phones that pick the same place at once are both listed', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    // A list with two places, and two phones whose backups start at the
    // same one.
    Future<_Phone> phone(String device, int seed, String name) async {
      final _Phone p = await _Phone.make(
        server,
        device,
        seed: seed,
        places: 2,
        platform: FakeSmsPlatform(
          conversations: <Conversation>[_conversation(7, _bob)],
          messages: <int, List<SmsMessage>>{
            7: <SmsMessage>[text(1, 'Hi', threadId: 7, address: _bob)],
          },
        )..phone = name,
      );
      p.setId = await p.backup.start();
      return p;
    }

    final _Phone a = await phone('phone-a', 1, 'Test Phone');
    late _Phone b;
    for (int seed = 2; ; seed++) {
      b = await phone('phone-b', seed, 'Other Phone');
      if (TextBackup.firstPlace(b.setId!, 2) ==
          TextBackup.firstPlace(a.setId!, 2)) {
        break;
      }
    }

    final BackupOutcome ranA = await a.backup.run(
      setId: a.setId!,
      name: 'Test Phone',
    );
    final BackupOutcome ranB = await b.backup.run(
      setId: b.setId!,
      name: 'Other Phone',
    );
    await a.engine.sync();
    await b.engine.sync();
    await a.engine.sync();

    // Both wrote the same item, and the newer write won: one line is
    // gone.
    expect((await a.backup.sets()).length, 1);

    // Each phone looks once more after sending, as the app does.
    final bool aBack = await a.backup.ensureListed(ranA, 'Test Phone');
    final bool bBack = await b.backup.ensureListed(ranB, 'Other Phone');
    expect(aBack != bBack, isTrue);
    await a.engine.sync();
    await b.engine.sync();
    await a.engine.sync();

    for (final _Phone p in <_Phone>[a, b]) {
      expect(
        <String>{for (final BackupSet s in await p.backup.sets()) s.name},
        <String>{'Test Phone', 'Other Phone'},
      );
      // Nothing more to put back.
      expect(await p.backup.ensureListed(ranA, 'Test Phone'), isFalse);
    }

    // A third backup has no place left, and says so.
    final _Phone c = await phone('phone-c', 50, 'Third Phone');
    await c.engine.sync();
    await expectLater(
      c.backup.run(setId: c.setId!, name: 'Third Phone'),
      throwsA(isA<StateError>()),
    );
  });

  test("a store that doesn't answer never empties the backup", () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final FakeSmsPlatform platform = _phoneWithTexts();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: platform,
    );
    await phone.backUp();
    final int live = server.rows.values
        .where((RemoteItem r) => !r.deleted)
        .length;

    platform.storeBroken = true;
    await expectLater(phone.backUp(), throwsA(isA<StateError>()));
    await phone.engine.sync();

    expect(server.rows.values.where((RemoteItem r) => !r.deleted).length, live);
    platform.storeBroken = false;
    expect((await phone.backUp()).changed, isFalse);
    expect((await phone.backup.sets()).single.texts, 12);
  });

  test('deleting a backup removes all of it; its phone notices', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone a = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await a.backUp();
    final _Phone b = await _Phone.make(server, 'phone-b', seed: 2);
    await b.engine.sync();

    await b.backup.delete(a.setId!);
    await b.engine.sync();

    expect(await b.backup.sets(), isEmpty);
    expect(await b.kinds(), <String, int>{});
    // Every row is a tombstone now.
    expect(server.rows.values.where((RemoteItem r) => !r.deleted), isEmpty);

    // The phone it belonged to finds it gone, and writes nothing.
    final BackupOutcome outcome = await a.backUp();
    expect(outcome.gone, isTrue);
    expect(outcome.changed, isFalse);
    expect(await a.backup.sets(), isEmpty);
  });
}
