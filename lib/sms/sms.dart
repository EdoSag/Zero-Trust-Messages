import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart'
    show ZtAlarm, ZtAlarmAction, ZtAlarms, ZtExactAlarmState;
import 'package:zerotrust_messages/util/phone_numbers.dart';

/// One conversation in Android's message store.
@immutable
class Conversation {
  const Conversation({
    required this.threadId,
    required this.addresses,
    required this.snippet,
    required this.date,
    this.unread = 0,
    this.count = 0,
    this.pinned = false,
    this.archived = false,
    this.muted = false,
    this.blocked = false,
    this.spam = false,
  });

  factory Conversation.fromMap(Map<Object?, Object?> m) => Conversation(
    threadId: (m['threadId'] as num).toInt(),
    addresses: <String>[
      for (final Object? a in (m['addresses'] as List<Object?>?) ?? <Object?>[])
        if (a is String && a.trim().isNotEmpty) a.trim(),
    ],
    snippet: (m['snippet'] as String?) ?? '',
    date: DateTime.fromMillisecondsSinceEpoch(
      (m['date'] as num?)?.toInt() ?? 0,
    ),
    unread: (m['unread'] as num?)?.toInt() ?? 0,
    count: (m['count'] as num?)?.toInt() ?? 0,
    pinned: m['pinned'] == true,
    archived: m['archived'] == true,
    muted: m['muted'] == true,
    blocked: m['blocked'] == true,
    spam: m['spam'] == true,
  );

  final int threadId;

  /// Who it is with: one number or sender name, several for a group.
  final List<String> addresses;

  /// The start of its newest text.
  final String snippet;
  final DateTime date;

  /// Received texts not read yet.
  final int unread;
  final int count;

  /// Kept at the top of the list.
  final bool pinned;

  /// Out of the list, on the Archived page, until a new text arrives.
  final bool archived;

  /// New texts in it arrive without a notification.
  final bool muted;

  /// Its sender is on the phone's list of blocked numbers.
  final bool blocked;

  /// One of the user's rules caught a text in it.
  final bool spam;

  /// Unwanted: shown under "Spam and blocked", not in the list. Its new
  /// texts arrive read and without a notification.
  bool get junk => blocked || spam;

  /// The number to write to, or '' for a group or a conversation Android
  /// kept no number for.
  String get address => addresses.length == 1 ? addresses.first : '';

  bool get isGroup => addresses.length > 1;
}

/// What keeps unwanted texts away, as the user set it. Kept on this
/// phone, on the Android side: a text mostly arrives while the app is
/// locked or closed.
@immutable
class SpamSettings {
  const SpamSettings({
    this.keywords = const <String>[],
    this.names = false,
    this.shortCodes = false,
    this.abroad = false,
    this.unknownApart = false,
    this.categories = false,
    this.deleteCodes = false,
    this.allowed = const <String>[],
    this.homeCode = '',
  });

  factory SpamSettings.fromMap(Map<Object?, Object?> m) => SpamSettings(
    keywords: <String>[
      for (final Object? k in (m['keywords'] as List<Object?>?) ?? <Object?>[])
        if (k is String) k,
    ],
    names: m['names'] == true,
    shortCodes: m['shortCodes'] == true,
    abroad: m['abroad'] == true,
    unknownApart: m['unknownApart'] == true,
    categories: m['categories'] == true,
    deleteCodes: m['deleteCodes'] == true,
    allowed: <String>[
      for (final Object? k in (m['allowed'] as List<Object?>?) ?? <Object?>[])
        if (k is String) k,
    ],
    homeCode: (m['homeCode'] as String?) ?? '',
  );

  /// A text with one of these words in it is caught.
  final List<String> keywords;

  /// Senders that are a name ("MyBank") are caught.
  final bool names;

  /// Senders with a number of up to six digits are caught.
  final bool shortCodes;

  /// Numbers of another country than the phone's own are caught.
  final bool abroad;

  /// People who aren't in the contacts get a list of their own.
  final bool unknownApart;

  /// The list gets tabs by kind (personal, transactions, codes, offers).
  /// Not about spam; kept here with the list's other choices.
  final bool categories;

  /// Texts with a one-time code are deleted a day after they arrive.
  final bool deleteCodes;

  /// Senders the user said are fine: no rule catches them.
  final List<String> allowed;

  /// The country code of the phone's own number, or '' when it isn't
  /// known: [abroad] can't tell then.
  final String homeCode;

  bool get anyRule => keywords.isNotEmpty || names || shortCodes || abroad;

  SpamSettings copyWith({
    List<String>? keywords,
    bool? names,
    bool? shortCodes,
    bool? abroad,
    bool? unknownApart,
    bool? categories,
    bool? deleteCodes,
    List<String>? allowed,
  }) => SpamSettings(
    keywords: keywords ?? this.keywords,
    names: names ?? this.names,
    shortCodes: shortCodes ?? this.shortCodes,
    abroad: abroad ?? this.abroad,
    unknownApart: unknownApart ?? this.unknownApart,
    categories: categories ?? this.categories,
    deleteCodes: deleteCodes ?? this.deleteCodes,
    allowed: allowed ?? this.allowed,
    homeCode: homeCode,
  );

  /// As the Android side takes it. The phone's country isn't a setting.
  Map<String, Object?> toMap() => <String, Object?>{
    'keywords': keywords,
    'names': names,
    'shortCodes': shortCodes,
    'abroad': abroad,
    'unknownApart': unknownApart,
    'categories': categories,
    'deleteCodes': deleteCodes,
    'allowed': allowed,
  };
}

/// Where a text stands (`Telephony.Sms.TYPE`).
enum SmsBox {
  received,
  sent,
  draft,
  sending,
  failed;

  static SmsBox fromAndroid(int type) => switch (type) {
    1 => received,
    2 => sent,
    3 => draft,
    // 4 is the outbox, 6 is queued: both on their way.
    4 || 6 => sending,
    5 => failed,
    _ => received,
  };
}

/// A conversation as the backup sees it: how many texts, and a mark that
/// changes whenever they do.
class BackupThread {
  const BackupThread({
    required this.threadId,
    required this.count,
    required this.mark,
  });

  final int threadId;
  final int count;
  final String mark;
}

/// One text as the backup keeps it: what is needed to put it back, and
/// nothing that only means something on the phone it came from (its SIM,
/// whether it was read).
class BackupText {
  const BackupText({
    required this.address,
    required this.body,
    required this.date,
    required this.type,
    this.id = 0,
    this.dateSent = 0,
  });

  factory BackupText.fromMap(Map<Object?, Object?> m) => BackupText(
    id: (m['id'] as num?)?.toInt() ?? 0,
    address: (m['address'] as String?) ?? '',
    body: (m['body'] as String?) ?? '',
    date: (m['date'] as num?)?.toInt() ?? 0,
    dateSent: (m['dateSent'] as num?)?.toInt() ?? 0,
    type: (m['type'] as num?)?.toInt() ?? 1,
  );

  /// Android's id on the phone it was read from; 0 for a text out of a
  /// backup.
  final int id;
  final String address;
  final String body;

  /// Milliseconds since 1970.
  final int date;
  final int dateSent;

  /// Android's kind: 1 came in, 2 went out, 5 didn't go out.
  final int type;

  Map<String, Object?> toMap() => <String, Object?>{
    'address': address,
    'body': body,
    'date': date,
    'dateSent': dateSent,
    'type': type,
  };
}

/// One line of the phone's journal of private texts: a text that arrived
/// or was written while it couldn't go into the account's items yet, or
/// what became of a text that was written ([of] set).
class PrivateEntry {
  const PrivateEntry({
    required this.seq,
    this.id = '',
    this.address = '',
    this.body = '',
    this.date = 0,
    this.dateSent = 0,
    this.type = 1,
    this.read = true,
    this.of,
  });

