import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/settings_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/codes.dart';
import 'package:zerotrust_messages/util/kinds.dart';

import 'support/fake_sms_platform.dart';

const String _ada = '+447700900123';
const String _stranger = '0501234567';

const List<Contact> _contacts = <Contact>[
  Contact(id: 'ada', name: 'Ada Lovelace', phones: <String>['07700 900123']),
];

Conversation _with(int id, String sender, String snippet) => Conversation(
  threadId: id,
  addresses: <String>[sender],
  snippet: snippet,
  date: DateTime(2026, 11, 29, 9, 60 - id),
  count: 1,
);

List<Conversation> _threads() => <Conversation>[
  _with(1, _ada, 'Your code is 111222, haha'),
  _with(2, 'MyBank', 'Your code is 482913. It expires in 10 minutes.'),
  _with(3, 'Shop', 'Sale! 20% off everything this week'),
  _with(4, 'Courier', 'Your package will be delivered tomorrow'),
  _with(5, _stranger, 'Hi, is the flat still free?'),
  _with(6, 'Clinic', 'See you on Monday at nine'),
];

Finder _key(String key) => find.byKey(ValueKey<String>(key));

Future<FakeSmsPlatform> _home(
  WidgetTester tester, {
  SpamSettings spam = const SpamSettings(categories: true),
}) async {
  final FakeSmsPlatform platform = FakeSmsPlatform(conversations: _threads())
    ..spam = spam;
  await tester.pumpWidget(
    inApp(const HomePage(), platform: platform, contacts: _contacts),
  );
  await tester.pumpAndSettle();
  return platform;
}

