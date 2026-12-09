import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';
import 'package:zerotrust_messages/web_link/web_link_backend.dart';
import 'package:zerotrust_messages/web_link/web_link_channel.dart';
import 'package:zerotrust_messages/web_link/web_link_host.dart';
import 'package:zerotrust_messages/web_link/web_link_settings_page.dart';

import 'support/fake_sms_platform.dart';
import 'support/fake_web_link.dart';

class _QuietChat extends ChatService {
  @override
  ChatServiceState build() => const ChatServiceState();
}

void main() {
  for (final Locale locale in const <Locale>[Locale('en'), Locale('he')]) {
    testWidgets('the switch turns the web companion on ($locale)', (
      WidgetTester tester,
    ) async {
      final FakeWebLinkBackend backend = FakeWebLinkBackend(on: false);
      final MemoryWebLinkHub hub = MemoryWebLinkHub();
      await tester.pumpWidget(
        inApp(
          const WebLinkSettingsPage(),
          platform: FakeSmsPlatform(),
          locale: locale,
          overrides: [
            webLinkBackendProvider.overrideWithValue(backend),
            webLinkChannelProvider.overrideWithValue(hub.channel),
            webLinkAppKeyProvider.overrideWith(
              (Ref ref) => Uint8List.fromList(List<int>.filled(32, 7)),
            ),
            webLinkTouchProvider.overrideWithValue(() {}),
            chatServiceProvider.overrideWith(_QuietChat.new),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final Finder toggle = find.byKey(
        const ValueKey<String>('web-link-switch'),
      );
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(backend.on, isTrue);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(find.text('messages.zerotrust.bz'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
