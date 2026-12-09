import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';

import 'web_link_host.dart';

/// The Settings row that opens [WebLinkSettingsPage].
class WebLinkTile extends ConsumerWidget {
  const WebLinkTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppL10n l = context.l10n;
    // A browser signs in to the account: there is none here.
    if (ref.watch(ztLocalVaultOpenProvider)) {
      return ListTile(
        key: const ValueKey<String>('web-link-row'),
        leading: const Icon(Icons.computer_outlined),
        title: Text(l.webLink),
        subtitle: Text(l.webLinkNeedsAccount),
        enabled: false,
      );
    }
    final WebLinkHostState state = ref.watch(webLinkHostProvider);
    return ListTile(
      key: const ValueKey<String>('web-link-row'),
      leading: const Icon(Icons.computer_outlined),
      title: Text(l.webLink),
      subtitle: Text(
        !state.on
            ? l.webLinkOff
            : state.browsers > 0
            ? l.webLinkUsed(state.browsers)
            : l.webLinkOn,
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const WebLinkSettingsPage()),
      ),
    );
  }
}

/// The web companion on this phone: on or off, who is connected, and
/// what it does with the messages.
class WebLinkSettingsPage extends ConsumerWidget {
  const WebLinkSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final WebLinkHostState state = ref.watch(webLinkHostProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.webLink)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(l.webLinkIntro),
          ),
          SwitchListTile(
            key: const ValueKey<String>('web-link-switch'),
            secondary: const Icon(Icons.computer_outlined),
            title: Text(l.webLinkSwitch),
            subtitle: !state.on
                ? null
                : Text(
                    state.failed
                        ? l.webLinkNoConnection
                        : state.browsers > 0
                        ? l.webLinkUsed(state.browsers)
                        : l.webLinkOn,
                  ),
            value: state.on,
            onChanged: (bool on) =>
                ref.read(webLinkHostProvider.notifier).setOn(on),
          ),
          ListTile(
            key: const ValueKey<String>('web-link-address'),
            leading: const Icon(Icons.link),
            title: Text(l.webLinkAddress, textDirection: TextDirection.ltr),
            subtitle: Text(l.webLinkCopy),
            onTap: () async {
              final ScaffoldMessengerState messenger = ScaffoldMessenger.of(
                context,
              );
              final String copied = l.webLinkCopied;
              await Clipboard.setData(
                const ClipboardData(text: 'https://messages.zerotrust.bz'),
              );
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(copied)));
            },
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(l.webLinkHowTitle, style: theme.textTheme.titleSmall),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(l.webLinkHow),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(l.webLinkNeedsTitle, style: theme.textTheme.titleSmall),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(l.webLinkNeeds),
          ),
        ],
      ),
    );
  }
}
