import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/web_link/web_link_backend.dart';
import 'package:zerotrust_messages/web_link/web_link_channel.dart';
import 'package:zerotrust_messages/web_link/web_link_client.dart';
import 'package:zerotrust_messages/web_link/web_link_host.dart';
import 'package:zerotrust_messages/web_link/web_link_protocol.dart';

import 'support/fake_sms_platform.dart';
import 'support/fake_web_link.dart';

Uint8List _appKey([int fill = 7]) =>
    Uint8List.fromList(List<int>.filled(32, fill));

class _Phone {
  _Phone(this.hub, {Uint8List? appKey, bool on = true})
    : backend = FakeWebLinkBackend(on: on) {
    container = ProviderContainer(
      overrides: [
        webLinkBackendProvider.overrideWithValue(backend),
        webLinkChannelProvider.overrideWithValue(hub.channel),
        webLinkAppKeyProvider.overrideWith((Ref ref) => key),
        webLinkTouchProvider.overrideWithValue(() => touches++),
        webLinkClockProvider.overrideWithValue(() => now),
        smsPlatformProvider.overrideWithValue(FakeSmsPlatform()),
        chatServiceProvider.overrideWith(_QuietChat.new),
      ],
    );
    key = appKey ?? _appKey();
  }

  final MemoryWebLinkHub hub;
  final FakeWebLinkBackend backend;
  late final ProviderContainer container;
  Uint8List? key;
  int touches = 0;
  DateTime now = DateTime(2026, 12, 9, 12);

  WebLinkHostState get state => container.read(webLinkHostProvider);

  Future<void> start() async {
    container.listen(webLinkHostProvider, (_, _) {});
    await pumpEventQueue();
  }

  void dispose() => container.dispose();
}

class _QuietChat extends ChatService {
  @override
  ChatServiceState build() => const ChatServiceState();
}

Future<WebLinkClient> _browser(
  MemoryWebLinkHub hub, {
  Uint8List? appKey,
  DateTime Function()? now,
}) async {
  final WebLinkKeys keys = await WebLinkKeys.derive(appKey ?? _appKey());
  final WebLinkClient client = WebLinkClient(
    channel: hub.channel(keys.topic),
    keys: keys,
    now: now ?? () => DateTime(2026, 12, 9, 12),
  );
  await client.open();
  return client;
}