  factory PrivateEntry.fromMap(Map<Object?, Object?> m) => PrivateEntry(
    seq: (m['seq'] as num?)?.toInt() ?? 0,
    id: (m['id'] as String?) ?? '',
    address: (m['address'] as String?) ?? '',
    body: (m['body'] as String?) ?? '',
    date: (m['date'] as num?)?.toInt() ?? 0,
    dateSent: (m['dateSent'] as num?)?.toInt() ?? 0,
    type: (m['type'] as num?)?.toInt() ?? 1,
    read: m['read'] != false,
    of: m['of'] as String?,
  );

  /// Its place in the journal, to take it out with once it is kept.
  final int seq;

  /// The text's own id, given on the phone.
  final String id;
  final String address;
  final String body;
  final int date;
  final int dateSent;

  /// Android's kind: 1 came in, 2 went out, 4 on its way, 5 didn't go
  /// out.
  final int type;

  /// False for a text that came in and should show as new.
  final bool read;

  /// Set on a line that only says what became of the text with this id:
  /// [type] is then 2 (went out) or 5 (didn't).
  final String? of;
}

/// What the network said about a sent text, when a delivery report was
/// asked for.
enum Delivery {
  /// No report was asked for.
  none,

  /// Asked for, not here yet.
  waiting,
  delivered,
  failed;

  /// Android's `status` column: -1 none, 0 delivered, 32 waiting, 64 failed.
  static Delivery fromAndroid(int status) => status < 0
      ? none
      : status < 32
      ? delivered
      : status < 64
      ? waiting
      : failed;
}

/// The phone's own number on one SIM.
@immutable
class OwnNumber {
  const OwnNumber({
    required this.sim,
    this.slot = 1,
    this.name = '',
    this.number = '',
    this.fromSim = false,
  });

  factory OwnNumber.fromMap(Map<Object?, Object?> m) => OwnNumber(
    sim: (m['sim'] as num).toInt(),
    slot: (m['slot'] as num?)?.toInt() ?? 1,
    name: ((m['name'] as String?) ?? '').trim(),
    number: ((m['number'] as String?) ?? '').trim(),
    fromSim: m['fromSim'] == true,
  );

  /// Android's id for the SIM ([Sim.id]).
  final int sim;

  /// 1 for the first SIM, 2 for the second.
  final int slot;

  /// The name the user gave the SIM in Android's settings.
  final String name;

  /// '' when the SIM doesn't say it and the user hasn't typed it.
  final String number;

  /// The SIM says it itself; otherwise the user typed it.
  final bool fromSim;

  bool get known => number.isNotEmpty;
}

/// A SIM in the phone (a card or an eSIM) that can send texts.
@immutable
class Sim {
  const Sim({
    required this.id,
    required this.slot,
    this.name = '',
    this.carrier = '',
    this.isDefault = false,
  });

  factory Sim.fromMap(Map<Object?, Object?> m) => Sim(
    id: (m['id'] as num).toInt(),
    slot: (m['slot'] as num?)?.toInt() ?? 1,
    name: ((m['name'] as String?) ?? '').trim(),
    carrier: ((m['carrier'] as String?) ?? '').trim(),
    isDefault: m['isDefault'] == true,
  );

  /// Android's id for the SIM (its subscription id).
  final int id;

  /// 1 for the first SIM, 2 for the second.
  final int slot;

  /// The name the user gave it in Android's settings ("Work"), often the
  /// carrier's name.
  final String name;
  final String carrier;

  /// The SIM Android sends texts from when none is chosen.
  final bool isDefault;
}

/// A picture or another file that came with a picture message (MMS).
@immutable
class MmsAttachment {
  const MmsAttachment({
    required this.partId,
    required this.contentType,
    this.name = '',
  });

  factory MmsAttachment.fromMap(Map<Object?, Object?> m) => MmsAttachment(
    partId: (m['id'] as num).toInt(),
    contentType: ((m['type'] as String?) ?? '').toLowerCase(),
    name: (m['name'] as String?) ?? '',
  );

  /// Android's id of the file, to ask for it.
  final int partId;

  /// What kind of file it is, like `image/jpeg`.
  final String contentType;
  final String name;

  bool get isPicture => contentType.startsWith('image/');
  bool get isVideo => contentType.startsWith('video/');
  bool get isSound => contentType.startsWith('audio/');
  bool get isContactCard =>
      contentType == 'text/x-vcard' || contentType == 'text/vcard';
}

/// One message: a text (SMS), or a picture or group message (MMS).
@immutable
class SmsMessage {
  const SmsMessage({
    required this.id,
    required this.threadId,
    required this.address,
    required this.body,
    required this.date,
    required this.box,
    this.read = true,
    this.simId,
    this.delivery = Delivery.none,
    this.starred = false,
    this.mms = false,
    this.subject = '',
    this.attachments = const <MmsAttachment>[],
    this.notDownloaded = false,
    this.downloading = false,
    this.downloadFailed = false,
  });

  factory SmsMessage.fromMap(Map<Object?, Object?> m) => SmsMessage(
    id: (m['id'] as num).toInt(),
    threadId: (m['threadId'] as num?)?.toInt() ?? 0,
    address: (m['address'] as String?) ?? '',
    body: (m['body'] as String?) ?? '',
    date: DateTime.fromMillisecondsSinceEpoch(
      (m['date'] as num?)?.toInt() ?? 0,
    ),
    box: SmsBox.fromAndroid((m['type'] as num?)?.toInt() ?? 1),
    read: m['read'] != false,
    simId: switch ((m['sim'] as num?)?.toInt()) {
      final int id when id >= 0 => id,
      _ => null,
    },
    delivery: Delivery.fromAndroid((m['status'] as num?)?.toInt() ?? -1),
    starred: m['starred'] == true,
    mms: m['mms'] == true,
    subject: ((m['subject'] as String?) ?? '').trim(),
    attachments: <MmsAttachment>[
      for (final Object? a
          in (m['attachments'] as List<Object?>?) ?? const <Object?>[])
        if (a is Map<Object?, Object?>) MmsAttachment.fromMap(a),
    ],
    notDownloaded: m['notDownloaded'] == true,
    downloading: m['downloading'] == true,
    downloadFailed: m['downloadFailed'] == true,
  );

  /// Unique among all messages. Android numbers texts and picture
  /// messages separately, so a picture message's id is negative here.

  final int id;
  final int threadId;
  final String address;
  final String body;
  final DateTime date;
  final SmsBox box;
  final bool read;

  /// The SIM it came in on or went out from ([Sim.id]), when Android
  /// recorded one.
  final int? simId;
  final Delivery delivery;

  /// Marked with a star, to find again on the Starred page.
  final bool starred;

  /// A picture or group message (MMS). Its [address] is who sent it,
  /// known only in a group; its [body] is the words that came with it.
  final bool mms;

  /// The subject line of a picture message, or ''.
  final String subject;

  /// The pictures and other files of a picture message.
  final List<MmsAttachment> attachments;

  /// A picture message the network still holds for this phone: it
  /// wasn't fetched yet.
  final bool notDownloaded;

  /// Being fetched right now.
  final bool downloading;

  /// The last try to fetch it failed.
  final bool downloadFailed;

  /// Written on this phone, not received.
  bool get mine => box != SmsBox.received;
}

/// Where a message written to go out later stands.
enum ScheduledState {
  /// Waiting for its time.
  waiting,

  /// Its time passed while the phone was off. It wasn't sent, and waits
  /// for the user to send or delete it.
  missed,

