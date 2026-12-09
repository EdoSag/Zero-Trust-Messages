import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/widgets/mms_parts.dart';

import 'support/fake_sms_platform.dart';

const List<Contact> _contacts = <Contact>[
  Contact(id: 'ada', name: 'Ada Lovelace', phones: <String>['07700 900123']),
];

const MmsAttachment _photo = MmsAttachment(
  partId: 71,
  contentType: 'image/jpeg',
  name: 'IMG_0001.jpg',
);
const MmsAttachment _clip = MmsAttachment(
  partId: 72,
  contentType: 'video/mp4',
  name: 'clip.mp4',
);
const MmsAttachment _card = MmsAttachment(
  partId: 73,
  contentType: 'text/x-vcard',
);

Future<FakeSmsPlatform> _open(
  WidgetTester tester,
  List<SmsMessage> messages, {
  List<String> addresses = const <String>['+447700900123'],
  Locale locale = const Locale('en'),
  bool settle = true,
}) async {
  final FakeSmsPlatform platform = FakeSmsPlatform(
    messages: <int, List<SmsMessage>>{1: messages},
  );
  await tester.pumpWidget(
    inApp(
      ThreadPage(threadId: 1, addresses: addresses),
      platform: platform,
      contacts: _contacts,
      locale: locale,
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // A spinner on screen never settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
  return platform;
}

void main() {
  test('a picture message from Android keeps its parts', () {
    final SmsMessage m = SmsMessage.fromMap(<Object?, Object?>{
      'id': -12,
      'threadId': 4,
      'address': '+972501234567',
      'body': 'Look at this',
      'date': 1795000000000,
      'type': 1,
      'read': false,
      'sim': -1,
      'status': -1,
      'mms': true,
      'subject': ' Holiday ',
      'notDownloaded': false,
      'attachments': <Object?>[
        <Object?, Object?>{'id': 5, 'type': 'IMAGE/JPEG', 'name': 'a.jpg'},
        <Object?, Object?>{'id': 6, 'type': 'audio/amr', 'name': null},
      ],
    });
    expect(m.mms, isTrue);
    expect(m.id, -12);
    expect(m.subject, 'Holiday');
    expect(m.mine, isFalse);
    expect(m.read, isFalse);
    expect(m.attachments, hasLength(2));
    expect(m.attachments[0].isPicture, isTrue);
    expect(m.attachments[0].partId, 5);
    expect(m.attachments[1].isSound, isTrue);
    expect(m.attachments[1].name, '');
    // A plain text has none of it.
    final SmsMessage plain = SmsMessage.fromMap(<Object?, Object?>{
      'id': 3,
      'body': 'Hi',
      'date': 1795000000000,
      'type': 2,
    });
    expect(plain.mms, isFalse);
    expect(plain.attachments, isEmpty);
  });

  test('pictures made ready are kept, the newest few', () async {
    final FakeSmsPlatform platform = FakeSmsPlatform();
    final PictureCache cache = PictureCache(platform, capacity: 2);
    expect(await cache.get(1), isNotNull);
    await cache.get(1);
    expect(platform.pictureReads, <(int, int)>[(1, 1024)]);
    // A bigger one of the same picture is another read.
    await cache.get(1, maxSide: 2048);
    await cache.get(2);
    // Picture 1 at the small size was the one used longest ago: gone.
    await cache.get(1);
    expect(platform.pictureReads, <(int, int)>[
      (1, 1024),
      (1, 2048),
      (2, 1024),
      (1, 1024),
    ]);
  });

  testWidgets('a picture message shows its picture above its words', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester, <SmsMessage>[
      pictureMessage(
        2,
        body: 'From the beach',
        attachments: <MmsAttachment>[_photo],
      ),
      text(1, 'Sending you a photo'),
    ]);
    // Not a group: nobody asked who each message is from.
    expect(platform.groupReads, everyElement(isFalse));
    expect(platform.pictureReads, <(int, int)>[(71, 1024)]);

    final Rect picture = tester.getRect(
      find.byKey(const ValueKey<String>('picture-71')),
    );
    final Rect words = tester.getRect(find.text('From the beach'));
    final Rect bubble = tester.getRect(
      find.byKey(const ValueKey<String>('bubble--2')),
    );
    expect(picture.width, MmsPicture.width);
    expect(picture.height, MmsPicture.height);
    expect(picture.left, greaterThanOrEqualTo(0));
    expect(picture.right, lessThanOrEqualTo(800));
    expect(words.top, greaterThanOrEqualTo(picture.bottom));
    // Both sit inside the same bubble, which is below the older text.
    expect(bubble.top, lessThanOrEqualTo(picture.top));
    expect(bubble.bottom, greaterThanOrEqualTo(words.bottom));
    expect(
      bubble.top,
      greaterThan(tester.getRect(find.text('Sending you a photo')).bottom),
    );
    // The old notice that picture messages aren't shown is gone.
    expect(find.textContaining("aren't shown"), findsNothing);

    // A tap opens it on the whole screen, read at a larger size.
    await tester.tap(find.byKey(const ValueKey<String>('picture-71')));
    await tester.pumpAndSettle();
    expect(find.byType(PicturePage), findsOneWidget);
    expect(platform.pictureReads.last, (71, 2048));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(PicturePage), findsNothing);
  });

  testWidgets('a picture that cannot be read leaves its box, not a crash', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[
          pictureMessage(2, attachments: <MmsAttachment>[_photo]),
        ],
      },
    )..brokenPictures = <int>{71};
    await tester.pumpWidget(
      inApp(
        const ThreadPage(threadId: 1, addresses: <String>['+447700900123']),
        platform: platform,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    final Rect box = tester.getRect(find.byType(MmsPicture));
    expect(box.width, MmsPicture.width);
    expect(box.height, MmsPicture.height);
    expect(find.byKey(const ValueKey<String>('picture-71')), findsNothing);
  });

  testWidgets('other files show what they are and open in another app', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester, <SmsMessage>[
      pictureMessage(
        2,
        subject: 'Party',
        body: 'See the clip',
        attachments: <MmsAttachment>[_clip, _card],
      ),
    ]);
    expect(find.text('Video · clip.mp4'), findsOneWidget);
    expect(find.text('Contact card'), findsOneWidget);
    // Subject and words share the bubble, under the files.
    final Rect words = tester.getRect(
      find.textContaining('See the clip', findRichText: true),
    );
    expect(find.textContaining('Party', findRichText: true), findsOneWidget);
    final Rect video = tester.getRect(
      find.byKey(const ValueKey<String>('file-72')),
    );
    final Rect card = tester.getRect(
      find.byKey(const ValueKey<String>('file-73')),
    );
    expect(card.top, greaterThanOrEqualTo(video.bottom));
    expect(words.top, greaterThanOrEqualTo(card.bottom));
    expect(video.height, greaterThanOrEqualTo(40));
    expect(video.right, lessThanOrEqualTo(800));

    await tester.tap(find.byKey(const ValueKey<String>('file-72')));
    await tester.pumpAndSettle();
    expect(platform.opened.single.partId, 72);
    expect(find.textContaining('No app on this phone'), findsNothing);

    platform.canOpenFiles = false;
    await tester.tap(find.byKey(const ValueKey<String>('file-73')));
    await tester.pumpAndSettle();
    expect(find.text('No app on this phone can open this file.'), findsOne);
  });

  testWidgets('in a group, each received message says who wrote it', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(
      tester,
      <SmsMessage>[
        pictureMessage(3, body: 'Me too', box: SmsBox.sent),
        pictureMessage(2, body: 'I am in', address: '0501234567'),
        pictureMessage(1, body: 'Dinner on Friday?', address: '+447700900123'),
      ],
      addresses: const <String>['+447700900123', '0501234567'],
    );
    expect(platform.groupReads, everyElement(isTrue));
    // A name from ZT Contacts, else the number.
    final Rect ada = tester.getRect(
      find.byKey(const ValueKey<String>('sender--1')),
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('sender--1'))).data,
      'Ada Lovelace',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('sender--2'))).data,
      contains('0501234567'),
    );
    // Above its own bubble.
    expect(
      ada.bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey<String>('bubble--1'))).top,
      ),
    );
    // Nothing above what was written here.
    expect(find.byKey(const ValueKey<String>('sender--3')), findsNothing);
    // A group can be written to (see group_conversations_test).
    expect(find.byKey(const ValueKey<String>('message-box')), findsOneWidget);
  });

  testWidgets('a failed picture message can be sent again with a tap', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester, <SmsMessage>[
      pictureMessage(
        3,
        body: 'Photo for you',
        box: SmsBox.failed,
        attachments: <MmsAttachment>[_photo],
      ),
    ]);
    expect(find.text('Not sent. Tap to try again.'), findsOneWidget);
    await tester.tap(find.text('Photo for you'));
    await tester.pumpAndSettle();
    // A picture message's id is negative.
    expect(platform.resent, <int>[-3]);
    expect(find.textContaining("Couldn't send the picture"), findsNothing);
  });

  testWidgets('a picture message that fails again says so', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester, <SmsMessage>[
      pictureMessage(
        3,
        body: 'Photo for you',
        box: SmsBox.failed,
        attachments: <MmsAttachment>[_photo],
      ),
    ]);
    platform.resendWorks = false;
    await tester.tap(find.text('Photo for you'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(platform.resent, <int>[-3]);
    expect(find.textContaining("Couldn't send the picture"), findsOneWidget);
  });

  testWidgets('a picture message can be starred and deleted by its own id', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester, <SmsMessage>[
      pictureMessage(2, body: 'From the beach'),
      text(2, 'A text with the same number'),
    ]);
    // A text and a picture message can have the same number in Android;
    // here they stay two messages.
    expect(find.text('From the beach'), findsOneWidget);
    expect(find.text('A text with the same number'), findsOneWidget);

    await tester.longPress(find.text('From the beach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Star'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('star--2')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('star-2')), findsNothing);

    await tester.longPress(find.text('From the beach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(platform.deletedMessages, <int>[-2]);
  });

  testWidgets('search finds the words of a picture message', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      conversations: <Conversation>[
        Conversation(
          threadId: 1,
          addresses: const <String>['+447700900123'],
          snippet: '',
          date: DateTime(2026, 11, 29, 9, 5),
          count: 2,
        ),
      ],
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[
          pictureMessage(
            2,
            body: 'From the beach',
            attachments: <MmsAttachment>[_photo],
          ),
          pictureMessage(1, attachments: <MmsAttachment>[_photo]),
        ],
      },
    );
    await tester.pumpWidget(
      inApp(const HomePage(), platform: platform, contacts: _contacts),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(SearchBar), 'beach');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey<String>('found--2')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('found--1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('found--2')));
    await tester.pumpAndSettle();
    expect(find.byType(ThreadPage), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bubble--2')), findsOneWidget);
  });

  testWidgets('Hebrew: files and notes have their words', (
    WidgetTester tester,
  ) async {
    await _open(tester, <SmsMessage>[
      pictureMessage(3, attachments: <MmsAttachment>[_clip]),
      pictureMessage(2, notDownloaded: true),
    ], locale: const Locale('he'));
    expect(find.text('סרטון · clip.mp4'), findsOneWidget);
    expect(find.text('הודעת תמונה ממתינה להורדה.'), findsOneWidget);
    expect(find.text('הורדה'), findsOneWidget);
  });

  test('a waiting picture message says how its download stands', () {
    Map<Object?, Object?> row(Map<Object?, Object?> more) => <Object?, Object?>{
      'id': -4,
      'date': 1795000000000,
      'type': 1,
      'mms': true,
      'notDownloaded': true,
      ...more,
    };
    final SmsMessage waiting = SmsMessage.fromMap(row(<Object?, Object?>{}));
    expect(waiting.notDownloaded, isTrue);
    expect(waiting.downloading, isFalse);
    expect(waiting.downloadFailed, isFalse);
    expect(
      SmsMessage.fromMap(
        row(<Object?, Object?>{'downloading': true}),
      ).downloading,
      isTrue,
    );
    expect(
      SmsMessage.fromMap(
        row(<Object?, Object?>{'downloadFailed': true}),
      ).downloadFailed,
      isTrue,
    );
  });

  testWidgets('a waiting picture message has a Download button that fetches '
      'it', (WidgetTester tester) async {
    final FakeSmsPlatform platform = await _open(tester, <SmsMessage>[
      pictureMessage(2, notDownloaded: true),
    ]);
    final Rect bubble = tester.getRect(
      find.byKey(const ValueKey<String>('bubble--2')),
    );
    final Rect note = tester.getRect(
      find.text('A picture message is waiting to be downloaded.'),
    );
    final Finder button = find.byKey(const ValueKey<String>('download--2'));
    final Rect download = tester.getRect(button);
    // The button sits under the note, inside the bubble, wide enough to
    // read and to hit.
    expect(download.top, greaterThanOrEqualTo(note.bottom));
    expect(download.bottom, lessThanOrEqualTo(bubble.bottom));
    expect(download.left, greaterThanOrEqualTo(bubble.left));
    expect(download.right, lessThanOrEqualTo(bubble.right));
    expect(download.width, greaterThan(90));
    expect(download.height, greaterThanOrEqualTo(40));
    expect(
      find.descendant(of: button, matching: find.text('Download')),
      findsOneWidget,
    );

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(platform.downloads, <int>[-2]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('while a picture message downloads, a spinner replaces the '
      'button', (WidgetTester tester) async {
    await _open(tester, <SmsMessage>[
      pictureMessage(2, notDownloaded: true, downloading: true),
    ], settle: false);
    expect(find.byKey(const ValueKey<String>('download--2')), findsNothing);
    final Rect bubble = tester.getRect(
      find.byKey(const ValueKey<String>('bubble--2')),
    );
    final Rect spinner = tester.getRect(find.byType(CircularProgressIndicator));
    final Rect words = tester.getRect(find.text('Downloading…'));
    expect(spinner.left, greaterThanOrEqualTo(bubble.left));
    expect(words.left, greaterThan(spinner.right));
    expect(words.right, lessThanOrEqualTo(bubble.right));
    expect(spinner.bottom, lessThanOrEqualTo(bubble.bottom));
  });

  testWidgets('a download that failed says so and can be tried again', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = await _open(tester, <SmsMessage>[
      pictureMessage(2, notDownloaded: true, downloadFailed: true),
    ]);
    expect(
      find.textContaining("Couldn't download this picture message"),
      findsOneWidget,
    );
    expect(
      find.text('A picture message is waiting to be downloaded.'),
      findsNothing,
    );
    // The phone can't even start: the user is told at once.
    platform.canDownload = false;
    await tester.tap(find.byKey(const ValueKey<String>('download--2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(platform.downloads, <int>[-2]);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining("Couldn't download"),
      ),
      findsOneWidget,
    );
  });
}
