import 'dart:math';

import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/sms/sms.dart';

/// One phone's backup, as the list of backups shows it.
class BackupSet {
  const BackupSet({
    required this.id,
    required this.deviceId,
    required this.name,
    required this.texts,
    required this.conversations,
    this.created,
    this.updated,
  });

  /// Also the id of the item that lists its conversations.
  final String id;

  /// The phone that keeps it up to date.
  final String deviceId;
  final String name;
  final int texts;
  final int conversations;
  final DateTime? created;
  final DateTime? updated;

  static BackupSet? fromJson(String id, Object? json) {
    if (json is! Map) return null;
    return BackupSet(
      id: id,
      deviceId: json['device'] as String? ?? '',
      name: json['name'] as String? ?? '',
      texts: (json['texts'] as num?)?.toInt() ?? 0,
      conversations: (json['conversations'] as num?)?.toInt() ?? 0,
      created: DateTime.tryParse(json['created'] as String? ?? ''),
      updated: DateTime.tryParse(json['updated'] as String? ?? ''),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'device': deviceId,
    'name': name,
    'texts': texts,
    'conversations': conversations,
    if (created != null) 'created': created!.toUtc().toIso8601String(),
    if (updated != null) 'updated': updated!.toUtc().toIso8601String(),
  };
}

/// How a backup run ended.
class BackupOutcome {
  const BackupOutcome({
    required this.setId,
    this.texts = 0,
    this.conversations = 0,
    this.changed = false,
    this.gone = false,
    this.finished = true,
  });

  final String setId;
  final int texts;
  final int conversations;

  /// Something was saved: there is news to send to the account.
  final bool changed;

  /// This phone's backup was deleted from another device. Nothing was
  /// saved; the backup should turn itself off here.
  final bool gone;

  /// False when the run was asked to stop before the last conversation.
  final bool finished;
}

/// A backup that isn't in the account (any more).
class BackupNotFound implements Exception {
  const BackupNotFound();
}

/// Android wouldn't take the texts: ZT Messages isn't the default
/// Messages app.
class RestoreRefused implements Exception {
  const RestoreRefused();
}

/// The backup of this phone's texts in the account, and its way back.
///
/// Everything is kept as items of the `messages` app, sealed with the
/// account's key before it leaves the phone:
///
/// - `backups`, the one item with a fixed id: every phone's backup, with
///   its name and how much it holds.
/// - one item per backup (its id is the backup's id): which item holds
///   which conversation.
/// - one item per conversation: who it is with, its newest texts (up to
///   [chunkTexts]) and where its older texts are.
/// - items of older texts, [chunkTexts] each. Only the item a change
///   falls in is written again, so a conversation of ten thousand texts
///   costs one small upload when a text arrives.
///
/// Item ids are random: nothing about a conversation shows in them.
///
/// A phone only ever writes its own backup. Texts are found again by
/// Android's ids, which mean nothing on another phone, so a phone that
/// restores someone else's backup then starts a backup of its own.
class TextBackup {
  TextBackup({
    required this.platform,
    required this.store,
    required this.engine,
    required this.deviceId,
    Random? random,
    DateTime Function()? clock,
    this.chunkTexts = 200,
    this.chunkChars = 200000,
  }) : _random = random ?? Random.secure(),
       _clock = clock ?? DateTime.now;

  final SmsPlatform platform;
  final LocalItemStore store;
  final ItemSyncEngine engine;
  final String deviceId;
  final Random _random;
  final DateTime Function() _clock;

  /// The most texts in one item.
  final int chunkTexts;

  /// The most letters in one item, far inside the account's limit of
  /// 1 MiB an item even when every letter takes three bytes.
  final int chunkChars;

  /// The one item every phone's backup is listed in.
  static const String listId = 'backups';

  static const String _kindList = 'backups';
  static const String _kindSet = 'backup-set';
  static const String _kindConversation = 'backup-conversation';
  static const String _kindTexts = 'backup-texts';

  /// The mark each conversation's item was saved with, so a run only
  /// reads the items of conversations it hasn't looked at since the app
  /// was unlocked.
  final Map<String, String> _marks = <String, String>{};

  String _newId() {
    const String hex = '0123456789abcdef';
    return String.fromCharCodes(<int>[
      for (int i = 0; i < 32; i++) hex.codeUnitAt(_random.nextInt(16)),
    ]);
  }

