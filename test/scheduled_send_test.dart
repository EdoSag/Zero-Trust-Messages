import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/scheduled_pages.dart';
import 'package:zerotrust_messages/pages/settings_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/when.dart';

import 'support/fake_sms_platform.dart';

const String _ada = '+447700900123';
const String _bob = '+15550111';

const List<Contact> _contacts = <Contact>[
  Contact(id: 'ada', name: 'Ada Lovelace', phones: <String>['07700 900123']),
  Contact(id: 'bob', name: 'Bob Kahn', phones: <String>[_bob]),
];

Map<int, List<SmsMessage>> _texts() => <int, List<SmsMessage>>{
  1: <SmsMessage>[
    text(2, 'On my way', box: SmsBox.sent),
    text(1, 'Where are you?'),
  ],
};

/// Tomorrow at 08:00, the ready-made time every hour of the day offers.
DateTime _tomorrowMorning() {
  final DateTime now = DateTime.now();
  return DateTime(now.year, now.month, now.day + 1, 8);
}

Future<FakeSmsPlatform> _open(
  WidgetTester tester, {
  FakeSmsPlatform? platform,
  List<String> addresses = const <String>[_ada],
  int? threadId = 1,
  Locale locale = const Locale('en'),
}) async {
  final FakeSmsPlatform fake = platform ?? FakeSmsPlatform(messages: _texts());
  await tester.pumpWidget(
    inApp(
      ThreadPage(threadId: threadId, addresses: addresses),
      platform: fake,
      contacts: _contacts,
      locale: locale,
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

Finder _key(String key) => find.byKey(ValueKey<String>(key));

Future<void> _snack(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Waits until the snackbar has left, so what it covered can be tapped.
Future<void> _gone(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  test('the ready-made times lie ahead, and tonight ends at eight', () {
    final Map<SendWhen, DateTime> morning = sendTimeChoices(
      DateTime(2026, 11, 29, 10, 15, 40),
    );
    expect(morning.keys, <SendWhen>[
      SendWhen.in1Hour,
      SendWhen.tonight,
      SendWhen.tomorrowMorning,
    ]);
    // On the minute, not 40 seconds past it.
    expect(morning[SendWhen.in1Hour], DateTime(2026, 11, 29, 11, 15));
    expect(morning[SendWhen.tonight], DateTime(2026, 11, 29, 21));
    expect(morning[SendWhen.tomorrowMorning], DateTime(2026, 11, 30, 8));

    final Map<SendWhen, DateTime> evening = sendTimeChoices(
      DateTime(2026, 11, 30, 20, 5),
    );
    expect(evening.keys, <SendWhen>[
      SendWhen.in1Hour,
      SendWhen.tomorrowMorning,
    ]);
    // The first of the next month.
    expect(evening[SendWhen.tomorrowMorning], DateTime(2026, 12, 1, 8));
  });

  test('a scheduled message from Android, and whose conversation it is', () {
    final ScheduledMessage m = ScheduledMessage.fromMap(<Object?, Object?>{
      'id': 'abc',
      'addresses': <Object?>['+44 7700 900123', ' '],
      'body': 'Happy birthday',
      'at': 1795000000000,
      'sim': -1,
      'state': 'missed',
    });
    expect(m.id, 'abc');
    expect(m.addresses, <String>['+44 7700 900123']);
    expect(m.at, DateTime.fromMillisecondsSinceEpoch(1795000000000));
    expect(m.simId, isNull);
    expect(m.state, ScheduledState.missed);
    // The same person, spelled another way.
    expect(m.isFor(<String>['07700 900123']), isTrue);
    expect(m.isFor(<String>[_bob]), isFalse);
    // Not a group they are in.
    expect(m.isFor(<String>['07700 900123', _bob]), isFalse);

    final ScheduledMessage group = ScheduledMessage(
      id: 'g',
      addresses: const <String>[_ada, _bob],
      body: 'Dinner?',
      at: DateTime(2026, 12, 1, 8),
      simId: 7,
    );
    expect(group.isFor(<String>[_bob, '07700 900123']), isTrue);
    expect(group.isFor(<String>[_bob]), isFalse);
    expect(ScheduledState.fromAndroid('failed'), ScheduledState.failed);
    expect(ScheduledState.fromAndroid(null), ScheduledState.waiting);
  });

  testWidgets('when a message goes out reads as part of a sentence', (
    WidgetTester tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      inApp(
        Builder(
          builder: (BuildContext c) {
            context = c;
            return const SizedBox();
          },
        ),
        platform: FakeSmsPlatform(),
      ),
    );
    await tester.pumpAndSettle();
    final DateTime now = DateTime(2026, 11, 29, 10);
    expect(
      sendTimeLabel(context, DateTime(2026, 11, 29, 21), now),
      'today at 9:00 PM',
    );
    expect(
      sendTimeLabel(context, DateTime(2026, 11, 30, 8), now),
      'tomorrow at 8:00 AM',
    );
    expect(
      sendTimeLabel(context, DateTime(2026, 12, 3, 8, 30), now),
      'Dec 3 at 8:30 AM',
    );
    expect(
      sendTimeLabel(context, DateTime(2027, 1, 2, 8), now),
      'Jan 2, 2027 at 8:00 AM',
    );
  });

  testWidgets('the clock keeps what is written for a time picked', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);

    // The clock sits inside the box, before the send button.
    final Rect box = tester.getRect(_key('message-box'));
    final Rect clock = tester.getRect(_key('schedule-send'));
    final Rect send = tester.getRect(_key('send'));
    expect(clock.left, greaterThan(box.left + 200));
    expect(clock.right, lessThanOrEqualTo(box.right));
    expect(clock.right, lessThanOrEqualTo(send.left));
    expect(clock.center.dy, closeTo(box.center.dy, 2));

    await tester.enterText(_key('message-box'), 'Happy birthday');
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();

    // The times, one under the other, each with its hour at the end.
    expect(find.text('When should it go out?'), findsOneWidget);
    final Rect inHour = tester.getRect(_key('send-in1Hour'));
    final Rect tomorrow = tester.getRect(_key('send-tomorrowMorning'));
    final Rect own = tester.getRect(_key('send-own-time'));
    expect(inHour.top, lessThan(tomorrow.top));
    expect(tomorrow.bottom, lessThanOrEqualTo(own.top));
    final Rect hour = tester.getRect(find.text('8:00 AM'));
    expect(hour.center.dy, closeTo(tomorrow.center.dy, 2));
    expect(hour.left, greaterThan(tomorrow.center.dx));
    expect(hour.right, lessThanOrEqualTo(tomorrow.right));
    // Nothing about being late when Android allows exact times.
    expect(_key('schedule-inexact'), findsNothing);

    await tester.tap(_key('send-tomorrowMorning'));
    await tester.pumpAndSettle();

    // Kept, not sent.
    expect(platform.sent, isEmpty);
    expect(platform.waiting, hasLength(1));
    expect(platform.waiting.single.addresses, <String>[_ada]);
    expect(platform.waiting.single.body, 'Happy birthday');
    expect(platform.waiting.single.at, _tomorrowMorning());
    expect(
      tester.widget<TextField>(_key('message-box')).controller!.text,
      isEmpty,
    );

    // It shows after the newest text, on the side of the texts written
    // here, above the box, with its time under it.
    final Rect bubble = tester.getRect(_key('scheduled-s1'));
    final Rect newest = tester.getRect(_key('bubble-2'));
    final Rect status = tester.getRect(_key('scheduled-status-s1'));
    expect(bubble.top, greaterThanOrEqualTo(newest.bottom));
    expect(bubble.right, greaterThan(760));
    expect(bubble.left, greaterThan(100));
    expect(status.top, greaterThanOrEqualTo(bubble.bottom));
    expect(status.bottom, lessThanOrEqualTo(box.top));
    expect(
      tester.widget<Text>(_key('scheduled-status-s1')).data,
      'Goes out tomorrow at 8:00 AM',
    );
    expect(find.text('Happy birthday'), findsOneWidget);
  });

  testWidgets('a date and time of one\'s own: an hour from now to start with', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    await tester.enterText(_key('message-box'), 'See you there');
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    final DateTime before = DateTime.now();
    await tester.tap(_key('send-own-time'));
    await tester.pumpAndSettle();
    // The day, then the hour.
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final DateTime at = platform.waiting.single.at;
    expect(at.second, 0);
    expect(at.isAfter(before.add(const Duration(minutes: 58))), isTrue);
    expect(at.isBefore(before.add(const Duration(minutes: 62))), isTrue);
    expect(_key('scheduled-s1'), findsOneWidget);
  });

  testWidgets('nothing written, or a picture: said, and no time is asked', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    await tester.tap(_key('schedule-send'));
    await _snack(tester);
    expect(
      find.text('Write the message first, then pick when it goes out.'),
      findsOneWidget,
    );
    expect(find.text('When should it go out?'), findsNothing);
    await _gone(tester);

    platform.nextPicture = PickedPicture(
      token: 'picked-1.jpg',
      preview: onePixelPng,
      bytes: 1200,
    );
    await tester.tap(_key('attach-picture'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('message-box'), 'Look');
    await tester.tap(_key('schedule-send'));
    await _snack(tester);
    expect(
      find.text(
        "A picture can't be sent later yet. Remove it, or send it now.",
      ),
      findsOneWidget,
    );
    expect(find.text('When should it go out?'), findsNothing);
    expect(platform.waiting, isEmpty);
  });

  testWidgets('a message that could not be kept stays in the box', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.sendWorks = false;
    await tester.enterText(_key('message-box'), 'Later');
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    await tester.tap(_key('send-tomorrowMorning'));
    await _snack(tester);
    expect(find.text("Couldn't keep the message for later."), findsOneWidget);
    expect(
      tester.widget<TextField>(_key('message-box')).controller!.text,
      'Later',
    );
  });

  testWidgets('without exact alarms the sheet says so and opens the setting', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(messages: _texts())
      ..exactAlarms = false;
    await _open(tester, platform: platform);
    await tester.enterText(_key('message-box'), 'Later');
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();

    // Above the times.
    final Rect note = tester.getRect(_key('schedule-inexact'));
    expect(find.text('May be a few minutes late'), findsOneWidget);
    expect(
      note.bottom,
      lessThanOrEqualTo(tester.getRect(_key('send-in1Hour')).top),
    );
    await tester.tap(_key('schedule-inexact'));
    await tester.pumpAndSettle();
    expect(platform.exactSettingsOpened, 1);
  });

  testWidgets('a waiting message can go now, move, be changed or deleted', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(messages: _texts())
      ..waiting = <ScheduledMessage>[
        ScheduledMessage(
          id: 'a',
          addresses: const <String>[_ada],
          body: 'First',
          at: _tomorrowMorning(),
        ),
        ScheduledMessage(
          id: 'b',
          addresses: const <String>[_ada],
          body: 'Second',
          at: _tomorrowMorning().add(const Duration(hours: 2)),
        ),
        ScheduledMessage(
          id: 'c',
          addresses: const <String>[_ada],
          body: 'Third',
          at: _tomorrowMorning().add(const Duration(hours: 4)),
        ),
        // Someone else's: not shown here.
        ScheduledMessage(
          id: 'x',
          addresses: const <String>[_bob],
          body: 'For Bob',
          at: _tomorrowMorning(),
        ),
      ];
    await _open(tester, platform: platform);

    // In the order they go out, the first one on top.
    expect(find.text('For Bob'), findsNothing);
    final Rect a = tester.getRect(_key('scheduled-a'));
    final Rect b = tester.getRect(_key('scheduled-b'));
    final Rect c = tester.getRect(_key('scheduled-c'));
    expect(a.bottom, lessThan(b.top));
    expect(b.bottom, lessThan(c.top));

    // The four things to do, one under the other.
    await tester.tap(_key('scheduled-a'));
    await tester.pumpAndSettle();
    final List<double> tops = <double>[
      for (final String k in <String>[
        'scheduled-send-now',
        'scheduled-change-time',
        'scheduled-edit-text',
        'scheduled-delete',
      ])
        tester.getRect(_key(k)).top,
    ];
    expect(tops, List<double>.of(tops)..sort());
    expect(tops.toSet(), hasLength(4));

    // Send now: it becomes a text of the conversation.
    await tester.tap(_key('scheduled-send-now'));
    await tester.pumpAndSettle();
    expect(platform.sentNow, <String>['a']);
    expect(platform.sent, <(String, String)>[(_ada, 'First')]);
    expect(_key('scheduled-a'), findsNothing);
    expect(find.text('First'), findsOneWidget);

    // Change time.
    await tester.tap(_key('scheduled-b'));
    await tester.pumpAndSettle();
    await tester.tap(_key('scheduled-change-time'));
    await tester.pumpAndSettle();
    await tester.tap(_key('send-tomorrowMorning'));
    await tester.pumpAndSettle();
    expect(
      platform.waiting.firstWhere((ScheduledMessage m) => m.id == 'b').at,
      _tomorrowMorning(),
    );
    expect(
      tester.widget<Text>(_key('scheduled-status-b')).data,
      'Goes out tomorrow at 8:00 AM',
    );

    // Edit text: back into the box, no longer waiting.
    await tester.tap(_key('scheduled-b'));
    await tester.pumpAndSettle();
    await tester.tap(_key('scheduled-edit-text'));
    await tester.pumpAndSettle();
    expect(_key('scheduled-b'), findsNothing);
    expect(
      tester.widget<TextField>(_key('message-box')).controller!.text,
      'Second',
    );

    // Delete.
    await tester.tap(_key('scheduled-c'));
    await tester.pumpAndSettle();
    await tester.tap(_key('scheduled-delete'));
    await tester.pumpAndSettle();
    expect(_key('scheduled-c'), findsNothing);
    expect(platform.waiting.map((ScheduledMessage m) => m.id), <String>['x']);
  });

  testWidgets('a message the phone was off for says so, in the error colour', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(messages: _texts())
      ..waiting = <ScheduledMessage>[
        ScheduledMessage(
          id: 'm',
          addresses: const <String>[_ada],
          body: 'Good luck today',
          at: DateTime.now().subtract(const Duration(hours: 5)),
          state: ScheduledState.missed,
        ),
        ScheduledMessage(
          id: 'f',
          addresses: const <String>[_ada],
          body: 'Second try',
          at: DateTime.now().subtract(const Duration(minutes: 5)),
          state: ScheduledState.failed,
        ),
      ];
    await _open(tester, platform: platform);
    final Text missed = tester.widget<Text>(_key('scheduled-status-m'));
    expect(
      missed.data,
      'Not sent: the phone was off at its time. Tap to send or delete.',
    );
    final BuildContext context = tester.element(_key('scheduled-status-m'));
    expect(missed.style?.color, Theme.of(context).colorScheme.error);
    expect(
      tester.widget<Text>(_key('scheduled-status-f')).data,
      "Couldn't be sent at its time. Tap to try again.",
    );
    // The long words wrap inside the screen, under their bubble.
    final Rect status = tester.getRect(_key('scheduled-status-m'));
    expect(status.left, greaterThanOrEqualTo(0));
    expect(status.right, lessThanOrEqualTo(800));
    expect(
      status.top,
      greaterThanOrEqualTo(tester.getRect(_key('scheduled-m')).bottom),
    );
  });

  testWidgets('a conversation with nothing but a waiting message shows it', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform()
      ..waiting = <ScheduledMessage>[
        ScheduledMessage(
          id: 'n',
          addresses: const <String>[_bob],
          body: 'See you at the station',
          at: _tomorrowMorning(),
        ),
      ];
    await _open(
      tester,
      platform: platform,
      addresses: const <String>[_bob],
      threadId: null,
    );
    expect(find.text('See you at the station'), findsOneWidget);
    expect(find.text('No messages here yet.'), findsNothing);
  });

  testWidgets('to a group it is kept for everyone, by the default app only', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(isDefault: false);
    await _open(
      tester,
      platform: platform,
      addresses: const <String>[_ada, _bob],
      threadId: null,
    );
    await tester.enterText(_key('message-box'), 'Dinner on Friday?');
    await tester.tap(_key('schedule-send'));
    await _snack(tester);
    expect(
      find.text(
        'To write to a group, make ZT Messages your default Messages app.',
      ),
      findsOneWidget,
    );
    expect(find.text('When should it go out?'), findsNothing);
    await _gone(tester);

    platform.isDefault = true;
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    await tester.tap(_key('send-tomorrowMorning'));
    await tester.pumpAndSettle();
    expect(platform.waiting.single.addresses, <String>[_ada, _bob]);
    expect(_key('scheduled-s1'), findsOneWidget);
  });

  testWidgets('it goes out from the SIM picked for the conversation', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: _texts(),
      simCards: const <Sim>[
        Sim(id: 3, slot: 1, name: 'Personal', isDefault: true),
        Sim(id: 7, slot: 2, name: 'Work'),
      ],
    );
    await _open(tester, platform: platform);
    await tester.tap(_key('sim-picker'));
    await tester.pumpAndSettle();
    await tester.tap(_key('sim-2'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('message-box'), 'From work');
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    await tester.tap(_key('send-tomorrowMorning'));
    await tester.pumpAndSettle();
    expect(platform.waiting.single.simId, 7);
  });

  testWidgets(
    'the Scheduled page lists every waiting message by who it is for',
    (WidgetTester tester) async {
      final FakeSmsPlatform platform = FakeSmsPlatform(messages: _texts())
        ..waiting = <ScheduledMessage>[
          ScheduledMessage(
            id: 'late',
            addresses: const <String>[_bob],
            body: 'For Bob',
            at: _tomorrowMorning().add(const Duration(hours: 3)),
          ),
          ScheduledMessage(
            id: 'soon',
            addresses: const <String>[_ada],
            body: 'For Ada',
            at: _tomorrowMorning(),
          ),
        ];
      await tester.pumpWidget(
        inApp(const HomePage(), platform: platform, contacts: _contacts),
      );
      await tester.pumpAndSettle();
      await tester.tap(_key('home-menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scheduled'));
      await tester.pumpAndSettle();

      // The one that goes out first is on top.
      final Rect soon = tester.getRect(_key('scheduled-row-soon'));
      final Rect late = tester.getRect(_key('scheduled-row-late'));
      expect(soon.bottom, lessThanOrEqualTo(late.top));
      // Who, what and when, one under the other, inside the row.
      final Rect who = tester.getRect(find.text('Ada Lovelace'));
      final Rect what = tester.getRect(find.text('For Ada'));
      final Rect when = tester.getRect(
        find.text('Goes out tomorrow at 8:00 AM'),
      );
      expect(who.bottom, lessThanOrEqualTo(what.top));
      expect(what.bottom, lessThanOrEqualTo(when.top));
      expect(when.bottom, lessThanOrEqualTo(soon.bottom));
      expect(find.text('Bob Kahn'), findsOneWidget);

      // Tapping one opens its conversation, with the message waiting in it.
      await tester.tap(_key('scheduled-row-late'));
      await tester.pumpAndSettle();
      expect(find.byType(ThreadPage), findsOneWidget);
      expect(_key('scheduled-late'), findsOneWidget);
      expect(_key('scheduled-soon'), findsNothing);
    },
  );

  testWidgets('with nothing waiting the Scheduled page says how to', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      inApp(const ScheduledPage(), platform: FakeSmsPlatform()),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'No messages waiting to go out. To send one later, write it and '
        'tap the clock.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('settings offer exact times only while Android withholds them', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform()..exactAlarms = false;
    await tester.pumpWidget(
      inApp(const Scaffold(body: ExactSchedulingTile()), platform: platform),
    );
    await tester.pumpAndSettle();
    expect(find.text('Scheduled messages on the minute'), findsOneWidget);
    await tester.tap(_key('exact-scheduling'));
    await tester.pumpAndSettle();
    expect(platform.exactSettingsOpened, 1);

    // Back in the app with it allowed: the row is gone.
    for (final AppLifecycleState state in <AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(_key('exact-scheduling'), findsNothing);
  });

  testWidgets('Hebrew: the waiting message sits on the left, in Hebrew', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(messages: _texts())
      ..waiting = <ScheduledMessage>[
        ScheduledMessage(
          id: 'h',
          addresses: const <String>[_ada],
          body: 'מזל טוב',
          at: _tomorrowMorning(),
        ),
      ];
    await _open(tester, platform: platform, locale: const Locale('he'));
    final Rect bubble = tester.getRect(_key('scheduled-h'));
    expect(bubble.left, lessThan(40));
    expect(bubble.right, lessThan(700));
    expect(
      tester.widget<Text>(_key('scheduled-status-h')).data,
      startsWith('תישלח מחר ב-'),
    );

    await tester.enterText(_key('message-box'), 'שלום');
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    expect(find.text('מתי לשלוח?'), findsOneWidget);
    expect(find.text('מחר בבוקר'), findsOneWidget);
    // The hour sits at the left end of its row.
    final Rect row = tester.getRect(_key('send-tomorrowMorning'));
    final Rect title = tester.getRect(find.text('מחר בבוקר'));
    expect(title.right, greaterThan(row.center.dx));
    expect(title.center.dy, closeTo(row.center.dy, 2));
  });
}
