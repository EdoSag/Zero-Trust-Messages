import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';

const String _ada = '+447700900123';

PickedPicture _picked(String token) =>
    PickedPicture(token: token, preview: onePixelPng, bytes: 120000);

Future<FakeSmsPlatform> _open(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  bool isDefault = true,
}) async {
  final FakeSmsPlatform platform = FakeSmsPlatform(
    isDefault: isDefault,
    messages: <int, List<SmsMessage>>{
      1: <SmsMessage>[text(11, 'Hello', address: _ada)],
    },
  );
  await tester.pumpWidget(
    inApp(
      const ThreadPage(threadId: 1, addresses: <String>[_ada]),
      platform: platform,
      locale: locale,
    ),
  );
  await tester.pumpAndSettle();
  return platform;
}

final Finder _attach = find.byKey(const ValueKey<String>('attach-picture'));
final Finder _attached = find.byKey(const ValueKey<String>('attached-picture'));
final Finder _remove = find.byKey(const ValueKey<String>('remove-picture'));
final Finder _box = find.byKey(const ValueKey<String>('message-box'));
final Finder _send = find.byKey(const ValueKey<String>('send'));

bool _canPress(WidgetTester tester, Finder button) =>
    tester.widget<IconButton>(button).onPressed != null;

void main() {
  testWidgets('the attach button sits before the message box and the '
      'picked picture shows above it', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.nextPicture = _picked('picked-1.pdu');

    // Before the box, on its row, big enough to hit.
    final Rect attach = tester.getRect(_attach);
    final Rect box = tester.getRect(_box);
    expect(attach.right, lessThanOrEqualTo(box.left));
    expect(attach.left, greaterThanOrEqualTo(0));
    expect(attach.width, greaterThanOrEqualTo(40));
    expect(attach.height, greaterThanOrEqualTo(40));
    expect(attach.center.dy, greaterThan(box.top));
    expect(attach.center.dy, lessThan(box.bottom));
    expect(_attached, findsNothing);
    // Nothing to send yet.
    expect(_canPress(tester, _send), isFalse);

    await pickPictureKind(tester);
    await tester.pumpAndSettle();
    expect(platform.pickRequests, 1);

    // The picture shows above the box, on screen, with its remove button
    // on its far top corner.
    final Rect picture = tester.getRect(_attached);
    final Rect boxNow = tester.getRect(_box);
    expect(picture.width, 96);
    expect(picture.height, 96);
    expect(picture.bottom, lessThanOrEqualTo(boxNow.top));
    expect(picture.left, greaterThanOrEqualTo(0));
    expect(picture.top, greaterThan(0));
    final Rect remove = tester.getRect(_remove);
    expect(remove.center.dx, greaterThan(picture.center.dx));
    expect(remove.center.dy, lessThan(picture.center.dy));
    expect(remove.right, lessThanOrEqualTo(800));
    // A picture alone can be sent.
    expect(_canPress(tester, _send), isTrue);
  });

  testWidgets('a picture goes out with its words, from this conversation', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.nextPicture = _picked('picked-1.pdu');
    await pickPictureKind(tester);
    await tester.pumpAndSettle();
    await tester.enterText(_box, 'Look at this');
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();

    expect(platform.sentPictures, <(String, String, String)>[
      (_ada, 'Look at this', 'picked-1.pdu'),
    ]);
    // Not also as a plain text.
    expect(platform.sent, isEmpty);
    // The box is empty again and the picture is in the conversation.
    expect(_attached, findsNothing);
    expect(tester.widget<TextField>(_box).controller!.text, isEmpty);
    expect(find.text('Look at this'), findsOneWidget);
    expect(find.text('Sending…'), findsOneWidget);
    // Handed to the phone, so its copy isn't thrown away here.
    expect(platform.discarded, isEmpty);
  });

  testWidgets('a picture alone can be sent, without words', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.nextPicture = _picked('picked-1.pdu');
    await pickPictureKind(tester);
    await tester.pumpAndSettle();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(platform.sentPictures, <(String, String, String)>[
      (_ada, '', 'picked-1.pdu'),
    ]);
    expect(_attached, findsNothing);
  });

  testWidgets('backing out of the picker attaches nothing', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    await pickPictureKind(tester);
    await tester.pumpAndSettle();
    expect(platform.pickRequests, 1);
    expect(_attached, findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(_canPress(tester, _attach), isTrue);
  });

  testWidgets('a file that is not a picture is refused with a reason', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.pictureUnreadable = true;
    await pickPictureKind(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_attached, findsNothing);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text("This file can't be read as a picture."),
      ),
      findsOneWidget,
    );
  });

  testWidgets('when ZT Messages is not the default app, the picker stays '
      'closed and the reason is given', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _open(tester, isDefault: false);
    platform.nextPicture = _picked('picked-1.pdu');
    await pickPictureKind(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(platform.pickRequests, 0);
    expect(_attached, findsNothing);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('default Messages app'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the picture can be taken off again', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.nextPicture = _picked('picked-1.pdu');
    await pickPictureKind(tester);
    await tester.pumpAndSettle();
    await tester.tap(_remove);
    await tester.pumpAndSettle();
    expect(_attached, findsNothing);
    expect(platform.discarded, <String>['picked-1.pdu']);
    expect(_canPress(tester, _send), isFalse);
  });

  testWidgets('picking another picture replaces the first', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.nextPicture = _picked('picked-1.pdu');
    await pickPictureKind(tester);
    await tester.pumpAndSettle();
    platform.nextPicture = _picked('picked-2.pdu');
    await pickPictureKind(tester);
    await tester.pumpAndSettle();
    expect(_attached, findsOneWidget);
    expect(platform.discarded, <String>['picked-1.pdu']);
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(platform.sentPictures.single.$3, 'picked-2.pdu');
  });

  testWidgets('when sending fails, the picture and the words stay', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.nextPicture = _picked('picked-1.pdu');
    platform.sendWorks = false;
    await pickPictureKind(tester);
    await tester.pumpAndSettle();
    await tester.enterText(_box, 'Look at this');
    await tester.pump();
    await tester.tap(_send);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_attached, findsOneWidget);
    expect(tester.widget<TextField>(_box).controller!.text, 'Look at this');
    expect(platform.discarded, isEmpty);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining("Couldn't send the picture"),
      ),
      findsOneWidget,
    );
  });

  testWidgets('leaving the conversation drops a picture that was not sent', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.nextPicture = _picked('picked-1.pdu');
    await pickPictureKind(tester);
    await tester.pumpAndSettle();
    await tester.pumpWidget(inApp(const SizedBox.shrink(), platform: platform));
    await tester.pumpAndSettle();
    expect(platform.discarded, <String>['picked-1.pdu']);
  });

  testWidgets('Hebrew: the attach button is on the right of the box', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(
      tester,
      locale: const Locale('he'),
    );
    platform.nextPicture = _picked('picked-1.pdu');
    final Rect attach = tester.getRect(_attach);
    final Rect box = tester.getRect(_box);
    expect(attach.left, greaterThanOrEqualTo(box.right));
    expect(attach.right, lessThanOrEqualTo(800));
    expect(find.byTooltip('צירוף תמונה, סרטון או קובץ'), findsOneWidget);
    await pickPictureKind(tester);
    await tester.pumpAndSettle();
    expect(find.byTooltip('הסרת התמונה'), findsOneWidget);
    // The picture starts from the right side too.
    expect(tester.getRect(_attached).center.dx, greaterThan(400));
  });

  testWidgets('a video is picked from the sheet and goes out with the words', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.nextFile = PickedPicture(
      token: 'pickedfile-1.pdu',
      preview: Uint8List(0),
      bytes: 250 * 1024,
      name: 'beach.mp4',
      type: 'video/mp4',
    );
    await tester.tap(_attach);
    await tester.pumpAndSettle();
    expect(find.text('Picture'), findsOneWidget);
    expect(find.text('File'), findsOneWidget);
    await tester.tap(find.text('Video'));
    await tester.pumpAndSettle();
    expect(platform.fileRequests, <bool>[true]);
    expect(find.byKey(const ValueKey<String>('attached-file')), findsOneWidget);
    expect(find.text('beach.mp4'), findsOneWidget);
    expect(find.text('250 KB'), findsOneWidget);
    // The file sits above the box, inside the screen.
    final Rect file = tester.getRect(
      find.byKey(const ValueKey<String>('attached-file')),
    );
    expect(file.bottom, lessThanOrEqualTo(tester.getRect(_box).top));
    expect(file.left, greaterThanOrEqualTo(0));
    expect(file.right, lessThanOrEqualTo(800));

    await tester.enterText(_box, 'Look at this');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();
    expect(platform.sentPictures.single.$2, 'Look at this');
    expect(platform.sentPictures.single.$3, 'pickedfile-1.pdu');
    expect(find.byKey(const ValueKey<String>('attached-file')), findsNothing);
  });

  testWidgets('a file too big for a picture message says how much fits', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.nextFile = const FileTooBig(limit: 300 * 1024);
    await tester.tap(_attach);
    await tester.pumpAndSettle();
    await tester.tap(find.text('File'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(platform.fileRequests, <bool>[false]);
    expect(
      find.text(
        'This file is too big for a picture message. At most 300 KB fits.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('attached-file')), findsNothing);
  });

  testWidgets('a video too long says how many seconds fit', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester);
    platform.nextFile = const FileTooBig(limit: 300 * 1024, seconds: 26);
    await tester.tap(_attach);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Video'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(
      find.text(
        'This video is too long for a picture message. About 26 seconds fit.',
      ),
      findsOneWidget,
    );
  });
}
