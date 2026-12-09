import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';

const String _ada = '+447700900123';

Future<FakeSmsPlatform> _open(
  WidgetTester tester, {
  bool isDefault = true,
  List<SmsMessage>? messages,
}) async {
  final FakeSmsPlatform platform = FakeSmsPlatform(
    isDefault: isDefault,
    messages: <int, List<SmsMessage>>{
      1: messages ?? <SmsMessage>[text(11, 'Hello', address: _ada)],
    },
  );
  await tester.pumpWidget(
    inApp(
      const ThreadPage(threadId: 1, addresses: <String>[_ada]),
      platform: platform,
    ),
  );
  await tester.pumpAndSettle();
  return platform;
}

final Finder _mic = find.byKey(const ValueKey<String>('chat-record-voice'));
final Finder _box = find.byKey(const ValueKey<String>('message-box'));
final Finder _recorder = find.byKey(
  const ValueKey<String>('chat-voice-recorder'),
);
final Finder _sendVoice = find.byKey(const ValueKey<String>('chat-voice-send'));
final Finder _cancelVoice = find.byKey(
  const ValueKey<String>('chat-voice-cancel'),
);

void main() {
  testWidgets('the mic sits on the box row; a voice message records and '
      'goes out as a picture message', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _open(tester);
    final Rect mic = tester.getRect(_mic);
    final Rect box = tester.getRect(_box);
    expect(mic.right, lessThanOrEqualTo(box.left));
    expect(mic.width, greaterThanOrEqualTo(40));
    expect(mic.center.dy, greaterThan(box.top));
    expect(mic.center.dy, lessThan(box.bottom));

    await tester.tap(_mic);
    await tester.pump();
    expect(platform.recording, isTrue);
    expect(_recorder, findsOneWidget);
    expect(_box, findsNothing);
    // The recorder fits the screen.
    final Rect send = tester.getRect(_sendVoice);
    expect(send.right, lessThanOrEqualTo(800));
    expect(tester.getRect(_cancelVoice).left, greaterThanOrEqualTo(0));

    await tester.tap(_sendVoice);
    await tester.pumpAndSettle();
    expect(platform.recording, isFalse);
    expect(platform.sentToGroups, hasLength(1));
    expect(platform.sentToGroups.single.$1, <String>[_ada]);
    expect(platform.sentToGroups.single.$2, '');
    expect(platform.sentToGroups.single.$3, 'voice-1');
    expect(_recorder, findsNothing);
    expect(_box, findsOneWidget);
  });

  testWidgets('a recording can be thrown away', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _open(tester);
    await tester.tap(_mic);
    await tester.pump();
    await tester.tap(_cancelVoice);
    await tester.pumpAndSettle();
    expect(platform.voiceCancels, 1);
    expect(platform.sentToGroups, isEmpty);
    expect(_box, findsOneWidget);
  });

  testWidgets('only the default Messages app can send one', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester, isDefault: false);
    await tester.tap(_mic);
    await tester.pumpAndSettle();
    expect(platform.recording, isFalse);
    expect(_recorder, findsNothing);
    expect(
      find.text(
        'To send a voice message, make ZT Messages your default Messages '
        'app.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('without the microphone nothing records', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.micAllowed = false;
    await tester.tap(_mic);
    await tester.pumpAndSettle();
    expect(_recorder, findsNothing);
    expect(platform.mmsVoiceFrom, isEmpty);
  });

  testWidgets('a voice message that came plays here, and stops', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(
      tester,
      messages: <SmsMessage>[
        pictureMessage(
          5,
          address: _ada,
          attachments: const <MmsAttachment>[
            MmsAttachment(
              partId: 77,
              contentType: 'audio/amr',
              name: 'voice.amr',
            ),
          ],
        ),
      ],
    );
    final Finder play = find.byKey(const ValueKey<String>('sound-play'));
    expect(play, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('file-77')));
    await tester.pump();
    expect(platform.playedParts, <int>[77]);
    expect(find.byKey(const ValueKey<String>('sound-stop')), findsOneWidget);
    expect(find.text('Sound · 0:01'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('file-77')));
    await tester.pump();
    expect(platform.stops, 1);
    expect(play, findsOneWidget);
    // Played to the end, it shows play again by itself.
    await tester.tap(find.byKey(const ValueKey<String>('file-77')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(play, findsOneWidget);
  });
}
