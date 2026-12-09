import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/web/web_session.dart';
import 'package:zerotrust_messages/web_link/web_link_backend.dart';
import 'package:zerotrust_messages/web_link/web_link_channel.dart';
import 'package:zerotrust_messages/web_link/web_link_host.dart';
import 'package:zerotrust_messages/web_link/web_link_protocol.dart';

import 'support/fake_sms_platform.dart';
import 'support/fake_web_link.dart';

Uint8List _appKey([int fill = 7]) =>
    Uint8List.fromList(List<int>.filled(32, fill));

class _QuietChat extends ChatService {
  @override
  ChatServiceState build() => const ChatServiceState();
}

/// A phone with the web companion on, at [hub].
Future<(ProviderContainer, FakeWebLinkBackend)> _phone(
  MemoryWebLinkHub hub, {
  Uint8List? appKey,
}) async {
  final FakeWebLinkBackend backend = FakeWebLinkBackend();
  final ProviderContainer phone = ProviderContainer(
    overrides: [
      webLinkBackendProvider.overrideWithValue(backend),
      webLinkChannelProvider.overrideWithValue(hub.channel),
      webLinkAppKeyProvider.overrideWith((Ref ref) => appKey ?? _appKey()),
      webLinkTouchProvider.overrideWithValue(() {}),
      smsPlatformProvider.overrideWithValue(FakeSmsPlatform()),
      chatServiceProvider.overrideWith(_QuietChat.new),
    ],
  );
  addTearDown(phone.dispose);
  phone.listen(webLinkHostProvider, (_, _) {});
  await pumpEventQueue();
  return (phone, backend);
}

/// A browser signed in with [appKey], at [hub].
Future<ProviderContainer> _browser(
  MemoryWebLinkHub hub, {
  Uint8List? appKey,
  bool signedIn = true,
}) async {
  final ProviderContainer browser = ProviderContainer(
    overrides: [
      webLinkChannelProvider.overrideWithValue(hub.channel),
      webSessionKeyProvider.overrideWith(
        (Ref ref) => signedIn ? appKey ?? _appKey() : null,
      ),
      webSessionBeatProvider.overrideWithValue(const Duration(minutes: 5)),
    ],
  );
  addTearDown(browser.dispose);
  browser.listen(webSessionProvider, (_, _) {});
  await pumpEventQueue();
  return browser;
}

void main() {
  test('the browser finds the phone and learns what it can do', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    await _phone(hub);
    final ProviderContainer browser = await _browser(hub);
    final WebSessionState state = browser.read(webSessionProvider);
    expect(state.link, WebPhoneLink.there);
    expect(state.name, 'Test phone');
    expect(state.canRead, isTrue);
    expect(state.canSend, isTrue);
    expect(state.chat, isTrue);
  });

  test('what the pages ask reaches the phone, and its no comes back', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final (_, FakeWebLinkBackend backend) = await _phone(hub);
    backend.refuse[WebLinkOps.chatList] = WebLinkErrors.noChat;
    final ProviderContainer browser = await _browser(hub);
    final WebSession session = browser.read(webSessionProvider.notifier);

    expect(
      await session.ask(WebLinkOps.smsSend, <String, Object?>{
        'to': <String>['+15550101'],
        'text': 'Hi',
      }),
      <String, Object?>{'id': 1},
    );
    expect(backend.asked.last.$1, WebLinkOps.smsSend);
    await expectLater(
      session.ask(WebLinkOps.chatList),
      throwsA(isA<WebLinkRefused>()),
    );
    // It said no, so it is there.
    expect(browser.read(webSessionProvider).link, WebPhoneLink.there);
  });

  test('a phone that does not answer shows as away, then as back', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final ProviderContainer browser = await _browser(hub);
    final WebSession session = browser.read(webSessionProvider.notifier);
    await expectLater(
      session.ask(WebLinkOps.hello, null, const Duration(milliseconds: 50)),
      throwsA(isA<WebLinkNoAnswer>()),
    );
    expect(browser.read(webSessionProvider).link, WebPhoneLink.away);

    await _phone(hub);
    final int before = browser.read(webSessionProvider).sms;
    await session.hello();
    final WebSessionState state = browser.read(webSessionProvider);
    expect(state.link, WebPhoneLink.there);
    // The pages ask for everything again.
    expect(state.sms, greaterThan(before));
  });

  test('news from the phone makes the pages ask again', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final (ProviderContainer phone, _) = await _phone(hub);
    final ProviderContainer browser = await _browser(hub);
    final WebSessionState before = browser.read(webSessionProvider);
    phone.read(webLinkHostProvider.notifier).changed('chat');
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await pumpEventQueue();
    final WebSessionState after = browser.read(webSessionProvider);
    expect(after.chats, before.chats + 1);
    expect(after.sms, before.sms);
  });

  test('another account, or no sign-in, reaches nothing', () async {
    final MemoryWebLinkHub hub = MemoryWebLinkHub();
    final (_, FakeWebLinkBackend backend) = await _phone(hub);
    final ProviderContainer other = await _browser(hub, appKey: _appKey(8));
    await expectLater(
      other
          .read(webSessionProvider.notifier)
          .ask(WebLinkOps.smsList, null, const Duration(milliseconds: 50)),
      throwsA(isA<WebLinkNoAnswer>()),
    );
    final ProviderContainer nobody = await _browser(hub, signedIn: false);
    await expectLater(
      nobody.read(webSessionProvider.notifier).ask(WebLinkOps.smsList),
      throwsA(isA<WebLinkNoAnswer>()),
    );
    expect(backend.asked.where((a) => a.$1 == WebLinkOps.smsList), isEmpty);
  });
}
