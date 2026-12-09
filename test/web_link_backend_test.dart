import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/web_link/web_link_backend.dart';
import 'package:zerotrust_messages/web_link/web_link_protocol.dart';

import 'support/fake_sms_platform.dart';

const String _ada = '+15550101';
const String _shop = 'SHOP';

SmsMessage _text(int id, String body, {bool mine = false}) => SmsMessage(
  id: id,
  threadId: 1,
  address: _ada,
  body: body,
  date: DateTime(2026, 12, 1, 10, id),
  box: mine ? SmsBox.sent : SmsBox.received,
);

void main() {
  late FakeSmsPlatform phone;
  late WebLinkBackend backend;

  setUp(() {
    phone = FakeSmsPlatform(
      conversations: <Conversation>[
        Conversation(
          threadId: 1,
          addresses: const <String>[_ada],
          snippet: 'See you',
          date: DateTime(2026, 12, 1),
          unread: 2,
        ),
        Conversation(
          threadId: 2,
          addresses: const <String>[_shop],
          snippet: 'You won',
          date: DateTime(2026, 12, 2),
          spam: true,
        ),
      ],
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[_text(2, 'See you', mine: true), _text(1, 'Hello')],
      },
    );
    final ProviderContainer app = ProviderContainer(
      overrides: [smsPlatformProvider.overrideWithValue(phone)],
    );
    addTearDown(app.dispose);
    backend = app.read(webLinkBackendProvider);
  });

  test('the switch and the browser count go to the phone', () async {
    expect(await backend.isOn(), isFalse);
    await backend.setOn(true);
    expect(phone.webLinkOn, isTrue);
    await backend.browsersChanged(1);
    expect(phone.webLinkCounts, <int>[1]);
  });

  test('hello says what this phone can do', () async {
    final Map<String, Object?> hello = await backend.answer(
      WebLinkOps.hello,
      const <String, Object?>{},
    );
    expect(hello['read'], isTrue);
    expect(hello['send'], isTrue);
    expect(hello['chat'], isFalse);
  });

  test('the list leaves out what a spam rule caught', () async {
    final Map<String, Object?> list = await backend.answer(
      WebLinkOps.smsList,
      const <String, Object?>{},
    );
    final List<Object?> items = list['items']! as List<Object?>;
    expect(items, hasLength(1));
    final Map<String, Object?> first = items.single! as Map<String, Object?>;
    expect(first['id'], 1);
    expect(first['to'], <String>[_ada]);
    expect(first['unread'], 2);
  });

  test('a conversation comes oldest first', () async {
    final Map<String, Object?> thread = await backend.answer(
      WebLinkOps.smsThread,
      const <String, Object?>{'id': 1},
    );
    final List<Object?> items = thread['items']! as List<Object?>;
    expect(
      <Object?>[for (final Object? m in items) (m! as Map)['text']],
      <String>['Hello', 'See you'],
    );
    expect((items.last! as Map)['mine'], isTrue);
    expect(thread['more'], isFalse);
  });

  test('a spam, blocked or unknown conversation is not handed over', () async {
    for (final int id in <int>[2, 99]) {
      await expectLater(
        backend.answer(WebLinkOps.smsThread, <String, Object?>{'id': id}),
        throwsA(isA<WebLinkRefused>()),
      );
    }
    // One the browser had open is blocked on the phone meanwhile.
    await backend.answer(WebLinkOps.smsThread, const <String, Object?>{
      'id': 1,
    });
    phone.threads = <Conversation>[
      Conversation(
        threadId: 1,
        addresses: const <String>[_ada],
        snippet: 'See you',
        date: DateTime(2026, 12, 1),
        blocked: true,
      ),
    ];
    await expectLater(
      backend.answer(WebLinkOps.smsThread, const <String, Object?>{'id': 1}),
      throwsA(isA<WebLinkRefused>()),
    );
    // A picture is given only from a conversation that was handed over.
    await expectLater(
      backend.answer(WebLinkOps.smsPicture, const <String, Object?>{'part': 7}),
      throwsA(isA<WebLinkRefused>()),
    );
  });

  test('a text from the browser goes out from the phone', () async {
    await backend.answer(WebLinkOps.smsSend, const <String, Object?>{
      'to': <String>[_ada],
      'text': 'On my way',
    });
    expect(phone.sent, <(String, String)>[(_ada, 'On my way')]);
  });

  test('sending is refused when this is not the SMS app', () async {
    phone.isDefault = false;
    await expectLater(
      backend.answer(WebLinkOps.smsSend, const <String, Object?>{
        'to': <String>[_ada],
        'text': 'Hi',
      }),
      throwsA(
        isA<WebLinkRefused>().having(
          (WebLinkRefused e) => e.why,
          'why',
          WebLinkErrors.notDefault,
        ),
      ),
    );
    expect(phone.sent, isEmpty);
  });

  test('bad requests and unknown ones are refused', () async {
    await expectLater(
      backend.answer(WebLinkOps.smsSend, const <String, Object?>{
        'to': <String>[],
        'text': 'Hi',
      }),
      throwsA(isA<WebLinkRefused>()),
    );
    await expectLater(
      backend.answer('sms.erase', const <String, Object?>{}),
      throwsA(isA<WebLinkRefused>()),
    );
  });

  test('private chats are refused while private chat is off', () async {
    await expectLater(
      backend.answer(WebLinkOps.chatList, const <String, Object?>{}),
      throwsA(
        isA<WebLinkRefused>().having(
          (WebLinkRefused e) => e.why,
          'why',
          WebLinkErrors.noChat,
        ),
      ),
    );
  });
}
