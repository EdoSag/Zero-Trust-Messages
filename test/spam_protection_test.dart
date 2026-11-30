import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/spam_pages.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/links.dart';

import 'support/fake_sms_platform.dart';

const String _ada = '+447700900123';
const String _stranger = '0501234567';

const List<Contact> _contacts = <Contact>[
  Contact(id: 'ada', name: 'Ada Lovelace', phones: <String>['07700 900123']),
];

List<Conversation> _threads({
  bool strangerBlocked = false,
  bool bankSpam = false,
}) => <Conversation>[
  Conversation(
    threadId: 1,
    addresses: const <String>[_ada],
    snippet: 'Thanks, got it',
    date: DateTime(2026, 11, 29, 9, 5),
    count: 2,
  ),
  Conversation(
    threadId: 2,
    addresses: const <String>['MyBank'],
    snippet: 'Your parcel waits',
    date: DateTime(2026, 11, 20, 14),
    count: 1,
    unread: 1,
    spam: bankSpam,
  ),
  Conversation(
    threadId: 3,
    addresses: const <String>[_stranger],
    snippet: 'You won a prize',
    date: DateTime(2026, 11, 10, 8),
    count: 1,
    blocked: strangerBlocked,
  ),
];

Map<int, List<SmsMessage>> _texts() => <int, List<SmsMessage>>{
  1: <SmsMessage>[
    text(11, 'Photos are at https://example.org/album, have a look'),
  ],
  2: <SmsMessage>[
    text(
      20,
      'Your parcel waits: www.example.com/track?id=7.',
      threadId: 2,
      address: 'MyBank',
    ),
  ],
  3: <SmsMessage>[text(30, 'You won a prize', threadId: 3, address: _stranger)],
};