void main() {
  // The same texts are checked against the Android side's rules
  // (Codes.kt), which find the code for the notification.
  test('a one-time code is found by the words around it', () {
    const Map<String, String?> cases = <String, String?>{
      'Your code is 482913. It expires in 10 minutes.': '482913',
      '482913 is your verification code': '482913',
      'Use 4829 to verify your account': '4829',
      'G-482913 is your Google verification code.': '482913',
      'Your WhatsApp code: 482-913': '482913',
      'Your code is 482 913': '482913',
      'קוד האימות שלך הוא 482913': '482913',
      'הקוד שלך: 4829. אין למסור אותו לאף אחד': '4829',
      'סיסמתך החד פעמית היא 48291375': '48291375',
      // Of several numbers, the one nearest to the word.
      r'Your OTP for the payment of $1500 is 739201': '739201',
      'Card *1234: one-time password 739201 for 250.00 NIS': '739201',
      'PIN 0042': '0042',
      // No word that says "code": no code.
      'Your order 12345678 has shipped': null,
      'See you at 1800 tomorrow': null,
      // Dates, times, phone numbers and prices aren't codes.
      'Your password was changed on 12/03/2026': null,
      'Call 054-1234567 about the code': null,
      'Call +972541234567 for your code': null,
      'Your code expires at 10:30': null,
      'The code costs ₪ 4500': null,
      'Code: 123456789': null,
      // Half of a code made of letters and digits is no code.
      'Your verification code is AB123456CD': null,
      'Your code is X482913': null,
      // A phone number written with spaces.
      'For verification call 020 7946 0958': null,
      'Code help line: 03 5551234 or 5551234 03': null,
      // Whole words only.
      'Scan the barcode 482913': null,
      'In my opinion 482913 is fine': null,
      'קודם כל, 482913': null,
      '': null,
    };
    cases.forEach((String text, String? code) {
      expect(Codes.find(text), code, reason: text);
    });
  });

  test('a conversation gets its kind from its sender and newest text', () {
    TextKind? kind(String sender, String words, {bool known = false}) =>
        Kinds.of(_with(1, sender, words), known: known);

    // Someone in the contacts is personal whatever they write.
    expect(kind(_ada, 'Your code is 111222', known: true), TextKind.personal);
    expect(kind('MyBank', 'Your code is 482913'), TextKind.codes);
    expect(kind('Shop', 'Sale! 20% off everything'), TextKind.offers);
    expect(kind('Shop', 'מבצע סוף עונה, להסרה השיבו הסר'), TextKind.offers);
    expect(
      kind('Courier', 'Your package was delivered'),
      TextKind.transactions,
    );
    expect(kind('Bank', 'בוצע חיוב של 250 ₪ בכרטיס'), TextKind.transactions);
    // An offer that names an order is still an offer.
    expect(kind('Shop', '15% discount on your next order'), TextKind.offers);
    // An ordinary number with ordinary words: a person.
    expect(kind(_stranger, 'Hi, is the flat still free?'), TextKind.personal);
    // A business with nothing telling: no kind, shown under All only.
    expect(kind('Clinic', 'See you on Monday at nine'), isNull);
    expect(kind('12345', 'See you on Monday'), isNull);
    // Several people are a group of people.
    expect(
      Kinds.of(
        Conversation(
          threadId: 9,
          addresses: const <String>[_ada, _stranger],
          snippet: 'Sale!',
          date: DateTime(2026),
        ),
        known: false,
      ),
      TextKind.personal,
    );
  });

  testWidgets('the tabs by kind show only when asked for', (
    WidgetTester tester,
  ) async {
    await _home(tester, spam: const SpamSettings());
    expect(_key('kind-all'), findsNothing);
    expect(find.text('MyBank'), findsOneWidget);
    expect(find.text('Shop'), findsOneWidget);
  });

  testWidgets('a tab lists the conversations of its kind', (
    WidgetTester tester,
  ) async {
    await _home(tester);

    // The tabs sit in one row above the list, in reading order.
    final Rect all = tester.getRect(_key('kind-all'));
    final Rect personal = tester.getRect(_key('kind-personal'));
    final Rect codes = tester.getRect(_key('kind-codes'));
    expect(personal.left, greaterThanOrEqualTo(all.right));
    expect(codes.left, greaterThan(personal.right));
    expect(personal.center.dy, moreOrLessEquals(all.center.dy, epsilon: 1));
    expect(
      tester.getRect(find.text('Ada Lovelace')).top,
      greaterThanOrEqualTo(all.bottom),
    );

    List<String> listed() => <String>[
      for (final String name in <String>[
        'Ada Lovelace',
        'MyBank',
        'Shop',
        'Courier',
        'Clinic',
      ])
        if (find.text(name).evaluate().isNotEmpty) name,
    ];
    expect(listed(), hasLength(5));

    await tester.tap(_key('kind-codes'));
    await tester.pumpAndSettle();
    // Ada's text has a code too, but she is in the contacts.
    expect(listed(), <String>['MyBank']);

    await tester.tap(_key('kind-offers'));
    await tester.pumpAndSettle();
    expect(listed(), <String>['Shop']);

    await tester.tap(_key('kind-transactions'));
    await tester.pumpAndSettle();
    expect(listed(), <String>['Courier']);

    await tester.tap(_key('kind-personal'));
    await tester.pumpAndSettle();
    expect(listed(), <String>['Ada Lovelace']);
    expect(find.text('Hi, is the flat still free?'), findsOneWidget);

    // The clinic fits no kind: it is under All.
    await tester.tap(_key('kind-all'));
    await tester.pumpAndSettle();
    expect(listed(), contains('Clinic'));
  });

  testWidgets('a kind with nothing in it says so', (WidgetTester tester) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: <Conversation>[_with(1, _ada, 'Hello')],
    )..spam = const SpamSettings(categories: true);
    await tester.pumpWidget(
      inApp(const HomePage(), platform: platform, contacts: _contacts),
    );
    await tester.pumpAndSettle();
    await tester.tap(_key('kind-offers'));
    await tester.pumpAndSettle();
    expect(find.text('No conversations of this kind.'), findsOneWidget);
    expect(find.text('Ada Lovelace'), findsNothing);
  });

  testWidgets('a code in a received text is copied with one tap', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: _threads(),
      messages: <int, List<SmsMessage>>{
        2: <SmsMessage>[
          text(
            20,
            'Your code is 482913. It expires in 10 minutes.',
            threadId: 2,
            address: 'MyBank',
          ),
          text(21, 'Your parcel is on its way', threadId: 2, address: 'MyBank'),
          // Written here: nothing to copy from one's own text.
          text(
            22,
            'My code is 999888',
            threadId: 2,
            address: 'MyBank',
            box: SmsBox.sent,
          ),
        ],
      },
    );
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 2, addresses: <String>['MyBank']),
        platform: platform,
        contacts: _contacts,
      ),
    );
    await tester.pumpAndSettle();

    expect(_key('copy-code-21'), findsNothing);
    expect(_key('copy-code-22'), findsNothing);
    // The button says which number it takes, and sits right under its
    // text, on the same side.
    final Rect bubble = tester.getRect(_key('bubble-20'));
    final Rect button = tester.getRect(_key('copy-code-20'));
    expect(
      find.descendant(
        of: _key('copy-code-20'),
        matching: find.text('Copy 482913'),
      ),
      findsOneWidget,
    );
    expect(button.top, greaterThanOrEqualTo(bubble.bottom - 1));
    expect(button.top - bubble.bottom, lessThan(12));
    expect(button.left, moreOrLessEquals(bubble.left, epsilon: 16));

    await tester.tap(_key('copy-code-20'));
    await tester.pumpAndSettle();
    expect(platform.copiedCodes, <String>['482913']);
    expect(find.text('Code copied'), findsOneWidget);
  });

  testWidgets('sorting by kind and deleting codes are turned on in settings', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform()
      ..spam = const SpamSettings(names: true);
    await tester.pumpWidget(
      inApp(
        const Scaffold(body: SingleChildScrollView(child: KindAndCodeTiles())),
        platform: platform,
      ),
    );
    await tester.pumpAndSettle();

    // Two rows, one under the other, both off.
    final Rect kinds = tester.getRect(_key('sort-by-kind'));
    final Rect codes = tester.getRect(_key('delete-codes'));
    expect(codes.top, greaterThanOrEqualTo(kinds.bottom));
    expect(tester.widget<SwitchListTile>(_key('sort-by-kind')).value, isFalse);
    expect(tester.widget<SwitchListTile>(_key('delete-codes')).value, isFalse);

    await tester.tap(_key('sort-by-kind'));
    await tester.pumpAndSettle();
    expect(platform.spam.categories, isTrue);
    expect(platform.spam.deleteCodes, isFalse);

    await tester.tap(_key('delete-codes'));
    await tester.pumpAndSettle();
    expect(platform.spam.deleteCodes, isTrue);
    expect(tester.widget<SwitchListTile>(_key('delete-codes')).value, isTrue);
    // The spam rules that were on stay on.
    expect(platform.spam.names, isTrue);
    expect(platform.spam.categories, isTrue);
  });
}
