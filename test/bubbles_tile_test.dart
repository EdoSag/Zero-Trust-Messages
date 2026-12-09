import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/pages/bubbles_tile.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';

Future<FakeSmsPlatform> _open(WidgetTester tester, BubbleSettings s) async {
  final FakeSmsPlatform platform = FakeSmsPlatform()..bubbleSettings = s;
  await tester.pumpWidget(
    inApp(
      Scaffold(body: ListView(children: const <Widget>[BubblesTile()])),
      platform: platform,
    ),
  );
  await tester.pumpAndSettle();
  return platform;
}

final Finder _switch = find.byKey(const ValueKey<String>('bubbles'));
final Finder _allow = find.byKey(const ValueKey<String>('bubbles-allow'));

void main() {
  testWidgets('off by default; turning it on reaches Android', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(
      tester,
      const BubbleSettings(allowed: 'all'),
    );
    expect(tester.widget<SwitchListTile>(_switch).value, isFalse);
    await tester.tap(_switch);
    await tester.pumpAndSettle();
    expect(platform.bubbleSettings.on, isTrue);
    expect(tester.widget<SwitchListTile>(_switch).value, isTrue);
    // Android allows them all: nothing more to do.
    expect(_allow, findsNothing);
    await tester.tap(_switch);
    await tester.pumpAndSettle();
    expect(platform.bubbleSettings.on, isFalse);
  });

  testWidgets('when Android blocks them, a button opens its setting', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(
      tester,
      const BubbleSettings(on: true, allowed: 'none'),
    );
    expect(
      find.text("Android doesn't let ZT Messages show bubbles yet."),
      findsOneWidget,
    );
    final Rect allow = tester.getRect(_allow);
    expect(allow.right, lessThanOrEqualTo(800));
    expect(allow.top, greaterThanOrEqualTo(tester.getRect(_switch).bottom));
    await tester.tap(_allow);
    expect(platform.bubbleSettingsOpened, 1);
  });

  testWidgets('nothing shows before Android 11', (WidgetTester tester) async {
    await _open(tester, const BubbleSettings());
    expect(_switch, findsNothing);
  });
}