Future<FakeSmsPlatform> _home(
  WidgetTester tester, {
  List<Conversation>? threads,
  bool isDefault = true,
  SpamSettings spam = const SpamSettings(),
}) async {
  final FakeSmsPlatform platform = FakeSmsPlatform(
    isDefault: isDefault,
    conversations: threads ?? _threads(),
    messages: _texts(),
  )..spam = spam;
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

Finder _key(String key) => find.byKey(ValueKey<String>(key));

void main() {
  test('blocked and caught conversations are in no list but their own', () {
    final List<Conversation> all = _threads(
      strangerBlocked: true,
      bankSpam: true,
    );
    expect(listedConversations(all).map((Conversation c) => c.threadId), <int>[
      1,
    ]);
    expect(
      listedConversations(
        all,
        folder: ConversationFolder.junk,
      ).map((Conversation c) => c.threadId),
      <int>[2, 3],
    );
    expect(listedConversations(all, archived: true), isEmpty);
  });

  test('with unknown senders apart, the main list holds who is known', () {
    final List<Conversation> all = _threads();
    bool known(Conversation c) => c.threadId == 1;
    expect(
      listedConversations(
        all,
        known: known,
      ).map((Conversation c) => c.threadId),
      <int>[1],
    );
    expect(
      listedConversations(
        all,
        folder: ConversationFolder.unknown,
        known: known,
      ).map((Conversation c) => c.threadId),
      <int>[2, 3],
    );
    // Without it, nobody is unknown.
    expect(
      listedConversations(all, folder: ConversationFolder.unknown),
      isEmpty,
    );
  });

  test('links are found where they plainly are one', () {
    List<String> links(String text) => <String>[
      for (final FoundLink l in Links.find(text)) l.uri.toString(),
    ];
    expect(links('See https://example.org/a?b=1, then call'), <String>[
      'https://example.org/a?b=1',
    ]);
    expect(links('Go to www.example.com/track.'), <String>[
      'https://www.example.com/track',
    ]);
    expect(links('(http://a.example/x) and HTTPS://B.example!'), <String>[
      'http://a.example/x',
      'https://b.example',
    ]);
    // Words with a dot, a price or a time are not links.
    expect(links('Meet at 8.30 at cafe.roma, it costs 4.50'), isEmpty);
    expect(links('http://nothing'), isEmpty);
    final FoundLink one = Links.find('x https://example.org.').single;
    expect(
      'x https://example.org.'.substring(one.start, one.end),
      'https://example.org',
    );
  });

  testWidgets('blocking a sender moves the conversation to Spam and blocked, '
      'and unblocking brings it back', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _home(tester);
    // Unknown senders aren't kept apart unless asked for: one list.
    expect(_key('folder-unknown'), findsNothing);
    await _pick(tester, 'You won a prize', 'Block');

    // It asks first, and says what blocking means.
    expect(find.textContaining('calls are blocked too'), findsOneWidget);
    expect(platform.blockedNumbers, isEmpty);
    // The dialog's buttons sit inside it, side by side.
    final Rect dialog = tester.getRect(find.byType(AlertDialog));
    final Rect yes = tester.getRect(_key('block-yes'));
    expect(yes.right, lessThanOrEqualTo(dialog.right));
    expect(yes.bottom, lessThanOrEqualTo(dialog.bottom));
    expect(yes.width, lessThan(dialog.width / 2));
    await tester.tap(_key('block-yes'));
    await tester.pumpAndSettle();

    expect(platform.blockedNumbers, <String>[_stranger]);
    expect(platform.deletedThreads, isEmpty);
    expect(find.text('You won a prize'), findsNothing);
    expect(find.text('Ada Lovelace'), findsOneWidget);

    await _openFromMenu(tester, 'Spam and blocked');
    expect(find.byType(SpamPage), findsOneWidget);
    expect(find.text('You won a prize'), findsOneWidget);
    expect(find.text('Ada Lovelace'), findsNothing);

    // Opened, it says why it is quiet, with the way back.
    await tester.tap(find.text('You won a prize'));
    await tester.pumpAndSettle();
    expect(find.byType(ThreadPage), findsOneWidget);
    final Rect banner = tester.getRect(_key('junk-banner'));
    expect(banner.width, tester.getSize(find.byType(ThreadPage)).width);
    expect(find.textContaining('You blocked this sender'), findsOneWidget);
    final Rect undo = tester.getRect(_key('junk-undo'));
    expect(undo.right, lessThanOrEqualTo(banner.right));
    expect(undo.top, greaterThanOrEqualTo(banner.top));
    expect(undo.bottom, lessThanOrEqualTo(banner.bottom));
    await tester.tap(_key('junk-undo'));
    await tester.pumpAndSettle();
    expect(platform.blockedNumbers, isEmpty);
    expect(_key('junk-banner'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing here'), findsOneWidget);
  });

  testWidgets('blocking can delete the conversation with it', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _home(tester);
    await _pick(tester, 'You won a prize', 'Block');
    await tester.tap(_key('block-delete'));
    await tester.pumpAndSettle();
    await tester.tap(_key('block-yes'));
    await tester.pumpAndSettle();

    expect(platform.blockedNumbers, <String>[_stranger]);
    expect(platform.deletedThreads, <int>[3]);
  });

  testWidgets('blocking needs the default Messages app, and says so', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _home(tester, isDefault: false);
    await tester.longPress(find.text('MyBank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(AlertDialog), findsNothing);
    expect(
      find.textContaining('Only the default Messages app can block'),
      findsOneWidget,
    );
    expect(platform.blockedNumbers, isEmpty);
  });

  testWidgets('"Not spam" brings a caught conversation back and keeps the '
      'rules off its sender', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _home(
      tester,
      threads: _threads(bankSpam: true),
    );
    expect(find.text('MyBank'), findsNothing);

    await _openFromMenu(tester, 'Spam and blocked');
    expect(find.text('MyBank'), findsOneWidget);
    // Pinning and muting say nothing here.
    await tester.longPress(find.text('MyBank'));
    await tester.pumpAndSettle();
    expect(find.text('Pin to top'), findsNothing);
    expect(find.text('Mute'), findsNothing);
    await tester.tap(find.text('Not spam'));
    await tester.pumpAndSettle();

    expect(platform.threads[1].spam, isFalse);
    expect(platform.spam.allowed, <String>['MyBank']);
    expect(find.textContaining('Nothing here'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('MyBank'), findsOneWidget);
  });

  testWidgets('unknown senders get a list of their own when asked for', (
    WidgetTester tester,
  ) async {
    await _home(tester, spam: const SpamSettings(unknownApart: true));
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.text('MyBank'), findsNothing);
    // The two tabs sit side by side under the search bar, and the second
    // says how many unknown conversations have something unread.
    final Rect inbox = tester.getRect(_key('folder-inbox'));
    final Rect unknown = tester.getRect(_key('folder-unknown'));
    expect(unknown.left, greaterThan(inbox.right));
    expect((unknown.center.dy - inbox.center.dy).abs(), lessThan(1));
    expect(inbox.top, greaterThan(tester.getRect(find.byType(SearchBar)).top));
    expect(
      unknown.right,
      lessThanOrEqualTo(tester.getSize(find.byType(HomePage)).width),
    );
    expect(find.text('Unknown senders · 1'), findsOneWidget);

    await tester.tap(_key('folder-unknown'));
    await tester.pumpAndSettle();
    expect(find.text('MyBank'), findsOneWidget);
    expect(find.text('You won a prize'), findsOneWidget);
    expect(find.text('Ada Lovelace'), findsNothing);

    // A search looks through every conversation, whatever its list.
    await tester.enterText(find.byType(SearchBar), 'Ada');
    await tester.pumpAndSettle();
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(_key('folder-unknown'), findsNothing);
  });

  testWidgets('a link from an unknown sender is words until it is asked for', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: _threads(),
      messages: _texts(),
    );
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 2, addresses: <String>['MyBank']),
        platform: platform,
        contacts: _contacts,
      ),
    );
    await tester.pumpAndSettle();

    bool underlined() => tester
        .widgetList<RichText>(find.byType(RichText))
        .any(
          (RichText t) =>
              t.text.toPlainText().contains('www.example.com') &&
              !t.text.visitChildren(
                (InlineSpan s) =>
                    s.style?.decoration != TextDecoration.underline,
              ),
        );

    expect(_key('link-warning-20'), findsOneWidget);
    expect(underlined(), isFalse);
    // The note and its button sit inside the bubble, under the words.
    final Rect bubble = tester.getRect(_key('bubble-20'));
    final Rect button = tester.getRect(_key('show-link-20'));
    final Rect words = tester.getRect(
      find.textContaining('Your parcel waits', findRichText: true),
    );
    expect(button.top, greaterThanOrEqualTo(words.bottom - 1));
    expect(button.bottom, lessThanOrEqualTo(bubble.bottom + 1));
    expect(button.right, lessThanOrEqualTo(bubble.right + 1));
    expect(
      tester.getRect(_key('link-warning-20')).left,
      greaterThanOrEqualTo(bubble.left),
    );

    await tester.tap(_key('show-link-20'));
    await tester.pumpAndSettle();
    expect(_key('link-warning-20'), findsNothing);
    expect(underlined(), isTrue);
  });

  testWidgets('a link from someone in the contacts is a link at once', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: _threads(),
      messages: _texts(),
    );
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 1, addresses: <String>[_ada]),
        platform: platform,
        contacts: _contacts,
      ),
    );
    await tester.pumpAndSettle();

    expect(_key('link-warning-11'), findsNothing);
    final RichText words = tester.widget<RichText>(
      find.textContaining('Photos are at', findRichText: true),
    );
    final List<String> links = <String>[];
    words.text.visitChildren((InlineSpan s) {
      if (s is TextSpan && s.recognizer != null) links.add(s.text ?? '');
      return true;
    });
    // Only the address, without the comma after it.
    expect(links, <String>['https://example.org/album']);
  });

  testWidgets('the rules are set on their own page', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform()
      ..spam = const SpamSettings(homeCode: '972', allowed: <String>['MyBank']);
    await tester.pumpWidget(
      inApp(const SpamSettingsPage(), platform: platform),
    );
    await tester.pumpAndSettle();

    await tester.tap(_key('unknown-apart'));
    await tester.pumpAndSettle();
    expect(platform.spam.unknownApart, isTrue);

    await tester.tap(_key('rule-short-codes'));
    await tester.pumpAndSettle();
    expect(platform.spam.shortCodes, isTrue);
    expect(platform.spam.names, isFalse);

    // The phone's own country is known: the rule says which, and works.
    expect(find.textContaining('+972', findRichText: true), findsOneWidget);
    await tester.ensureVisible(_key('rule-abroad'));
    await tester.pumpAndSettle();
    await tester.tap(_key('rule-abroad'));
    await tester.pumpAndSettle();
    expect(platform.spam.abroad, isTrue);

    // A word is added with the button beside the box, which sit in a row.
    // The page's own list: the box for a word scrolls too.
    final Finder page = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(_key('rule-word'), 200, scrollable: page);
    final Rect box = tester.getRect(_key('rule-word'));
    final Rect add = tester.getRect(_key('rule-word-add'));
    expect(add.left, greaterThanOrEqualTo(box.right));
    expect(add.center.dy, inInclusiveRange(box.top, box.bottom));
    await tester.enterText(_key('rule-word'), ' prize ');
    await tester.tap(_key('rule-word-add'));
    await tester.pumpAndSettle();
    expect(platform.spam.keywords, <String>['prize']);
    // The same word again changes nothing.
    await tester.enterText(_key('rule-word'), 'Prize');
    await tester.tap(_key('rule-word-add'));
    await tester.pumpAndSettle();
    expect(platform.spam.keywords, <String>['prize']);
    expect(_key('rule-word-prize'), findsOneWidget);

    // Senders marked as not spam are listed, and can be taken off.
    await tester.scrollUntilVisible(
      _key('allowed-MyBank'),
      200,
      scrollable: page,
    );
    await tester.tap(
      find.descendant(
        of: _key('allowed-MyBank'),
        matching: find.byType(IconButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(platform.spam.allowed, isEmpty);
    expect(_key('allowed-MyBank'), findsNothing);
  });

  testWidgets('without the phone\'s own number, "from abroad" can\'t be '
      'turned on and says why', (WidgetTester tester) async {
    final FakeSmsPlatform platform = FakeSmsPlatform();
    await tester.pumpWidget(
      inApp(const SpamSettingsPage(), platform: platform),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('needs your own number'), findsOneWidget);
    await tester.ensureVisible(_key('rule-abroad'));
    await tester.pumpAndSettle();
    await tester.tap(_key('rule-abroad'));
    await tester.pumpAndSettle();
    expect(platform.spam.abroad, isFalse);
  });
}
