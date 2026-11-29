import 'dart:math';

import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

/// One text of a private conversation.
class PrivateText {
  const PrivateText({
    required this.address,
    required this.body,
    required this.date,
    required this.type,
    this.dateSent = 0,
    this.id = '',
  });

  /// Given on the phone to a text that arrived or was written while its
  /// conversation was private; '' for one moved out of Android's message
  /// store.
  final String id;
  final String address;
  final String body;

  /// Milliseconds since 1970.
  final int date;
  final int dateSent;

  /// Android's kind: 1 came in, 2 went out, 4 on its way, 5 didn't go
  /// out.
  final int type;

  bool get mine => type != 1;

  /// What makes two copies of one text the same text.
  String get same => id.isNotEmpty ? 'i:$id' : '$date|$type|$body';

  int get _chars => body.length + 48;

  PrivateText withType(int type) => PrivateText(
    id: id,
    address: address,
    body: body,
    date: date,
    dateSent: dateSent,
    type: type,
  );

  /// As Android's message store takes it. A text whose outcome was never
  /// heard goes back as sent.
  BackupText toStore() => BackupText(
    address: address,
    body: body,
    date: date,
    dateSent: dateSent,
    type: type == 4 ? 2 : type,
  );

  static PrivateText? fromJson(Object? json, String address) {
    if (json is! Map) return null;
    final Object? date = json['d'];
    final Object? body = json['b'];
    if (date is! num || body is! String) return null;
    return PrivateText(
      id: json['i'] as String? ?? '',
      address: json['a'] as String? ?? address,
      body: body,
      date: date.toInt(),
      dateSent: (json['s'] as num?)?.toInt() ?? 0,
      type: (json['t'] as num?)?.toInt() ?? 1,
    );
  }

  /// [address] is who the conversation is with: a text only carries its
  /// own when that is spelled differently.
  Map<String, Object?> toJson(String address) => <String, Object?>{
    'd': date,
    't': type,
    'b': body,
    if (dateSent > 0) 's': dateSent,
    if (this.address != address && this.address.isNotEmpty) 'a': this.address,
    if (id.isNotEmpty) 'i': id,
  };
}

/// A private conversation, as the list of them shows it.
class PrivatePerson {
  const PrivatePerson({
    required this.key,
    required this.address,
    this.newest,
    this.preview = '',
    this.mine = false,
    this.failed = false,
    this.unread = false,
  });

  /// The number's key (`PhoneNumbers.lookupKey`).
  final String key;
  final String address;

  /// When its newest text was written; null while it has none.
  final DateTime? newest;

  /// The start of its newest text.
  final String preview;

  /// The newest text was written here.
  final bool mine;

  /// The newest text didn't go out.
  final bool failed;
  final bool unread;
}

/// Android refused: ZT Messages isn't the default Messages app, and only
/// that app may write or delete texts.
class PrivateNeedsDefault implements Exception {
  const PrivateNeedsDefault();
}

/// The account has private conversations on too many phones.
class PrivateTooManyPhones implements Exception {
  const PrivateTooManyPhones();
}

/// Private conversations: the texts of the people marked private live in
/// the account's encrypted items, and not in Android's message store.
///
/// Texts that can never be fetched again live here, and two phones of one
/// account may write at the same moment, where the newest write of an
/// item wins. So nothing here is ever written by two phones:
///
/// - Every phone has its own list (`private-set-<phone>`): who it marked
///   private and which items hold its texts. Only that phone writes it.
/// - A phone's texts are in items with random ids that only it writes,
///   and a written item's texts never change (only whether one went
///   out). New texts go into new items; small items are joined into
///   bigger ones by their own phone.
/// - A small line per phone (`private-00` and so on) lets the other
///   phones find its list.
///
/// A conversation is what all phones hold for a number, read together.
/// Taking a number out of the private ones, or deleting its texts, is a
/// dated note in the phone's own list that the others follow.
class PrivateTexts {
  PrivateTexts({
    required this.platform,
    required this.store,
    required this.engine,
    required this.deviceId,
    required this.userId,
    Random? random,
    DateTime Function()? clock,
    this.chunkTexts = 200,
    this.chunkChars = 200000,
    this.maxSmall = 12,
    this.places = linePlaces,
  }) : _random = random ?? Random.secure(),
       _clock = clock ?? DateTime.now;

