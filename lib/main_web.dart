import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/messages_config.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/web/web_home.dart';

/// The web companion (messages.zerotrust.bz): `flutter build web -t
/// lib/main_web.dart`. It signs in to the account, and then shows and
/// sends messages through the phone (see lib/web_link/). It holds none
/// of the phone app's own code: no texts, keys or chats live here.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  await Supabase.initialize(
    url: dotenv.env['SUPABASE_URL']!,
    publishableKey: dotenv.env['SUPABASE_ANON_KEY']!,
  );
  await ZtLanguageController.preload();
  runApp(
    ProviderScope(
      overrides: [ztAppConfigProvider.overrideWithValue(messagesAppConfig)],
      child: const MessagesWebApp(),
    ),
  );
}

class MessagesWebApp extends ConsumerWidget {
  const MessagesWebApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ZtThemeBuilder(
      builder: (context, theme, darkTheme, mode) => MaterialApp(
        title: 'ZT Messages',
        theme: theme,
        darkTheme: darkTheme,
        themeMode: mode,
        locale: ref.watch(ztLanguageProvider),
        supportedLocales: ZtLanguages.supported,
        localizationsDelegates: const [
          AppL10n.delegate,
          ...ZtLanguages.delegates,
        ],
        home: ZtAccountGate(
          // The companion works through a phone signed in to the same
          // account, so there is nothing to use without one.
          allowLocal: false,
          emailRedirectTo: 'https://zerotrust.bz/auth/confirmed/',
          home: (_) => const WebHomePage(),
        ),
        // Any click counts as using the page, for auto-lock.
        builder: (BuildContext context, Widget? child) => Listener(
          onPointerDown: (_) =>
              ref.read(vaultControllerProvider.notifier).touch(),
          child: child!,
        ),
      ),
    );
  }
}
