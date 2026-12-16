import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/app_gate.dart';
import 'package:zerotrust_messages/app/messages_config.dart';
import 'package:zerotrust_messages/app/native_strings.dart';
import 'package:zerotrust_messages/chat/chat_invite_links.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/private/private_move.dart';

/// The core's start (ztRunApp): the language picked in Settings, the
/// account server, then the links that open the app before the first
/// screen: those in account emails (ZtEmailLinks) and private-chat invites
/// ([ChatInviteLinks]).
Future<void> main() => ztRunApp(
  config: messagesAppConfig,
  beforeStart: () => dotenv.load(fileName: '.env'),
  server: () => ZtServer.fromEnv(dotenv.env),
  linkHandlers: const <ZtLinkHandler>[ChatInviteLinks.take],
  overrides: [
    // Private conversations kept without an account stay private in it.
    ztLocalMoveSourceProvider.overrideWith(
      (ref) => ref.watch(messagesLocalMoveSourceProvider),
    ),
  ],
  app: const ZeroTrustMessagesApp(),
);

class ZeroTrustMessagesApp extends StatelessWidget {
  const ZeroTrustMessagesApp({super.key});

  @override
  Widget build(BuildContext context) => ZtAppFrame(
    // On-device task switcher label; the store name is Zero-Trust
    // Messages.
    title: 'ZT Messages',
    localizationsDelegates: const [AppL10n.delegate],
    home: const AppGate(),
    // Notifications shown by Android follow the app's language too.
    builder: (BuildContext context, Widget? child) =>
        NativeStringsSync(child: child!),
  );
}
