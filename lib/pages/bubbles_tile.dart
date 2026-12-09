import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/sms/sms.dart';

/// The Settings switch for conversation bubbles (Android 11 and later;
/// nothing shows before). Off by default. When Android doesn't let the
/// app bubble, a row under it opens Android's own setting.
class BubblesTile extends ConsumerStatefulWidget {
  const BubblesTile({super.key});

  @override
  ConsumerState<BubblesTile> createState() => _BubblesTileState();
}

class _BubblesTileState extends ConsumerState<BubblesTile> {
  late final SmsPlatform _sms = ref.read(smsPlatformProvider);
  late final AppLifecycleListener _lifecycle;
  BubbleSettings _settings = const BubbleSettings();

  @override
  void initState() {
    super.initState();
    // Back from Android's settings: what it allows may have changed.
    _lifecycle = AppLifecycleListener(onResume: _read);
    _read();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final BubbleSettings now = await _sms.bubbles();
    if (mounted) setState(() => _settings = now);
  }

  Future<void> _set(bool on) async {
    setState(
      () => _settings = BubbleSettings(on: on, allowed: _settings.allowed),
    );
    await _sms.setBubbles(on);
    await _read();
  }

  @override
  Widget build(BuildContext context) {
    final BubbleSettings s = _settings;
    if (!s.supported) return const SizedBox.shrink();
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final String? limit = !s.on || s.allowed == 'all'
        ? null
        : s.allowed == 'selected'
        ? l.bubblesSelected
        : l.bubblesBlocked;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SwitchListTile(
          key: const ValueKey<String>('bubbles'),
          secondary: const Icon(Icons.bubble_chart_outlined),
          title: Text(l.bubbles),
          subtitle: Text(l.bubblesBody),
          isThreeLine: true,
          value: s.on,
          onChanged: _set,
        ),
        if (limit != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(72, 0, 16, 8),
            child: Row(
              key: const ValueKey<String>('bubbles-limit'),
              children: <Widget>[
                Expanded(
                  child: Text(
                    limit,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey<String>('bubbles-allow'),
                  onPressed: () => _sms.openBubbleSettings(),
                  child: Text(l.bubblesAllow),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
