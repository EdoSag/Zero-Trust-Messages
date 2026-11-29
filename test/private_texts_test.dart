import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/private/private_texts.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

import 'support/fake_sms_platform.dart';
import 'support/fake_sync_backend.dart';

final Uint8List _dek = Uint8List.fromList(List<int>.generate(32, (i) => i));

const String _user = 'user-1';
const String _ada = '+447700900123';
const String _bob = '+15550111';
final String _adaKey = PhoneNumbers.lookupKey(_ada);

/// One phone signed in to the account: Android's message store, the
/// phone's own encrypted items, and its private conversations.
class _Phone {
  _Phone._(this.platform, this.store, this.engine, this.private, this.clock);

  static Future<_Phone> make(
    FakeSyncBackend server,
    String deviceId, {
    FakeSmsPlatform? platform,
    int chunkTexts = 4,
    int maxSmall = 12,
    int places = PrivateTexts.linePlaces,
    int seed = 1,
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
    final _Clock clock = _Clock();
    return _Phone._(
      p,
      store,
      engine,
      PrivateTexts(
        platform: p,
        store: store,
        engine: engine,
        deviceId: deviceId,
        userId: _user,
        random: Random(seed),
        clock: clock.call,
        chunkTexts: chunkTexts,
        maxSmall: maxSmall,
        places: places,
      ),
      clock,
    );
  }

  final FakeSmsPlatform platform;
  final InMemoryItemStore store;
  final ItemSyncEngine engine;
  final PrivateTexts private;
  final _Clock clock;

  /// What the app does when it is unlocked: fetch, tell the phone who is
  /// private, follow the other phones, move what the phone held back and
  /// what sits in Android's store, send.
  Future<void> run() async {
    await engine.sync();
    await platform.setPrivateNumbers(_user, await private.numbers());
    await private.settle();
    await private.drain();
    await private.sweep(
      kept: () async {
        try {
          return !(await engine.sync()).storageFull;
        } on Object {
          return false;
        }
      },
    );
    await platform.setPrivateNumbers(_user, await private.numbers());
    try {
      await engine.sync();
    } on Object {
      // The account can't be reached.
    }
  }

  Future<void> makePrivate(String address) async {
    await engine.sync();
    await private.add(address);
    await run();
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

  /// A private conversation as (kind, words), oldest first.
  Future<List<String>> conversation(String key) async => <String>[
    for (final PrivateText t in await private.texts(key)) '${t.type} ${t.body}',
  ];

  /// What Android's message store holds for [address], oldest first.
  List<String> inStore(String address) =>
      (<SmsMessage>[
            for (final List<SmsMessage> list in platform.texts.values)
              for (final SmsMessage m in list)
                if (PhoneNumbers.same(m.address, address)) m,
          ]..sort((SmsMessage a, SmsMessage b) => a.date.compareTo(b.date)))
          .map((SmsMessage m) => m.body)
          .toList();
}

/// A clock that moves a second with every look, from noon.
class _Clock {
  DateTime now = DateTime(2026, 11, 29, 12);
  DateTime call() => now = now.add(const Duration(seconds: 1));
}

Conversation _conversation(int threadId, String address) => Conversation(
  threadId: threadId,
  addresses: <String>[address],
  snippet: '',
  date: DateTime(2026, 11, 29),
);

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

void main() {
  test(
    'making a conversation private moves its texts out of Android\'s store',
    () async {
      final FakeSyncBackend server = FakeSyncBackend();
      final _Phone phone = await _Phone.make(
        server,
        'phone-a',
        platform: _phoneWithTexts(),
      );

      await phone.makePrivate(_ada);

      // Ada's texts are gone from where every app could read them; Bob's
      // are untouched.
      expect(phone.inStore(_ada), isEmpty);
      expect(phone.inStore(_bob), <String>['Bob 1', 'Bob 2']);
      expect(phone.platform.threads.map((Conversation c) => c.threadId), <int>[
        2,
      ]);
      expect(phone.platform.privateLists[_user], <String>[_adaKey]);
      // All ten are in the account, in order, each with its kind.
      expect(await phone.conversation(_adaKey), <String>[
        for (int i = 1; i <= 10; i++) '${i.isEven ? 2 : 1} Ada $i',
      ]);
      // In small items: the phone's line, its list, and three of texts.
      expect(await phone.kinds(), <String, int>{
        'private-line': 1,
        'private-set': 1,
        'private-texts': 3,
      });
      // Nothing is left to send.
      expect(await phone.store.dirtyItems(), isEmpty);
      final List<PrivatePerson> people = await phone.private.people();
      expect(people.single.address, _ada);
      expect(people.single.preview, 'Ada 10');
      // Texts that were already on the phone aren't news.
      expect(people.single.unread, isFalse);
    },
  );

  test('a text that arrives while the app is locked waits on the phone, '
      'then moves into the account', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.makePrivate(_ada);

    // Locked: the phone alone decides, from the numbers it was told.
    await phone.platform.receive(_ada, 'Are you there?');
    await phone.platform.receive(_bob, 'Bob 3');

    expect(phone.inStore(_ada), isEmpty);
    expect(phone.inStore(_bob), <String>['Bob 1', 'Bob 2', 'Bob 3']);
    expect(phone.platform.journal, hasLength(1));

    // Unlocked.
    await phone.run();

    expect(phone.platform.journal, isEmpty);
    expect((await phone.conversation(_adaKey)).last, '1 Are you there?');
    PrivatePerson ada = (await phone.private.people()).single;
    expect(ada.preview, 'Are you there?');
    expect(ada.unread, isTrue);
    expect(ada.mine, isFalse);

    await phone.private.markRead(_adaKey);
    ada = (await phone.private.people()).single;
    expect(ada.unread, isFalse);
  });

  test('a text written to a private number is kept with what became of '
      'it', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.makePrivate(_ada);

    // It went out at once.
    expect(await phone.platform.send(_ada, 'On my way'), isTrue);
    await phone.run();
    expect(phone.inStore(_ada), isEmpty);
    expect((await phone.conversation(_adaKey)).last, '2 On my way');

    // The phone's answer comes later, after the text was already kept.
    phone.platform.answersAtOnce = false;
    await phone.platform.send(_ada, 'Running late');
    await phone.run();
    expect((await phone.conversation(_adaKey)).last, '4 Running late');
    phone.platform.answer(phone.platform.privateSent.last, sent: false);
    await phone.run();
    expect((await phone.conversation(_adaKey)).last, '5 Running late');
    final PrivatePerson ada = (await phone.private.people()).single;
    expect(ada.failed, isTrue);
    expect(ada.mine, isTrue);
    expect(ada.unread, isFalse);

    // Each text once, whatever happened to it.
    expect(
      (await phone.conversation(
        _adaKey,
      )).where((String t) => t.endsWith('Running late')),
      hasLength(1),
    );
  });

