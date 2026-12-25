import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/messages_config.dart';
import 'package:zerotrust_messages/chat/chat_invite.dart';
import 'package:zerotrust_messages/chat/chat_invite_pages.dart';
import 'package:zerotrust_messages/chat/chat_safety_number.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zt_qr_scan/zt_qr_scan.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';

/// A camera view with no camera: the test reads the codes itself.
class _Camera implements ZtScanCamera {
  ZtScanViewRequest? request;

  Widget build(BuildContext context, ZtScanViewRequest r) {
    request = r;
    return const ColoredBox(key: Key('fake-camera'), color: Colors.black);
  }

  void read(String text) => request!.onCode(ZtScannedCode(text));

  @override
  Future<void> pause() async {}

  @override
  Future<bool> hasLight() async => false;

  @override
  Future<void> toggleLight() async {}
}

/// Opens [page] from a button and records what it pops with.
Widget _app(Widget page, List<String?> popped) => MaterialApp(
  theme: ZtTheme.light(accent: messagesAppConfig.accent),
  supportedLocales: ZtLanguages.supported,
  localizationsDelegates: const <LocalizationsDelegate<Object>>[
    AppL10n.delegate,
    ...ZtLanguages.delegates,
  ],
  home: Builder(
    builder: (BuildContext context) => Scaffold(
      body: TextButton(
        onPressed: () async => popped.add(
          await Navigator.of(
            context,
          ).push<String>(MaterialPageRoute<String>(builder: (_) => page)),
        ),
        child: const Text('scan'),
      ),
    ),
  ),
);

void main() {
  testWidgets('an invite scan: another code keeps the camera going and says '
      'so; an invite comes back', (WidgetTester tester) async {
    final _Camera camera = _Camera();
    final List<String?> popped = <String?>[];
    final String invite = ChatInviteLink(
      userId: _bob,
      fingerprint: List<int>.generate(32, (int i) => i),
      name: 'Bob',
    ).toString();
    await tester.pumpWidget(
      _app(
        ChatScanPage(accept: ChatInviteLink.isInvite, scanView: camera.build),
        popped,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('scan'));
    await tester.pumpAndSettle();
    expect(find.text('Scan QR code'), findsOneWidget);
    expect(find.byKey(const Key('fake-camera')), findsOneWidget);

    camera.read('https://example.com');
    await tester.pump();
    expect(find.byKey(const Key('fake-camera')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('zt-qr-scan-hint'))).data,
      ZtQrScanStrings.en.wrongCode,
    );
    expect(popped, isEmpty);

    camera.read(invite);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fake-camera')), findsNothing);
    expect(popped, <String?>[invite]);
  });

  testWidgets('a safety code scan takes only a safety code, with its title', (
    WidgetTester tester,
  ) async {
    final _Camera camera = _Camera();
    final List<String?> popped = <String?>[];
    final ChatSafetyNumber number = ChatSafetyNumber.of(
      me: _alice,
      myKey: List<int>.generate(32, (int i) => i),
      them: _bob,
      theirKey: List<int>.generate(32, (int i) => 100 + i),
    );
    await tester.pumpWidget(
      _app(
        ChatScanPage(
          accept: ChatSafetyNumber.isCode,
          title: 'Scan their code',
          scanView: camera.build,
        ),
        popped,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('scan'));
    await tester.pumpAndSettle();
    expect(find.text('Scan their code'), findsOneWidget);

    // An invite is not a safety code.
    camera.read(
      ChatInviteLink(
        userId: _bob,
        fingerprint: List<int>.generate(32, (int i) => i),
      ).toString(),
    );
    await tester.pump();
    expect(find.byKey(const Key('fake-camera')), findsOneWidget);

    camera.read(number.code);
    await tester.pumpAndSettle();
    expect(popped, <String?>[number.code]);
  });

  testWidgets('going back returns nothing', (WidgetTester tester) async {
    final _Camera camera = _Camera();
    final List<String?> popped = <String?>[];
    await tester.pumpWidget(
      _app(
        ChatScanPage(accept: ChatInviteLink.isInvite, scanView: camera.build),
        popped,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('scan'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(popped, <String?>[null]);
  });
}