void main() {
  test('the key and the meeting place come from the app key alone', () async {
    final WebLinkKeys a = await WebLinkKeys.derive(_appKey());
    final WebLinkKeys again = await WebLinkKeys.derive(_appKey());
    final WebLinkKeys other = await WebLinkKeys.derive(_appKey(8));
    expect(a.topic, again.topic);
    expect(a.key, again.key);
    expect(a.topic, isNot(other.topic));
    expect(a.key, isNot(other.key));
    expect(a.topic, matches(RegExp(r'^zt-web-[0-9a-f]{32}$')));
    // The app key itself is neither.
    expect(a.key, isNot(_appKey()));
  });

  test('a frame opens only with its own key, and not when changed', () async {
    final WebLinkKeys keys = await WebLinkKeys.derive(_appKey());
    final WebLinkKeys other = await WebLinkKeys.derive(_appKey(8));
    final Map<String, Object?> frame = <String, Object?>{
      'v': 1,
      'f': 'w',
      's': 'tab',
      'i': 'one',
      't': 5,
      'o': 'hello',
    };
    final String sealed = await WebLinkProtocol.seal(frame, keys.key);
    expect(sealed.contains('hello'), isFalse);
    expect(await WebLinkProtocol.open(sealed, keys.key), frame);
    expect(await WebLinkProtocol.open(sealed, other.key), isNull);
    final String changed =
        sealed.substring(0, 20) +
        (sealed[20] == 'A' ? 'B' : 'A') +
        sealed.substring(21);
    expect(await WebLinkProtocol.open(changed, keys.key), isNull);
    expect(await WebLinkProtocol.open('not a frame', keys.key), isNull);
  });

  test('a long answer is cut in pieces, never inside a character', () {
    final String text = '${'a' * 9}😀${'b' * 10}';
    final List<String> pieces = WebLinkProtocol.pieces(text, length: 10);
    expect(pieces.join(), text);
    expect(pieces.first, 'a' * 9);
    expect(pieces[1].startsWith('😀'), isTrue);
    expect(WebLinkProtocol.pieces('short'), <String>['short']);
  });

  test('the browser asks and the phone answers', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final _Phone phone = _Phone(hub);
    addTearDown(phone.dispose);
    await phone.start();
    expect(phone.state.running, isTrue);
    final WebLinkClient browser = await _browser(hub);

    final Map<String, Object?> hello = await browser.ask(WebLinkOps.hello);
    expect(hello['name'], 'Test phone');
    expect(phone.backend.asked.single.$1, WebLinkOps.hello);
    expect(phone.state.browsers, 1);
    expect(phone.backend.browserCounts.last, 1);
    // Asking through the browser counts as using the app.
    expect(phone.touches, 1);
    // Nothing readable passed the server.
    expect(hub.sent.every((String f) => !f.contains('Test phone')), isTrue);

    await browser.close();
    await pumpEventQueue();
    expect(phone.state.browsers, 0);
    expect(phone.backend.browserCounts.last, 0);
  });

  test('a big answer arrives in parts and is put together', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final _Phone phone = _Phone(hub);
    addTearDown(phone.dispose);
    await phone.start();
    final WebLinkClient browser = await _browser(hub);
    await browser.ask(WebLinkOps.hello);
    final String big = 'x' * 130000;
    phone.backend.answers[WebLinkOps.smsPicture] = <String, Object?>{
      'data': big,
    };
    final int before = hub.sent.length;
    final Map<String, Object?> got = await browser.ask(
      WebLinkOps.smsPicture,
      <String, Object?>{'part': 4},
    );
    expect(got['data'], big);
    // One request, three parts back.
    expect(hub.sent.length - before, 4);
    expect(phone.backend.asked.last.$2, <String, Object?>{'part': 4});
  });

  test('the phone says no, and the browser hears why', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final _Phone phone = _Phone(hub);
    addTearDown(phone.dispose);
    await phone.start();
    final WebLinkClient browser = await _browser(hub);
    phone.backend.refuse[WebLinkOps.smsSend] = WebLinkErrors.notDefault;
    await expectLater(
      browser.ask(WebLinkOps.smsSend, <String, Object?>{
        'to': <String>['+972501234567'],
        'text': 'hi',
      }),
      throwsA(
        isA<WebLinkRefused>().having(
          (WebLinkRefused e) => e.why,
          'why',
          WebLinkErrors.notDefault,
        ),
      ),
    );
    await expectLater(
      browser.ask('no.such.thing'),
      throwsA(isA<WebLinkRefused>()),
    );
  });

  test('a recorded request played again is not done twice', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final _Phone phone = _Phone(hub);
    addTearDown(phone.dispose);
    await phone.start();
    final WebLinkClient browser = await _browser(hub);
    await browser.ask(WebLinkOps.hello);
    final int first = hub.sent.length;
    await browser.ask(WebLinkOps.smsSend, <String, Object?>{
      'to': <String>['+972501234567'],
      'text': 'once',
    });
    final String recorded = hub.sent[first];
    int sends() => phone.backend.asked
        .where(((String, Map<String, Object?>) a) => a.$1 == WebLinkOps.smsSend)
        .length;
    expect(sends(), 1);

    // Someone who saw the frame go by sends it again.
    final WebLinkChannel eavesdropper = hub.channel(browser.keys.topic);
    await eavesdropper.open();
    await eavesdropper.send(recorded);
    await pumpEventQueue();
    expect(sends(), 1);

    // The app locks and unlocks: the link comes back under the same
    // key, and still remembers what it took.
    final Uint8List key = phone.key!;
    phone.key = null;
    phone.container.invalidate(webLinkAppKeyProvider);
    await pumpEventQueue();
    phone.key = key;
    phone.container.invalidate(webLinkAppKeyProvider);
    await pumpEventQueue();
    expect(phone.state.running, isTrue);
    await eavesdropper.send(recorded);
    await pumpEventQueue();
    expect(sends(), 1);

    // And again much later, when the phone no longer remembers it.
    phone.now = phone.now.add(const Duration(minutes: 10));
    await eavesdropper.send(recorded);
    await pumpEventQueue();
    expect(sends(), 1);
  });

  test('with two phones on the account, only one sends', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final _Phone one = _Phone(hub);
    final _Phone two = _Phone(hub);
    addTearDown(one.dispose);
    addTearDown(two.dispose);
    await one.start();
    await two.start();
    final WebLinkClient browser = await _browser(hub);
    // No hello first: the browser meets a phone by itself.
    await browser.ask(WebLinkOps.smsSend, <String, Object?>{
      'to': <String>['+972501234567'],
      'text': 'once',
    });
    await pumpEventQueue();
    int sends(_Phone p) => p.backend.asked
        .where(((String, Map<String, Object?>) a) => a.$1 == WebLinkOps.smsSend)
        .length;
    expect(sends(one) + sends(two), 1);
    expect(browser.host, isNotNull);

    // Asked with no phone named, neither does it.
    final WebLinkClient bare = await _browser(hub);
    bare.host = 'nobody';
    await expectLater(
      bare.ask(WebLinkOps.smsSend, <String, Object?>{
        'to': <String>['+972501234567'],
        'text': 'twice',
      }, const Duration(milliseconds: 50)),
      throwsA(isA<WebLinkNoAnswer>()),
    );
    expect(sends(one) + sends(two), 1);
  });

  test("another account's browser gets no answer", () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final _Phone phone = _Phone(hub);
    addTearDown(phone.dispose);
    await phone.start();
    // Same meeting place (as if it had been found out), another key.
    final WebLinkKeys mine = await WebLinkKeys.derive(_appKey());
    final WebLinkKeys theirs = await WebLinkKeys.derive(_appKey(9));
    final WebLinkClient stranger = WebLinkClient(
      channel: hub.channel(mine.topic),
      keys: WebLinkKeys(key: theirs.key, topic: mine.topic),
      now: () => DateTime(2026, 12, 9, 12),
    );
    await stranger.open();
    await expectLater(
      stranger.ask(WebLinkOps.smsList, null, const Duration(milliseconds: 50)),
      throwsA(isA<WebLinkNoAnswer>()),
    );
    expect(phone.backend.asked, isEmpty);
    expect(phone.state.browsers, 0);
  });

  test('switched off, or locked, the phone does not listen', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final _Phone phone = _Phone(hub, on: false);
    addTearDown(phone.dispose);
    await phone.start();
    expect(phone.state.on, isFalse);
    expect(phone.state.running, isFalse);
    final WebLinkClient browser = await _browser(hub);
    await expectLater(
      browser.ask(WebLinkOps.hello, null, const Duration(milliseconds: 50)),
      throwsA(isA<WebLinkNoAnswer>()),
    );

    await phone.container.read(webLinkHostProvider.notifier).setOn(true);
    expect(phone.state.running, isTrue);
    expect((await browser.ask(WebLinkOps.hello))['name'], 'Test phone');
    expect(phone.state.browsers, 1);

    // The vault locks: the key is gone, and so is the listening.
    phone.key = null;
    phone.container.invalidate(webLinkAppKeyProvider);
    await pumpEventQueue();
    expect(phone.state.running, isFalse);
    expect(phone.state.browsers, 0);
    expect(phone.backend.browserCounts.last, 0);
    await expectLater(
      browser.ask(WebLinkOps.hello, null, const Duration(milliseconds: 50)),
      throwsA(isA<WebLinkNoAnswer>()),
    );
  });

  test('the phone tells browsers when something changed', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final _Phone phone = _Phone(hub);
    addTearDown(phone.dispose);
    await phone.start();
    final WebLinkClient browser = await _browser(hub);
    final List<String> news = <String>[];
    browser.changes.listen(news.add);

    // Nobody is there yet: nothing is said.
    phone.container.read(webLinkHostProvider.notifier).changed('sms');
    await pumpEventQueue();
    expect(news, isEmpty);

    await browser.ask(WebLinkOps.hello);
    phone.container.read(webLinkHostProvider.notifier).changed('sms');
    await pumpEventQueue();
    expect(news, <String>['sms']);
  });

  test('no connection at the start: it says so and tries again', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub()..down = true;
    final _Phone phone = _Phone(hub);
    addTearDown(phone.dispose);
    await phone.start();
    expect(phone.state.running, isFalse);
    expect(phone.state.failed, isTrue);
  });
}