  /// It couldn't be handed to the phone at its time.
  failed;

  static ScheduledState fromAndroid(Object? state) => switch (state) {
    'missed' => missed,
    'failed' => failed,
    _ => waiting,
  };
}

/// A message written now, to go out later. It waits on this phone,
/// outside Android's message store, and Android's side sends it at its
/// time, also while the app is locked or closed.
@immutable
class ScheduledMessage {
  const ScheduledMessage({
    required this.id,
    required this.addresses,
    required this.body,
    required this.at,
    this.simId,
    this.state = ScheduledState.waiting,
  });

  factory ScheduledMessage.fromMap(Map<Object?, Object?> m) => ScheduledMessage(
    id: (m['id'] as String?) ?? '',
    addresses: <String>[
      for (final Object? a in (m['addresses'] as List<Object?>?) ?? <Object?>[])
        if (a is String && a.trim().isNotEmpty) a.trim(),
    ],
    body: (m['body'] as String?) ?? '',
    at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num?)?.toInt() ?? 0),
    simId: switch ((m['sim'] as num?)?.toInt()) {
      final int id when id >= 0 => id,
      _ => null,
    },
    state: ScheduledState.fromAndroid(m['state']),
  );

  final String id;

  /// Who it goes to: one number, several for a group.
  final List<String> addresses;
  final String body;

  /// When it goes out.
  final DateTime at;

  /// The SIM it goes out from ([Sim.id]), when one was picked.
  final int? simId;
  final ScheduledState state;

  /// Whether it goes to the people of the conversation with [others],
  /// however their numbers are spelled.
  bool isFor(List<String> others) {
    Set<String> keys(List<String> list) => <String>{
      for (final String a in list)
        if (PhoneNumbers.lookupKey(a).isNotEmpty)
          PhoneNumbers.lookupKey(a)
        else
          a.trim(),
    };
    final Set<String> mine = keys(addresses);
    final Set<String> theirs = keys(others);
    return mine.length == theirs.length && mine.containsAll(theirs);
  }
}

/// A picture the user picked to send, made small enough for the mobile
/// network on the Android side. Also a video or another file picked to
/// send: that one has a [name], and a [preview] only when it is a video.
@immutable
class PickedPicture {
  const PickedPicture({
    required this.token,
    required this.preview,
    this.bytes = 0,
    this.name = '',
    this.type = 'image/jpeg',
  });

  /// The file's name, or '' for a picture.
  final String name;

  /// What kind of file it is ("video/mp4", "application/pdf").
  final String type;

  bool get isVideo => type.startsWith('video/');

  /// Shown as a picture above the message box, not as a named file.
  bool get showsAsPicture => name.isEmpty && preview.isNotEmpty;

  /// Names the ready copy on the Android side.
  final String token;

  /// A small version to show above the message box.
  final Uint8List preview;

  /// How big the copy to send is.
  final int bytes;
}

/// A voice message recorded to send as a picture message (MMS), kept
/// ready on the Android side.
@immutable
class PickedVoice {
  const PickedVoice({required this.token, this.millis = 0, this.bytes = 0});

  /// Names the recording on the Android side.
  final String token;
  final int millis;
  final int bytes;
}

/// Conversation bubbles: whether they are on in ZT Messages, and what
/// Android lets it bubble ("all", "selected", "none", or "unsupported"
/// before Android 11).
@immutable
class BubbleSettings {
  const BubbleSettings({this.on = false, this.allowed = 'unsupported'});

  final bool on;
  final String allowed;

  bool get supported => allowed != 'unsupported';
}

/// A picture picked for private chat.
class ChatPicture {
  const ChatPicture({required this.bytes, this.width, this.height});

  final Uint8List bytes;
  final int? width;
  final int? height;
}

/// A video or another file picked for private chat.
class ChatFile {
  const ChatFile({required this.bytes, required this.name, required this.type});

  final Uint8List bytes;
  final String name;

  /// What kind of file it is ("video/mp4", "application/pdf").
  final String type;
}

/// The file the user picked can't be read as a picture.
class UnreadablePicture implements Exception {
  const UnreadablePicture();
}

/// The file the user picked is more than a picture message takes.
class FileTooBig implements Exception {
  const FileTooBig({required this.limit, this.seconds});

  /// The most a file may weigh, in bytes.
  final int limit;

  /// For a video: about how many seconds of video fit. Null for other
  /// files.
  final int? seconds;
}

/// What another app asked ZT Messages to write ("Message" in ZT Phone, an
/// sms: link, shared text).
@immutable
class ComposeRequest {
  const ComposeRequest({required this.address, required this.body});
  final String address;
  final String body;
}

/// A conversation to open, from its notification.
@immutable
class ThreadRequest {
  const ThreadRequest({
    required this.threadId,
    required this.address,
    this.private = false,
    this.chat = false,
    this.chatNumber = false,
  });

  /// From ZT Contacts' "Message securely": private chat with [address].
  final bool chatNumber;

  /// From the notification of a private conversation, which names
  /// nobody: the private conversations open.
  final bool private;

  /// From the notification of a private chat message: the private chats
  /// open.
  final bool chat;

  /// Null when the notification wasn't about one conversation.
  final int? threadId;
  final String address;
}

