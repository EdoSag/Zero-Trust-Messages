import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/marked_pages.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/excerpt.dart';

import 'support/fake_sms_platform.dart';

const List<Contact> _contacts = <Contact>[
  Contact(id: 'ada', name: 'Ada Lovelace', phones: <String>['07700 900123']),
];

List<Conversation> _threads({
  bool bankPinned = false,
  bool bankArchived = false,
}) => <Conversation>[
  Conversation(
    threadId: 1,
    addresses: const <String>['+447700900123'],
    snippet: 'Thanks, got it',
    date: DateTime(2026, 11, 29, 9, 5),
    count: 3,
  ),
  Conversation(
    threadId: 2,
    addresses: const <String>['MyBank'],
    snippet: 'Your code is 123456',
    date: DateTime(2026, 11, 20, 14),
    count: 1,
    pinned: bankPinned,
    archived: bankArchived,
  ),
  Conversation(
    threadId: 3,
    addresses: const <String>['0501234567'],
    snippet: 'On my way',
    date: DateTime(2026, 11, 10, 8),
    count: 1,
  ),
];

/// Newest first, as Android hands them over.
Map<int, List<SmsMessage>> _texts() => <int, List<SmsMessage>>{
  1: <SmsMessage>[
    text(13, 'Thanks, got it', date: DateTime(2026, 11, 29, 9, 5)),
    text(
      12,
      'The door code for tonight is 4471, see you at eight',
      box: SmsBox.sent,
      date: DateTime(2026, 11, 28, 18),
    ),
    text(11, 'Are we still on for dinner?', date: DateTime(2026, 11, 28, 17)),
  ],
  2: <SmsMessage>[
    text(
      20,
      'Your code is 123456',
      threadId: 2,
      address: 'MyBank',
      date: DateTime(2026, 11, 20, 14),
    ),
  ],
  3: <SmsMessage>[
    text(
      30,
      'On my way',
      threadId: 3,
      address: '0501234567',
      date: DateTime(2026, 11, 10, 8),
    ),
  ],
};

Future<FakeSmsPlatform> _home(
  WidgetTester tester, {
  List<Conversation>? threads,
}) async {
  final FakeSmsPlatform platform = FakeSmsPlatform(
    conversations: threads ?? _threads(),
    messages: _texts(),
  );
  await tester.pumpWidget(
    inApp(const HomePage(), platform: platform, contacts: _contacts),
  );
  await tester.pumpAndSettle();
  return platform;
}