  Future<Map<String, Object?>?> _json(String id) async {
    final LocalItem? item = await store.get(id);
    if (item == null || item.deleted) return null;
    return item.json;
  }

  /// Every backup in the account, this phone's first, then newest first.
  Future<List<BackupSet>> sets() async {
    final Object? listed = (await _json(listId))?['sets'];
    final List<BackupSet> sets = <BackupSet>[
      if (listed is Map)
        for (final MapEntry<Object?, Object?> e in listed.entries)
          if (e.key is String) ?BackupSet.fromJson(e.key! as String, e.value),
    ];
    final DateTime never = DateTime.fromMillisecondsSinceEpoch(0);
    sets.sort((BackupSet a, BackupSet b) {
      final int mine =
          (b.deviceId == deviceId ? 1 : 0) - (a.deviceId == deviceId ? 1 : 0);
      if (mine != 0) return mine;
      return (b.updated ?? never).compareTo(a.updated ?? never);
    });
    return sets;
  }

  Future<void> _listSet(BackupSet? set, {String? remove}) async {
    final Map<String, Object?> sets = <String, Object?>{};
    final Object? listed = (await _json(listId))?['sets'];
    if (listed is Map) {
      for (final MapEntry<Object?, Object?> e in listed.entries) {
        if (e.key is String && e.key != remove) {
          sets[e.key! as String] = e.value;
        }
      }
    }
    if (set != null) sets[set.id] = set.toJson();
    await engine.save(listId, <String, Object?>{
      'kind': _kindList,
      'sets': sets,
    });
  }

  static Map<String, String> _heads(Map<String, Object?>? index) {
    final Object? heads = index?['heads'];
    return <String, String>{
      if (heads is Map)
        for (final MapEntry<Object?, Object?> e in heads.entries)
          if (e.key is String && e.value is String)
            e.key! as String: e.value! as String,
    };
  }

  Future<void> _saveIndex(String setId, Map<String, String> heads) =>
      engine.save(setId, <String, Object?>{'kind': _kindSet, 'heads': heads});

  /// Starts a backup for this phone and returns its id. Nothing is in it
  /// until [run].
  Future<String> start() async {
    final String id = _newId();
    await _saveIndex(id, <String, String>{});
    return id;
  }

  /// This phone's own backup, when the account has one.
  Future<BackupSet?> own() async {
    for (final BackupSet s in await sets()) {
      if (s.deviceId == deviceId) return s;
    }
    return null;
  }