/// Android's messaging side: the default Messages app role, the message
/// store, sending. Fakeable in tests.
class SmsPlatform {
  SmsPlatform([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('zt_messages/sms');

  final MethodChannel _channel;

  /// Ticks when Android's message store changes (a text arrived, went out,
  /// was read or deleted, here or in another app).
  final ValueNotifier<int> changes = ValueNotifier<int>(0);

  /// Ticks when another app asks to write a text while the app is open;
  /// the request waits on the Android side until [consumeCompose].
  final ValueNotifier<int> composeRequests = ValueNotifier<int>(0);

  /// Ticks when the phone's journal of private texts has something new.
  final ValueNotifier<int> privateChanges = ValueNotifier<int>(0);

  /// Ticks when a message notification is tapped while the app is open.
  final ValueNotifier<int> threadRequests = ValueNotifier<int>(0);

  bool get isSupported => defaultTargetPlatform == TargetPlatform.android;

  /// Starts hearing from the Android side. Call once.
  void listen() {
    _channel.setMethodCallHandler((MethodCall call) async {
      switch (call.method) {
        case 'smsChanged':
          changes.value++;
        case 'privateChanged':
          privateChanges.value++;
        case 'composePending':
          composeRequests.value++;
        case 'threadPending':
          threadRequests.value++;
      }
    });
  }

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> isDefaultSmsApp() async =>
      await _call<bool>('isDefaultSmsApp') ?? false;

  /// Shows Android's "Set as default Messages app?" question.
  Future<bool> requestDefaultSmsApp() async =>
      await _call<bool>('requestDefaultSmsApp') ?? false;

  Future<bool> canReadMessages() async =>
      await _call<bool>('canReadMessages') ?? false;

  /// Asks for the permissions still missing. True when messages can be
  /// read afterwards.
  Future<bool> requestPermissions() async =>
      await _call<bool>('requestPermissions') ?? false;

  /// Whether a new text would show a notification.
  Future<bool> notificationsReady() async =>
      await _call<bool>('notificationsReady') ?? true;

  Future<void> openNotificationSettings() =>
      _call<void>('openNotificationSettings');

  /// Conversations, newest first.
  Future<List<Conversation>> conversations() async {
    final List<Object?>? rows = await _call<List<Object?>>('conversations');
    return <Conversation>[
      for (final Object? r in rows ?? const <Object?>[])
        Conversation.fromMap(r! as Map<Object?, Object?>),
    ];
  }

  /// The most texts one [messages] call hands over (the same number as
  /// `SmsStore.MAX_MESSAGES` on the Android side).
  static const int maxMessagesPerRead = 500;

  /// Messages of a conversation, newest first: up to [limit] of them (at
  /// most [maxMessagesPerRead]), after skipping the newest [offset]. With
  /// [before], only older ones. With [group], a received picture message
  /// says who it is from.
  Future<List<SmsMessage>> messages(
    int threadId, {
    int limit = 100,
    int offset = 0,
    DateTime? before,
    bool group = false,
  }) async {
    final List<Object?>? rows =
        await _call<List<Object?>>('messages', <String, Object?>{
          'threadId': threadId,
          'limit': limit,
          'offset': offset,
          'before': before?.millisecondsSinceEpoch,
          'group': group,
        });
    return <SmsMessage>[
      for (final Object? r in rows ?? const <Object?>[])
        SmsMessage.fromMap(r! as Map<Object?, Object?>),
    ];
  }

  /// The conversation with [addresses] (one person, or a group together),
  /// made when there isn't one yet.
  Future<int?> threadIdFor(List<String> addresses) async => (await _call<num>(
    'threadIdFor',
    <String, Object?>{'addresses': addresses},
  ))?.toInt();

  /// Who the conversation [threadId] is with: one number or sender name,
  /// several for a group. Empty when Android doesn't know it.
  Future<List<String>> addressesOf(int threadId) async {
    final List<Object?>? rows = await _call<List<Object?>>(
      'addressesOf',
      <String, Object?>{'threadId': threadId},
    );
    return <String>[
      for (final Object? r in rows ?? const <Object?>[])
        if (r is String && r.isNotEmpty) r,
    ];
  }

  /// The phone's own number for each SIM, read from the SIM or typed by
  /// the user. Kept on the phone only; it tells the phone from the others
  /// in a group message.
  Future<List<OwnNumber>> ownNumbers() async {
    final List<Object?>? rows = await _call<List<Object?>>('ownNumbers');
    return <OwnNumber>[
      for (final Object? r in rows ?? const <Object?>[])
        OwnNumber.fromMap(r! as Map<Object?, Object?>),
    ];
  }

  /// Keeps the number the user typed for the SIM [sim], which doesn't say
  /// its own. '' forgets it.
  Future<void> setOwnNumber(int sim, String number) => _call<void>(
    'setOwnNumber',
    <String, Object?>{'sim': sim, 'number': number},
  );

  /// False when the text couldn't be handed to the phone at all. [sim]
  /// is the SIM to send from ([Sim.id]); without it, the one Android uses
  /// for texts.
  Future<bool> send(String address, String body, {int? sim}) async =>
      await _call<bool>('send', <String, Object?>{
        'address': address,
        'body': body,
        'sim': sim ?? -1,
      }) ??
      false;

  /// Opens Android's own picture picker and makes the picked picture
  /// ready to send from [sim]. Null when nothing was picked. Throws
  /// [UnreadablePicture] when the file can't be read as a picture.
  Future<PickedPicture?> pickPicture({int? sim}) async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'pickPicture',
      <String, Object?>{'sim': sim ?? -1},
    );
    if (m == null) return null;
    final Object? token = m['token'];
    final Object? preview = m['preview'];
    if (token is! String || preview is! Uint8List) {
      throw const UnreadablePicture();
    }
    return PickedPicture(
      token: token,
      preview: preview,
      bytes: (m['bytes'] as num?)?.toInt() ?? 0,
    );
  }

