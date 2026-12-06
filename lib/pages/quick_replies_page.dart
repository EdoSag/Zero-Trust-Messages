import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/sms/sms.dart';

/// The user's quick replies (see QuickReplies.kt).
final quickRepliesProvider =
    FutureProvider.autoDispose<({List<String> list, bool custom})>(
      (Ref ref) => ref.read(smsPlatformProvider).quickReplies(),
    );

/// The most quick replies, and the longest one.
const int maxQuickReplies = 10;
const int maxQuickReplyLength = 160;

/// Lets the user pick a quick reply (or go change them). Null when none
/// was picked.
Future<String?> pickQuickReply(BuildContext context, WidgetRef ref) async {
  final List<String> list = (await ref.read(quickRepliesProvider.future)).list;
  if (!context.mounted) return null;
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: <Widget>[
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(sheet.l10n.quickRepliesNone),
            ),
          for (int i = 0; i < list.length; i++)
            ListTile(
              key: ValueKey<String>('quick-reply-$i'),
              leading: const Icon(Icons.quickreply_outlined),
              title: Text(list[i]),
              onTap: () => Navigator.of(sheet).pop(list[i]),
            ),
          ListTile(
            key: const ValueKey<String>('quick-replies-edit'),
            leading: const Icon(Icons.edit_outlined),
            title: Text(sheet.l10n.quickRepliesEdit),
            onTap: () {
              Navigator.of(sheet).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const QuickRepliesPage(),
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}

/// Puts [reply] in [box]: in place of nothing, or after what is there.
void insertQuickReply(TextEditingController box, String reply) {
  final String had = box.text.trimRight();
  final String text = had.isEmpty ? reply : '$had $reply';
  box.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}

/// Settings: the quick replies, to add to, remove from, or reset.
class QuickRepliesPage extends ConsumerStatefulWidget {
  const QuickRepliesPage({super.key});

  @override
  ConsumerState<QuickRepliesPage> createState() => _QuickRepliesPageState();
}

class _QuickRepliesPageState extends ConsumerState<QuickRepliesPage> {
  final TextEditingController _new = TextEditingController();

  @override
  void initState() {
    super.initState();
    _new.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _new.dispose();
    super.dispose();
  }

  Future<void> _save(List<String>? list) async {
    await ref.read(smsPlatformProvider).setQuickReplies(list);
    ref.invalidate(quickRepliesProvider);
  }

  Future<void> _add(List<String> list) async {
    final String reply = _new.text.trim();
    if (reply.isEmpty || list.contains(reply)) return;
    if (list.length >= maxQuickReplies) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.l10n.quickRepliesFull)));
      return;
    }
    _new.clear();
    await _save(<String>[...list, reply]);
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ({List<String> list, bool custom})? now = ref
        .watch(quickRepliesProvider)
        .value;
    final List<String> list = now?.list ?? const <String>[];
    return Scaffold(
      appBar: AppBar(title: Text(l.quickReplies)),
      body: ListView(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(l.quickRepliesBody),
          ),
          for (int i = 0; i < list.length; i++)
            ListTile(
              key: ValueKey<String>('quick-reply-row-$i'),
              title: Text(list[i]),
              trailing: IconButton(
                key: ValueKey<String>('quick-reply-remove-$i'),
                tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _save(<String>[...list]..removeAt(i)),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('quick-reply-new'),
                    controller: _new,
                    maxLength: maxQuickReplyLength,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(labelText: l.quickReplyNew),
                    onSubmitted: (_) => _add(list),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: const ValueKey<String>('quick-reply-add'),
                  onPressed: _new.text.trim().isEmpty ? null : () => _add(list),
                  child: Text(l.quickReplyAdd),
                ),
              ],
            ),
          ),
          if (now?.custom ?? false)
            ListTile(
              key: const ValueKey<String>('quick-replies-reset'),
              leading: const Icon(Icons.restore),
              title: Text(l.quickRepliesReset),
              onTap: () => _save(null),
            ),
        ],
      ),
    );
  }
}
