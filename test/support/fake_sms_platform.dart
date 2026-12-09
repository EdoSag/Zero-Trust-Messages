import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/messages_config.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/contacts/vault_contacts.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

/// Android's messaging side in memory.
class FakeSmsPlatform extends SmsPlatform {
  FakeSmsPlatform({
    this.isDefault = true,
    this.canRead = true,
    this.sendWorks = true,
    List<Conversation>? conversations,
    Map<int, List<SmsMessage>>? messages,
    this.phoneNames = const <String, String>{},
    this.simCards = const <Sim>[],
  }) : threads = conversations ?? <Conversation>[],
       texts = messages ?? <int, List<SmsMessage>>{};

  bool isDefault;
  bool canRead;

  /// The web companion's switch, and the browser counts it was told.
  bool webLinkOn = false;
  final List<int> webLinkCounts = <int>[];

  @override
  Future<bool> webLink() async => webLinkOn;

  @override
  Future<void> setWebLink(bool on) async => webLinkOn = on;

  @override
  Future<void> webLinkBrowsers(int count) async => webLinkCounts.add(count);
  bool sendWorks;
  List<Conversation> threads;

  /// By conversation, newest first.
  Map<int, List<SmsMessage>> texts;
  Map<String, String> phoneNames;

  /// The SIMs in the phone.
  List<Sim> simCards;

  /// The phone's own number on each SIM. One SIM that says its number,
  /// unless a test sets it.
  List<OwnNumber> own = const <OwnNumber>[
    OwnNumber(sim: 1, number: '+15550100', fromSim: true),
  ];

  /// Numbers the user typed for a SIM: (SIM, number).
  final List<(int, String)> typedNumbers = <(int, String)>[];

  /// Messages sent to a group: (people, words, picture).
  final List<(List<String>, String, String?)> sentToGroups =
      <(List<String>, String, String?)>[];

  /// Every conversation looked up by its people.
  final List<List<String>> threadLookups = <List<String>>[];
  bool reports = false;

  /// The SIM each sent text was asked to go out from.
  final List<int?> sentFrom = <int?>[];

  final List<(String, String)> sent = <(String, String)>[];
  final List<int> resent = <int>[];
  bool resendWorks = true;

  /// Every read of a conversation's texts: (offset, limit).
  final List<(int, int)> reads = <(int, int)>[];

  /// Whether each read asked who the picture messages are from.
  final List<bool> groupReads = <bool>[];

  /// Pictures asked for: (file id, longest side).
  final List<(int, int)> pictureReads = <(int, int)>[];

  /// Files handed to another app to open.
  final List<MmsAttachment> opened = <MmsAttachment>[];

  /// Whether an app on the phone can open a file.
  bool canOpenFiles = true;

  /// File ids that can't be read as pictures.
  Set<int> brokenPictures = <int>{};
  final List<int> markedRead = <int>[];
  final List<int> deletedThreads = <int>[];
  final List<int> deletedMessages = <int>[];
  final List<int?> visible = <int?>[];
  int defaultRequests = 0;
  int permissionRequests = 0;
  int _nextId = 1000;

  @override
  bool get isSupported => true;

  @override
  void listen() {}

  @override
  Future<bool> isDefaultSmsApp() async => isDefault;

  @override
  Future<bool> requestDefaultSmsApp() async {
    defaultRequests++;
    isDefault = true;
    canRead = true;
    return true;
  }

  @override
  Future<bool> canReadMessages() async => canRead;

  @override
  Future<bool> requestPermissions() async {
    permissionRequests++;
    canRead = true;
    return true;
  }

  @override
  Future<bool> notificationsReady() async => true;

  @override
  Future<void> openNotificationSettings() async {}

  @override
  Future<List<Conversation>> conversations() async => threads;

  @override
  Future<List<SmsMessage>> messages(
    int threadId, {
    int limit = 100,
    int offset = 0,
    DateTime? before,
    bool group = false,
  }) async {
    reads.add((offset, limit));
    groupReads.add(group);
    return (texts[threadId] ?? <SmsMessage>[])
        .where((SmsMessage m) => before == null || m.date.isBefore(before))
        .skip(offset)
        .take(limit.clamp(1, SmsPlatform.maxMessagesPerRead))
        .toList();
  }

