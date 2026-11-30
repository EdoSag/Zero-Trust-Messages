import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/contacts/vault_contacts.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';
import 'package:zerotrust_messages/pages/private_pages.dart';
import 'package:zerotrust_messages/private/private_controller.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';
import 'package:zerotrust_messages/widgets/contact_avatar.dart';

/// Picks who a new text goes to: a name from ZT Contacts, or a number.
/// One tap on a person opens the conversation with them. The "add" button
/// beside a person starts a group instead: more people can be added, and
/// "Continue" opens the conversation with all of them together.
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

  final TextEditingController _field = TextEditingController();
  String _query = '';

  /// The people picked for a group so far, in the order they were picked.
  final List<String> _picked = <String>[];

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _open(List<String> numbers) => Navigator.of(context).pushReplacement(
    MaterialPageRoute<void>(
      builder: (_) => conversationPage(
        ref.read(privateProvider),
        numbers,
        initialBody: widget.initialBody,
      ),
    ),
  );

  bool _isPicked(String number) {
    final String key = PhoneNumbers.lookupKey(number);
    return _picked.any((String p) => PhoneNumbers.lookupKey(p) == key);
  }

  /// A tap on a person: the conversation with them, or one more for the
  /// group once a group is being put together.
  void _tap(String number) {
    if (_picked.isEmpty) {
      _open(<String>[number.trim()]);
    } else {
      _add(number);
    }
  }

  void _add(String number) {
    final String cleaned = number.trim();
    if (cleaned.isEmpty) return;
    setState(() {
      if (!_isPicked(cleaned)) _picked.add(cleaned);
      // Ready for the next name.
      _field.clear();
      _query = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<Contact> contacts =
        ref.watch(contactsProvider).value ?? const <Contact>[];
    final NameBook names = ref.watch(nameBookProvider);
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
          controller: _field,
          autofocus: true,
          decoration: InputDecoration(
            hintText: context.l10n.nameOrNumber,
            border: InputBorder.none,
          ),
          textInputAction: TextInputAction.go,
          onChanged: (String v) => setState(() => _query = v),
          onSubmitted: (String v) {
            if (PhoneNumbers.looksDialable(v)) _tap(v);
          },
        ),
      ),
      floatingActionButton: _picked.isEmpty
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey<String>('open-group'),
              onPressed: () => _open(List<String>.of(_picked)),
              icon: const Icon(Icons.arrow_forward),
              label: Text(context.l10n.continueLabel),
            ),
      body: ListView(
        // Room for the button, so it never covers the last person.
        padding: EdgeInsets.only(bottom: _picked.isEmpty ? 0 : 88),
        children: <Widget>[
          if (_picked.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 16,
                end: 16,
                top: 8,
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  for (final String p in _picked)
                    InputChip(
                      key: ValueKey<String>('picked-$p'),
                      label: Text(names.nameOf(p) ?? ltr(p)),
                      deleteButtonTooltipMessage: context.l10n.removePerson,
                      onDeleted: () => setState(() => _picked.remove(p)),
                    ),
                ],
              ),
            ),
          if (dialable)
            ListTile(
              key: const ValueKey<String>('send-to-number'),
              leading: const CircleAvatar(child: Icon(Icons.dialpad)),
              title: Text(context.l10n.sendTo(ltr(q))),
              trailing: _AddToGroup(
                number: q,
                picked: _isPicked(q),
                onAdd: _add,
              ),
              onTap: () => _tap(q),
            ),
          for (final (Contact c, String phone) in matches)
            ListTile(
              leading: ContactAvatar(label: c.name),
              title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(ltr(phone)),
              trailing: _AddToGroup(
                number: phone,
                picked: _isPicked(phone),
                onAdd: _add,
              ),
              onTap: () => _tap(phone),
            ),
          if (!dialable && matches.isEmpty && _picked.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                context.l10n.addMorePeople,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (!dialable && matches.isEmpty && _picked.isEmpty)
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

/// The button beside a person that puts them in a group message.
class _AddToGroup extends StatelessWidget {
  const _AddToGroup({
    required this.number,
    required this.picked,
    required this.onAdd,
  });

  final String number;

  /// Already one of the group's people.
  final bool picked;
  final ValueChanged<String> onAdd;

  @override
  Widget build(BuildContext context) => IconButton(
    key: ValueKey<String>('add-to-group-$number'),
    tooltip: context.l10n.addToGroup,
    icon: Icon(picked ? Icons.check : Icons.group_add_outlined),
    onPressed: picked ? null : () => onAdd(number),
  );
}
