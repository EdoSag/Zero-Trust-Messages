import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/contacts/vault_contacts.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';

/// Picks who a new text goes to: a name from ZT Contacts, or a number.
class NewMessagePage extends ConsumerStatefulWidget {
  const NewMessagePage({super.key, this.initialBody = ''});

  /// Text shared from another app, carried on to the conversation.
  final String initialBody;

  @override
  ConsumerState<NewMessagePage> createState() => _NewMessagePageState();
}

class _NewMessagePageState extends ConsumerState<NewMessagePage> {
  /// A long address book is not laid out row by row for every letter.
  static const int _most = 60;

  String _query = '';

  void _open(String number) => Navigator.of(context).pushReplacement(
    MaterialPageRoute<void>(
      builder: (_) => ThreadPage(
        addresses: <String>[number],
        initialBody: widget.initialBody,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final List<Contact> contacts =
        ref.watch(contactsProvider).value ?? const <Contact>[];
    final String q = _query.trim();
    final bool dialable = PhoneNumbers.looksDialable(q);
    final List<(Contact, String)> matches = <(Contact, String)>[];
    if (q.isNotEmpty) {
      outer:
      for (final Contact c in contacts) {
        if (!c.matches(q)) continue;
        for (final String phone in c.phones) {
          matches.add((c, phone));
          if (matches.length >= _most) break outer;
        }
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          key: const ValueKey<String>('recipient'),
          autofocus: true,
          decoration: InputDecoration(
            hintText: context.l10n.nameOrNumber,
            border: InputBorder.none,
          ),
          textInputAction: TextInputAction.go,
          onChanged: (String v) => setState(() => _query = v),
          onSubmitted: (String v) {
            if (PhoneNumbers.looksDialable(v)) _open(v.trim());
          },
        ),
      ),
      body: ListView(
        children: <Widget>[
          if (dialable)
            ListTile(
              key: const ValueKey<String>('send-to-number'),
              leading: const CircleAvatar(child: Icon(Icons.dialpad)),
              title: Text(context.l10n.sendTo(ltr(q))),
              onTap: () => _open(q),
            ),
          for (final (Contact c, String phone) in matches)
            ListTile(
              leading: ContactAvatar(label: c.name),
              title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(ltr(phone)),
              onTap: () => _open(phone),
            ),
          if (!dialable && matches.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                q.isEmpty
                    ? context.l10n.typeNameOrNumber
                    : context.l10n.noContactsMatchTypeNumber,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