  @override
  Future<int?> threadIdFor(List<String> addresses) async {
    threadLookups.add(List<String>.of(addresses));
    if (addresses.length > 1) {
      for (final Conversation c in threads) {
        if (c.addresses.length == addresses.length &&
            c.addresses.toSet().containsAll(addresses)) {
          return c.threadId;
        }
      }
      return 901;
    }
    final String address = addresses.isEmpty ? '' : addresses.first;
    for (final Conversation c in threads) {
      if (c.address == address) return c.threadId;
    }
    for (final MapEntry<int, List<SmsMessage>> e in texts.entries) {
      if (e.value.any((SmsMessage m) => m.address == address)) return e.key;
    }
    return 900;
  }

  @override
  Future<List<String>> addressesOf(int threadId) async {
    for (final Conversation c in threads) {
      if (c.threadId == threadId) return c.addresses;
    }
    return const <String>[];
  }

  @override
  Future<List<OwnNumber>> ownNumbers() async => own;

  @override
  Future<void> setOwnNumber(int sim, String number) async {
    typedNumbers.add((sim, number));
    own = <OwnNumber>[
      for (final OwnNumber n in own)
        if (n.sim == sim)
          OwnNumber(sim: n.sim, slot: n.slot, name: n.name, number: number)
        else
          n,
    ];
  }

  @override
  Future<bool> sendToGroup(
    List<String> addresses,
    String body, {
    PickedPicture? picture,
    PickedVoice? voice,
    int? sim,
  }) async {
    if (addresses.length == 1 && picture != null) {
      return sendPicture(addresses.first, body, picture, sim: sim);
    }
    sentToGroups.add((
      List<String>.of(addresses),
      body,
      voice?.token ?? picture?.token,
    ));
    sentFrom.add(sim);
    if (!sendWorks) return false;
    final int threadId = (await threadIdFor(addresses))!;
    texts[threadId] = <SmsMessage>[
      SmsMessage(
        id: -(_nextId++),
        threadId: threadId,
        address: '',
        body: body,
        date: DateTime(2026, 11, 29, 12, 32),
        box: SmsBox.sending,
        simId: sim,
        mms: true,
      ),
      ...?texts[threadId],
    ];
    return true;
  }

  /// Messages waiting to go out, in the order they were kept.
  List<ScheduledMessage> waiting = <ScheduledMessage>[];

  /// Whether Android lets scheduled messages go out on the minute.
  bool exactAlarms = true;
  int exactSettingsOpened = 0;

  /// Scheduled messages sent by hand, by id.
  final List<String> sentNow = <String>[];
  int _nextScheduled = 1;

  @override
  Future<List<ScheduledMessage>> scheduled() async => List<ScheduledMessage>.of(
    waiting,
  )..sort((ScheduledMessage a, ScheduledMessage b) => a.at.compareTo(b.at));

  @override
  Future<String?> schedule(
    List<String> addresses,
    String body,
    DateTime at, {
    int? sim,
  }) async {
    if (!sendWorks) return null;
    final String id = 's${_nextScheduled++}';
    waiting.add(
      ScheduledMessage(
        id: id,
        addresses: List<String>.of(addresses),
        body: body,
        at: at,
        simId: sim,
      ),
    );
    return id;
  }

  @override
  Future<bool> setScheduledTime(String id, DateTime at) async {
    bool found = false;
    waiting = <ScheduledMessage>[
      for (final ScheduledMessage m in waiting)
        if (m.id == id)
          ScheduledMessage(
            id: m.id,
            addresses: m.addresses,
            body: m.body,
            at: at,
            simId: m.simId,
          )
        else
          m,
    ];
    for (final ScheduledMessage m in waiting) {
      if (m.id == id) found = true;
    }
    return found;
  }

  @override
  Future<bool> removeScheduled(String id) async {
    final int before = waiting.length;
    waiting = <ScheduledMessage>[
      for (final ScheduledMessage m in waiting)
        if (m.id != id) m,
    ];
    return waiting.length < before;
  }

  @override
  Future<bool> sendScheduledNow(String id) async {
    sentNow.add(id);
    ScheduledMessage? one;
    for (final ScheduledMessage m in waiting) {
      if (m.id == id) one = m;
    }
    if (one == null || !sendWorks) return false;
    await removeScheduled(id);
    return one.addresses.length > 1
        ? sendToGroup(one.addresses, one.body, sim: one.simId)
        : send(one.addresses.first, one.body, sim: one.simId);
  }

  @override
  Future<bool> canScheduleExactly() async => exactAlarms;

  @override
  Future<void> openExactAlarmSettings() async {
    exactSettingsOpened++;
    exactAlarms = true;
  }

  @override
  Future<List<Sim>> sims() async => simCards;

