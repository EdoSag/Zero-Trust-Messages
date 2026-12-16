import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/messages_config.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/web/web_home.dart';

/// The web companion (messages.zerotrust.bz): `flutter build web -t
/// lib/main_web.dart`. It signs in to the account, and then shows and
/// sends messages through the phone (see lib/web_link/). It holds none
/// of the phone app's own code: no texts, keys or chats live here.
Future<void> main() => ztRunApp(
  config: messagesAppConfig,
  beforeStart: () => dotenv.load(fileName: '.env'),
  server: () => ZtServer.fromEnv(dotenv.env),
  app: const MessagesWebApp(),
);

class MessagesWebApp extends StatelessWidget {
  const MessagesWebApp({super.key});

  @override
  Widget build(BuildContext context) => ZtAppFrame(
    title: 'ZT Messages',
    localizationsDelegates: const [AppL10n.delegate],
    // Signing in once for the suite's apps is a phone's; the web has none.
    signInHandoff: false,
    home: ZtAccountGate(
      // The companion works through a phone signed in to the same
      // account, so there is nothing to use without one.
      allowLocal: false,
      emailRedirectTo: ZtEmailLinks.confirmed,
      home: (_) => const WebHomePage(),
    ),
  );
}