  final SmsPlatform platform;
  final LocalItemStore store;
  final ItemSyncEngine engine;
  final String deviceId;

  /// The account: the phone holds private texts per account.
  final String userId;
  final Random _random;
  final DateTime Function() _clock;

  /// The most texts, and the most characters, one item holds.
  final int chunkTexts;
  final int chunkChars;

  /// How many items that aren't full a conversation may have on this
  /// phone before they are joined.
  final int maxSmall;

  /// How many phones of one account can have private conversations.
  final int places;

  static const int linePlaces = 16;
  static const String _kindLine = 'private-line';
  static const String _kindSet = 'private-set';
  static const String _kindTexts = 'private-texts';

  /// How much of the newest text the list keeps to show.
  static const int _previewChars = 140;

  /// A written text nothing is known of yet (Android's "outbox").
  static const int _waiting = 4;

  /// The id of the item that holds the line in [place].
  static String placeId(int place) =>
      'private-${place.toString().padLeft(2, '0')}';

  /// The id of a phone's own list.
  static String setId(String deviceId) {
    final String clean = deviceId.replaceAll(RegExp('[^A-Za-z0-9_-]'), '');
    return 'private-set-${clean.length > 120 ? clean.substring(0, 120) : clean}';
  }

  String _newId() {
    const String hex = '0123456789abcdef';
    return String.fromCharCodes(<int>[
      for (int i = 0; i < 32; i++) hex.codeUnitAt(_random.nextInt(16)),
    ]);
  }

  int get _now => _clock().millisecondsSinceEpoch;

  Future<Map<String, Object?>?> _json(String id) async {
    final LocalItem? item = await store.get(id);
    if (item == null || item.deleted) return null;
    return item.json;
  }

  /// Whether this phone's copy of the account's items was ever fetched.
  /// Until then "no private numbers" only means "not known yet", and
  /// nothing may be decided from it.
  Future<bool> everFetched() async {
    final Object s = store;
    if (s is PullCheckpoint) return await s.lastPullCompletedAt() != null;
    return await store.lastPulledAt() != null;
  }

  /// What every phone of the account wrote down, this phone's part
  /// first.
  Future<_View> _view() async {
    final Set<String> devices = <String>{deviceId};
    for (int place = 0; place < places; place++) {
      final Map<String, Object?>? line = await _json(placeId(place));
      final Object? device = line?['device'];
      if (line?['kind'] == _kindLine && device is String) devices.add(device);
    }
    _Set? own;
    final List<_Set> others = <_Set>[];
    for (final String device in devices) {
      final _Set? set = _Set.fromJson(await _json(setId(device)));
      if (device == deviceId) {
        own = set;
      } else if (set != null) {
        others.add(set);
      }
    }
    return _View(own ?? _Set(), others);
  }

  /// Whether this phone's line was seen or written since the app was
  /// unlocked.
  bool _listed = false;

  Future<void> _saveOwn(_Set own) async {
    await engine.save(setId(deviceId), own.toJson(deviceId));
    // A list the other phones can't find would hide its texts from them.
    if (!_listed) await ensureListed();
  }

  /// Writes this phone's line when it has a list and no line, and says
  /// whether it had to.
  ///
  /// Two phones that write their first line in the same moment can pick
  /// the same free place. The newer write wins and the other line is
  /// gone, with that phone's list and texts whole but out of the other
  /// phones' sight. Called on every run, after fetching what the others
  /// wrote, this finds the line gone and writes it in another place.
  Future<bool> ensureListed() async {
    if (await _json(setId(deviceId)) == null) return false;
    final Set<int> taken = <int>{};
    for (int place = 0; place < places; place++) {
      final Map<String, Object?>? line = await _json(placeId(place));
      if (line == null) continue;
      if (line['kind'] == _kindLine && line['device'] == deviceId) {
        _listed = true;
        return false;
      }
      taken.add(place);
    }
    int first = 0;
    for (final int unit in deviceId.codeUnits) {
      first = (first * 31 + unit) & 0x7fffffff;
    }
    for (int step = 0; step < places; step++) {
      final int place = (first + step) % places;
      if (taken.contains(place)) continue;
      await engine.save(placeId(place), <String, Object?>{
        'kind': _kindLine,
        'device': deviceId,
      });
      _listed = true;
      return true;
    }
    throw const PrivateTooManyPhones();
  }