  /// Brings this phone's backup [setId] up to date with Android's message
  /// store: new texts go in, deleted ones come out. Only conversations
  /// whose texts changed are read.
  ///
  /// [saved] is called after every few items are saved, to send them on
  /// their way; [progress] with how many conversations are done; [stop]
  /// is asked between conversations.
  Future<BackupOutcome> run({
    required String setId,
    required String name,
    Future<void> Function()? saved,
    void Function(int done, int total)? progress,
    bool Function()? stop,
  }) async {
    final String id = setId;
    final Map<String, Object?>? index = await _json(id);
    if (index == null) return BackupOutcome(setId: id, gone: true);
    final Map<String, String> heads = _heads(index);
    bool changed = false;
    int unsent = 0;
    Future<void> wrote([int items = 1]) async {
      changed = true;
      unsent += items;
      if (unsent >= _sendEvery && saved != null) {
        unsent = 0;
        await saved();
      }
    }

    final List<BackupThread> threads = await platform.backupThreads();
    final Set<String> there = <String>{
      for (final BackupThread t in threads) '${t.threadId}',
    };

    // Conversations deleted on the phone leave the backup too.
    bool indexChanged = false;
    for (final String thread in heads.keys.toList()) {
      if (there.contains(thread)) continue;
      await wrote(await _deleteConversation(heads.remove(thread)!));
      indexChanged = true;
    }
    if (indexChanged) {
      await _saveIndex(id, heads);
      await wrote();
    }

    int texts = 0;
    int conversations = 0;
    bool finished = true;
    for (int i = 0; i < threads.length; i++) {
      if (stop?.call() ?? false) {
        finished = false;
        break;
      }
      final BackupThread thread = threads[i];
      String? headId = heads['${thread.threadId}'];
      Map<String, Object?>? head;
      if (headId != null && _marks[headId] != thread.mark) {
        head = await _json(headId);
        _marks[headId] = head?['mark'] as String? ?? '';
      }
      if (headId == null || _marks[headId] != thread.mark) {
        if (headId == null) {
          // Listed before it is written, so an item is never left behind
          // unlisted when the app is closed halfway.
          headId = _newId();
          heads['${thread.threadId}'] = headId;
          await _saveIndex(id, heads);
          await wrote();
        }
        if (await _backUp(thread, headId, head, wrote)) {
          _marks[headId] = thread.mark;
        } else {
          // Nobody to put it back to: not kept.
          await _deleteConversation(headId);
          heads.remove('${thread.threadId}');
          await _saveIndex(id, heads);
          await wrote();
          progress?.call(i + 1, threads.length);
          continue;
        }
      }
      texts += thread.count;
      conversations++;
      progress?.call(i + 1, threads.length);
    }

    if (finished) {
      // The list is one item every phone writes to. What the other
      // phones wrote is fetched just before this one adds its line, so
      // theirs aren't written over (see [ensureListed] for the rest).
      if (changed && saved != null) await saved();
      BackupSet? listed;
      for (final BackupSet s in await sets()) {
        if (s.id == id) listed = s;
      }
      if (changed ||
          listed == null ||
          listed.texts != texts ||
          listed.conversations != conversations ||
          listed.name != name) {
        final DateTime now = _clock();
        await _listSet(
          BackupSet(
            id: id,
            deviceId: deviceId,
            name: name,
            texts: texts,
            conversations: conversations,
            created: listed?.created ?? now,
            updated: now,
          ),
        );
        changed = true;
      }
    }
    return BackupOutcome(
      setId: id,
      texts: texts,
      conversations: conversations,
      changed: changed,
      finished: finished,
    );
  }

  /// Puts this phone's backup back in the list when it isn't there, and
  /// says whether it had to.
  ///
  /// Every phone's backup is listed in one item, and the newest write of
  /// an item wins. Two phones that finish a run in the same moment each
  /// write the list with their own line, and one of the two lines is
  /// lost: that backup would be in the account, whole, but out of sight.
  /// Called after sending, with what the other phones wrote fetched, this
  /// finds the line gone and writes it again beside theirs.
  Future<bool> ensureListed(BackupOutcome outcome, String name) async {
    if (outcome.gone || !outcome.finished) return false;
    for (final BackupSet s in await sets()) {
      if (s.id == outcome.setId) return false;
    }
    // Deleted from another device meanwhile: it stays gone.
    if (await _json(outcome.setId) == null) return false;
    final DateTime now = _clock();
    await _listSet(
      BackupSet(
        id: outcome.setId,
        deviceId: deviceId,
        name: name,
        texts: outcome.texts,
        conversations: outcome.conversations,
        created: now,
        updated: now,
      ),
    );
    return true;
  }

  /// Items saved between two sends to the account, so a first backup of
  /// years of texts goes up bit by bit and can be picked up where it
  /// stopped.
  static const int _sendEvery = 20;

