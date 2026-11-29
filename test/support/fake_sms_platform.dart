import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/messages_config.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/contacts/vault_contacts.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/sms/sms.dart';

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
  bool sendWorks;
  List<Conversation> threads;

  /// By conversation, newest first.
  Map<int, List<SmsMessage>> texts;
  Map<String, String> phoneNames;

  /// The SIMs in the phone.
  List<Sim> simCards;
  bool reports = false;

  /// The SIM each sent text was asked to go out from.
  final List<int?> sentFrom = <int?>[];

  final List<(String, String)> sent = <(String, String)>[];
  final List<int> resent = <int>[];

  /// Every read of a conversation's texts: (offset, limit).
  final List<(int, int)> reads = <(int, int)>[];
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
  }) async {
    reads.add((offset, limit));
    return (texts[threadId] ?? <SmsMessage>[])
        .skip(offset)
        .take(limit.clamp(1, SmsPlatform.maxMessagesPerRead))
        .toList();
  }

  @override
  Future<int?> threadIdFor(String address) async {
    for (final Conversation c in threads) {
      if (c.address == address) return c.threadId;
    }
    for (final MapEntry<int, List<SmsMessage>> e in texts.entries) {
      if (e.value.any((SmsMessage m) => m.address == address)) return e.key;
    }
    return 900;
  }

  @override
  Future<List<Sim>> sims() async => simCards;

  @override
  Future<bool> deliveryReports() async => reports;

  @override
  Future<void> setDeliveryReports(bool on) async => reports = on;

  @override
  Future<bool> send(String address, String body, {int? sim}) async {
    sent.add((address, body));
    sentFrom.add(sim);
    if (!sendWorks) return false;
    final int threadId = (await threadIdFor(address))!;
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
    return true;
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
);

/// [child] as the app shows it: the suite's theme, the app's strings, the
/// fake platform and an address book.
Widget inApp(
  Widget child, {
  required FakeSmsPlatform platform,
  List<Contact> contacts = const <Contact>[],
  Locale locale = const Locale('en'),
}) => ProviderScope(
  overrides: [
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
