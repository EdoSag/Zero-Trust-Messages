import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/pages/quick_replies_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';

const List<Contact> _contacts = <Contact>[
  Contact(id: 'ada', name: 'Ada Lovelace', phones: <String>['07700 900123']),
];

Widget _thread(FakeSmsPlatform platform) => inApp(
  const ThreadPage(threadId: 1, addresses: <String>['+447700900123']),
  platform: platform,
  contacts: _contacts,
);

void main() {
  testWidgets('a reaction that came as a text shows on the message it '
      'names, not as a text', (WidgetTester tester) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[
          text(4, 'Liked “On my way”'),
          text(3, 'On my way', box: SmsBox.sent),
          text(2, 'Where are you?'),
        ],
      },
    );
    await tester.pumpWidget(_thread(platform));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bubble-4')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('sms-reaction-3-👍')),
      findsOneWidget,
    );
    // Under the message it is about.
    expect(
      tester
          .getTopLeft(find.byKey(const ValueKey<String>('sms-reaction-3-👍')))
          .dy,
      greaterThan(
        tester.getBottomLeft(find.byKey(const ValueKey<String>('bubble-3'))).dy,
      ),
    );
  });

  testWidgets('reacting sends the iPhone words, and leaves the box as it '
      'was', (WidgetTester tester) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[text(2, 'Where are you?')],
      },
    );
    await tester.pumpWidget(_thread(platform));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'half written',
    );
    await tester.longPress(find.byKey(const ValueKey<String>('bubble-2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('iPhones'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('sms-react-❤️')));
    await tester.pumpAndSettle();
    expect(platform.sent.last, ('+447700900123', 'Loved “Where are you?”'));
    expect(find.text('half written'), findsOneWidget);
  });

  testWidgets('a quick reply goes in the box; the list can be changed', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[text(2, 'Where are you?')],
      },
    );
    await tester.pumpWidget(_thread(platform));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('quick-reply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('quick-reply-0')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey<String>('message-box')))
          .controller!
          .text,
      'On my way',
    );
    expect(platform.sent, isEmpty);

    await tester.tap(find.byKey(const ValueKey<String>('quick-reply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('quick-replies-edit')));
    await tester.pumpAndSettle();
    expect(find.byType(QuickRepliesPage), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('quick-reply-new')),
      'In a meeting',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('quick-reply-add')));
    await tester.pumpAndSettle();
    expect(platform.quickReplyList, <String>[
      'On my way',
      'Thanks!',
      'In a meeting',
    ]);
    await tester.tap(
      find.byKey(const ValueKey<String>('quick-reply-remove-0')),
    );
    await tester.pumpAndSettle();
    expect(platform.quickReplyList, <String>['Thanks!', 'In a meeting']);
    await tester.tap(find.byKey(const ValueKey<String>('quick-replies-reset')));
    await tester.pumpAndSettle();
    expect(platform.quickReplyList, isNull);
    expect(find.text('On my way'), findsOneWidget);
  });
}