  /// Opens Android's picker for a video ([video]) or any file to send in
  /// private chat. A video too big is made smaller on the phone first.
  /// Null when nothing was picked. Throws [FileTooBig] when it can't
  /// fit, and [UnreadablePicture] when the file can't be read.
  Future<ChatFile?> pickChatFile({bool video = false}) async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'pickChatFile',
      <String, Object?>{'video': video},
    );
    if (m == null) return null;
    if (m['tooBig'] == true) {
      throw FileTooBig(
        limit: (m['limit'] as num?)?.toInt() ?? 0,
        seconds: (m['seconds'] as num?)?.toInt(),
      );
    }
    final Object? bytes = m['bytes'];
    if (bytes is! Uint8List) throw const UnreadablePicture();
    return ChatFile(
      bytes: bytes,
      name: m['name'] as String? ?? '',
      type: m['type'] as String? ?? 'application/octet-stream',
    );
  }

  /// Hands a video or file of a private chat to another app to open.
  /// False when no app on the phone opens it.
  Future<bool> openChatFile(
    Uint8List bytes, {
    required String name,
    required String type,
  }) async =>
      await _call<bool>('openChatFile', <String, Object?>{
        'bytes': bytes,
        'name': name,
        'type': type,
      }) ??
      false;

  /// Opens Android's picker for a video ([video]) or any file, and makes
  /// what was picked ready to send from [sim] as a picture message (MMS).
  /// A video too big for the mobile network is made smaller on the phone
  /// first. Null when nothing was picked. Throws [FileTooBig] when it
  /// can't fit, and [UnreadablePicture] when the file can't be read.
  Future<PickedPicture?> pickFile({int? sim, bool video = false}) async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'pickFile',
      <String, Object?>{'sim': sim ?? -1, 'video': video},
    );
    if (m == null) return null;
    if (m['tooBig'] == true) {
      throw FileTooBig(
        limit: (m['limit'] as num?)?.toInt() ?? 0,
        seconds: (m['seconds'] as num?)?.toInt(),
      );
    }
    final Object? token = m['token'];
    if (token is! String) throw const UnreadablePicture();
    final Object? preview = m['preview'];
    return PickedPicture(
      token: token,
      preview: preview is Uint8List ? preview : Uint8List(0),
      bytes: (m['bytes'] as num?)?.toInt() ?? 0,
      name: m['name'] as String? ?? '',
      type: m['type'] as String? ?? 'image/jpeg',
    );
  }

  /// Opens Android's picture picker for a picture to send in private chat:
  /// at most 2048 pixels on its longest side, as JPEG. Null when nothing
  /// was picked. Throws [UnreadablePicture] when it can't be read.
  Future<ChatPicture?> pickChatPicture() async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'pickChatPicture',
    );
    if (m == null) return null;
    final Object? bytes = m['bytes'];
    if (bytes is! Uint8List) throw const UnreadablePicture();
    return ChatPicture(
      bytes: bytes,
      width: (m['width'] as num?)?.toInt(),
      height: (m['height'] as num?)?.toInt(),
    );
  }

  /// Asks for the microphone, for voice notes. True when it may be used.
  Future<bool> askMic() async => await _call<bool>('askMic') ?? false;

  /// Starts recording a voice note. False when the microphone can't be used.
  Future<bool> voiceStart() async => await _call<bool>('voiceStart') ?? false;

  /// Stops recording: the voice note (AAC in MPEG-4) and its length, or
  /// null when nothing was recorded.
  Future<({Uint8List bytes, int millis})?> voiceStop() async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'voiceStop',
    );
    final Object? bytes = m?['bytes'];
    if (bytes is! Uint8List) return null;
    return (bytes: bytes, millis: (m?['millis'] as num?)?.toInt() ?? 0);
  }

  /// Stops recording and throws it away.
  Future<void> voiceCancel() => _call<void>('voiceCancel');

  /// Plays a voice note: its length in milliseconds, or -1 when it can't.
  Future<int> voicePlay(Uint8List bytes) async =>
      await _call<int>('voicePlay', <String, Object?>{'bytes': bytes}) ?? -1;

  Future<void> voiceStopPlaying() => _call<void>('voiceStopPlaying');

  /// The user's quick replies, and whether they changed the usual ones.
  Future<({List<String> list, bool custom})> quickReplies() async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'quickReplies',
    );
    return (
      list: <String>[
        for (final Object? r in (m?['list'] as List<Object?>?) ?? <Object?>[])
          if (r is String && r.trim().isNotEmpty) r,
      ],
      custom: m?['custom'] == true,
    );
  }

  /// Keeps [list] as the quick replies; null goes back to the usual ones.
  Future<void> setQuickReplies(List<String>? list) =>
      _call<void>('setQuickReplies', <String, Object?>{'list': list});

  /// Starts recording a voice message to send by MMS from [sim]: AMR, as
  /// long as the network takes (about 3 minutes). False when the
  /// microphone can't be used, or ZT Messages isn't the default app.
  Future<bool> voiceStartMms({int? sim}) async =>
      await _call<bool>('voiceStartMms', <String, Object?>{'sim': sim ?? -1}) ??
      false;

  /// Stops it and keeps it ready to send. Null when nothing was recorded.
  Future<PickedVoice?> voiceStopMms() async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'voiceStopMms',
    );
    final Object? token = m?['token'];
    if (token is! String) return null;
    return PickedVoice(
      token: token,
      millis: (m?['millis'] as num?)?.toInt() ?? 0,
      bytes: (m?['bytes'] as num?)?.toInt() ?? 0,
    );
  }

  /// Removes a recorded voice message that won't be sent.
  Future<void> discardVoice(PickedVoice voice) =>
      _call<void>('discardPicture', <String, Object?>{'token': voice.token});

  /// Plays a sound of a picture message: its length in milliseconds, or
  /// -1 when it can't be played.
  Future<int> playMmsSound(MmsAttachment file) async =>
      await _call<int>('playMmsSound', <String, Object?>{
        'part': file.partId,
      }) ??
      -1;

  /// Whether bubbles are on, and what Android allows.
  Future<BubbleSettings> bubbles() async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'bubbles',
    );
    final Object? allowed = m?['allowed'];
    return BubbleSettings(
      on: m?['on'] == true,
      allowed: allowed is String ? allowed : 'unsupported',
    );
  }

  /// Turns bubbles on or off. Off also takes the conversation shortcuts
  /// away.
  Future<void> setBubbles(bool on) =>
      _call<void>('setBubbles', <String, Object?>{'on': on});

  /// Opens Android's bubble settings for ZT Messages.
  Future<bool> openBubbleSettings() async =>
      await _call<bool>('openBubbleSettings') ?? false;

  /// Removes a picked picture that won't be sent.
  Future<void> discardPicture(PickedPicture picture) =>
      _call<void>('discardPicture', <String, Object?>{'token': picture.token});

  /// Sends [picture] to [address] as a picture message (MMS), with [body]
  /// as its words (may be empty). False when it couldn't be handed to the
  /// phone; the picture is kept then. Only works while ZT Messages is the
  /// default Messages app.
  Future<bool> sendPicture(
    String address,
    String body,
    PickedPicture picture, {
    int? sim,
  }) => sendToGroup(<String>[address], body, picture: picture, sim: sim);

  /// Sends one message to everyone in [addresses] (a group message, MMS):
  /// they all see each other, and their answers go to everyone. With
  /// [picture], it carries the picture too. False when it couldn't be
  /// handed to the phone. Only works while ZT Messages is the default
  /// Messages app.
  Future<bool> sendToGroup(
    List<String> addresses,
    String body, {
    PickedPicture? picture,
    PickedVoice? voice,
    int? sim,
  }) async =>
      await _call<bool>('sendPictureMessage', <String, Object?>{
        'addresses': addresses,
        'body': body,
        'token': voice?.token ?? picture?.token,
        'sim': sim ?? -1,
      }) ??
      false;

  /// Messages written to go out later, the one that goes first at the
  /// top.
  Future<List<ScheduledMessage>> scheduled() async {
    final List<Object?>? raw = await _call<List<Object?>>('scheduled');
    return <ScheduledMessage>[
      for (final Object? m in raw ?? const <Object?>[])
        if (m is Map<Object?, Object?>) ScheduledMessage.fromMap(m),
    ];
  }

  /// Keeps [body] on the phone to send to [addresses] (one person, or a
  /// group) at [at], from [sim]. Its id, or null when it couldn't be kept.
  ///
  /// The message waits in Android's side of the app; the core's alarm
  /// ([ZtAlarms]) wakes that side at its time to send it, also while the
  /// app is locked or closed.
  Future<String?> schedule(
    List<String> addresses,
    String body,
    DateTime at, {
    int? sim,
  }) async {
    final String? id = await _call<String>('schedule', <String, Object?>{
      'addresses': addresses,
      'body': body,
      'at': at.millisecondsSinceEpoch,
      'sim': sim ?? -1,
    });
    if (id == null) return null;
    if (!await _arm(id, at)) {
      // Without its alarm it would never go out: not kept.
      await _call<bool>('removeScheduled', <String, Object?>{'id': id});
      return null;
    }
    return id;
  }

  /// Another time for a scheduled message. It waits again, also after it
  /// wasn't sent at its first time.
  Future<bool> setScheduledTime(String id, DateTime at) async {
    final bool changed =
        await _call<bool>('setScheduledTime', <String, Object?>{
          'id': id,
          'at': at.millisecondsSinceEpoch,
        }) ??
        false;
    return changed && await _arm(id, at);
  }

  /// The scheduled message won't be sent.
  Future<bool> removeScheduled(String id) async {
    final bool had =
        await _call<bool>('removeScheduled', <String, Object?>{'id': id}) ??
        false;
    await _disarm(id);
    return had;
  }

  /// Sends a scheduled message now. False when it couldn't be handed to
  /// the phone.
  Future<bool> sendScheduledNow(String id) async {
    final bool sent =
        await _call<bool>('sendScheduledNow', <String, Object?>{'id': id}) ??
        false;
    // Taken out of the list either way (a text that couldn't go out comes
    // back as not sent, with no time to wait for).
    await _disarm(id);
    return sent;
  }

  /// Sets the alarm of every message still waiting for its time, once each
  /// time the app starts. The alarms of messages kept by an older version
  /// of the app, which set its own, move to the core's then.
  Future<void> armScheduled() async {
    if (!isSupported) return;
    List<ScheduledMessage> all = const <ScheduledMessage>[];
    try {
      all = await scheduled();
    } on Object {
      // Not readable now: set again the next time the app starts.
    }
    for (final ScheduledMessage m in all) {
      if (m.state != ScheduledState.waiting || m.id.isEmpty) continue;
      if (await _arm(m.id, m.at)) {
        await _call<bool>('dropOldAlarm', <String, Object?>{'id': m.id});
      }
    }
  }

  /// The receiver on Android's side that sends a scheduled message when
  /// its alarm goes off, and the action it is sent with. Neither may
  /// change: an alarm set before an update names them.
  static const String scheduledReceiver =
      'dev.sagron.zerotrustmessages.ScheduledSendReceiver';
  static const String scheduledDueAction =
      'dev.sagron.zerotrustmessages.SCHEDULED_DUE';

  /// Sets (or moves) the alarm of the scheduled message [id] to [at]. Its
  /// id is the message's own, and so is the payload Android's side reads.
  Future<bool> _arm(String id, DateTime at) async {
    if (!isSupported) return false;
    try {
      return await ZtAlarms.instance.schedule(
        ZtAlarm(
          id: id,
          at: at,
          payload: id,
          action: const ZtAlarmAction.broadcast(
            receiver: scheduledReceiver,
            action: scheduledDueAction,
          ),
        ),
      );
    } on Object {
      return false;
    }
  }

  Future<void> _disarm(String id) async {
    if (!isSupported || id.isEmpty) return;
    try {
      await ZtAlarms.instance.cancel(id);
    } on Object {
      // Nothing set: a message whose alarm is gone is never sent by it.
    }
  }

  /// Whether Android lets scheduled messages go out on the minute. Without
  /// its "Alarms & reminders" access they can be a few minutes late.
  Future<bool> canScheduleExactly() async {
    if (!isSupported) return true;
    final ZtExactAlarmState? state = await ZtAlarms.instance.exactState();
    return state?.canBeExact ?? true;
  }

  /// Opens Android's "Alarms & reminders" page for ZT Messages.
  Future<void> openExactAlarmSettings() async {
    if (!isSupported) return;
    await ZtAlarms.instance.openExactSettings();
  }

  /// The SIMs in the phone, first slot first. Empty when the phone
  /// permission is missing.
  Future<List<Sim>> sims() async {
    final List<Object?>? rows = await _call<List<Object?>>('sims');
    return <Sim>[
      for (final Object? r in rows ?? const <Object?>[])
        Sim.fromMap(r! as Map<Object?, Object?>),
    ];
  }

  /// Whether sent texts ask the network for a delivery report. Kept on
  /// the Android side, where a reply from a notification is sent too.
  Future<bool> deliveryReports() async =>
      await _call<bool>('deliveryReports') ?? false;

  Future<void> setDeliveryReports(bool on) =>
      _call<void>('setDeliveryReports', <String, Object?>{'on': on});

  /// Every conversation that has texts, each with a mark that changes
  /// when a text is added to it, removed from it or changes its kind. For
  /// the backup: no words are read.
  Future<List<BackupThread>> backupThreads() async {
    final List<Object?>? rows = await _call<List<Object?>>('backupThreads');
    return <BackupThread>[
      for (final Object? r in rows ?? const <Object?>[])
        if (r is Map<Object?, Object?>)
          BackupThread(
            threadId: (r['threadId'] as num).toInt(),
            count: (r['count'] as num?)?.toInt() ?? 0,
            mark: (r['mark'] as String?) ?? '',
          ),
    ];
  }

  /// The ids and Android kinds of a conversation's texts, oldest first.
  Future<({List<int> ids, List<int> types})> backupIds(int threadId) async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'backupIds',
      <String, Object?>{'threadId': threadId},
    );
    return (
      ids: <int>[...?(m?['ids'] as List<Object?>?)?.cast<int>()],
      types: <int>[...?(m?['types'] as List<Object?>?)?.cast<int>()],
    );
  }

  /// The most texts one [backupTexts] or [restoreTexts] call takes.
  static const int maxBackupTexts = 500;

  /// A conversation's texts with ids from [first] to [last], oldest
  /// first.
  Future<List<BackupText>> backupTexts(
    int threadId,
    int first,
    int last,
  ) async {
    final List<Object?>? rows = await _call<List<Object?>>(
      'backupTexts',
      <String, Object?>{'threadId': threadId, 'first': first, 'last': last},
    );
    return <BackupText>[
      for (final Object? r in rows ?? const <Object?>[])
        if (r is Map<Object?, Object?>) BackupText.fromMap(r),
    ];
  }

  /// Puts texts back into the conversation with [addresses], leaving out
  /// the ones already there. Returns how many were added, -1 when ZT
  /// Messages isn't the default Messages app, or -2 when Android's
  /// message store didn't answer.
  Future<int> restoreTexts(
    List<String> addresses,
    List<BackupText> texts,
  ) async =>
      (await _call<num>('restoreTexts', <String, Object?>{
        'addresses': addresses,
        'texts': <Map<String, Object?>>[
          for (final BackupText t in texts) t.toMap(),
        ],
      }))?.toInt() ??
      -2;

  /// This phone's name for the list of backups.
  Future<String> phoneName() async => await _call<String>('phoneName') ?? '';

  /// The web companion's switch, kept on this phone only. Off by default.
  Future<bool> webLink() async => await _call<bool>('webLink') ?? false;

  Future<void> setWebLink(bool on) =>
      _call<void>('setWebLink', <String, Object?>{'on': on});

  /// Tells Android how many browser tabs are using the phone: while
  /// there are any, it keeps the app running, with a notification.
  Future<void> webLinkBrowsers(int count) =>
      _call<void>('webLinkBrowsers', <String, Object?>{'count': count});

  /// The backup choice made on this phone: '' while off (see
  /// `BackupSetting`).
  Future<String> backupSetting() async =>
      await _call<String>('backupSetting') ?? '';

  Future<void> setBackupSetting(String value) =>
      _call<void>('setBackupSetting', <String, Object?>{'value': value});

  /// The number keys [owner] (an account id) marked private on this
  /// phone: texts to and from them are kept out of Android's message
  /// store.
  Future<List<String>> privateNumbers(String owner) async => <String>[
    ...?(await _call<List<Object?>>('privateNumbers', <String, Object?>{
      'owner': owner,
    }))?.whereType<String>(),
  ];

  Future<void> setPrivateNumbers(String owner, List<String> keys) =>
      _call<void>('setPrivateNumbers', <String, Object?>{
        'owner': owner,
        'keys': keys,
      });

  /// Data kept without an account ([from]) moved into account [to]: the
  /// numbers [from] marked private on this phone, and the texts held for
  /// it, become [to]'s.
  Future<void> adoptPrivate(String from, String to) =>
      _call<void>('adoptPrivate', <String, Object?>{'from': from, 'to': to});

  /// The private texts the phone holds for [owner] until they are moved
  /// into the account's items, oldest first. At most 500 a call.
  Future<List<PrivateEntry>> privateJournal(String owner) async {
    final List<Object?>? rows = await _call<List<Object?>>(
      'privateJournal',
      <String, Object?>{'owner': owner},
    );
    return <PrivateEntry>[
      for (final Object? r in rows ?? const <Object?>[])
        if (r is Map<Object?, Object?>) PrivateEntry.fromMap(r),
    ];
  }

  /// Takes journal lines off the phone: they are in the account's items.
  Future<void> ackPrivate(List<int> seqs) =>
      _call<void>('ackPrivate', <String, Object?>{'seqs': seqs});

  /// Texts of [owner]'s private numbers that sit in Android's message
  /// store, oldest first, each with its number key. At most 500 a call.
  Future<List<({String key, BackupText text})>> privateStray(
    String owner,
  ) async {
    final List<Object?>? rows = await _call<List<Object?>>(
      'privateStray',
      <String, Object?>{'owner': owner},
    );
    return <({String key, BackupText text})>[
      for (final Object? r in rows ?? const <Object?>[])
        if (r is Map<Object?, Object?>)
          (key: (r['key'] as String?) ?? '', text: BackupText.fromMap(r)),
    ];
  }

  /// Takes texts out of Android's message store by their ids. Returns
  /// how many went, or -1 when ZT Messages isn't the default Messages
  /// app.
  Future<int> deletePrivateTexts(List<int> ids) async =>
      (await _call<num>('deletePrivateTexts', <String, Object?>{
        'ids': ids,
      }))?.toInt() ??
      0;

  /// While the private conversations are on screen, a new private text
  /// needs no notification.
  /// Starts the checks for private chat while the app is closed.
  Future<void> wakeStart({
    required String url,
    required String key,
    required String secret,
  }) => _call<void>('wakeStart', <String, Object?>{
    'url': url,
    'key': key,
    'secret': secret,
  });

  /// Stops them; [userOff]: the user turned them off.
  Future<void> wakeStop({required bool userOff}) =>
      _call<void>('wakeStop', <String, Object?>{'userOff': userOff});

  /// The app was opened: the next waiting message notifies again.
  Future<void> wakeSeen() => _call<void>('wakeSeen');

  /// The phone's side of waking (see [ChatWakeState]).
  Future<Map<Object?, Object?>?> wakeState() =>
      _call<Map<Object?, Object?>>('wakeState');

  Future<void> wakeUploaded(String? endpoint) =>
      _call<void>('wakeUploaded', <String, Object?>{'endpoint': endpoint});

  /// UnifiedPush distributor apps on the phone.
  Future<List<String>> pushDistributors() async =>
      (await _call<List<Object?>>('pushDistributors') ?? const <Object?>[])
          .whereType<String>()
          .toList();

  Future<String?> pushDistributor() => _call<String>('pushDistributor');

  Future<void> pushRegister(String distributor) => _call<void>(
    'pushRegister',
    <String, Object?>{'distributor': distributor},
  );

  Future<void> pushUnregister() => _call<void>('pushUnregister');

  /// A private chat message arrived: a notification that names nobody.
  Future<void> notifyChat() => _call<void>('notifyChat');

  /// The private chats were opened: their notification comes down.
  Future<void> cancelChatNotification() =>
      _call<void>('cancelChatNotification');

  Future<void> setPrivateVisible(bool on) =>
      _call<void>('setPrivateVisible', <String, Object?>{'on': on});

  /// Sends a text that didn't go out once more.
  Future<bool> resend(int messageId) async =>
      await _call<bool>('resend', <String, Object?>{'id': messageId}) ?? false;

  Future<bool> markThreadRead(int threadId) async =>
      await _call<bool>('markThreadRead', <String, Object?>{
        'threadId': threadId,
      }) ??
      false;

  Future<bool> deleteThread(int threadId) async =>
      await _call<bool>('deleteThread', <String, Object?>{
        'threadId': threadId,
      }) ??
      false;

  Future<bool> deleteMessage(int messageId) async =>
      await _call<bool>('deleteMessage', <String, Object?>{'id': messageId}) ??
      false;

  Future<void> _setThreadMark(int threadId, String kind, bool on) =>
      _call<void>('setThreadMark', <String, Object?>{
        'threadId': threadId,
        'kind': kind,
        'on': on,
      });

  /// Pinned conversations stay at the top of the list. Like archiving,
  /// muting and stars, this is kept on this phone only and works without
  /// being the default Messages app.
  Future<void> setPinned(int threadId, bool on) =>
      _setThreadMark(threadId, 'pinned', on);

  /// An archived conversation leaves the list until a new text arrives
  /// in it.
  Future<void> setArchived(int threadId, bool on) =>
      _setThreadMark(threadId, 'archived', on);

  /// A muted conversation gets its texts without a notification.
  Future<void> setMuted(int threadId, bool on) =>
      _setThreadMark(threadId, 'muted', on);

  Future<SpamSettings> spamSettings() async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'spamSettings',
    );
    return m == null ? const SpamSettings() : SpamSettings.fromMap(m);
  }

  Future<void> setSpamSettings(SpamSettings settings) =>
      _call<void>('setSpamSettings', settings.toMap());

  /// Marks a conversation as spam, or says it isn't: its sender
  /// ([address], '' for a group) is then left alone by every rule.
  Future<void> setSpam(int threadId, String address, bool on) => _call<void>(
    'setSpam',
    <String, Object?>{'threadId': threadId, 'address': address, 'on': on},
  );

  /// Whether the phone's list of blocked numbers can be changed: only
  /// the default Messages and Phone apps may.
  Future<bool> canBlock() async => await _call<bool>('canBlock') ?? false;

  /// Puts [address] on the phone's list of blocked numbers, shared with
  /// the Phone app, or takes it off. False when Android refused.
  Future<bool> setBlocked(String address, bool on) async =>
      await _call<bool>('setBlocked', <String, Object?>{
        'address': address,
        'on': on,
      }) ??
      false;

  /// Opens Android's own list of blocked numbers.
  Future<bool> openBlockedNumbers() async =>
      await _call<bool>('openBlockedNumbers') ?? false;

  /// Puts a one-time code on the clipboard, marked as sensitive so
  /// Android doesn't show it in its "copied" preview. `copied` is false
  /// when Android refused; `said` is true when Android says "copied"
  /// itself (13 and later), so the app needn't.
  Future<({bool copied, bool said})> copyCode(String code) async {
    final Map<Object?, Object?>? answer = await _call<Map<Object?, Object?>>(
      'copyCode',
      <String, Object?>{'code': code},
    );
    return (copied: answer?['copied'] == true, said: answer?['said'] == true);
  }

  Future<void> setStarred(SmsMessage message, bool on) =>
      _call<void>('setStarred', <String, Object?>{
        'id': message.id,
        'date': message.date.millisecondsSinceEpoch,
        'on': on,
      });

  /// Starred texts from every conversation, newest first.
  Future<List<SmsMessage>> starred() async {
    final List<Object?>? rows = await _call<List<Object?>>('starred');
    return <SmsMessage>[
      for (final Object? r in rows ?? const <Object?>[])
        SmsMessage.fromMap(r! as Map<Object?, Object?>),
    ];
  }

  /// Texts with [query] in their words, from every conversation, newest
  /// first, at most [limit].
  Future<List<SmsMessage>> search(String query, {int limit = 100}) async {
    final List<Object?>? rows = await _call<List<Object?>>(
      'search',
      <String, Object?>{'query': query, 'limit': limit},
    );
    return <SmsMessage>[
      for (final Object? r in rows ?? const <Object?>[])
        SmsMessage.fromMap(r! as Map<Object?, Object?>),
    ];
  }

  /// A picture of a picture message, made small enough to show: no side
  /// longer than [maxSide]. Null when it can't be read as a picture.
  Future<Uint8List?> mmsPicture(int partId, {int maxSide = 1024}) =>
      _call<Uint8List>('mmsPicture', <String, Object?>{
        'part': partId,
        'maxSide': maxSide,
      });

  /// Asks Android to fetch a picture message the network still holds
  /// ([SmsMessage.notDownloaded]). False when it couldn't be started;
  /// the list changes when it arrives or fails.
  Future<bool> downloadMms(SmsMessage message) async =>
      await _call<bool>('downloadMms', <String, Object?>{'id': message.id}) ??
      false;

  /// Hands a file of a picture message (a video, a sound, a contact card)
  /// to an app that can open it. False when none can.
  Future<bool> openAttachment(MmsAttachment file) async =>
      await _call<bool>('openAttachment', <String, Object?>{
        'part': file.partId,
        'name': file.name,
        'type': file.contentType,
      }) ??
      false;

  /// Names the phone's own contacts give [numbers], for the ones ZT
  /// Contacts doesn't know.
  Future<Map<String, String>> systemNames(List<String> numbers) async {
    if (numbers.isEmpty) return const <String, String>{};
    final Map<Object?, Object?>? found = await _call<Map<Object?, Object?>>(
      'systemNames',
      <String, Object?>{'numbers': numbers},
    );
    return <String, String>{
      for (final MapEntry<Object?, Object?> e
          in (found ?? const <Object?, Object?>{}).entries)
        if (e.key is String && e.value is String)
          e.key! as String: e.value! as String,
    };
  }

  /// The conversation on screen, which needs no notification; null when
  /// none is.
  Future<void> setVisibleThread(int? threadId) =>
      _call<void>('setVisibleThread', <String, Object?>{'threadId': threadId});

  /// Names by lookup key for notifications. With [keep] they also stay on
  /// this phone, encrypted with a key in Android's Keystore, for when the
  /// app is locked or closed.
  Future<void> setNames(Map<String, String> names, {required bool keep}) =>
      _call<void>('setNames', <String, Object?>{'names': names, 'keep': keep});

  /// The vault locked: the names held in memory go.
  Future<void> lockNames() => _call<void>('lockNames');

  /// Signed out: no names stay on this phone.
  Future<void> clearNames() => _call<void>('clearNames');

  Future<void> setNativeStrings(Map<String, String> strings) =>
      _call<void>('setNativeStrings', <String, Object?>{'strings': strings});

  Future<ComposeRequest?> consumeCompose() async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'consumeCompose',
    );
    if (m == null) return null;
    return ComposeRequest(
      address: (m['address'] as String?) ?? '',
      body: (m['body'] as String?) ?? '',
    );
  }

  Future<ThreadRequest?> consumeThread() async {
    final Map<Object?, Object?>? m = await _call<Map<Object?, Object?>>(
      'consumeThread',
    );
    if (m == null) return null;
    final int id = (m['threadId'] as num?)?.toInt() ?? -1;
    return ThreadRequest(
      threadId: id < 0 ? null : id,
      address: (m['address'] as String?) ?? '',
      private: m['private'] == true,
      chat: m['chat'] == true,
      chatNumber: m['chatNumber'] == true,
    );
  }
}