  @override
  Future<Uint8List?> mmsPicture(int partId, {int maxSide = 1024}) async {
    pictureReads.add((partId, maxSide));
    return brokenPictures.contains(partId) ? null : onePixelPng;
  }

  /// What the picture picker gives next: a picture, or null when the user
  /// backs out.
  PickedPicture? nextPicture;

  /// The picked file can't be read as a picture.
  bool pictureUnreadable = false;
  int pickRequests = 0;
  final List<int?> pickedFor = <int?>[];
  final List<String> discarded = <String>[];

  /// Pictures sent: (address, words, the picture's name).
  final List<(String, String, String)> sentPictures =
      <(String, String, String)>[];

  /// The quick replies (null: the usual ones).
  List<String>? quickReplyList;

  @override
  Future<({List<String> list, bool custom})> quickReplies() async => (
    list: quickReplyList ?? <String>['On my way', 'Thanks!'],
    custom: quickReplyList != null,
  );

  @override
  Future<void> setQuickReplies(List<String>? list) async =>
      quickReplyList = list;

  /// What the private chat picture picker gives next.
  ChatPicture? nextChatPicture;

  /// Whether the microphone may be used, and the voice note recording
  /// gives when stopped.
  bool micAllowed = true;
  ({Uint8List bytes, int millis})? nextVoice;
  bool recording = false;
  int voiceCancels = 0;

  /// Voice notes played, and how long playing says they are (-1: can't).
  final List<Uint8List> played = <Uint8List>[];
  int playMillis = 1500;

  @override
  Future<ChatPicture?> pickChatPicture() async => nextChatPicture;

  /// What [pickChatFile] gives back, or throws when it is an exception.
  Object? nextChatFile;
  final List<bool> chatFileRequests = <bool>[];
  final List<(String, String, int)> openedChatFiles = <(String, String, int)>[];
  bool chatFileOpens = true;

  @override
  Future<ChatFile?> pickChatFile({bool video = false}) async {
    chatFileRequests.add(video);
    final Object? next = nextChatFile;
    if (next is Exception) throw next;
    return next as ChatFile?;
  }

  @override
  Future<bool> openChatFile(
    Uint8List bytes, {
    required String name,
    required String type,
  }) async {
    openedChatFiles.add((name, type, bytes.length));
    return chatFileOpens;
  }

  @override
  Future<bool> askMic() async => micAllowed;

  @override
  Future<bool> voiceStart() async {
    if (!micAllowed) return false;
    recording = true;
    return true;
  }

  @override
  Future<({Uint8List bytes, int millis})?> voiceStop() async {
    recording = false;
    return nextVoice;
  }

  @override
  Future<void> voiceCancel() async {
    recording = false;
    voiceCancels++;
  }

  @override
  Future<int> voicePlay(Uint8List bytes) async {
    played.add(bytes);
    return playMillis;
  }

  @override
  Future<void> voiceStopPlaying() async {
    stops++;
  }

  int stops = 0;

  BubbleSettings bubbleSettings = const BubbleSettings(allowed: 'all');
  int bubbleSettingsOpened = 0;

  @override
  Future<BubbleSettings> bubbles() async => bubbleSettings;

  @override
  Future<void> setBubbles(bool on) async =>
      bubbleSettings = BubbleSettings(on: on, allowed: bubbleSettings.allowed);

  @override
  Future<bool> openBubbleSettings() async {
    bubbleSettingsOpened++;
    return true;
  }

  /// The voice message recording for MMS gives when stopped.
  PickedVoice? nextMmsVoice = const PickedVoice(
    token: 'voice-1',
    millis: 4000,
    bytes: 6400,
  );
  final List<int?> mmsVoiceFrom = <int?>[];
  final List<String> discardedVoices = <String>[];

  /// Sounds of picture messages played.
  final List<int> playedParts = <int>[];

  @override
  Future<bool> voiceStartMms({int? sim}) async {
    if (!micAllowed) return false;
    mmsVoiceFrom.add(sim);
    recording = true;
    return true;
  }

  @override
  Future<PickedVoice?> voiceStopMms() async {
    recording = false;
    return nextMmsVoice;
  }

  @override
  Future<void> discardVoice(PickedVoice voice) async {
    discardedVoices.add(voice.token);
  }

  @override
  Future<int> playMmsSound(MmsAttachment file) async {
    playedParts.add(file.partId);
    return playMillis;
  }

  @override
  Future<PickedPicture?> pickPicture({int? sim}) async {
    pickRequests++;
    pickedFor.add(sim);
    if (pictureUnreadable) throw const UnreadablePicture();
    return nextPicture;
  }