  /// The keys of the numbers that are private now, for the phone to keep
  /// their texts out of Android's message store.
  Future<List<String>> numbers() async => (await _view()).keys.toList()..sort();

  /// The private conversations, the one with the newest text first.
  Future<List<PrivatePerson>> people() async {
    final _View view = await _view();
    final List<PrivatePerson> people = <PrivatePerson>[];
    for (final String key in view.keys) {
      final int cleared = view.cleared(key);
      Map<String, Object?>? top;
      for (final _Set set in view.all) {
        final Map<String, Object?>? t = set.people[key]?.top;
        if (t == null || _date(t) <= cleared) continue;
        if (top == null || _date(t) > _date(top)) top = t;
      }
      final int type = (top?['t'] as num?)?.toInt() ?? 1;
      people.add(
        PrivatePerson(
          key: key,
          address: view.address(key),
          newest: top == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(_date(top)),
          preview: top?['b'] as String? ?? '',
          mine: type != 1,
          failed: type == 5,
          unread: top != null && type == 1 && _date(top) > view.read(key),
        ),
      );
    }
    final DateTime never = DateTime.fromMillisecondsSinceEpoch(0);
    people.sort((PrivatePerson a, PrivatePerson b) {
      final int byTime = (b.newest ?? never).compareTo(a.newest ?? never);
      return byTime != 0 ? byTime : a.key.compareTo(b.key);
    });
    return people;
  }

  /// Oldest first; texts of the same moment always in the same order.
  static int _byTime(PrivateText a, PrivateText b) {
    final int byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.same.compareTo(b.same);
  }

  static int _date(Map<String, Object?> top) =>
      (top['d'] as num?)?.toInt() ?? 0;

  /// A private conversation's texts from every phone, oldest first.
  Future<List<PrivateText>> texts(String key) async {
    final _View view = await _view();
    final int cleared = view.cleared(key);
    final List<PrivateText> all = <PrivateText>[];
    for (final _Set set in view.all) {
      final _Person? person = set.people[key];
      if (person == null) continue;
      all.addAll(await _read(key, person));
    }
    return _unique(all, cleared);
  }

  /// One of each text written after [cleared], oldest first.
  ///
  /// A text can be kept twice: the app was stopped after it saved what
  /// the phone held back and before it told the phone so, and the phone
  /// handed it over again. What became of a written text is then noted on
  /// one copy only, so of two copies the one that knows wins. Otherwise a
  /// text that went out would go on showing as waiting, and then as not
  /// sent.
  static List<PrivateText> _unique(Iterable<PrivateText> texts, int cleared) {
    final Map<String, PrivateText> one = <String, PrivateText>{};
    for (final PrivateText t in texts) {
      if (t.date <= cleared) continue;
      final PrivateText? before = one[t.same];
      if (before == null || (before.type == _waiting && t.type != _waiting)) {
        one[t.same] = t;
      }
    }
    return one.values.toList()..sort(_byTime);
  }

  /// Whether this phone holds the item [id]: it was read here, and wasn't
  /// deleted. Nothing may be decided about one that isn't held. It may be
  /// on its way down still, with texts no phone has put anywhere else.
  Future<bool> _holds(String id) async => await _json(id) != null;

  /// The texts in the items [person] lists, in no order.
  Future<List<PrivateText>> _read(String key, _Person person) async {
    final List<PrivateText> out = <PrivateText>[];
    for (final _Item item in person.items) {
      final Map<String, Object?>? json = await _json(item.id);
      if (json == null || json['kind'] != _kindTexts || json['key'] != key) {
        continue;
      }
      final Object? texts = json['texts'];
      if (texts is! List) continue;
      for (final Object? t in texts) {
        final PrivateText? text = PrivateText.fromJson(t, person.address);
        if (text != null) out.add(text);
      }
    }
    return out;
  }

  /// Makes the conversation with [address] private and returns its key.
  /// Its texts leave Android's message store with the next [sweep], and
  /// new ones never get there once the phone has [numbers].
  Future<String> add(String address) async {
    final String key = PhoneNumbers.lookupKey(address);
    if (key.isEmpty) throw ArgumentError.value(address, 'address');
    final _View view = await _view();
    final _Set own = view.own;
    final _Person person = own.people.putIfAbsent(
      key,
      () => _Person(address: address.trim()),
    );
    // Later than any note that took it out, whatever the clocks say.
    person.since = max(_now, view.removed(key) + 1);
    own.removed.remove(key);
    await _saveOwn(own);
    return key;
  }