  test('many small items of one conversation are joined', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: FakeSmsPlatform(),
      maxSmall: 3,
    );
    await phone.makePrivate(_ada);

    // Each text arrives by itself and gets its own item.
    for (int i = 1; i <= 9; i++) {
      await phone.platform.receive(_ada, 'One $i');
      await phone.run();
    }

    expect(await phone.conversation(_adaKey), <String>[
      for (int i = 1; i <= 9; i++) '1 One $i',
    ]);
    // Never more than three items that aren't full, plus the full ones.
    final Map<String, int> kinds = await phone.kinds();
    expect(kinds['private-texts'], lessThanOrEqualTo(5));
    // What the server holds is what the phone holds: the joined items
    // replaced the small ones there too.
    final int live = server.rows.values
        .where((RemoteItem r) => !r.deleted)
        .length;
    expect(live, kinds.values.reduce((int a, int b) => a + b));
  });

  test('a second phone of the account sees the conversation, keeps the '
      'number private, and adds its own texts', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone a = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    final _Phone b = await _Phone.make(
      server,
      'phone-b',
      platform: FakeSmsPlatform(
        conversations: <Conversation>[_conversation(1, _ada)],
        messages: <int, List<SmsMessage>>{
          1: <SmsMessage>[
            text(50, 'Old one on B', date: DateTime(2026, 11, 1)),
          ],
        },
      ),
      seed: 2,
    );
    await a.makePrivate(_ada);

    await b.run();

    // Phone B was told, and moved the text it had with Ada too.
    expect(b.platform.privateLists[_user], <String>[_adaKey]);
    expect(b.inStore(_ada), isEmpty);
    expect((await b.conversation(_adaKey)).first, '1 Old one on B');
    expect(await b.conversation(_adaKey), hasLength(11));

    // A text arrives on B; A sees it after its next run.
    await b.platform.receive(_ada, 'To phone B');
    await b.run();
    await a.run();

    expect((await a.conversation(_adaKey)).last, '1 To phone B');
    expect(await a.conversation(_adaKey), hasLength(12));
    expect((await a.private.people()).single.preview, 'To phone B');
    // Each phone has its own line and its own list.
    final Map<String, int> kinds = await a.kinds();
    expect(kinds['private-line'], 2);
    expect(kinds['private-set'], 2);
  });

  test('taking a conversation out of the private ones puts its texts back '
      'and tells the other phone', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone a = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    final _Phone b = await _Phone.make(server, 'phone-b', seed: 2);
    await a.makePrivate(_ada);
    await b.run();
    await b.platform.receive(_ada, 'To phone B');
    await b.run();
    // A minute later on phone A.
    a.platform.now = a.platform.now.add(const Duration(minutes: 1));
    await a.platform.receive(_ada, 'To phone A');

    await a.engine.sync();
    await a.private.release(_adaKey);
    await a.run();

    // Everything is back in A's message store, B's text and the one A
    // still held back included.
    expect(a.inStore(_ada), <String>[
      for (int i = 1; i <= 10; i++) 'Ada $i',
      'To phone B',
      'To phone A',
    ]);
    expect(a.platform.privateLists[_user], isNull);
    expect(await a.private.people(), isEmpty);
    // Nothing of it is left in the account: the lines and lists only.
    expect((await a.kinds())['private-texts'], isNull);

    // A text Ada sends to phone B before B hears of it is still kept
    // back there, and goes to B's message store when B catches up.
    await b.platform.receive(_ada, 'Late to B');
    expect(b.inStore(_ada), isEmpty);
    await b.run();

    expect(b.platform.privateLists[_user], isNull);
    expect(await b.private.people(), isEmpty);
    expect(b.inStore(_ada), <String>['Late to B']);
    expect(b.platform.journal, isEmpty);
    final int texts = server.rows.entries
        .where(
          (MapEntry<String, RemoteItem> e) =>
              !e.value.deleted && !e.key.contains('/private-'),
        )
        .length;
    expect(texts, 0);

    // New texts from Ada are ordinary texts again.
    await a.platform.receive(_ada, 'Hello again');
    expect(a.inStore(_ada).last, 'Hello again');

    // And she can be made private once more.
    await a.makePrivate(_ada);
    expect(a.inStore(_ada), isEmpty);
    expect(await a.conversation(_adaKey), hasLength(13));
    await b.run();
    expect(b.platform.privateLists[_user], <String>[_adaKey]);
    // The text B put back into its store moves in again.
    expect(b.inStore(_ada), isEmpty);
    expect(await b.conversation(_adaKey), hasLength(14));
  });

  test('taking a conversation out needs the default Messages app: nothing '
      'changes without it', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.makePrivate(_ada);
    phone.platform.isDefault = false;

    await expectLater(
      phone.private.release(_adaKey),
      throwsA(isA<PrivateNeedsDefault>()),
    );

    expect(phone.platform.privateLists[_user], <String>[_adaKey]);
    expect(phone.inStore(_ada), isEmpty);
    expect(await phone.conversation(_adaKey), hasLength(10));
  });

  test('deleting a private conversation deletes it on every phone, and the '
      'number stays private', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone a = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    final _Phone b = await _Phone.make(server, 'phone-b', seed: 2);
    await a.makePrivate(_ada);
    await b.run();
    await b.platform.receive(_ada, 'To phone B');
    await b.run();
    await a.run();
    expect(await a.conversation(_adaKey), hasLength(11));

    await a.private.clear(_adaKey);
    await a.run();
    await b.run();

    for (final _Phone phone in <_Phone>[a, b]) {
      expect(await phone.conversation(_adaKey), isEmpty);
      expect(phone.inStore(_ada), isEmpty);
      expect((await phone.kinds())['private-texts'], isNull);
      final PrivatePerson ada = (await phone.private.people()).single;
      expect(ada.key, _adaKey);
      expect(ada.newest, isNull);
      expect(ada.preview, '');
    }

    // The next text starts the conversation anew.
    await b.platform.receive(_ada, 'Fresh start');
    await b.run();
    await a.run();
    expect(await a.conversation(_adaKey), <String>['1 Fresh start']);
  });

  test('while ZT Messages isn\'t the default app nothing is moved, and '
      'nothing is copied twice', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.makePrivate(_ada);
    phone.platform.isDefault = false;
    // Another app is the default one and saves Ada's texts in the store.
    phone.platform.privateLists.clear();
    await phone.platform.receive(_ada, 'Seen by the other app');
    phone.platform.privateLists[_user] = <String>[_adaKey];

    await phone.run();
    await phone.run();

    expect(phone.inStore(_ada), <String>['Seen by the other app']);
    expect(await phone.conversation(_adaKey), hasLength(10));

    // Default again: the text moves in, once.
    phone.platform.isDefault = true;
    await phone.run();
    await phone.run();

    expect(phone.inStore(_ada), isEmpty);
    expect(await phone.conversation(_adaKey), hasLength(11));
  });

  test('no text leaves Android\'s store before the account has it', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.engine.sync();
    await phone.private.add(_ada);
    await phone.engine.sync();

    // The account's storage is full: the texts are saved on the phone,
    // can't be sent, and so stay in Android's store.
    server.full = true;
    await phone.run();
    await phone.run();

    expect(phone.inStore(_ada), hasLength(10));
    expect(phone.platform.deletedPrivate, isEmpty);

    // Room again: they move, and each is there once.
    server.full = false;
    await phone.run();

    expect(phone.inStore(_ada), isEmpty);
    expect(await phone.conversation(_adaKey), <String>[
      for (int i = 1; i <= 10; i++) '${i.isEven ? 2 : 1} Ada $i',
    ]);
    expect((await phone.kinds())['private-texts'], 3);
  });

  test('a run cut short before the phone lets go of its texts doesn\'t '
      'double them', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _FailingAck platform = _FailingAck();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: platform,
    );
    await phone.makePrivate(_ada);
    await platform.receive(_ada, 'Only once');
    platform.failAcks = 1;

    // Kept in the account's items, but the app is closed before the
    // phone's journal is told.
    await expectLater(phone.private.drain(), throwsStateError);
    expect(platform.journal, hasLength(1));
    await phone.run();

    expect(platform.journal, isEmpty);
    expect(await phone.conversation(_adaKey), <String>['1 Only once']);
  });

  test('a written text that was kept twice still shows what became of '
      'it', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _FailingAck platform = _FailingAck()..answersAtOnce = false;
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: platform,
    );
    await phone.makePrivate(_ada);
    await platform.send(_ada, 'Running late');
    platform.failAcks = 1;

    // Kept, but the app is closed before the phone's journal is told:
    // the phone hands the text over once more.
    await expectLater(phone.private.drain(), throwsStateError);
    await phone.run();
    expect(await phone.conversation(_adaKey), <String>['4 Running late']);

    // It went out. Whichever copy the note lands on, that is what shows.
    platform.answer(platform.privateSent.last, sent: true);
    await phone.run();
    expect(await phone.conversation(_adaKey), <String>['2 Running late']);

    // And that is what goes back into Android's store, once.
    platform.isDefault = true;
    await phone.private.release(_adaKey);
    expect(phone.inStore(_ada), <String>['Running late']);
  });

  test('joining small items leaves one that hasn\'t come down alone', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: FakeSmsPlatform(),
      maxSmall: 3,
    );
    await phone.makePrivate(_ada);
    for (int i = 1; i <= 3; i++) {
      await phone.platform.receive(_ada, 'One $i');
      await phone.run();
    }
    // The same phone with its items only half fetched: its list is
    // there, one of its three items of texts isn't.
    final _Phone half = await _Phone.make(
      server,
      'phone-a',
      platform: phone.platform,
      maxSmall: 3,
      seed: 2,
    );
    String? missing;
    for (final LocalItem item in await phone.store.all()) {
      if (item.json?['kind'] == 'private-texts') {
        missing ??= item.itemId;
        if (item.itemId == missing) continue;
      }
      await half.store.put(item.copyWith(dirty: false));
    }

    // A fourth small item: more than three, so they are joined.
    await half.platform.receive(_ada, 'One 4');
    await half.private.drain();
    expect(await half.store.get(missing!), isNull);
    expect(await half.conversation(_adaKey), hasLength(3));

    // The item that wasn't read was not deleted: when it comes down,
    // every text is there.
    await half.engine.sync();
    expect(server.rows['messages/$missing']!.deleted, isFalse);
    expect(await half.conversation(_adaKey), <String>[
      for (int i = 1; i <= 4; i++) '1 One $i',
    ]);
  });

  test('taking a conversation out leaves another phone\'s item that '
      'hasn\'t come down to that phone', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone first = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await first.makePrivate(_ada);
    // A second phone that fetched the first one's list, and all but one
    // of its items of texts.
    final _Phone second = await _Phone.make(server, 'phone-b', seed: 2);
    String? missing;
    for (final LocalItem item in await first.store.all()) {
      if (item.json?['kind'] == 'private-texts') {
        missing ??= item.itemId;
        if (item.itemId == missing) continue;
      }
      await second.store.put(item.copyWith(dirty: false));
    }
    final int held = (await second.conversation(_adaKey)).length;
    expect(held, lessThan(10));

    second.platform.isDefault = true;
    await second.private.release(_adaKey);
    await second.engine.sync();

    // It put back what it could read, and only deleted that.
    expect(second.inStore(_ada), hasLength(held));
    expect(server.rows['messages/$missing']!.deleted, isFalse);

    // The first phone follows: the texts nobody else read go back into
    // its own store, and only then leave the account.
    await first.run();
    expect(first.inStore(_ada), hasLength(10 - held));
    expect(server.rows['messages/$missing']!.deleted, isTrue);
    expect(await first.private.numbers(), isEmpty);
  });

  test('two phones that pick the same place at once are both found', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    // With one place more than phones, and both starting at the same
    // one.
    final _Phone a = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
      places: 2,
    );
    final _Phone b = await _Phone.make(server, 'phone-c', seed: 2, places: 2);
    // Neither has heard of the other.
    await a.private.add(_ada);
    await b.private.add(_bob);
    await a.engine.sync();
    await b.engine.sync();

    for (int round = 0; round < 3; round++) {
      await a.run();
      await b.run();
    }

    for (final _Phone phone in <_Phone>[a, b]) {
      expect((await phone.kinds())['private-line'], 2);
      expect(
        (await phone.private.people()).map((PrivatePerson p) => p.address),
        unorderedEquals(<String>[_ada, _bob]),
      );
    }
  });

  test('an item that hasn\'t come down yet is not taken for a deleted '
      'one', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(
      server,
      'phone-a',
      platform: _phoneWithTexts(),
    );
    await phone.makePrivate(_ada);
    // The same phone with its items only half fetched: its list is
    // there, one item of texts isn't yet.
    final _Phone half = await _Phone.make(
      server,
      'phone-a',
      platform: phone.platform,
    );
    String? missing;
    for (final LocalItem item in await phone.store.all()) {
      if (item.json?['kind'] == 'private-texts') {
        missing ??= item.itemId;
        if (item.itemId == missing) continue;
      }
      await half.store.put(item.copyWith(dirty: false));
    }

    await half.private.settle();
    expect(await half.conversation(_adaKey), hasLength(lessThan(10)));

    // The rest arrives: everything is there, nothing was forgotten.
    await half.run();
    expect(await half.conversation(_adaKey), hasLength(10));
  });

  test('nothing is decided before the account was fetched once', () async {
    final FakeSyncBackend server = FakeSyncBackend();
    final _Phone phone = await _Phone.make(server, 'phone-a');
    expect(await phone.private.everFetched(), isFalse);
    server.offline = true;
    await expectLater(phone.engine.sync(), throwsStateError);
    expect(await phone.private.everFetched(), isFalse);
    server.offline = false;
    await phone.engine.sync();
    expect(await phone.private.everFetched(), isTrue);
  });
}

/// A phone whose journal can't be told, a number of times, that its
/// lines were kept: the app was closed at that moment.
class _FailingAck extends FakeSmsPlatform {
  int failAcks = 0;

  @override
  Future<void> ackPrivate(List<int> seqs) {
    if (failAcks > 0) {
      failAcks--;
      throw StateError('closed');
    }
    return super.ackPrivate(seqs);
  }
}