  /// What [pickFile] gives back, or throws when it is an exception.
  Object? nextFile;
  final List<bool> fileRequests = <bool>[];

  @override
  Future<PickedPicture?> pickFile({int? sim, bool video = false}) async {
    fileRequests.add(video);
    final Object? next = nextFile;
    if (next is Exception) throw next;
    return next as PickedPicture?;
  }

  @override
  Future<void> discardPicture(PickedPicture picture) async {
    discarded.add(picture.token);
  }

  @override
  Future<bool> sendPicture(
    String address,
    String body,
    PickedPicture picture, {
    int? sim,
  }) async {
    sentPictures.add((address, body, picture.token));
    sentFrom.add(sim);
    if (!sendWorks) return false;
    final int threadId = (await threadIdFor(<String>[address]))!;
    texts[threadId] = <SmsMessage>[
      SmsMessage(
        id: -(_nextId++),
        threadId: threadId,
        address: address,
        body: body,
        date: DateTime(2026, 11, 29, 12, 31),
        box: SmsBox.sending,
        simId: sim,
        mms: true,
        attachments: const <MmsAttachment>[
          MmsAttachment(
            partId: 900,
            contentType: 'image/jpeg',
            name: 'image.jpg',
          ),
        ],
      ),
      ...?texts[threadId],
    ];
    return true;
  }

  /// Waiting picture messages the app asked to download.
  final List<int> downloads = <int>[];

  /// Whether a download can be started (false: no mobile network).
  bool canDownload = true;

  @override
  Future<bool> downloadMms(SmsMessage message) async {
    downloads.add(message.id);
    return canDownload;
  }

  @override
  Future<bool> openAttachment(MmsAttachment file) async {
    opened.add(file);
    return canOpenFiles;
  }

  /// What keeps unwanted texts away, as the user set it.
  SpamSettings spam = const SpamSettings();

  /// Senders put on the phone's list of blocked numbers.
  final List<String> blockedNumbers = <String>[];

  /// How often Android's own list of blocked numbers was opened.
  int blockedNumbersOpened = 0;

  @override
  Future<SpamSettings> spamSettings() async => spam;

  @override
  Future<void> setSpamSettings(SpamSettings settings) async => spam = settings;

  @override
  Future<void> setSpam(int threadId, String address, bool on) async {
    _mark(threadId, spam: on);
    if (address.isEmpty) return;
    spam = spam.copyWith(
      allowed: <String>[
        for (final String a in spam.allowed)
          if (a != address) a,
        if (!on) address,
      ],
    );
  }

  /// Only the default Messages app may change the list.
  @override
  Future<bool> canBlock() async => isDefault;

  @override
  Future<bool> setBlocked(String address, bool on) async {
    if (!isDefault) return false;
    blockedNumbers.remove(address);
    if (on) blockedNumbers.add(address);
    threads = <Conversation>[
      for (final Conversation c in threads)
        c.address == address ? _marked(c, blocked: on) : c,
    ];
    return true;
  }

  /// The one-time codes that were copied, in order.
  final List<String> copiedCodes = <String>[];

  @override
  Future<({bool copied, bool said})> copyCode(String code) async {
    copiedCodes.add(code);
    return (copied: true, said: false);
  }

  @override
  Future<bool> openBlockedNumbers() async {
    if (!isDefault) return false;
    blockedNumbersOpened++;
    return true;
  }

  Conversation _marked(
    Conversation c, {
    bool? pinned,
    bool? archived,
    bool? muted,
    bool? blocked,
    bool? spam,
  }) => Conversation(
    threadId: c.threadId,
    addresses: c.addresses,
    snippet: c.snippet,
    date: c.date,
    unread: c.unread,
    count: c.count,
    pinned: pinned ?? c.pinned,
    archived: archived ?? c.archived,
    muted: muted ?? c.muted,
    blocked: blocked ?? c.blocked,
    spam: spam ?? c.spam,
  );

  void _mark(
    int threadId, {
    bool? pinned,
    bool? archived,
    bool? muted,
    bool? spam,
  }) {
    threads = <Conversation>[
      for (final Conversation c in threads)
        c.threadId == threadId
            ? _marked(
                c,
                pinned: pinned,
                archived: archived,
                muted: muted,
                spam: spam,
              )
            : c,
    ];
  }

  @override
  Future<void> setPinned(int threadId, bool on) async =>
      _mark(threadId, pinned: on);