  /// Moves what the phone holds in its journal (texts that arrived or
  /// were written, and what became of the written ones) into this
  /// phone's items. True when there was something.
  Future<bool> drain() async {
    bool any = false;
    for (int round = 0; round < 100; round++) {
      final List<PrivateEntry> entries = await platform.privateJournal(userId);
      if (entries.isEmpty) break;
      await _take(entries);
      // Only now: a text leaves the phone's journal once it is kept.
      await platform.ackPrivate(<int>[
        for (final PrivateEntry e in entries) e.seq,
      ]);
      any = true;
    }
    return any;
  }

  Future<void> _take(List<PrivateEntry> entries) async {
    final _View view = await _view();
    final _Set own = view.own;
    final Set<String> keys = view.keys;
    final Map<String, List<PrivateText>> fresh = <String, List<PrivateText>>{};
    final Map<String, int> seenUntil = <String, int>{};
    final Map<String, int> outcomes = <String, int>{};
    for (final PrivateEntry e in entries) {
      final String? of = e.of;
      if (of != null) {
        outcomes[of] = e.type;
        continue;
      }
      final String key = PhoneNumbers.lookupKey(e.address);
      if (key.isEmpty) continue;
      (fresh[key] ??= <PrivateText>[]).add(
        PrivateText(
          id: e.id,
          address: e.address,
          body: e.body,
          date: e.date,
          dateSent: e.dateSent,
          type: e.type,
        ),
      );
      // From a blocked number: kept, but not news.
      if (e.type == 1 && e.read) {
        seenUntil[key] = max(seenUntil[key] ?? 0, e.date);
      }
    }
    // What became of a text that is in this very batch.
    for (final List<PrivateText> list in fresh.values) {
      for (int i = 0; i < list.length; i++) {
        final int? type = outcomes.remove(list[i].id);
        if (type != null) list[i] = list[i].withType(type);
      }
    }
    for (final MapEntry<String, List<PrivateText>> e in fresh.entries) {
      final List<PrivateText> list = e.value;
      if (!keys.contains(e.key)) {
        // Taken out of the private ones on another phone while this one
        // was locked: its texts go where every other text is.
        if (!await _putBack(list.first.address, list)) {
          throw const PrivateNeedsDefault();
        }
        continue;
      }
      final _Person person = await _append(
        view,
        e.key,
        list.first.address,
        list,
      );
      for (final PrivateText t in list) {
        if (t.type == _waiting && t.id.isNotEmpty) own.open[t.id] = e.key;
      }
      person.read = max(person.read, seenUntil[e.key] ?? 0);
    }
    // What became of a text kept earlier.
    for (final MapEntry<String, int> e in outcomes.entries) {
      final String? key = own.open.remove(e.key);
      if (key != null) await _setType(own, key, e.key, e.value);
    }
    await _saveOwn(own);
  }

  /// Moves the texts of private numbers that sit in Android's message
  /// store into this phone's items: the ones from before a number became
  /// private, and any that got in while ZT Messages wasn't the default
  /// Messages app.
  ///
  /// A text is taken out of Android's store only after it is saved here
  /// and [kept] says yes: the caller sends what was saved to the account
  /// there, so nothing leaves the store before the account has it. When
  /// [kept] says no, the texts stay in the store, and the next sweep
  /// finds them already saved and doesn't save them twice.
  ///
  /// Returns how many moved, and whether none are left.
  Future<({int moved, bool complete})> sweep({
    Future<bool> Function()? kept,
    void Function(int moved)? progress,
  }) async {
    // Only the default Messages app may delete.
    if (!await platform.isDefaultSmsApp()) return (moved: 0, complete: false);
    int moved = 0;
    for (int round = 0; round < 1000; round++) {
      final List<({String key, BackupText text})> stray = await platform
          .privateStray(userId);
      if (stray.isEmpty) break;
      final _View view = await _view();
      final Set<String> keys = view.keys;
      final Map<String, List<PrivateText>> byKey =
          <String, List<PrivateText>>{};
      final List<int> ids = <int>[];
      for (final ({String key, BackupText text}) s in stray) {
        if (!keys.contains(s.key)) continue;
        (byKey[s.key] ??= <PrivateText>[]).add(
          PrivateText(
            address: s.text.address,
            body: s.text.body,
            date: s.text.date,
            dateSent: s.text.dateSent,
            type: s.text.type,
          ),
        );
        ids.add(s.text.id);
      }
      if (ids.isEmpty) break;
      for (final MapEntry<String, List<PrivateText>> e in byKey.entries) {
        // Not the ones a sweep that was cut short already saved.
        final _Person? before = view.own.people[e.key];
        final Set<String> seen = <String>{
          if (before != null)
            for (final PrivateText t in await _read(e.key, before)) t.same,
        };
        final List<PrivateText> fresh = <PrivateText>[
          for (final PrivateText t in e.value)
            if (seen.add(t.same)) t,
        ];
        if (fresh.isEmpty) continue;
        final _Person person = await _append(
          view,
          e.key,
          fresh.first.address,
          fresh,
        );
        // Texts that were already on the phone aren't news.
        for (final PrivateText t in fresh) {
          person.read = max(person.read, t.date);
        }
      }
      await _saveOwn(view.own);
      if (kept != null && !await kept()) return (moved: moved, complete: false);
      if (await platform.deletePrivateTexts(ids) <= 0) {
        return (moved: moved, complete: false);
      }
      moved += ids.length;
      progress?.call(moved);
    }
    return (moved: moved, complete: true);
  }