Future<void> _pick(WidgetTester tester, String row, String action) async {
  await tester.longPress(find.text(row));
  await tester.pumpAndSettle();
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

Future<void> _openFromMenu(WidgetTester tester, String item) async {
  await tester.tap(find.byKey(const ValueKey<String>('home-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

void main() {
  test('pinned conversations come first, each group in its own order', () {
    final List<Conversation> all = _threads(bankPinned: true);
    expect(listedConversations(all).map((Conversation c) => c.threadId), <int>[
      2,
      1,
      3,
    ]);
    expect(listedConversations(all, archived: true), isEmpty);
    final List<Conversation> withArchive = _threads(bankArchived: true);
    expect(
      listedConversations(withArchive).map((Conversation c) => c.threadId),
      <int>[1, 3],
    );
    expect(
      listedConversations(
        withArchive,
        archived: true,
      ).map((Conversation c) => c.threadId),
      <int>[2],
    );
  });

  test('a found text is cut to the part around the words', () {
    final Excerpt cut = Excerpt.around(
      'The door code for tonight is 4471,\nsee you at eight. Bring the big '
          'blue umbrella from the hall',
      'UMBRELLA',
    );
    expect(cut.match, 'umbrella');
    expect(cut.before, startsWith('…'));
    expect(cut.before, endsWith('blue '));
    expect(cut.after, ' from the hall');
    // Near the start, nothing is cut.
    final Excerpt early = Excerpt.around('Your code is 123456', 'code');
    expect(early.before, 'Your ');
    expect(early.match, 'code');
    // Not in the text: the whole text, nothing marked.
    final Excerpt none = Excerpt.around('On my way', 'zebra');
    expect(none.before, 'On my way');
    expect(none.match, isEmpty);
  });

  testWidgets('pinning moves a conversation to the top and marks its row', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _home(tester);
    expect(
      tester.getTopLeft(find.text('MyBank')).dy,
      greaterThan(tester.getTopLeft(find.text('Ada Lovelace')).dy),
    );
    await _pick(tester, 'MyBank', 'Pin to top');
    expect(platform.threads[1].pinned, isTrue);
    expect(
      tester.getTopLeft(find.text('MyBank')).dy,
      lessThan(tester.getTopLeft(find.text('Ada Lovelace')).dy),
    );
    // The pin sits in the row, at its end, before the date.
    final Rect pin = tester.getRect(
      find.byKey(const ValueKey<String>('pinned-2')),
    );
    final Rect row = tester.getRect(
      find.ancestor(of: find.text('MyBank'), matching: find.byType(ListTile)),
    );
    expect(pin.width, greaterThan(0));
    expect(pin.left, greaterThan(tester.getRect(find.text('MyBank')).right));
    expect(pin.right, lessThanOrEqualTo(row.right));
    expect(pin.top, greaterThanOrEqualTo(row.top));
    expect(pin.bottom, lessThanOrEqualTo(row.bottom));

    await _pick(tester, 'MyBank', 'Unpin');
    expect(platform.threads[1].pinned, isFalse);
    expect(find.byKey(const ValueKey<String>('pinned-2')), findsNothing);
  });

  testWidgets('an archived conversation leaves the list for the Archived '
      'page, and comes back from there', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _home(tester);
    await _pick(tester, 'MyBank', 'Archive');
    expect(platform.threads[1].archived, isTrue);
    expect(find.text('MyBank'), findsNothing);
    expect(find.text('Ada Lovelace'), findsOneWidget);

    await _openFromMenu(tester, 'Archived');
    expect(find.byType(ArchivedPage), findsOneWidget);
    expect(find.text('MyBank'), findsOneWidget);
    await _pick(tester, 'MyBank', 'Move back to the list');
    expect(platform.threads[1].archived, isFalse);
    expect(find.textContaining('No archived conversations'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('MyBank'), findsOneWidget);
  });

  testWidgets('muting works without being the default app and shows on the '
      'row', (WidgetTester tester) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      isDefault: false,
      conversations: _threads(),
      messages: _texts(),
    );
    await tester.pumpWidget(
      inApp(const HomePage(), platform: platform, contacts: _contacts),
    );
    await tester.pumpAndSettle();
    await _pick(tester, 'Ada Lovelace', 'Mute notifications');
    expect(platform.threads[0].muted, isTrue);
    expect(find.textContaining('Only the default Messages app'), findsNothing);
    final Rect bell = tester.getRect(
      find.byKey(const ValueKey<String>('muted-1')),
    );
    expect(bell.width, greaterThan(0));
    expect(bell.right, lessThanOrEqualTo(800));
    await tester.longPress(find.text('Ada Lovelace'));
    await tester.pumpAndSettle();
    expect(find.text('Turn notifications back on'), findsOneWidget);
  });

  testWidgets('the conversation page can pin, mute and archive too', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _home(tester);
    await tester.tap(find.text('Ada Lovelace'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('thread-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mute notifications'));
    await tester.pumpAndSettle();
    expect(platform.threads[0].muted, isTrue);
    await tester.tap(find.byKey(const ValueKey<String>('thread-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Turn notifications back on'), findsOneWidget);
    expect(find.text('Pin to top'), findsOneWidget);
    expect(find.text('Archive'), findsOneWidget);
  });

  testWidgets('search looks inside every text, also in archived '
      'conversations', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _home(
      tester,
      threads: _threads(bankArchived: true),
    );
    expect(find.text('MyBank'), findsNothing);
    await tester.enterText(find.byType(SearchBar), 'code');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(platform.searches, <String>['code']);

    // Two texts have the word: one from Ada's conversation, one from the
    // archived bank conversation. Newest first.
    expect(find.text('Messages'), findsOneWidget);
    final Finder fromAda = find.byKey(const ValueKey<String>('found-12'));
    final Finder fromBank = find.byKey(const ValueKey<String>('found-20'));
    expect(fromAda, findsOneWidget);
    expect(fromBank, findsOneWidget);
    expect(
      tester.getTopLeft(fromAda).dy,
      lessThan(tester.getTopLeft(fromBank).dy),
    );
    expect(
      find.descendant(of: fromAda, matching: find.text('Ada Lovelace')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: fromBank, matching: find.text('MyBank')),
      findsOneWidget,
    );
    // A text written here says so, and the word shows inside its row.
    final Finder words = find.descendant(
      of: fromAda,
      matching: find.textContaining(
        'door code for tonight',
        findRichText: true,
      ),
    );
    expect(words, findsOneWidget);
    expect(
      find.descendant(
        of: fromAda,
        matching: find.textContaining('You: ', findRichText: true),
      ),
      findsOneWidget,
    );
    final Rect row = tester.getRect(fromAda);
    final Rect wordsAt = tester.getRect(words);
    expect(wordsAt.left, greaterThanOrEqualTo(row.left));
    expect(wordsAt.right, lessThanOrEqualTo(row.right));
    expect(wordsAt.bottom, lessThanOrEqualTo(row.bottom));
  });

  testWidgets('a name finds its conversation, above the texts', (
    WidgetTester tester,
  ) async {
    await _home(tester);
    await tester.enterText(find.byType(SearchBar), 'ada');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('Conversations'), findsOneWidget);
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.text('MyBank'), findsNothing);
    // No text has "ada" in it.
    expect(find.text('Messages'), findsNothing);
  });

  testWidgets('one letter only looks at names and newest texts', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _home(tester);
    await tester.enterText(find.byType(SearchBar), 'y');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(platform.searches, isEmpty);
    // "MyBank", "On my way".
    expect(find.text('MyBank'), findsOneWidget);
    expect(find.text('On my way'), findsOneWidget);
  });

  testWidgets('a found text opens its conversation at that text', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _home(tester);
    platform.texts[1] = <SmsMessage>[
      text(14, 'New one', read: false, date: DateTime(2026, 11, 29, 10)),
      ...platform.texts[1]!,
    ];
    await tester.enterText(find.byType(SearchBar), 'door');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey<String>('found-12')));
    await tester.pumpAndSettle();
    expect(find.byType(ThreadPage), findsOneWidget);

    // The found text and the older ones show; the newer ones don't yet.
    final Finder found = find.byKey(const ValueKey<String>('bubble-12'));
    expect(found, findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bubble-11')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bubble-13')), findsNothing);
    expect(find.byKey(const ValueKey<String>('bubble-14')), findsNothing);
    expect(
      tester
          .widget<MessageBubble>(
            find.ancestor(of: found, matching: find.byType(MessageBubble)),
          )
          .marked,
      isTrue,
    );
    // The newest text wasn't seen, so it stays unread.
    expect(platform.markedRead, isEmpty);
    // A text that arrives now wouldn't be in this list, so it must still
    // get its notification: Android isn't told the conversation is open.
    expect(platform.visible, isNot(contains(1)));

    // A bar between the texts and the box says so, with the way out.
    final Rect bar = tester.getRect(find.text('Showing older messages'));
    final Rect latest = tester.getRect(
      find.byKey(const ValueKey<String>('show-latest')),
    );
    final Rect box = tester.getRect(
      find.byKey(const ValueKey<String>('message-box')),
    );
    expect(bar.top, greaterThanOrEqualTo(tester.getRect(found).bottom));
    expect(bar.bottom, lessThanOrEqualTo(box.top));
    expect(latest.left, greaterThanOrEqualTo(bar.right));
    expect(latest.right, lessThanOrEqualTo(800));
    expect(latest.width, greaterThan(40));

    await tester.tap(find.byKey(const ValueKey<String>('show-latest')));
    await tester.pumpAndSettle();
    expect(find.text('Showing older messages'), findsNothing);
    expect(find.byKey(const ValueKey<String>('bubble-14')), findsOneWidget);
    expect(platform.markedRead, <int>[1]);
    // With the newest texts on show again, a new one needs no notification.
    expect(platform.visible.last, 1);
  });

  testWidgets('starring a text marks it and lists it under Starred', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _home(tester);
    await tester.tap(find.text('Ada Lovelace'));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const ValueKey<String>('bubble-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Star'));
    await tester.pumpAndSettle();
    expect(platform.texts[1]![2].starred, isTrue);

    // The star sits under the text, beside its time.
    final Rect star = tester.getRect(
      find.byKey(const ValueKey<String>('star-11')),
    );
    final Rect bubble = tester.getRect(
      find.byKey(const ValueKey<String>('bubble-11')),
    );
    expect(star.width, greaterThan(0));
    expect(star.top, greaterThanOrEqualTo(bubble.bottom));
    expect(star.left, greaterThanOrEqualTo(0));
    expect(find.byKey(const ValueKey<String>('star-12')), findsNothing);

    // The menu now offers to take it off.
    await tester.longPress(find.byKey(const ValueKey<String>('bubble-11')));
    await tester.pumpAndSettle();
    expect(find.text('Remove star'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await _openFromMenu(tester, 'Starred');
    expect(find.byType(StarredPage), findsOneWidget);
    final Finder row = find.byKey(const ValueKey<String>('starred-11'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('Ada Lovelace')),
      findsOneWidget,
    );
    expect(
      find.textContaining('Are we still on for dinner?', findRichText: true),
      findsOneWidget,
    );
    final Rect unstar = tester.getRect(
      find.byKey(const ValueKey<String>('unstar-11')),
    );
    expect(unstar.right, lessThanOrEqualTo(800));
    expect(unstar.width, greaterThanOrEqualTo(40));

    await tester.tap(find.byKey(const ValueKey<String>('unstar-11')));
    await tester.pumpAndSettle();
    expect(platform.texts[1]![2].starred, isFalse);
    expect(find.textContaining('No starred messages'), findsOneWidget);
  });

  testWidgets('Hebrew: the marks and pages have their words', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: _threads(bankPinned: true),
      messages: _texts(),
    );
    await tester.pumpWidget(
      inApp(
        const HomePage(),
        platform: platform,
        contacts: _contacts,
        locale: const Locale('he'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('MyBank'));
    await tester.pumpAndSettle();
    expect(find.text('ביטול ההצמדה'), findsOneWidget);
    expect(find.text('העברה לארכיון'), findsOneWidget);
    expect(find.text('השתקת התראות'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    // Right to left: the pin sits before the name's side of the row, at
    // the row's end, which is on the left.
    final Rect pin = tester.getRect(
      find.byKey(const ValueKey<String>('pinned-2')),
    );
    expect(pin.right, lessThan(tester.getRect(find.text('MyBank')).left));
    expect(pin.left, greaterThanOrEqualTo(0));

    await tester.tap(find.byKey(const ValueKey<String>('home-menu')));
    await tester.pumpAndSettle();
    expect(find.text('ארכיון'), findsOneWidget);
    expect(find.text('מסומנות בכוכב'), findsOneWidget);
    expect(find.text('הגדרות'), findsOneWidget);
  });
}