final smsPlatformProvider = Provider<SmsPlatform>((ref) => SmsPlatform());

/// Pictures of picture messages already made ready to show, so scrolling
/// back to one doesn't read it from Android again. Holds the newest few.
class PictureCache {
  PictureCache(this._platform, {this.capacity = 40});

  final SmsPlatform _platform;
  final int capacity;
  final Map<(int, int), Future<Uint8List?>> _held =
      <(int, int), Future<Uint8List?>>{};

  Future<Uint8List?> get(int partId, {int maxSide = 1024}) {
    final (int, int) key = (partId, maxSide);
    final Future<Uint8List?>? held = _held.remove(key);
    // Put back at the end: the least recently used one goes first.
    final Future<Uint8List?> picture =
        held ??
        _platform
            .mmsPicture(partId, maxSide: maxSide)
            .catchError((Object _) => null);
    _held[key] = picture;
    while (_held.length > capacity) {
      _held.remove(_held.keys.first);
    }
    return picture;
  }
}

final pictureCacheProvider = Provider<PictureCache>(
  (ref) => PictureCache(ref.watch(smsPlatformProvider)),
);

/// Rebuilds whatever watches it when Android's message store changes.
final smsChangesProvider = NotifierProvider<SmsChanges, int>(SmsChanges.new);