  /// Brings one conversation's items up to date. False when Android
  /// doesn't say who the conversation is with.
  Future<bool> _backUp(
    BackupThread thread,
    String headId,
    Map<String, Object?>? head,
    Future<void> Function([int items]) wrote,
  ) async {
    final ({List<int> ids, List<int> types}) now = await platform.backupIds(
      thread.threadId,
    );
    final List<int> ids = now.ids;
    List<String> people = await platform.addressesOf(thread.threadId);
    if (people.isEmpty) {
      people = <String>[
        for (final Object? p
            in head?['people'] as List<Object?>? ?? <Object?>[])
          if (p is String) p,
      ];
    }

    // Older texts, in items that are only written again when one of their
    // texts changed. Each item holds the ids after the one before it, up
    // to its own last id, so no text falls between two items.
    final List<_Chunk> chunks = <_Chunk>[];
    int from = 0;
    for (final _Chunk chunk in _Chunk.listFrom(head?['chunks'])) {
      final int to = _after(ids, chunk.last);
      if (to <= from) {
        // Every text in it was deleted.
        await engine.delete(chunk.item);
        await wrote();
        continue;
      }
      final String mark = _markOf(now, from, to);
      if (mark != chunk.mark) {
        final List<BackupText> texts = await _read(
          thread.threadId,
          ids,
          from,
          to,
        );
        if (people.isEmpty) people = _whoFrom(texts);
        await engine.save(chunk.item, _textsItem(texts, people));
        await wrote();
      }
      chunks.add(_Chunk(chunk.item, chunk.last, mark));
      from = to;
    }

    // The texts after them: full items are closed, the rest stay in the
    // conversation's own item.
    List<BackupText> tail = <BackupText>[];
    while (from < ids.length) {
      final int to = min(from + chunkTexts, ids.length);
      final List<BackupText> texts = await _read(
        thread.threadId,
        ids,
        from,
        to,
      );
      if (people.isEmpty) people = _whoFrom(texts);
      if (people.isEmpty) return false;
      final List<List<BackupText>> packs = _packed(texts);
      final bool full = to - from == chunkTexts;
      final int close = full ? packs.length : packs.length - 1;
      int at = from;
      for (int p = 0; p < close; p++) {
        final List<BackupText> pack = packs[p];
        // The last pack of a full window ends where the window does, even
        // if a text in it was deleted between the two reads.
        final int end = p == packs.length - 1 ? to : _after(ids, pack.last.id);
        final String item = _newId();
        await engine.save(item, _textsItem(pack, people));
        chunks.add(_Chunk(item, ids[end - 1], _markOf(now, at, end)));
        at = end;
        // The conversation's item follows at once, without its mark: a
        // run that is cut short finds these texts again and goes on
        // from here.
        await engine.save(headId, _headItem(people, chunks, tail, ''));
        await wrote(2);
      }
      if (!full) tail = packs.last;
      from = to;
    }
    if (people.isEmpty) return false;
    await engine.save(headId, _headItem(people, chunks, tail, thread.mark));
    await wrote();
    return true;
  }

