import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/native_strings.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/when.dart';

import 'support/fake_sms_platform.dart';

void main() {
  test('every English string has a Hebrew translation with the same '
      'placeholders', () {
    Map<String, dynamic> read(String name) =>
        jsonDecode(File('lib/l10n/$name').readAsStringSync())
            as Map<String, dynamic>;
    final Map<String, dynamic> en = read('app_en.arb');
    final Map<String, dynamic> he = read('app_he.arb');
    final RegExp placeholder = RegExp(r'\{(\w+)[,}]|%[sd]');
    Set<String> names(String s) =>
        placeholder.allMatches(s).map((Match m) => m[1] ?? m[0]!).toSet();
    for (final String key in en.keys.where((String k) => !k.startsWith('@'))) {
      expect(he[key], isA<String>(), reason: 'app_he.arb is missing "$key"');
      expect(names(he[key] as String), names(en[key] as String), reason: key);
    }
  });

  test(
    'every word Android shows has a built-in English and Hebrew fallback',
    () {
      // Until the app has run once, notifications use strings.xml.
      final String kotlin = Directory('android/app/src/main/kotlin')
          .listSync(recursive: true)
          .whereType<File>()
          .map((File f) {
            return f.readAsStringSync();
          })
          .join('\n');
      final Set<String> used = RegExp(
        r'NativeStrings\.(?:get|format)\(\s*\w+,\s*"(\w+)",\s*R\.string\.(\w+)',
      ).allMatches(kotlin).map((Match m) => '${m[1]}|${m[2]}').toSet();
      expect(used, isNotEmpty);
      final Map<String, String> sent = nativeStrings(
        lookupAppL10n(const Locale('en')),
      );
      final String en = File(
        'android/app/src/main/res/values/strings.xml',
      ).readAsStringSync();
      final String he = File(
        'android/app/src/main/res/values-iw/strings.xml',
      ).readAsStringSync();
      for (final String pair in used) {
        final List<String> p = pair.split('|');
        expect(
          sent,
          contains(p[0]),
          reason: 'nativeStrings is missing ${p[0]}',
        );
        expect(en, contains('name="${p[1]}"'), reason: p[1]);
        expect(he, contains('name="${p[1]}"'), reason: p[1]);
      }
      // And nothing is sent that Android never reads.
      expect(
        sent.keys.toSet(),
        used.map((String u) => u.split('|').first).toSet(),
      );
    },
  );

  testWidgets('Hebrew: sides flip, numbers stay readable', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[text(2, 'בדרך', box: SmsBox.sent), text(1, 'איפה את?')],
      },
    );
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 1, addresses: <String>['+972501234567']),
        platform: platform,
        locale: ZtLanguages.hebrew,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      Directionality.of(tester.element(find.byType(ThreadPage))),
      TextDirection.rtl,
    );
    // Received texts start on the right in Hebrew, written ones on the left.
    final Rect received = tester.getRect(
      find.byKey(const ValueKey<String>('bubble-1')),
    );
    final Rect sent = tester.getRect(
      find.byKey(const ValueKey<String>('bubble-2')),
    );
    expect(received.right, greaterThan(760));
    expect(sent.left, lessThan(40));
    // The send button is on the left of the box.
    final Rect box = tester.getRect(
      find.byKey(const ValueKey<String>('message-box')),
    );
    final Rect send = tester.getRect(
      find.byKey(const ValueKey<String>('send')),
    );
    expect(send.right, lessThanOrEqualTo(box.left));
    expect(send.left, greaterThanOrEqualTo(0));
    expect(find.text('הודעת טקסט'), findsOneWidget);
    // The number in the title is kept left-to-right.
    expect(find.text('\u2066+972501234567\u2069'), findsOneWidget);
  });

  testWidgets('day labels and the list follow the language', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: <Conversation>[
        Conversation(
          threadId: 1,
          addresses: const <String>['MyBank'],
          snippet: 'קוד האימות שלך 123456',
          date: DateTime.now().subtract(const Duration(days: 1)),
          unread: 1,
          count: 1,
        ),
      ],
    );
    await tester.pumpWidget(
      inApp(const HomePage(), platform: platform, locale: ZtLanguages.hebrew),
    );
    await tester.pumpAndSettle();
    expect(find.text('חיפוש בהודעות'), findsOneWidget);
    expect(find.text('הודעה חדשה'), findsOneWidget);
    expect(find.text('אתמול'), findsOneWidget);
    // In Hebrew the row starts on the right: the name is right of the
    // time, and the new message button is at the bottom left.
    expect(
      tester.getRect(find.text('MyBank')).left,
      greaterThan(tester.getRect(find.text('אתמול')).right),
    );
    expect(
      tester.getRect(find.byType(FloatingActionButton)).right,
      lessThan(400),
    );

    final DateTime now = DateTime(2026, 11, 9, 12);
    expect(dayLabel(DateTime(2026, 11, 9, 1), now), 'היום');
    expect(dayLabel(DateTime(2026, 11, 8, 1), now), 'אתמול');
    expect(dayLabel(DateTime(2026, 3, 2), now), '2 במרץ');
  });
}
