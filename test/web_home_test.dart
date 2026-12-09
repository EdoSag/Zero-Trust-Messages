import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/web/web_home.dart';
import 'package:zerotrust_messages/web/web_session.dart';
import 'package:zerotrust_messages/web_link/web_link_client.dart';
import 'package:zerotrust_messages/web_link/web_link_protocol.dart';

import 'support/fake_sms_platform.dart';

/// A phone that answers from a table, with no link in between.
class _Session extends WebSession {
  _Session(this.first);

  final WebSessionState first;
  final List<(String, Map<String, Object?>?)> asked =
      <(String, Map<String, Object?>?)>[];
  final Map<String, Map<String, Object?>> answers =
      <String, Map<String, Object?>>{
        WebLinkOps.smsList: <String, Object?>{
          'items': <Object?>[
            <String, Object?>{
              'id': 1,
              'to': <String>['+15550101'],
              'names': <String?>['Ada'],
              'text': 'See you',
              'at': DateTime(2026, 12, 1, 10).millisecondsSinceEpoch,
              'unread': 2,
            },
          ],
        },
        WebLinkOps.smsThread: <String, Object?>{
          'to': <String>['+15550101'],
          'names': <String?>['Ada'],
          'more': false,
          'items': <Object?>[
            <String, Object?>{
              'id': 5,
              'text': 'Hello',
              'at': DateTime(2026, 12, 1, 9).millisecondsSinceEpoch,
              'mine': false,
              'state': 'received',
            },
            <String, Object?>{
              'id': 6,
              'text': 'See you',
              'at': DateTime(2026, 12, 1, 10).millisecondsSinceEpoch,
              'mine': true,
              'state': 'sent',
            },
          ],
        },
        WebLinkOps.smsRead: <String, Object?>{},
        WebLinkOps.smsSend: <String, Object?>{'id': 1},
        WebLinkOps.chatList: <String, Object?>{
          'items': <Object?>[
            <String, Object?>{
              'peer': 'peer-1',
              'name': 'Grace',
              'group': false,
              'unread': 0,
              'last': <String, Object?>{
                'id': 'm1',
                'mine': false,
                'kind': 'picture',
                'text': '',
                'at': DateTime(2026, 12, 2, 8).millisecondsSinceEpoch,
                'state': 'sent',
              },
            },
          ],
        },
      };
  final Map<String, String> refuse = <String, String>{};

  @override
  WebSessionState build() => first;

  /// The phone says its texts changed.
  void bump() => state = state.copyWith(sms: state.sms + 1);

  @override
  Future<void> hello() async {}

  @override
  Future<Map<String, Object?>> ask(
    String op, [
    Map<String, Object?>? args,
    Duration timeout = WebLinkClient.patience,
  ]) async {
    asked.add((op, args));
    final String? no = refuse[op];
    if (no != null) throw WebLinkRefused(no);
    final Map<String, Object?>? yes = answers[op];
    if (yes == null) throw const WebLinkNoAnswer();
    return yes;
  }
}

const WebSessionState _there = WebSessionState(
  link: WebPhoneLink.there,
  name: 'Pixel',
  canRead: true,
  canSend: true,
  chat: true,
);

