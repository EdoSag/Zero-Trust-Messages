import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/widgets/found_text_tile.dart';

/// Conversations moved out of the main list. A new text in one brings it
/// back.
class ArchivedPage extends StatelessWidget {
  const ArchivedPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.archived)),
    body: const ConversationList(archived: true),
  );
}

/// Every starred text, newest first. Tapping one opens its conversation
/// at that text.
class StarredPage extends ConsumerWidget {
  const StarredPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SmsPlatform platform = ref.watch(smsPlatformProvider);
    final AsyncValue<List<SmsMessage>> loaded = ref.watch(starredProvider);
    final List<SmsMessage>? texts = loaded.value;
    final List<Conversation> all =
        ref.watch(conversationsProvider).value ?? const <Conversation>[];
    final NameBook names = ref.watch(nameBookProvider);
    final DateTime now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.starred)),
      body: texts == null
          ? loaded.hasError
                ? EmptyNote(
                    icon: Icons.error_outline,
                    text: context.l10n.couldntReadMessages,
                  )
                : const Center(child: CircularProgressIndicator())
          : texts.isEmpty
          ? EmptyNote(icon: Icons.star_outline, text: context.l10n.noStarred)
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: texts.length,
              itemBuilder: (BuildContext context, int i) {
                final SmsMessage m = texts[i];
                final List<String> addresses = addressesOfThread(all, m);
                return FoundTextTile(
                  key: ValueKey<String>('starred-${m.id}'),
                  message: m,
                  title: conversationTitle(context.l10n, names, addresses),
                  now: now,
                  trailing: IconButton(
                    key: ValueKey<String>('unstar-${m.id}'),
                    tooltip: context.l10n.unstar,
                    icon: const Icon(Icons.star),
                    onPressed: () async {
                      await platform.setStarred(m, false);
                      platform.changes.value++;
                    },
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ThreadPage(
                        threadId: m.threadId,
                        addresses: addresses,
                        around: m,
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