  /// [texts] cut into parts that each fit one item.
  List<List<PrivateText>> _parts(List<PrivateText> texts) {
    final List<List<PrivateText>> parts = <List<PrivateText>>[];
    List<PrivateText> part = <PrivateText>[];
    int chars = 0;
    for (final PrivateText t in texts) {
      if (part.isNotEmpty &&
          (part.length >= chunkTexts || chars + t._chars > chunkChars)) {
        parts.add(part);
        part = <PrivateText>[];
        chars = 0;
      }
      part.add(t);
      chars += t._chars;
    }
    if (part.isNotEmpty) parts.add(part);
    return parts;
  }

  Future<void> _saveItem(
    String id,
    String key,
    _Person person,
    List<PrivateText> texts,
  ) => engine.save(id, <String, Object?>{
    'kind': _kindTexts,
    'key': key,
    'texts': <Object?>[
      for (final PrivateText t in texts) t.toJson(person.address),
    ],
  });

  /// Keeps [texts] in new items of this phone's. The caller saves the
  /// phone's list once more when it is done with it.
  Future<_Person> _append(
    _View view,
    String key,
    String address,
    List<PrivateText> texts,
  ) async {
    final _Set own = view.own;
    final _Person person = own.people.putIfAbsent(
      key,
      () => _Person(address: address.trim(), since: view.since(key)),
    );
    for (final List<PrivateText> part in _parts(texts)) {
      final String id = _newId();
      // Listed before it is written, so texts are never left in an item
      // nothing points to when the app is closed halfway.
      person.items.add(_Item(id, part.length));
      await _saveOwn(own);
      await _saveItem(id, key, person, part);
    }
    for (final PrivateText t in texts) {
      final Map<String, Object?>? top = person.top;
      if (top == null || t.date >= _date(top)) person.top = _top(t);
    }
    final int small = person.items
        .where((_Item i) => i.texts < chunkTexts)
        .length;
    if (small > maxSmall) await _join(own, key, view.cleared(key));
    return person;
  }

  static Map<String, Object?> _top(PrivateText t) => <String, Object?>{
    'd': t.date,
    't': t.type,
    'b': t.body.length > _previewChars
        ? t.body.substring(0, _previewChars)
        : t.body,
    if (t.id.isNotEmpty) 'i': t.id,
  };

  /// Joins this phone's small items of a conversation into full ones.
  Future<void> _join(_Set own, String key, int cleared) async {
    final _Person? person = own.people[key];
    if (person == null) return;
    // Only items this phone holds: one that isn't here (a fetch that was
    // cut short, an item that couldn't be read) stays listed as it is,
    // or its texts would be deleted without ever being copied.
    final List<_Item> small = <_Item>[
      for (final _Item i in person.items)
        if (i.texts < chunkTexts && await _holds(i.id)) i,
    ];
    if (small.length < 2) return;
    final List<PrivateText> texts = _unique(
      await _read(key, _Person(address: person.address)..items.addAll(small)),
      cleared,
    );
    final List<List<PrivateText>> parts = _parts(texts);
    final List<_Item> joined = <_Item>[
      for (final List<PrivateText> part in parts) _Item(_newId(), part.length),
    ];
    // The new items are listed and written before the old ones are taken
    // off the list and deleted: at no moment is a text out of the list.
    person.items.addAll(joined);
    await _saveOwn(own);
    for (int i = 0; i < parts.length; i++) {
      await _saveItem(joined[i].id, key, person, parts[i]);
    }
    final Set<String> old = <String>{for (final _Item i in small) i.id};
    person.items.removeWhere((_Item i) => old.contains(i.id));
    await _saveOwn(own);
    for (final String id in old) {
      await engine.delete(id);
    }
  }

