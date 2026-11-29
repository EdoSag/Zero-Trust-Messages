import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/pages/new_message_page.dart';
import 'package:zerotrust_messages/pages/settings_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';

const List<Contact> _contacts = <Contact>[
  Contact(id: 'ada', name: 'Ada Lovelace', phones: <String>['07700 900123']),
  Contact(id: 'grace', name: 'Grace Hopper', phones: <String>['0501234567']),
];

const List<String> _group = <String>['+447700900123', '0501234567'];

Conversation _groupThread() => Conversation(
  threadId: 5,
  addresses: _group,
  snippet: 'Dinner on Friday?',
  date: DateTime(2026, 11, 29, 9),
  count: 2,
);

Map<int, List<SmsMessage>> _groupTexts() => <int, List<SmsMessage>>{
  5: <SmsMessage>[
    // Newest first.
    pictureMessage(2, threadId: 5, body: 'I am in', address: '0501234567'),
    pictureMessage(
      1,
      threadId: 5,
      body: 'Dinner on Friday?',
      address: '+447700900123',
    ),
  ],
};

Future<FakeSmsPlatform> _openGroup(
  WidgetTester tester, {
  FakeSmsPlatform? platform,
  Locale locale = const Locale('en'),
}) async {
  final FakeSmsPlatform fake =
      platform ??
      FakeSmsPlatform(
        conversations: <Conversation>[_groupThread()],
        messages: _groupTexts(),
      );
  await tester.pumpWidget(
    inApp(
      const ThreadPage(threadId: 5, addresses: _group),
      platform: fake,
      contacts: _contacts,
      locale: locale,
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  test('a SIM\'s own number comes over from Android as it is', () {
    final OwnNumber told = OwnNumber.fromMap(<Object?, Object?>{
      'sim': 7,
      'slot': 2,
      'name': ' Work ',
      'number': ' +972501234567 ',
      'fromSim': true,
    });
    expect(told.sim, 7);
    expect(told.slot, 2);
    expect(told.name, 'Work');
    expect(told.number, '+972501234567');
    expect(told.fromSim, isTrue);
    expect(told.known, isTrue);

    final OwnNumber silent = OwnNumber.fromMap(<Object?, Object?>{
      'sim': 3,
      'number': '',
    });
    expect(silent.known, isFalse);
    expect(silent.fromSim, isFalse);
  });

  testWidgets('what is written in a group goes to everyone in it, as one '
      'message', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _openGroup(tester);

    // The group's people in the title, and how many they are under it.
    final Rect title = tester.getRect(find.text('Ada Lovelace, Grace Hopper'));
    final Rect count = tester.getRect(find.text('2 people'));
    expect(count.top, greaterThanOrEqualTo(title.bottom));
    // A group can't be called.
    expect(find.byIcon(Icons.call_outlined), findsNothing);
    // The phone knows its number: nothing to add.
    expect(
      find.byKey(const ValueKey<String>('group-needs-number')),
      findsNothing,
    );

    // The box to write in sits under the messages, with Send beside it.
    final Rect box = tester.getRect(
      find.byKey(const ValueKey<String>('message-box')),
    );
    final Rect send = tester.getRect(
      find.byKey(const ValueKey<String>('send')),
    );
    expect(
      box.top,
      greaterThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey<String>('bubble--2'))).bottom,
      ),
    );
    expect(send.left, greaterThanOrEqualTo(box.right));

    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'See you all there',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();

    // One message to both, not a text to each.
    expect(platform.sent, isEmpty);
    expect(platform.sentToGroups, hasLength(1));
    expect(platform.sentToGroups.single.$1, _group);
    expect(platform.sentToGroups.single.$2, 'See you all there');
    expect(platform.sentToGroups.single.$3, isNull);
    // It shows in the conversation, under the ones before it.
    final Rect mine = tester.getRect(find.text('See you all there'));
    expect(
      mine.top,
      greaterThanOrEqualTo(tester.getRect(find.text('I am in')).bottom),
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey<String>('message-box')))
          .controller!
          .text,
      isEmpty,
    );
  });

  testWidgets('a picture goes to the whole group too', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _openGroup(tester);
    platform.nextPicture = PickedPicture(
      token: 'picked-1.pdu',
      preview: onePixelPng,
      bytes: 120000,
    );
    await tester.tap(find.byKey(const ValueKey<String>('attach-picture')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('attached-picture')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();
    expect(platform.sentPictures, isEmpty);
    expect(platform.sentToGroups, hasLength(1));
    expect(platform.sentToGroups.single.$1, _group);
    expect(platform.sentToGroups.single.$3, isNotNull);
    expect(
      find.byKey(const ValueKey<String>('attached-picture')),
      findsNothing,
    );
  });

  testWidgets('a group message that couldn\'t be sent leaves the words in '
      'the box', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _openGroup(
      tester,
      platform: FakeSmsPlatform(
        sendWorks: false,
        conversations: <Conversation>[_groupThread()],
        messages: _groupTexts(),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'Running late',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(platform.sentToGroups, hasLength(1));
    expect(find.textContaining("Couldn't send"), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey<String>('message-box')))
          .controller!
          .text,
      'Running late',
    );
  });

  testWidgets('only the default Messages app writes to a group', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _openGroup(
      tester,
      platform: FakeSmsPlatform(
        isDefault: false,
        conversations: <Conversation>[_groupThread()],
        messages: _groupTexts(),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'Hello all',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(platform.sentToGroups, isEmpty);
    expect(platform.sent, isEmpty);
    expect(find.textContaining('To write to a group'), findsOneWidget);
    // Nothing is lost.
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey<String>('message-box')))
          .controller!
          .text,
      'Hello all',
    );
  });

  testWidgets('without the phone\'s own number a group says so, above the '
      'box to write in', (WidgetTester tester) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: <Conversation>[_groupThread()],
      messages: _groupTexts(),
    )..own = const <OwnNumber>[OwnNumber(sim: 1)];
    await _openGroup(tester, platform: platform);

    final Rect note = tester.getRect(
      find.byKey(const ValueKey<String>('group-needs-number')),
    );
    final Rect box = tester.getRect(
      find.byKey(const ValueKey<String>('message-box')),
    );
    final Rect button = tester.getRect(
      find.byKey(const ValueKey<String>('group-number-settings')),
    );
    expect(find.textContaining("doesn't know your number"), findsOneWidget);
    expect(note.bottom, lessThanOrEqualTo(box.top));
    // The way to Settings sits inside the note, on screen.
    expect(button.top, greaterThanOrEqualTo(note.top));
    expect(button.bottom, lessThanOrEqualTo(note.bottom));
    expect(button.right, lessThanOrEqualTo(800));
    expect(button.width, greaterThan(40));
    // Writing still works.
    expect(find.byKey(const ValueKey<String>('send')), findsOneWidget);
  });

  testWidgets('a conversation with one person never asks for the number', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[text(1, 'Hello')],
      },
    )..own = const <OwnNumber>[];
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 1, addresses: <String>['+447700900123']),
        platform: platform,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('group-needs-number')),
      findsNothing,
    );
    expect(find.text('1 person'), findsNothing);
  });

  testWidgets('the title of a group opens the list of its people', (
    WidgetTester tester,
  ) async {
    await _openGroup(tester);
    await tester.tap(find.byKey(const ValueKey<String>('thread-title')));
    await tester.pumpAndSettle();
    expect(find.text('People in this conversation'), findsOneWidget);
    final Rect ada = tester.getRect(
      find.byKey(const ValueKey<String>('person-+447700900123')),
    );
    final Rect grace = tester.getRect(
      find.byKey(const ValueKey<String>('person-0501234567')),
    );
    expect(grace.top, greaterThanOrEqualTo(ada.bottom));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('person-0501234567')),
        matching: find.text('Grace Hopper'),
      ),
      findsOneWidget,
    );

    // A person opens the conversation with them alone.
    await tester.tap(find.byKey(const ValueKey<String>('person-0501234567')));
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<ThreadPage>(find.byType(ThreadPage)).last.addresses,
      <String>['0501234567'],
    );
  });

  testWidgets('a new message can go to several people together', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform();
    await tester.pumpWidget(
      inApp(const NewMessagePage(), platform: platform, contacts: _contacts),
    );
    await tester.pumpAndSettle();
    // Nobody picked: nothing to continue with.
    expect(find.byKey(const ValueKey<String>('open-group')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey<String>('recipient')),
      'ada',
    );
    await tester.pumpAndSettle();
    // The add button sits at the end of the person's row.
    final Rect row = tester.getRect(
      find.widgetWithText(ListTile, 'Ada Lovelace'),
    );
    final Rect add = tester.getRect(
      find.byKey(const ValueKey<String>('add-to-group-07700 900123')),
    );
    expect(add.left, greaterThan(row.center.dx));
    expect(add.right, lessThanOrEqualTo(row.right));
    expect(add.width, greaterThanOrEqualTo(40));
    await tester.tap(
      find.byKey(const ValueKey<String>('add-to-group-07700 900123')),
    );
    await tester.pumpAndSettle();

    // Picked: shown by name at the top, and the box is ready for the next.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('picked-07700 900123')),
        matching: find.text('Ada Lovelace'),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey<String>('recipient')))
          .controller!
          .text,
      isEmpty,
    );
    expect(find.textContaining('Add more people'), findsOneWidget);

    // Once a group is being put together, a tap on a person adds them.
    await tester.enterText(
      find.byKey(const ValueKey<String>('recipient')),
      'grace',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Grace Hopper'));
    await tester.pumpAndSettle();
    expect(find.byType(NewMessagePage), findsOneWidget);
    final Rect first = tester.getRect(
      find.byKey(const ValueKey<String>('picked-07700 900123')),
    );
    final Rect second = tester.getRect(
      find.byKey(const ValueKey<String>('picked-0501234567')),
    );
    expect(second.left, greaterThanOrEqualTo(first.right));

    // The same person twice is one person.
    await tester.enterText(
      find.byKey(const ValueKey<String>('recipient')),
      '+44 7700 900123',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('send-to-number')));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNWidgets(2));

    // Continue is on screen, clear of the people.
    final Rect go = tester.getRect(
      find.byKey(const ValueKey<String>('open-group')),
    );
    expect(go.top, greaterThan(second.bottom));
    expect(go.right, lessThanOrEqualTo(800));
    expect(go.bottom, lessThanOrEqualTo(600));
    await tester.tap(find.byKey(const ValueKey<String>('open-group')));
    await tester.pumpAndSettle();
    expect(find.byType(NewMessagePage), findsNothing);
    expect(
      tester.widget<ThreadPage>(find.byType(ThreadPage)).addresses,
      <String>['07700 900123', '0501234567'],
    );
    // The conversation of these people together is looked up, not one
    // person's.
    expect(platform.threadLookups.last, <String>['07700 900123', '0501234567']);
  });

  testWidgets('a picked person can be taken out again', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      inApp(
        const NewMessagePage(),
        platform: FakeSmsPlatform(),
        contacts: _contacts,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('recipient')),
      'ada',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('add-to-group-07700 900123')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);
    expect(find.byKey(const ValueKey<String>('open-group')), findsNothing);
    // Back to one tap, one person.
    await tester.enterText(
      find.byKey(const ValueKey<String>('recipient')),
      'grace',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Grace Hopper'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ThreadPage>(find.byType(ThreadPage)).addresses,
      <String>['0501234567'],
    );
  });

  testWidgets('Settings shows the number the SIM says, and takes a typed '
      'one for a SIM that doesn\'t say', (WidgetTester tester) async {
    final FakeSmsPlatform platform = FakeSmsPlatform()
      ..own = const <OwnNumber>[
        OwnNumber(sim: 3, name: 'Personal', number: '+15550100', fromSim: true),
        OwnNumber(sim: 7, slot: 2, name: 'Work'),
      ];
    await tester.pumpWidget(
      inApp(
        const Scaffold(body: SingleChildScrollView(child: OwnNumberTiles())),
        platform: platform,
      ),
    );
    await tester.pumpAndSettle();

    final Rect personal = tester.getRect(
      find.byKey(const ValueKey<String>('own-number-3')),
    );
    final Rect work = tester.getRect(
      find.byKey(const ValueKey<String>('own-number-7')),
    );
    expect(work.top, greaterThanOrEqualTo(personal.bottom));
    expect(find.text('Your number on Personal'), findsOneWidget);
    expect(find.textContaining('read from the SIM'), findsOneWidget);
    expect(find.textContaining("doesn't say its number"), findsOneWidget);

    // What the SIM says isn't changed here.
    await tester.tap(find.byKey(const ValueKey<String>('own-number-3')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('own-number-field')),
      findsNothing,
    );

    // Not a number: refused.
    await tester.tap(find.byKey(const ValueKey<String>('own-number-7')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('own-number-field')),
      'my number',
    );
    await tester.tap(find.byKey(const ValueKey<String>('own-number-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(platform.typedNumbers, isEmpty);
    expect(find.textContaining("doesn't look like a phone number"), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 5));

    await tester.tap(find.byKey(const ValueKey<String>('own-number-7')));
    await tester.pumpAndSettle();
    // Save sits beside Cancel, on screen.
    final Rect save = tester.getRect(
      find.byKey(const ValueKey<String>('own-number-save')),
    );
    expect(save.width, greaterThan(40));
    expect(save.right, lessThanOrEqualTo(800));
    await tester.enterText(
      find.byKey(const ValueKey<String>('own-number-field')),
      '050 765 4321',
    );
    await tester.tap(find.byKey(const ValueKey<String>('own-number-save')));
    await tester.pumpAndSettle();
    expect(platform.typedNumbers, <(int, String)>[(7, '050 765 4321')]);
    expect(find.textContaining('typed by you'), findsOneWidget);
    expect(find.textContaining("doesn't say its number"), findsNothing);
  });

  testWidgets('with one SIM the row is just "Your number"', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      inApp(
        const Scaffold(body: OwnNumberTiles()),
        platform: FakeSmsPlatform(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your number'), findsOneWidget);
    expect(find.textContaining('+15550100'), findsOneWidget);
  });

  testWidgets('Hebrew: a group is written to from the other side', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: <Conversation>[_groupThread()],
      messages: _groupTexts(),
    )..own = const <OwnNumber>[OwnNumber(sim: 1)];
    await _openGroup(tester, platform: platform, locale: const Locale('he'));

    expect(find.text('2 אנשים'), findsOneWidget);
    // Send is at the left of the box, and the way to Settings at the
    // left of the note.
    final Rect box = tester.getRect(
      find.byKey(const ValueKey<String>('message-box')),
    );
    final Rect send = tester.getRect(
      find.byKey(const ValueKey<String>('send')),
    );
    expect(send.right, lessThanOrEqualTo(box.left));
    final Rect note = tester.getRect(find.textContaining('לא יודעת מה המספר'));
    final Rect button = tester.getRect(
      find.byKey(const ValueKey<String>('group-number-settings')),
    );
    expect(button.right, lessThanOrEqualTo(note.left));
    expect(button.left, greaterThanOrEqualTo(0));

    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'מגיעים',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();
    expect(platform.sentToGroups.single.$1, _group);
    expect(platform.sentToGroups.single.$2, 'מגיעים');
  });
}