  @override
  Future<void> setArchived(int threadId, bool on) async =>
      _mark(threadId, archived: on);

  @override
  Future<void> setMuted(int threadId, bool on) async =>
      _mark(threadId, muted: on);

  @override
  Future<void> setStarred(SmsMessage message, bool on) async {
    texts = <int, List<SmsMessage>>{
      for (final MapEntry<int, List<SmsMessage>> e in texts.entries)
        e.key: <SmsMessage>[
          for (final SmsMessage m in e.value)
            m.id == message.id
                ? SmsMessage(
                    id: m.id,
                    threadId: m.threadId,
                    address: m.address,
                    body: m.body,
                    date: m.date,
                    box: m.box,
                    read: m.read,
                    simId: m.simId,
                    delivery: m.delivery,
                    starred: on,
                    mms: m.mms,
                    subject: m.subject,
                    attachments: m.attachments,
                    notDownloaded: m.notDownloaded,
                  )
                : m,
        ],
    };
  }

  List<SmsMessage> _everyText() =>
      <SmsMessage>[for (final List<SmsMessage> list in texts.values) ...list]
        ..sort((SmsMessage a, SmsMessage b) => b.date.compareTo(a.date));

  @override
  Future<List<SmsMessage>> starred() async => <SmsMessage>[
    for (final SmsMessage m in _everyText())
      if (m.starred) m,
  ];

  /// What was searched for in all texts.
  final List<String> searches = <String>[];

  @override
  Future<List<SmsMessage>> search(String query, {int limit = 100}) async {
    searches.add(query);
    final String q = query.toLowerCase();
    return <SmsMessage>[
      for (final SmsMessage m in _everyText())
        if (m.body.toLowerCase().contains(q)) m,
    ].take(limit).toList();
  }

  /// The backup choice kept on the phone.
  String backupChoice = '';

  /// What the phone calls itself.
  String phone = 'Test Phone';

  /// Every read of texts for the backup: (conversation, first id, last id).
  final List<(int, int, int)> backupReads = <(int, int, int)>[];

  /// Every batch of texts put back: (people, how many were handed over).
  final List<(List<String>, int)> restores = <(List<String>, int)>[];

  static int _android(SmsBox box) => switch (box) {
    SmsBox.received => 1,
    SmsBox.sent => 2,
    SmsBox.draft => 3,
    SmsBox.sending => 4,
    SmsBox.failed => 5,
  };

  /// A conversation's texts the backup keeps, oldest first.
  List<SmsMessage> _kept(int threadId) => <SmsMessage>[
    for (final SmsMessage m in texts[threadId] ?? <SmsMessage>[])
      if (!m.mms &&
          (m.box == SmsBox.received ||
              m.box == SmsBox.sent ||
              m.box == SmsBox.failed))
        m,
  ]..sort((SmsMessage a, SmsMessage b) => a.id.compareTo(b.id));

  /// Android's message store doesn't answer.
  bool storeBroken = false;

  @override
  Future<List<BackupThread>> backupThreads() async => storeBroken
      ? throw StateError("The message store didn't answer")
      : <BackupThread>[
          for (final int threadId in texts.keys)
            if (_kept(threadId) case final List<SmsMessage> kept
                when kept.isNotEmpty)
              BackupThread(
                threadId: threadId,
                count: kept.length,
                mark: <Object>[
                  kept.length,
                  kept.last.id,
                  kept.fold<int>(
                    0,
                    (int mix, SmsMessage m) =>
                        (mix * 31 + m.id * 7 + _android(m.box)) & 0x7fffffff,
                  ),
                ].join('.'),
              ),
        ];

  @override
  Future<({List<int> ids, List<int> types})> backupIds(int threadId) async {
    final List<SmsMessage> kept = _kept(threadId);
    return (
      ids: <int>[for (final SmsMessage m in kept) m.id],
      types: <int>[for (final SmsMessage m in kept) _android(m.box)],
    );
  }

  @override
  Future<List<BackupText>> backupTexts(
    int threadId,
    int first,
    int last,
  ) async {
    backupReads.add((threadId, first, last));
    return <BackupText>[
      for (final SmsMessage m in _kept(threadId))
        if (m.id >= first && m.id <= last)
          BackupText(
            id: m.id,
            address: m.address,
            body: m.body,
            date: m.date.millisecondsSinceEpoch,
            type: _android(m.box),
          ),
    ].take(SmsPlatform.maxBackupTexts).toList();
  }