  /// Writes down what became of the text [id]: it went out (2) or it
  /// didn't (5).
  Future<void> _setType(_Set own, String key, String id, int type) async {
    final _Person? person = own.people[key];
    if (person == null) return;
    for (final _Item item in person.items.reversed) {
      final Map<String, Object?>? json = await _json(item.id);
      final Object? texts = json?['texts'];
      if (json == null || texts is! List) continue;
      final int at = texts.indexWhere((Object? t) => t is Map && t['i'] == id);
      if (at < 0) continue;
      final List<Object?> changed = List<Object?>.of(texts);
      changed[at] = <String, Object?>{
        ...(texts[at] as Map).cast<String, Object?>(),
        't': type,
      };
      await engine.save(item.id, <String, Object?>{...json, 'texts': changed});
      break;
    }
    final Map<String, Object?>? top = person.top;
    if (top != null && top['i'] == id) {
      person.top = <String, Object?>{...top, 't': type};
    }
  }

  /// Writes [texts] into Android's message store. False when it refused.
  Future<bool> _putBack(String address, List<PrivateText> texts) async {
    const int step = SmsPlatform.maxBackupTexts;
    for (int i = 0; i < texts.length; i += step) {
      final int n = await platform.restoreTexts(
        <String>[address],
        <BackupText>[
          for (final PrivateText t in texts.skip(i).take(step)) t.toStore(),
        ],
      );
      if (n < 0) return false;
    }
    return true;
  }

  /// The conversation was opened: its texts are read.
  Future<void> markRead(String key) async {
    final _View view = await _view();
    int newest = 0;
    for (final _Set set in view.all) {
      final Map<String, Object?>? top = set.people[key]?.top;
      if (top != null) newest = max(newest, _date(top));
    }
    if (newest <= view.read(key)) return;
    final _Set own = view.own;
    final _Person person = own.people.putIfAbsent(
      key,
      () => _Person(address: view.address(key), since: view.since(key)),
    );
    person.read = newest;
    await _saveOwn(own);
  }

  /// Every item of [key]'s texts, on any phone, as this phone knows them.
  /// The items of a conversation, from every phone, that this phone
  /// holds. Only these may be deleted from here: an item that isn't held
  /// was never read, so its texts weren't shown or put back, and its own
  /// phone deals with it when it follows the note this phone leaves.
  Future<List<String>> _heldOf(_View view, String key) async => <String>[
    for (final _Set set in view.all)
      for (final _Item i in set.people[key]?.items ?? const <_Item>[])
        if (await _holds(i.id)) i.id,
  ];

  /// Deletes a private conversation's texts for good, on every phone.
  /// The number stays private.
  ///
  /// Another phone's items can be deleted from here, because a written
  /// item's texts never change: nothing can have been added to one
  /// since this phone last saw it.
  Future<void> clear(String key) async {
    final _View view = await _view();
    final _Set own = view.own;
    int newest = _now;
    for (final _Set set in view.all) {
      final Map<String, Object?>? top = set.people[key]?.top;
      if (top != null) newest = max(newest, _date(top));
    }
    final List<String> items = await _heldOf(view, key);
    final _Person person = own.people.putIfAbsent(
      key,
      () => _Person(address: view.address(key), since: view.since(key)),
    );
    // The note the other phones follow: nothing older than this is
    // shown or kept.
    person.cleared = newest;
    person.done = newest;
    final Set<String> gone = items.toSet();
    person.items.removeWhere((_Item i) => gone.contains(i.id));
    person.top = null;
    own.open.removeWhere((String _, String k) => k == key);
    await _saveOwn(own);
    for (final String id in items) {
      await engine.delete(id);
    }
  }