Future<_Session> _pump(
  WidgetTester tester, {
  WebSessionState state = _there,
  Locale locale = const Locale('en'),
  Size size = const Size(1200, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final _Session session = _Session(state);
  await tester.pumpWidget(
    inApp(
      const WebHomePage(),
      platform: FakeSmsPlatform(),
      locale: locale,
      overrides: [webSessionProvider.overrideWith(() => session)],
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

void main() {
  for (final Locale locale in const <Locale>[Locale('en'), Locale('he')]) {
    testWidgets('texts are listed, opened and answered ($locale)', (
      WidgetTester tester,
    ) async {
      final _Session session = await _pump(tester, locale: locale);
      expect(
        find.byKey(const ValueKey<String>('web-phone-there')),
        findsOneWidget,
      );
      expect(find.text('Ada'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('web-sms-1')));
      await tester.pumpAndSettle();
      expect(find.text('Hello'), findsOneWidget);
      // Opening it marks it read on the phone.
      expect(session.asked.map((a) => a.$1), contains(WebLinkOps.smsRead));

      // In a wide window the list stays beside the conversation.
      final double listLeft = tester
          .getTopLeft(find.byKey(const ValueKey<String>('web-sms-1')))
          .dx;
      final double wordsLeft = tester
          .getTopLeft(find.byKey(const ValueKey<String>('web-words')))
          .dx;
      expect(
        (listLeft - wordsLeft).abs(),
        greaterThan(300),
        reason: 'list and conversation side by side',
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('web-words')),
        'On my way',
      );
      await tester.tap(find.byKey(const ValueKey<String>('web-send')));
      await tester.pumpAndSettle();
      final (String, Map<String, Object?>?) sent = session.asked.lastWhere(
        (a) => a.$1 == WebLinkOps.smsSend,
      );
      expect(sent.$2, <String, Object?>{
        'to': <String>['+15550101'],
        'text': 'On my way',
      });
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a text that arrives while open is marked read, once', (
    WidgetTester tester,
  ) async {
    final _Session session = await _pump(tester);
    await tester.tap(find.byKey(const ValueKey<String>('web-sms-1')));
    await tester.pumpAndSettle();
    int reads() =>
        session.asked.where((a) => a.$1 == WebLinkOps.smsRead).length;
    expect(reads(), 1);

    // The phone says texts changed, with nothing new: not said again.
    session.bump();
    await tester.pumpAndSettle();
    expect(reads(), 1);

    // A new text from Ada shows, and is marked read.
    final List<Object?> items =
        session.answers[WebLinkOps.smsThread]!['items']! as List<Object?>;
    session.answers[WebLinkOps.smsThread] = <String, Object?>{
      ...session.answers[WebLinkOps.smsThread]!,
      'items': <Object?>[
        ...items,
        <String, Object?>{
          'id': 7,
          'text': 'Where are you?',
          'at': DateTime(2026, 12, 1, 11).millisecondsSinceEpoch,
          'mine': false,
          'state': 'received',
        },
      ],
    };
    session.bump();
    await tester.pumpAndSettle();
    expect(find.text('Where are you?'), findsOneWidget);
    expect(reads(), 2);
    session.bump();
    await tester.pumpAndSettle();
    expect(reads(), 2);
  });

  testWidgets('private chats show what kind the last message is', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('Private chats'));
    await tester.pumpAndSettle();
    expect(find.text('Grace'), findsOneWidget);
    expect(find.text('Picture'), findsOneWidget);
  });

  testWidgets('private chat off on the phone says so', (
    WidgetTester tester,
  ) async {
    final _Session session = await _pump(tester);
    session.refuse[WebLinkOps.chatList] = WebLinkErrors.noChat;
    await tester.tap(find.text('Private chats'));
    await tester.pumpAndSettle();
    expect(find.text('Private chat is off on your phone.'), findsOneWidget);
  });

  testWidgets('a phone that is away says what to do, and writing is off', (
    WidgetTester tester,
  ) async {
    await _pump(tester, state: const WebSessionState(link: WebPhoneLink.away));
    expect(find.text("Can't reach your phone"), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('web-try-again')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('web-new-text')), findsNothing);
  });

  testWidgets('a narrow window shows one thing at a time', (
    WidgetTester tester,
  ) async {
    await _pump(tester, size: const Size(420, 800));
    await tester.tap(find.byKey(const ValueKey<String>('web-sms-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('web-sms-1')), findsNothing);
    expect(find.text('Hello'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('web-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('web-sms-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a text to a new number makes its conversation', (
    WidgetTester tester,
  ) async {
    final _Session session = await _pump(tester);
    await tester.tap(find.byKey(const ValueKey<String>('web-new-text')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('web-new-number')),
      '+15550199',
    );
    await tester.tap(find.byKey(const ValueKey<String>('web-new-ok')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('web-words')),
      'Hi',
    );
    await tester.tap(find.byKey(const ValueKey<String>('web-send')));
    await tester.pumpAndSettle();
    expect(
      session.asked.lastWhere((a) => a.$1 == WebLinkOps.smsSend).$2,
      <String, Object?>{
        'to': <String>['+15550199'],
        'text': 'Hi',
      },
    );
    // The conversation the phone made opens.
    expect(session.asked.map((a) => a.$1), contains(WebLinkOps.smsThread));
  });

  testWidgets('sending is off when the phone app is not the SMS app', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      state: const WebSessionState(
        link: WebPhoneLink.there,
        canRead: true,
        canSend: false,
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('web-sms-1')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey<String>('web-words')))
          .enabled,
      isFalse,
    );
    expect(find.textContaining('default SMS app'), findsOneWidget);
  });
}
