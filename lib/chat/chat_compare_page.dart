import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';

import 'chat_invite_pages.dart';
import 'chat_safety_number.dart';
import 'chat_service.dart';

/// The key check with one person, read again whenever something changes.
final chatKeyCheckProvider = FutureProvider.autoDispose
    .family<ChatKeyCheck?, String>((Ref ref, String peer) async {
      ref.watch(chatServiceProvider.select((ChatServiceState s) => s.version));
      return ref.read(chatServiceProvider.notifier).keyCheck(peer);
    });

/// "Compare keys": the 60 digits both phones show, a code to scan, and a
/// way to mark the key as checked.
class ChatComparePage extends ConsumerStatefulWidget {
  const ChatComparePage({super.key, required this.peer, required this.name});

  final String peer;
  final String name;

  @override
  ConsumerState<ChatComparePage> createState() => _ChatComparePageState();
}

class _ChatComparePageState extends ConsumerState<ChatComparePage> {
  /// What the last scan said: true matched, false didn't.
  bool? _scanned;

  Future<void> _scan(ChatKeyCheck check) async {
    final String? code = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (BuildContext context) => ChatScanPage(
          accept: ChatSafetyNumber.isCode,
          title: context.l10n.chatCompareScan,
        ),
      ),
    );
    if (code == null || !mounted) return;
    await scanned(check, code);
  }

  /// What the camera read; public for tests, which have no camera.
  Future<void> scanned(ChatKeyCheck check, String code) async {
    final bool same = check.number.matches(code);
    if (same) {
      await ref
          .read(chatServiceProvider.notifier)
          .keysMatched(widget.peer, check.theirs);
    }
    if (mounted) setState(() => _scanned = same);
  }

  Future<void> _markChecked(ChatKeyCheck check) async {
    final AppL10n l = context.l10n;
    final bool sure =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: Text(l.chatMarkCheckedTitle),
            content: Text(l.chatMarkCheckedBody),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l.cancel),
              ),
              TextButton(
                key: const ValueKey<String>('chat-mark-checked-sure'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l.chatCompareMarkChecked),
              ),
            ],
          ),
        ) ==
        true;
    if (!sure) return;
    await ref
        .read(chatServiceProvider.notifier)
        .keysMatched(widget.peer, check.theirs);
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final AsyncValue<ChatKeyCheck?> loaded = ref.watch(
      chatKeyCheckProvider(widget.peer),
    );
    final ChatKeyCheck? check = loaded.value;
    final List<Widget> body;
    if (loaded.isLoading && !loaded.hasValue) {
      body = <Widget>[const Center(child: CircularProgressIndicator())];
    } else if (check == null) {
      body = <Widget>[
        Text(l.chatCompareNoKey, key: const ValueKey<String>('chat-no-key')),
      ];
    } else {
      final bool? scanned = _scanned;
      body = <Widget>[
        Text(l.chatCompareIntro(widget.name)),
        const SizedBox(height: 16),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Wrap(
            key: const ValueKey<String>('chat-safety-number'),
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 8,
            children: <Widget>[
              for (final String g in check.number.groups)
                Text(
                  g,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.all(12),
            child: QrImageView(
              data: check.number.code,
              size: 220,
              backgroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (scanned != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              scanned ? l.chatCompareMatch : l.chatCompareNoMatch,
              key: ValueKey<String>(
                scanned ? 'chat-compare-match' : 'chat-compare-no-match',
              ),
              style: TextStyle(
                color: scanned
                    ? theme.colorScheme.tertiary
                    : theme.colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (check.checked)
          Row(
            key: const ValueKey<String>('chat-compare-checked'),
            children: <Widget>[
              Icon(Icons.verified_user, color: theme.colorScheme.tertiary),
              const SizedBox(width: 8),
              Expanded(child: Text(l.chatCompareChecked)),
            ],
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const ValueKey<String>('chat-compare-scan'),
          onPressed: () => _scan(check),
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(l.chatCompareScan),
        ),
        if (!check.checked) ...<Widget>[
          const SizedBox(height: 8),
          OutlinedButton(
            key: const ValueKey<String>('chat-mark-checked'),
            onPressed: () => _markChecked(check),
            child: Text(l.chatCompareMarkChecked),
          ),
        ],
      ];
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.chatCompareKeys)),
      body: ZtReadableListView(
        padding: const EdgeInsets.all(16),
        children: body,
      ),
    );
  }
}