  /// Takes [key] out of the private ones: its texts go back into
  /// Android's message store on this phone, and leave the account.
  /// Throws [PrivateNeedsDefault] when Android won't take them; nothing
  /// has changed then.
  Future<void> release(String key) async {
    await drain();
    final _View view = await _view();
    if (!view.keys.contains(key)) return;
    if (!await platform.isDefaultSmsApp()) throw const PrivateNeedsDefault();
    final String address = view.address(key);
    final List<PrivateText> all = await texts(key);
    final List<String> items = await _heldOf(view, key);
    // First the phone stops holding its texts back, or the ones put back
    // would be taken for strays and moved in again.
    final Set<String> keys = view.keys;
    await platform.setPrivateNumbers(
      userId,
      (keys.toList()..remove(key))..sort(),
    );
    if (!await _putBack(address, all)) {
      await platform.setPrivateNumbers(userId, keys.toList()..sort());
      throw const PrivateNeedsDefault();
    }
    final _Set own = view.own;
    // The note the other phones follow, later than every note that made
    // it private, whatever the clocks say.
    own.removed[key] = max(_now, view.since(key));
    own.people.remove(key);
    own.open.removeWhere((String _, String k) => k == key);
    await _saveOwn(own);
    for (final String id in items) {
      await engine.delete(id);
    }
  }

  /// Follows what other phones of the account did since the last look:
  /// forgets items they deleted, drops texts they cleared, and gives up
  /// a number they took out of the private ones (the texts this phone
  /// still holds for it go back into its Android message store). Also
  /// [ensureListed]. True when something was written.
  Future<bool> settle() async {
    final _View view = await _view();
    final _Set own = view.own;
    bool changed = false;
    for (final String key in own.people.keys.toList()) {
      final _Person person = own.people[key]!;
      // Items deleted from another phone. Only ones known to be deleted:
      // an item that simply isn't here may still be on its way down.
      final int before = person.items.length;
      final List<_Item> kept = <_Item>[];
      for (final _Item item in person.items) {
        final LocalItem? local = await store.get(item.id);
        if (local == null || !local.deleted) kept.add(item);
      }
      if (kept.length != before) {
        person.items
          ..clear()
          ..addAll(kept);
        changed = true;
      }

      final int cleared = view.cleared(key);
      if (cleared > person.done) {
        await _dropCleared(key, person, cleared);
        person.done = cleared;
        changed = true;
      }

      if (view.removed(key) >= view.since(key)) {
        if (person.items.isNotEmpty) {
          final List<PrivateText> mine = _unique(
            await _read(key, person),
            cleared,
          );
          // Not the default Messages app: tried again on a later run.
          if (!await platform.isDefaultSmsApp()) continue;
          if (!await _putBack(person.address, mine)) continue;
          for (final _Item item in person.items) {
            // Not one whose texts weren't read, and so weren't put back.
            if (await _holds(item.id)) await engine.delete(item.id);
          }
        }
        own.people.remove(key);
        own.open.removeWhere((String _, String k) => k == key);
        changed = true;
      }
    }
    if (changed) await _saveOwn(own);
    final bool listed = await ensureListed();
    return changed || listed;
  }

  /// Takes the texts written before [cleared] out of this phone's items.
  Future<void> _dropCleared(String key, _Person person, int cleared) async {
    final Map<String, Object?>? top = person.top;
    if (top != null && _date(top) <= cleared) person.top = null;
    for (final _Item item in person.items.toList()) {
      final List<PrivateText> texts = await _read(
        key,
        _Person(address: person.address)..items.add(item),
      );
      final List<PrivateText> left = <PrivateText>[
        for (final PrivateText t in texts)
          if (t.date > cleared) t,
      ];
      if (left.length == texts.length) continue;
      person.items.remove(item);
      if (left.isEmpty) {
        await engine.delete(item.id);
      } else {
        person.items.add(_Item(item.id, left.length));
        await _saveItem(item.id, key, person, left);
      }
    }
  }
}

/// One item of texts, as a phone's list names it.
class _Item {
  _Item(this.id, this.texts);
  final String id;

  /// How many texts it holds.
  final int texts;
}

/// What one phone wrote down about one private number.
class _Person {
  _Person({required this.address, this.since = 0});

  String address;

  /// When it was last made private from this phone.
  int since;

  /// Texts up to this moment were read on this phone.
  int read = 0;

  /// Texts up to this moment were deleted from this phone, for every
  /// phone.
  int cleared = 0;

  /// The newest clearing, from any phone, this phone already followed.
  int done = 0;
  final List<_Item> items = <_Item>[];