  @override
  Future<int> restoreTexts(
    List<String> addresses,
    List<BackupText> restored,
  ) async {
    if (!isDefault) return -1;
    restores.add((List<String>.of(addresses), restored.length));
    int threadId = (await threadIdFor(addresses))!;
    if (!texts.containsKey(threadId) &&
        !threads.any((Conversation c) => c.threadId == threadId)) {
      // A conversation the phone doesn't have yet.
      threadId = 2000 + threads.length + texts.length;
      threads = <Conversation>[
        ...threads,
        Conversation(
          threadId: threadId,
          addresses: List<String>.of(addresses),
          snippet: '',
          date: DateTime(2026, 11, 29),
        ),
      ];
    }
    final List<SmsMessage> there = <SmsMessage>[...?texts[threadId]];
    int added = 0;
    for (final BackupText t in restored) {
      final DateTime date = DateTime.fromMillisecondsSinceEpoch(t.date);
      final SmsBox box = SmsBox.fromAndroid(t.type);
      if (there.any(
        (SmsMessage m) => m.date == date && m.box == box && m.body == t.body,
      )) {
        continue;
      }
      there.add(
        SmsMessage(
          id: _nextId++,
          threadId: threadId,
          address: t.address,
          body: t.body,
          date: date,
          box: box,
        ),
      );
      added++;
    }
    there.sort((SmsMessage a, SmsMessage b) => b.date.compareTo(a.date));
    texts[threadId] = there;
    return added;
  }

  @override
  Future<String> phoneName() async => phone;

  @override
  Future<String> backupSetting() async => backupChoice;

  @override
  Future<void> setBackupSetting(String value) async => backupChoice = value;

  @override
  Future<bool> deliveryReports() async => reports;

  @override
  Future<void> setDeliveryReports(bool on) async => reports = on;

  /// The number keys each account marked private on this phone.
  final Map<String, List<String>> privateLists = <String, List<String>>{};

  /// The phone's journal of private texts: (account, line).
  final List<(String, PrivateEntry)> journal = <(String, PrivateEntry)>[];

  /// Android ids taken out of the message store as private.
  final List<int> deletedPrivate = <int>[];

  /// Whether the private conversations were said to be on screen.
  bool privateVisible = false;

  /// The phone's clock, for private texts that arrive or are written.
  DateTime now = DateTime(2026, 11, 29, 12, 30);

  /// With this off, the phone doesn't say what became of a private text
  /// until [answer].
  bool answersAtOnce = true;
  int _seq = 1;

  /// A private text's id is random on a real phone: never the same on
  /// two phones.
  static int _textIds = 1;
  static String _textId() => 'p${_textIds++}';

  String? _ownerOf(String address) {
    final String key = PhoneNumbers.lookupKey(address);
    if (key.isEmpty) return null;
    for (final MapEntry<String, List<String>> e in privateLists.entries) {
      if (e.value.contains(key)) return e.key;
    }
    return null;
  }

  /// A text arrives on the phone, as Android hands it to the default
  /// Messages app: kept back when its sender is private, saved in the
  /// message store otherwise.
  Future<void> receive(String address, String body) async {
    now = now.add(const Duration(seconds: 1));
    final String? owner = _ownerOf(address);
    if (owner != null) {
      journal.add((
        owner,
        PrivateEntry(
          seq: _seq++,
          id: _textId(),
          address: address,
          body: body,
          date: now.millisecondsSinceEpoch,
          dateSent: now.millisecondsSinceEpoch - 2000,
          type: 1,
          read: false,
        ),
      ));
      privateChanges.value++;
      return;
    }
    final int threadId = (await threadIdFor(<String>[address]))!;
    texts[threadId] = <SmsMessage>[
      SmsMessage(
        id: _nextId++,
        threadId: threadId,
        address: address,
        body: body,
        date: now,
        box: SmsBox.received,
        read: false,
      ),
      ...?texts[threadId],
    ];
    changes.value++;
  }

  /// The phone says what became of the private text [id].
  void answer(String id, {required bool sent}) {
    final String owner = journal
        .firstWhere(
          ((String, PrivateEntry) l) => l.$2.id == id,
          orElse: () => (privateLists.keys.first, const PrivateEntry(seq: 0)),
        )
        .$1;
    journal.add((owner, PrivateEntry(seq: _seq++, of: id, type: sent ? 2 : 5)));
    privateChanges.value++;
  }

  /// The ids of private texts handed to the phone, in order.
  final List<String> privateSent = <String>[];

  @override
  Future<List<String>> privateNumbers(String owner) async =>
      List<String>.of(privateLists[owner] ?? const <String>[]);