class SmsChanges extends Notifier<int> {
  @override
  int build() {
    final SmsPlatform platform = ref.watch(smsPlatformProvider);
    void bump() => state = platform.changes.value;
    platform.changes.addListener(bump);
    ref.onDispose(() => platform.changes.removeListener(bump));
    return platform.changes.value;
  }
}

/// Whether ZT Messages is the default Messages app. Refresh with
/// `ref.invalidate(defaultSmsAppProvider)`.
final defaultSmsAppProvider = FutureProvider<bool>(
  (ref) => ref.watch(smsPlatformProvider).isDefaultSmsApp(),
);

/// Whether the app may read texts (it is the default app, or the user
/// allowed reading only).
final canReadMessagesProvider = FutureProvider<bool>((ref) {
  ref.watch(defaultSmsAppProvider);
  return ref.watch(smsPlatformProvider).canReadMessages();
});

/// See [SmsPlatform.notificationsReady].
final notificationsReadyProvider = FutureProvider<bool>((ref) {
  ref.watch(defaultSmsAppProvider);
  return ref.watch(smsPlatformProvider).notificationsReady();
});

/// Conversations, newest first. Follows the message store.
final conversationsProvider = FutureProvider<List<Conversation>>((ref) async {
  ref.watch(smsChangesProvider);
  if (!await ref.watch(canReadMessagesProvider.future)) {
    return const <Conversation>[];
  }
  return ref.watch(smsPlatformProvider).conversations();
});

