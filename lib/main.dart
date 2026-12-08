import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/app_gate.dart';
import 'package:zerotrust_messages/app/email_links.dart';
import 'package:zerotrust_messages/app/messages_config.dart';
import 'package:zerotrust_messages/app/native_strings.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/private/private_move.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  await Supabase.initialize(
    url: dotenv.env['SUPABASE_URL']!,
    publishableKey: dotenv.env['SUPABASE_ANON_KEY']!,
  );
  unawaited(EmailLinks.listen());
  // English or Hebrew, as picked in Settings, from the first frame.
  await ZtLanguageController.preload();
  runApp(
    ProviderScope(
      overrides: [
        ztAppConfigProvider.overrideWithValue(messagesAppConfig),
        // Private conversations kept without an account stay private in it.
        ztLocalMoveSourceProvider.overrideWith(
          (ref) => ref.watch(messagesLocalMoveSourceProvider),
        ),
      ],
      child: const ZeroTrustMessagesApp(),
    ),
  );
}

class ZeroTrustMessagesApp extends ConsumerWidget {
  const ZeroTrustMessagesApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ZtThemeBuilder(
      builder: (context, theme, darkTheme, mode) => MaterialApp(
        // On-device task switcher label; the store name is Zero-Trust
        // Messages.
        title: 'ZT Messages',
        theme: theme,
        darkTheme: darkTheme,
        themeMode: mode,
        // English (default) or Hebrew, from Settings → Appearance → Language.
        locale: ref.watch(ztLanguageProvider),
        supportedLocales: ZtLanguages.supported,
        localizationsDelegates: const [
          AppL10n.delegate,
          ...ZtLanguages.delegates,
        ],
        home: const ZtSignInHandoffScope(child: AppGate()),
        // Any touch on any screen counts as activity for auto-lock.
        builder: (BuildContext context, Widget? child) => Listener(
          onPointerDown: (_) =>
              ref.read(vaultControllerProvider.notifier).touch(),
          // Notifications shown by Android follow the app's language too.
          child: NativeStringsSync(child: child!),
        ),
      ),
    );
  }
}