  @override
  Future<void> setPrivateNumbers(String owner, List<String> keys) async {
    if (keys.isEmpty) {
      privateLists.remove(owner);
    } else {
      privateLists[owner] = List<String>.of(keys);
    }
  }

  @override
  Future<void> adoptPrivate(String from, String to) async {
    final List<String>? moved = privateLists.remove(from);
    if (moved != null) {
      privateLists[to] = <String>{...?privateLists[to], ...moved}.toList()
        ..sort();
    }
    for (var i = 0; i < journal.length; i++) {
      if (journal[i].$1 == from) journal[i] = (to, journal[i].$2);
    }
  }

  @override
  Future<List<PrivateEntry>> privateJournal(String owner) async =>
      <PrivateEntry>[
        for (final (String, PrivateEntry) line in journal)
          if (line.$1 == owner) line.$2,
      ].take(500).toList();

  @override
  Future<void> ackPrivate(List<int> seqs) async => journal.removeWhere(
    ((String, PrivateEntry) l) => seqs.contains(l.$2.seq),
  );

  @override
  Future<List<({String key, BackupText text})>> privateStray(
    String owner,
  ) async {
    if (storeBroken) throw StateError("The message store didn't answer");
    final List<String> keys = privateLists[owner] ?? const <String>[];
    final List<SmsMessage> found = <SmsMessage>[
      for (final int threadId in texts.keys)
        for (final SmsMessage m in _kept(threadId))
          if (keys.contains(PhoneNumbers.lookupKey(m.address))) m,
    ]..sort((SmsMessage a, SmsMessage b) => a.id.compareTo(b.id));
    return <({String key, BackupText text})>[
      for (final SmsMessage m in found.take(500))
        (
          key: PhoneNumbers.lookupKey(m.address),
          text: BackupText(
            id: m.id,
            address: m.address,
            body: m.body,
            date: m.date.millisecondsSinceEpoch,
            type: _android(m.box),
          ),
        ),
    ];
  }

  @override
  Future<int> deletePrivateTexts(List<int> ids) async {
    if (!isDefault) return -1;
    int gone = 0;
    for (final int threadId in texts.keys.toList()) {
      final List<SmsMessage> left = <SmsMessage>[
        for (final SmsMessage m in texts[threadId]!)
          if (!ids.contains(m.id)) m,
      ];
      gone += texts[threadId]!.length - left.length;
      if (left.isEmpty) {
        // Android drops a conversation with its last message.
        texts.remove(threadId);
        threads = <Conversation>[
          for (final Conversation c in threads)
            if (c.threadId != threadId) c,
        ];
      } else {
        texts[threadId] = left;
      }
    }
    deletedPrivate.addAll(ids);
    if (gone > 0) changes.value++;
    return gone;
  }

  @override
  Future<void> setPrivateVisible(bool on) async => privateVisible = on;

  @override
  Future<bool> send(String address, String body, {int? sim}) async {
    sent.add((address, body));
    sentFrom.add(sim);
    final String? owner = isDefault ? _ownerOf(address) : null;
    if (owner != null) {
      // Kept back from the message store, with what became of it.
      now = now.add(const Duration(seconds: 1));
      final String id = _textId();
      journal.add((
        owner,
        PrivateEntry(
          seq: _seq++,
          id: id,
          address: address,
          body: body,
          date: now.millisecondsSinceEpoch,
          type: 4,
        ),
      ));
      privateSent.add(id);
      if (!sendWorks) {
        journal.add((owner, PrivateEntry(seq: _seq++, of: id, type: 5)));
      } else if (answersAtOnce) {
        journal.add((owner, PrivateEntry(seq: _seq++, of: id, type: 2)));
      }
      privateChanges.value++;
      return sendWorks;
    }
    if (!sendWorks) return false;
    final int threadId = (await threadIdFor(<String>[address]))!;
    texts[threadId] = <SmsMessage>[
      SmsMessage(
        id: _nextId++,
        threadId: threadId,
        address: address,
        body: body,
        date: DateTime(2026, 11, 29, 12, 30),
        box: SmsBox.sending,
        simId: sim,
      ),
      ...?texts[threadId],
    ];
    return true;
  }

  @override
  Future<bool> resend(int messageId) async {
    resent.add(messageId);
    return resendWorks;
  }