  /// The index of the first id after [last].
  static int _after(List<int> ids, int last) {
    int low = 0;
    int high = ids.length;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (ids[mid] <= last) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  /// A mark for the texts from index [from] up to [to]: it changes when
  /// one is added, removed, or changes its kind (a text that didn't go
  /// out and then did).
  static String _markOf(
    ({List<int> ids, List<int> types}) texts,
    int from,
    int to,
  ) {
    int mix = 0;
    for (int i = from; i < to; i++) {
      mix = (mix * 31 + texts.ids[i] * 7 + texts.types[i]) & 0x7fffffff;
    }
    return '${to - from}.${to > from ? texts.ids[to - 1] : 0}.$mix';
  }

  Future<List<BackupText>> _read(
    int threadId,
    List<int> ids,
    int from,
    int to,
  ) async {
    final List<BackupText> texts = <BackupText>[];
    for (int at = from; at < to; at += SmsPlatform.maxBackupTexts) {
      final int end = min(at + SmsPlatform.maxBackupTexts, to);
      texts.addAll(await platform.backupTexts(threadId, ids[at], ids[end - 1]));
    }
    return texts;
  }

  static List<String> _whoFrom(List<BackupText> texts) => <String>[
    for (final BackupText t in texts)
      if (t.address.trim().isNotEmpty) t.address,
  ].take(1).toList();

  /// [texts] in as few lists as fit under [chunkChars] each.
  List<List<BackupText>> _packed(List<BackupText> texts) {
    final List<List<BackupText>> packs = <List<BackupText>>[<BackupText>[]];
    int chars = 0;
    for (final BackupText t in texts) {
      if (packs.last.isNotEmpty && chars + t.body.length > chunkChars) {
        packs.add(<BackupText>[]);
        chars = 0;
      }
      packs.last.add(t);
      chars += t.body.length;
    }
    return packs;
  }

  static List<Map<String, Object?>> _textsJson(
    List<BackupText> texts,
    List<String> people,
  ) => <Map<String, Object?>>[
    for (final BackupText t in texts)
      <String, Object?>{
        'd': t.date,
        't': t.type,
        'b': t.body,
        if (t.dateSent > 0) 's': t.dateSent,
        // Nearly always the conversation's own number: only said when
        // it isn't.
        if (people.isEmpty || t.address != people.first) 'a': t.address,
      },
  ];

  static List<BackupText> _textsFrom(
    Object? json,
    List<String> people,
  ) => <BackupText>[
    if (json is List)
      for (final Object? t in json)
        if (t is Map)
          BackupText(
            address: t['a'] as String? ?? (people.isEmpty ? '' : people.first),
            body: t['b'] as String? ?? '',
            date: (t['d'] as num?)?.toInt() ?? 0,
            dateSent: (t['s'] as num?)?.toInt() ?? 0,
            type: (t['t'] as num?)?.toInt() ?? 1,
          ),
  ];

  static Map<String, Object?> _textsItem(
    List<BackupText> texts,
    List<String> people,
  ) => <String, Object?>{
    'kind': _kindTexts,
    'texts': _textsJson(texts, people),
  };

  static Map<String, Object?> _headItem(
    List<String> people,
    List<_Chunk> chunks,
    List<BackupText> tail,
    String mark,
  ) => <String, Object?>{
    'kind': _kindConversation,
    'people': people,
    'mark': mark,
    'chunks': <Object?>[
      for (final _Chunk c in chunks) <Object?>[c.item, c.last, c.mark],
    ],
    'texts': _textsJson(tail, people),
  };

  /// Deletes a conversation's items. Returns how many.
  Future<int> _deleteConversation(String headId) async {
    int deleted = 0;
    final Map<String, Object?>? head = await _json(headId);
    for (final _Chunk c in _Chunk.listFrom(head?['chunks'])) {
      await engine.delete(c.item);
      deleted++;
    }
    if (head != null) {
      await engine.delete(headId);
      deleted++;
    }
    _marks.remove(headId);
    return deleted;
  }

  /// Puts every text of a backup back into Android's message store,
  /// leaving out the ones already there. Returns how many were added.
  ///
  /// Throws [BackupNotFound], or [RestoreRefused] when ZT Messages isn't
  /// the default Messages app.
  Future<int> restore(
    String setId, {
    void Function(int done, int total)? progress,
  }) async {
    final Map<String, Object?>? index = await _json(setId);
    if (index == null) throw const BackupNotFound();
    final List<String> heads = _heads(index).values.toList();
    int added = 0;
    Future<void> put(List<String> people, List<BackupText> texts) async {
      for (int at = 0; at < texts.length; at += chunkTexts) {
        final int n = await platform.restoreTexts(
          people,
          texts.sublist(at, min(at + chunkTexts, texts.length)),
        );
        if (n == -1) throw const RestoreRefused();
        if (n < 0) throw StateError("Android's message store refused");
        added += n;
      }
    }

    for (int i = 0; i < heads.length; i++) {
      final Map<String, Object?>? head = await _json(heads[i]);
      final List<String> people = <String>[
        for (final Object? p
            in head?['people'] as List<Object?>? ?? <Object?>[])
          if (p is String && p.trim().isNotEmpty) p,
      ];
      if (head != null && people.isNotEmpty) {
        for (final _Chunk c in _Chunk.listFrom(head['chunks'])) {
          final Map<String, Object?>? chunk = await _json(c.item);
          await put(people, _textsFrom(chunk?['texts'], people));
        }
        await put(people, _textsFrom(head['texts'], people));
      }
      progress?.call(i + 1, heads.length);
    }
    return added;
  }

  /// Deletes a backup: every item of it, and its line in the list.
  Future<void> delete(String setId, {Future<void> Function()? saved}) async {
    int unsent = 0;
    for (final String headId in _heads(await _json(setId)).values) {
      unsent += await _deleteConversation(headId);
      if (unsent >= _sendEvery && saved != null) {
        unsent = 0;
        await saved();
      }
    }
    if (await _json(setId) != null) await engine.delete(setId);
    await _listSet(null, remove: setId);
  }
}

/// An item of older texts, as a conversation's item lists it.
class _Chunk {
  const _Chunk(this.item, this.last, this.mark);

  /// The item's id.
  final String item;

  /// Android's id of its last text.
  final int last;

  /// What its texts looked like when it was written (see
  /// `TextBackup._markOf`).
  final String mark;

  static List<_Chunk> listFrom(Object? json) => <_Chunk>[
    if (json is List)
      for (final Object? c in json)
        if (c is List &&
            c.length == 3 &&
            c[0] is String &&
            c[1] is num &&
            c[2] is String)
          _Chunk(c[0] as String, (c[1] as num).toInt(), c[2] as String),
  ];
}
