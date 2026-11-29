import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/pages/new_message_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';

const List<Contact> _contacts = <Contact>[
  Contact(id: 'ada', name: 'Ada Lovelace', phones: <String>['07700 900123']),
];

Map<int, List<SmsMessage>> _texts() => <int, List<SmsMessage>>{
  1: <SmsMessage>[
    // Newest first, as Android hands them over.
    text(4, 'Did not go out', box: SmsBox.failed),
    text(3, 'On my way', box: SmsBox.sent),
    text(2, 'Where are you?'),
    text(1, 'An older one', date: DateTime(2026, 11, 20, 18)),
  ],
};

void main() {
  testWidgets('received texts sit at the start, written ones at the end', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(messages: _texts());
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 1, addresses: <String>['+447700900123']),
        platform: platform,
        contacts: _contacts,
      ),
    );
    await tester.pumpAndSettle();

    // The name on top, with the number under it.
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.textContaining('+447700900123'), findsOneWidget);

    final Rect received = tester.getRect(
      find.byKey(const ValueKey<String>('bubble-2')),
    );
    final Rect sent = tester.getRect(
      find.byKey(const ValueKey<String>('bubble-3')),
    );
    expect(received.left, lessThan(40));
    expect(received.right, lessThan(700));
    expect(sent.right, greaterThan(760));
    expect(sent.left, greaterThan(100));

    // Oldest at the top, newest just above the box to write in.
    final Rect oldest = tester.getRect(
      find.byKey(const ValueKey<String>('bubble-1')),
    );
    final Rect newest = tester.getRect(
      find.byKey(const ValueKey<String>('bubble-4')),
    );
    final Rect box = tester.getRect(
      find.byKey(const ValueKey<String>('message-box')),
    );
    expect(oldest.top, lessThan(received.top));
    expect(received.top, lessThan(sent.top));
    expect(sent.top, lessThan(newest.top));
    expect(newest.bottom, lessThan(box.top));
    expect(box.bottom, lessThanOrEqualTo(600));

    // The send button is beside the box, on screen, and off while empty.
    final Rect send = tester.getRect(
      find.byKey(const ValueKey<String>('send')),
    );
    expect(send.left, greaterThanOrEqualTo(box.right));
    expect(send.right, lessThanOrEqualTo(800));
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey<String>('send')))
          .onPressed,
      isNull,
    );

    expect(find.text('Not sent. Tap to try again.'), findsOneWidget);
  });

  testWidgets('sending puts the text in the conversation', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(messages: _texts());
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 1, addresses: <String>['+447700900123']),
        platform: platform,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      '  Almost there  ',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();
    expect(platform.sent, <(String, String)>[
      ('+447700900123', 'Almost there'),
    ]);
    expect(find.text('Almost there'), findsOneWidget);
    expect(find.text('Sending…'), findsOneWidget);
    // The box is empty again.
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey<String>('message-box')))
          .controller
          ?.text,
      '',
    );
  });

  testWidgets('a text the phone refused goes back in the box', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: _texts(),
      sendWorks: false,
    );
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 1, addresses: <String>['+447700900123']),
        platform: platform,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'Hello',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't send"), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey<String>('message-box')))
          .controller
          ?.text,
      'Hello',
    );
  });

  testWidgets('tapping a text that did not go out sends it again', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(messages: _texts());
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 1, addresses: <String>['+447700900123']),
        platform: platform,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('bubble-4')));
    await tester.pumpAndSettle();
    expect(platform.resent, <int>[4]);
    // A sent text does nothing on a tap.
    await tester.tap(find.byKey(const ValueKey<String>('bubble-3')));
    await tester.pumpAndSettle();
    expect(platform.resent, <int>[4]);
  });

  testWidgets('a sender name gets no box to reply in', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: <int, List<SmsMessage>>{
        2: <SmsMessage>[
          text(9, 'Your code is 123456', threadId: 2, address: 'MyBank'),
        ],
      },
    );
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 2, addresses: <String>['MyBank']),
        platform: platform,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your code is 123456'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('message-box')), findsNothing);
    expect(find.text("This sender can't get replies."), findsOneWidget);
  });

  testWidgets('a text handed over by another app waits in the box', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform();
    await tester.pumpWidget(
      inApp(
        const ThreadPage(
          addresses: <String>['0501234567'],
          initialBody: 'Running late',
        ),
        platform: platform,
      ),
    );
    await tester.pumpAndSettle();
    // Never sent by itself.
    expect(platform.sent, isEmpty);
    expect(find.text('Running late'), findsOneWidget);
    expect(find.text('No texts in this conversation yet.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();
    expect(platform.sent, <(String, String)>[('0501234567', 'Running late')]);
  });

  testWidgets('a new message goes to a contact or a typed number', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform();
    await tester.pumpWidget(
      inApp(const NewMessagePage(), platform: platform, contacts: _contacts),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ada Lovelace'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey<String>('recipient')),
      'ada',
    );
    await tester.pumpAndSettle();
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('send-to-number')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey<String>('recipient')),
      '050 123 4567',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('send-to-number')));
    await tester.pumpAndSettle();
    expect(find.byType(ThreadPage), findsOneWidget);
    expect(find.byType(NewMessagePage), findsNothing);
    expect(
      tester.widget<ThreadPage>(find.byType(ThreadPage)).addresses,
      <String>['050 123 4567'],
    );
  });
}