/// Starred texts, newest first. Follows the message store.
final starredProvider = FutureProvider<List<SmsMessage>>((ref) async {
  ref.watch(smsChangesProvider);
  if (!await ref.watch(canReadMessagesProvider.future)) {
    return const <SmsMessage>[];
  }
  return ref.watch(smsPlatformProvider).starred();
});

/// Messages written to go out later, the one that goes first at the top.
/// Follows the message store: Android's side says so when one goes out.
final scheduledProvider = FutureProvider<List<ScheduledMessage>>((ref) async {
  ref.watch(smsChangesProvider);
  try {
    return await ref.watch(smsPlatformProvider).scheduled();
  } on Object {
    return const <ScheduledMessage>[];
  }
});

/// Whether scheduled messages can go out on the minute
/// ([SmsPlatform.canScheduleExactly]).
final exactSchedulingProvider = FutureProvider<bool>((ref) async {
  try {
    return await ref.watch(smsPlatformProvider).canScheduleExactly();
  } on Object {
    return true;
  }
});

/// The fewest letters a search inside all texts starts with.
const int minTextSearchLength = 2;

/// Texts with the given words in them, from every conversation, newest
/// first. Waits a moment first, so typing a word doesn't search for each
/// of its letters.
final textSearchProvider = FutureProvider.autoDispose
    .family<List<SmsMessage>, String>((ref, String query) async {
      final SmsPlatform platform = ref.watch(smsPlatformProvider);
      ref.watch(smsChangesProvider);
      if (query.trim().length < minTextSearchLength) {
        return const <SmsMessage>[];
      }
      bool gone = false;
      ref.onDispose(() => gone = true);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (gone || !await platform.canReadMessages()) {
        return const <SmsMessage>[];
      }
      return platform.search(query.trim());
    });

/// The phone's own numbers, one per SIM.
final ownNumbersProvider = FutureProvider<List<OwnNumber>>((ref) async {
  try {
    return await ref.watch(smsPlatformProvider).ownNumbers();
  } on Object {
    return const <OwnNumber>[];
  }
});

/// The SIMs in the phone. More than one means the user chooses which one
/// a text goes out from.
final simsProvider = FutureProvider<List<Sim>>((ref) async {
  try {
    return await ref.watch(smsPlatformProvider).sims();
  } on Object {
    return const <Sim>[];
  }
});

/// "Delivery reports" in settings. Off by default. On this phone only.
final deliveryReportsProvider = NotifierProvider<DeliveryReports, bool>(
  DeliveryReports.new,
);

class DeliveryReports extends Notifier<bool> {
  @override
  bool build() {
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final bool on = await ref.read(smsPlatformProvider).deliveryReports();
      if (ref.mounted) state = on;
    } on Object {
      // Unreadable: stays off.
    }
  }

  Future<void> set(bool on) async {
    state = on;
    await ref.read(smsPlatformProvider).setDeliveryReports(on);
  }
}

/// The user's settings against unwanted texts.
final spamSettingsProvider =
    NotifierProvider<SpamSettingsNotifier, SpamSettings>(
      SpamSettingsNotifier.new,
    );

class SpamSettingsNotifier extends Notifier<SpamSettings> {
  @override
  SpamSettings build() {
    _load();
    return const SpamSettings();
  }

  Future<void> _load() async {
    try {
      final SpamSettings now = await ref
          .read(smsPlatformProvider)
          .spamSettings();
      if (ref.mounted) state = now;
    } on Object {
      // Unreadable: nothing is on.
    }
  }

  /// Reads them again: "not spam" adds a sender on the Android side.
  Future<void> reload() => _load();

  Future<void> set(SpamSettings settings) async {
    state = settings;
    await ref.read(smsPlatformProvider).setSpamSettings(settings);
  }
}
