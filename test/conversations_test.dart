import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';

const List<Contact> _contacts = <Contact>[
  Contact(id: 'ada', name: 'Ada Lovelace', phones: <String>['07700 900123']),
];

List<Conversation> _threads() => <Conversation>[
  Conversation(
    threadId: 1,
    addresses: const <String>['+447700900123'],
    snippet: 'See you at eight',
    date: DateTime(2026, 11, 29, 9, 5),
    unread: 2,
    count: 5,
  ),
  Conversation(
    threadId: 2,
    addresses: const <String>['MyBank'],
    snippet: 'Your code is 123456',
    date: DateTime(2026, 11, 20, 14),
    count: 1,
  ),
  Conversation(
    threadId: 3,
    addresses: const <String>['0501234567'],
    snippet: '',
    date: DateTime(2026, 11, 10, 8),
    count: 1,
  ),
];

void main() {
  test('search finds by name, number and text', () {
    final NameBook names = NameBook(
      ContactDirectory(_contacts),
      const <String, String>{'0501234567': 'Dana'},
    );
    List<int> ids(String q) => filterConversations(
      _threads(),
      names,
      query: q,
    ).map((Conversation c) => c.threadId).toList();
    expect(ids(''), <int>[1, 2, 3]);
    expect(ids('ada'), <int>[1]);
    expect(ids('900123'), <int>[1]);
    expect(ids('code'), <int>[2]);
    expect(ids('mybank'), <int>[2]);
    // A name from the phone's own contacts counts too.
    expect(ids('dana'), <int>[3]);
    expect(ids('nobody'), isEmpty);
  });

  testWidgets('the list shows names, unread texts and when', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: _threads(),
      phoneNames: const <String, String>{'0501234567': 'Dana'},
    );
    await tester.pumpWidget(
      inApp(const HomePage(), platform: platform, contacts: _contacts),
    );
    await tester.pumpAndSettle();

    // Names from ZT Contacts, then the phone's contacts, else the sender.
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.text('MyBank'), findsOneWidget);
    expect(find.text('Dana'), findsOneWidget);
    expect(find.text('See you at eight'), findsOneWidget);
    // No text to show for a picture message.
    expect(find.text('Picture or group message'), findsOneWidget);

    // Newest first, top to bottom.
    final double ada = tester.getTopLeft(find.text('Ada Lovelace')).dy;
    final double bank = tester.getTopLeft(find.text('MyBank')).dy;
    final double dana = tester.getTopLeft(find.text('Dana')).dy;
    expect(ada, lessThan(bank));
    expect(bank, lessThan(dana));

    // The unread count sits at the end of its row, past the name, and is
    // on screen.
    final Rect badge = tester.getRect(find.text('2'));
    final Rect name = tester.getRect(find.text('Ada Lovelace'));
    expect(badge.left, greaterThan(name.right));
    expect(badge.right, lessThanOrEqualTo(800));
    expect(badge.width, greaterThan(0));
    final Text title = tester.widget<Text>(find.text('Ada Lovelace'));
    expect(title.style?.fontWeight, FontWeight.w700);
    expect(tester.widget<Text>(find.text('MyBank')).style?.fontWeight, isNull);

    // No banner: it is the default app and notifications are on.
    expect(find.byType(MaterialBanner), findsNothing);
    // The new message button is on screen, at the bottom end.
    final Rect fab = tester.getRect(find.byType(FloatingActionButton));
    expect(fab.bottom, lessThanOrEqualTo(600));
    expect(fab.right, lessThanOrEqualTo(800));
    expect(fab.left, greaterThan(400));
  });

  testWidgets('searching narrows the list', (WidgetTester tester) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: _threads(),
      messages: <int, List<SmsMessage>>{
        2: <SmsMessage>[
          text(20, 'Your code is 123456', threadId: 2, address: 'MyBank'),
        ],
      },
    );
    await tester.pumpWidget(
      inApp(const HomePage(), platform: platform, contacts: _contacts),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(SearchBar), 'code');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('MyBank'), findsOneWidget);
    expect(find.text('Ada Lovelace'), findsNothing);
    await tester.enterText(find.byType(SearchBar), 'zzz');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('No messages match "zzz"'), findsOneWidget);
  });

  testWidgets('a tap opens the conversation', (WidgetTester tester) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: _threads(),
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[text(1, 'See you at eight', read: false)],
      },
    );
    await tester.pumpWidget(
      inApp(const HomePage(), platform: platform, contacts: _contacts),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ada Lovelace'));
    await tester.pumpAndSettle();
    expect(find.byType(ThreadPage), findsOneWidget);
    // Seeing a text is reading it, and its notification isn't needed.
    expect(platform.markedRead, contains(1));
    expect(platform.visible, contains(1));
  });

  testWidgets('before it may read texts, the welcome offers both ways in', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      isDefault: false,
      canRead: false,
      conversations: _threads(),
    );
    await tester.pumpWidget(inApp(const HomePage(), platform: platform));
    await tester.pumpAndSettle();
    expect(find.text('Your texts, in a private app'), findsOneWidget);
    expect(find.text('Ada Lovelace'), findsNothing);
    // Told up front what doesn't work here.
    expect(find.textContaining('RCS'), findsOneWidget);
    expect(find.textContaining('group'), findsNothing);

    // Both buttons are on screen, wide enough to read, one under the other.
    final Rect makeDefault = tester.getRect(
      find.byKey(const ValueKey<String>('welcome-set-default')),
    );
    final Rect readOnly = tester.getRect(
      find.byKey(const ValueKey<String>('welcome-read-only')),
    );
    expect(makeDefault.width, greaterThan(120));
    expect(readOnly.width, greaterThan(120));
    expect(makeDefault.left, greaterThanOrEqualTo(0));
    expect(makeDefault.right, lessThanOrEqualTo(800));
    expect(readOnly.top, greaterThanOrEqualTo(makeDefault.bottom));
    expect(readOnly.bottom, lessThanOrEqualTo(600));

    await tester.tap(find.byKey(const ValueKey<String>('welcome-set-default')));
    await tester.pumpAndSettle();
    expect(platform.defaultRequests, 1);
    // The role alone doesn't bring notifications: they are asked for next.
    expect(platform.permissionRequests, 1);
    expect(find.text('See you at eight'), findsOneWidget);
  });

  testWidgets('reading only: the list shows, with a banner to become default', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      isDefault: false,
      canRead: false,
      conversations: _threads(),
    );
    await tester.pumpWidget(inApp(const HomePage(), platform: platform));
    await tester.pumpAndSettle();
    platform.isDefault = false;
    await tester.tap(find.byKey(const ValueKey<String>('welcome-read-only')));
    await tester.pumpAndSettle();
    expect(platform.defaultRequests, 0);
    expect(find.text('See you at eight'), findsOneWidget);
    expect(find.byType(MaterialBanner), findsOneWidget);
    // The banner is above the list, its button on screen.
    final Rect button = tester.getRect(find.text('Set as default'));
    expect(button.bottom, lessThan(tester.getTopLeft(find.text('MyBank')).dy));
    expect(button.right, lessThanOrEqualTo(800));

    // Deleting needs the default app role: nothing is deleted, and the
    // app says why.
    await tester.longPress(find.text('MyBank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete conversation'));
    await tester.pumpAndSettle();
    expect(platform.deletedThreads, isEmpty);
    expect(
      find.textContaining('Only the default Messages app'),
      findsOneWidget,
    );
  });

  testWidgets('deleting a conversation asks first', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(conversations: _threads());
    await tester.pumpWidget(
      inApp(const HomePage(), platform: platform, contacts: _contacts),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('MyBank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete conversation'));
    await tester.pumpAndSettle();
    expect(find.text('Delete the conversation with MyBank?'), findsOneWidget);
    expect(platform.deletedThreads, isEmpty);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(platform.deletedThreads, <int>[2]);
    expect(find.text('MyBank'), findsNothing);
  });
}