  /// This phone's newest text: `d` when, `t` its kind, `b` how it
  /// starts, `i` its id.
  Map<String, Object?>? top;

  static _Person? fromJson(Object? json) {
    if (json is! Map) return null;
    final _Person p = _Person(
      address: json['a'] as String? ?? '',
      since: (json['since'] as num?)?.toInt() ?? 0,
    );
    p.read = (json['read'] as num?)?.toInt() ?? 0;
    p.cleared = (json['cleared'] as num?)?.toInt() ?? 0;
    p.done = (json['done'] as num?)?.toInt() ?? 0;
    final Object? items = json['items'];
    if (items is List) {
      for (final Object? i in items) {
        if (i is List && i.length == 2 && i[0] is String && i[1] is num) {
          p.items.add(_Item(i[0] as String, (i[1] as num).toInt()));
        }
      }
    }
    final Object? top = json['top'];
    if (top is Map) p.top = top.cast<String, Object?>();
    return p;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'a': address,
    'since': since,
    if (read > 0) 'read': read,
    if (cleared > 0) 'cleared': cleared,
    if (done > 0) 'done': done,
    'items': <Object?>[
      for (final _Item i in items) <Object?>[i.id, i.texts],
    ],
    if (top != null) 'top': top,
  };
}

/// One phone's list: the numbers it marked private with the items that
/// hold their texts, and the numbers it took out of the private ones.
class _Set {
  final Map<String, _Person> people = <String, _Person>{};

  /// Number key to when this phone took it out of the private ones.
  final Map<String, int> removed = <String, int>{};

  /// Texts handed to the phone whose outcome isn't known yet: text id to
  /// number key.
  final Map<String, String> open = <String, String>{};

  static _Set? fromJson(Map<String, Object?>? json) {
    if (json == null || json['kind'] != PrivateTexts._kindSet) return null;
    final _Set set = _Set();
    final Object? people = json['people'];
    if (people is Map) {
      for (final MapEntry<Object?, Object?> e in people.entries) {
        final _Person? p = _Person.fromJson(e.value);
        if (e.key is String && p != null) set.people[e.key! as String] = p;
      }
    }
    final Object? removed = json['removed'];
    if (removed is Map) {
      for (final MapEntry<Object?, Object?> e in removed.entries) {
        if (e.key is String && e.value is num) {
          set.removed[e.key! as String] = (e.value! as num).toInt();
        }
      }
    }
    final Object? open = json['open'];
    if (open is Map) {
      for (final MapEntry<Object?, Object?> e in open.entries) {
        if (e.key is String && e.value is String) {
          set.open[e.key! as String] = e.value! as String;
        }
      }
    }
    return set;
  }

  Map<String, Object?> toJson(String deviceId) => <String, Object?>{
    'kind': PrivateTexts._kindSet,
    'device': deviceId,
    'people': <String, Object?>{
      for (final MapEntry<String, _Person> e in people.entries)
        e.key: e.value.toJson(),
    },
    if (removed.isNotEmpty) 'removed': removed,
    if (open.isNotEmpty) 'open': open,
  };
}

/// Every phone's list, read together.
class _View {
  _View(this.own, this.others);

  /// This phone's list; empty and unsaved while it has none.
  final _Set own;
  final List<_Set> others;

  Iterable<_Set> get all => <_Set>[own, ...others];

  int _most(int Function(_Set set) of) {
    int most = 0;
    for (final _Set set in all) {
      most = max(most, of(set));
    }
    return most;
  }

  /// When [key] was last made private, on any phone.
  int since(String key) => _most((_Set s) => s.people[key]?.since ?? 0);

  /// When [key] was last taken out of the private ones, on any phone.
  int removed(String key) => _most((_Set s) => s.removed[key] ?? 0);

  int cleared(String key) => _most((_Set s) => s.people[key]?.cleared ?? 0);

  int read(String key) => _most((_Set s) => s.people[key]?.read ?? 0);

  /// The numbers that are private now: made private later than they were
  /// last taken out.
  Set<String> get keys => <String>{
    for (final _Set set in all)
      for (final String key in set.people.keys)
        if (since(key) > removed(key)) key,
  };

  String address(String key) {
    for (final _Set set in all) {
      final String? a = set.people[key]?.address;
      if (a != null && a.isNotEmpty) return a;
    }
    return key;
  }
}