  @override
  Future<bool> markThreadRead(int threadId) async {
    markedRead.add(threadId);
    if (!isDefault) return false;
    texts[threadId] = <SmsMessage>[
      for (final SmsMessage m in texts[threadId] ?? <SmsMessage>[])
        SmsMessage(
          id: m.id,
          threadId: m.threadId,
          address: m.address,
          body: m.body,
          date: m.date,
          box: m.box,
          simId: m.simId,
          delivery: m.delivery,
          starred: m.starred,
          mms: m.mms,
          subject: m.subject,
          attachments: m.attachments,
          notDownloaded: m.notDownloaded,
        ),
    ];
    return true;
  }

  @override
  Future<bool> deleteThread(int threadId) async {
    deletedThreads.add(threadId);
    threads = <Conversation>[
      for (final Conversation c in threads)
        if (c.threadId != threadId) c,
    ];
    return true;
  }

  @override
  Future<bool> deleteMessage(int messageId) async {
    deletedMessages.add(messageId);
    return true;
  }

  @override
  Future<Map<String, String>> systemNames(List<String> numbers) async =>
      <String, String>{
        for (final String n in numbers)
          if (phoneNames.containsKey(n)) n: phoneNames[n]!,
      };

  @override
  Future<void> setVisibleThread(int? threadId) async => visible.add(threadId);

  @override
  Future<void> setNames(
    Map<String, String> names, {
    required bool keep,
  }) async {}

  @override
  Future<void> lockNames() async {}

  @override
  Future<void> clearNames() async {}

  @override
  Future<void> setNativeStrings(Map<String, String> strings) async {}

  @override
  Future<ComposeRequest?> consumeCompose() async => null;

  @override
  Future<ThreadRequest?> consumeThread() async => null;
}

/// The smallest picture there is: one see-through dot, as a PNG file.
final Uint8List onePixelPng = Uint8List.fromList(const <int>[
  // dart format off
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0B, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x60, 0x00, 0x02, 0x00, 0x00, 0x05, 0x00, 0x01, 0x7A, 0x5E, 0xAB, 0x3F, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  // dart format on
]);

/// A picture or group message. Its id is negative, as Android's side
/// hands it over.
SmsMessage pictureMessage(
  int id, {
  String body = '',
  String subject = '',
  int threadId = 1,
  String address = '',
  SmsBox box = SmsBox.received,
  bool read = true,
  DateTime? date,
  List<MmsAttachment> attachments = const <MmsAttachment>[],
  bool notDownloaded = false,
  bool downloading = false,
  bool downloadFailed = false,
}) => SmsMessage(
  id: -id,
  threadId: threadId,
  address: address,
  body: body,
  date: date ?? DateTime(2026, 11, 29, 9, id),
  box: box,
  read: read,
  mms: true,
  subject: subject,
  attachments: attachments,
  notDownloaded: notDownloaded,
  downloading: downloading,
  downloadFailed: downloadFailed,
);

SmsMessage text(
  int id,
  String body, {
  int threadId = 1,
  String address = '+447700900123',
  SmsBox box = SmsBox.received,
  bool read = true,
  DateTime? date,
  int? sim,
  Delivery delivery = Delivery.none,
  bool starred = false,
}) => SmsMessage(
  id: id,
  threadId: threadId,
  address: address,
  body: body,
  date: date ?? DateTime(2026, 11, 29, 9, id),
  box: box,
  read: read,
  simId: sim,
  delivery: delivery,
  starred: starred,
);

/// [child] as the app shows it: the suite's theme, the app's strings, the
/// fake platform and an address book.
Widget inApp(
  Widget child, {
  required FakeSmsPlatform platform,
  List<Contact> contacts = const <Contact>[],
  Locale locale = const Locale('en'),
  List<Override> overrides = const <Override>[],
}) => ProviderScope(
  overrides: [
    ...overrides,
    smsPlatformProvider.overrideWithValue(platform),
    contactsProvider.overrideWith(
      (ref) => Stream<List<Contact>>.value(contacts),
    ),
  ],
  child: MaterialApp(
    theme: ZtTheme.light(accent: messagesAppConfig.accent),
    locale: locale,
    supportedLocales: ZtLanguages.supported,
    localizationsDelegates: const <LocalizationsDelegate<Object>>[
      AppL10n.delegate,
      ...ZtLanguages.delegates,
    ],
    home: child,
  ),
);

/// Presses the attach button and picks "Picture" on the sheet it opens.
Future<void> pickPictureKind(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('attach-picture')));
  await tester.pumpAndSettle();
  final Finder kind = find.byKey(const ValueKey<String>('attach-kind-picture'));
  if (kind.evaluate().isEmpty) return;
  await tester.tap(kind);
  await tester.pump();
}
