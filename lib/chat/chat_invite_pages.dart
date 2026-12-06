import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/l10n/l10n.dart';

import 'chat_contacts_page.dart';
import 'chat_find_pages.dart';
import 'chat_group_pages.dart';
import 'chat_history.dart';
import 'chat_invite.dart';
import 'chat_pages.dart';
import 'chat_service.dart';

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 4)),
    );
}

/// "New chat": show this account's invite, or use someone else's.
Future<void> showNewChatSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheet) {
        final AppL10n l = sheet.l10n;
        void open(Widget page) {
          Navigator.of(sheet).pop();
          Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => page));
        }

        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: <Widget>[
              ListTile(
                key: const ValueKey<String>('chat-my-invite'),
                leading: const Icon(Icons.qr_code),
                title: Text(l.chatMyInvite),
                subtitle: Text(l.chatMyInviteHint),
                onTap: () => open(const ChatMyInvitePage()),
              ),
              ListTile(
                key: const ValueKey<String>('chat-use-invite'),
                leading: const Icon(Icons.qr_code_scanner),
                title: Text(l.chatUseInvite),
                subtitle: Text(l.chatUseInviteHint),
                onTap: () => open(const ChatUseInvitePage()),
              ),
              ListTile(
                key: const ValueKey<String>('chat-from-contacts'),
                leading: const Icon(Icons.contacts_outlined),
                title: Text(l.chatContactsTitle),
                subtitle: Text(l.chatContactsHint),
                onTap: () => open(const ChatContactsPage()),
              ),
              ListTile(
                key: const ValueKey<String>('chat-new-group'),
                leading: const Icon(Icons.group_add_outlined),
                title: Text(l.chatNewGroup),
                subtitle: Text(l.chatNewGroupHint),
                onTap: () => open(const ChatNewGroupPage()),
              ),
              ListTile(
                key: const ValueKey<String>('chat-find-by-number'),
                leading: const Icon(Icons.dialpad),
                title: Text(l.chatFindNumber),
                subtitle: Text(l.chatFindNumberHint),
                onTap: () => open(const ChatFindNumberPage()),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

/// This account's invite, as a QR code and a link, with the name it
/// carries.
class ChatMyInvitePage extends ConsumerStatefulWidget {
  const ChatMyInvitePage({super.key});

  @override
  ConsumerState<ChatMyInvitePage> createState() => _ChatMyInvitePageState();
}

class _ChatMyInvitePageState extends ConsumerState<ChatMyInvitePage> {
  final TextEditingController _name = TextEditingController();
  ChatInviteLink? _link;
  bool _loading = true;

  ChatService get _service => ref.read(chatServiceProvider.notifier);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String name = '';
    try {
      name = await _service.myName();
    } on Object {
      // Start empty.
    }
    if (!mounted) return;
    _name.text = name;
    await _remake();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _remake() async {
    final ChatInviteLink? link = await _service.myInvite(name: _name.text);
    if (mounted) setState(() => _link = link);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _keepName() async {
    try {
      await _service.saveMyName(_name.text);
    } on Object {
      // The invite works without it.
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final ChatInviteLink? link = _link;
    return Scaffold(
      appBar: AppBar(title: Text(l.chatInviteTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : link == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(l.chatNotRunning, textAlign: TextAlign.center),
              ),
            )
          : ZtReadableListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                TextField(
                  key: const ValueKey<String>('chat-invite-name'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  maxLength: ChatInviteLink.maxName,
                  decoration: InputDecoration(
                    labelText: l.chatInviteName,
                    helperText: l.chatInviteNameHint,
                  ),
                  onChanged: (_) => _remake(),
                ),
                const SizedBox(height: 16),
                Center(
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(12),
                    child: QrImageView(
                      key: const ValueKey<String>('chat-invite-qr'),
                      data: link.qrData,
                      size: 240,
                      semanticsLabel: l.chatInviteQr,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey<String>('chat-invite-copy'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: () async {
                          await _keepName();
                          await Clipboard.setData(
                            ClipboardData(text: link.toString()),
                          );
                          if (context.mounted) {
                            _snack(context, l.chatInviteCopied);
                          }
                        },
                        icon: const Icon(Icons.copy),
                        label: Text(l.chatInviteCopy),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey<String>('chat-invite-send'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: () async {
                          await _keepName();
                          // The share sheet leaves the app; it mustn't lock
                          // the vault behind it.
                          await ref
                              .read(vaultControllerProvider.notifier)
                              .whileShowingSystemUi(
                                () => SharePlus.instance.share(
                                  ShareParams(
                                    text: l.chatInviteMessage(link.toString()),
                                  ),
                                ),
                              );
                        },
                        icon: const Icon(Icons.share),
                        label: Text(l.chatInviteSend),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(l.chatInviteExplain, style: theme.textTheme.bodySmall),
              ],
            ),
    );
  }
}

/// Starts a chat from someone's invite: pasted, scanned, or opened as a
/// link.
class ChatUseInvitePage extends ConsumerStatefulWidget {
  const ChatUseInvitePage({super.key, this.initialLink});

  final String? initialLink;

  @override
  ConsumerState<ChatUseInvitePage> createState() => _ChatUseInvitePageState();
}

class _ChatUseInvitePageState extends ConsumerState<ChatUseInvitePage> {
  late final TextEditingController _link = TextEditingController(
    text: widget.initialLink,
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  ChatInviteLink? get _parsed {
    try {
      return ChatInviteLink.parse(_link.text);
    } on FormatException {
      return null;
    }
  }

  Future<void> _scan() async {
    final String? text = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const ChatScanPage(accept: ChatInviteLink.isInvite),
      ),
    );
    if (text != null && mounted) {
      setState(() {
        _link.text = text;
        _error = null;
      });
    }
  }

  String _problemText(AppL10n l, ChatInviteProblem problem) =>
      switch (problem) {
        ChatInviteProblem.notRunning => l.chatNotRunning,
        ChatInviteProblem.own => l.chatInviteOwn,
        ChatInviteProblem.noPrivateChat => l.chatInviteNoChat,
        ChatInviteProblem.keysDiffer => l.chatInviteKeysDiffer,
        ChatInviteProblem.failed => l.chatInviteFailed,
      };

  Future<void> _start() async {
    final AppL10n l = context.l10n;
    final ChatInviteLink? link = _parsed;
    if (link == null) {
      setState(() => _error = l.chatInviteInvalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ChatPeer peer = await ref
          .read(chatServiceProvider.notifier)
          .acceptInvite(link);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ChatThreadPage(peer: peer.userId, name: peer.name),
        ),
      );
    } on ChatInviteException catch (e) {
      if (mounted) setState(() => _error = _problemText(l, e.problem));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppL10n l = context.l10n;
    final ThemeData theme = Theme.of(context);
    final ChatInviteLink? link = _parsed;
    final String? error = _error;
    return Scaffold(
      appBar: AppBar(title: Text(l.chatUseInvite)),
      body: ZtReadableListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(l.chatUseInviteHint),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey<String>('chat-invite-link'),
            controller: _link,
            minLines: 1,
            maxLines: 3,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: l.chatInviteLink,
              suffixIcon: IconButton(
                tooltip: l.chatScanQr,
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: _scan,
              ),
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
          if (link != null) ...<Widget>[
            const SizedBox(height: 16),
            ListTile(
              key: const ValueKey<String>('chat-invite-from'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.lock_outline,
                color: theme.colorScheme.tertiary,
              ),
              title: Text(
                l.chatInviteFrom(chatName(l, link.userId, link.name)),
              ),
            ),
          ],
          if (error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              error,
              key: const ValueKey<String>('chat-invite-error'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            key: const ValueKey<String>('chat-invite-start'),
            onPressed: _busy ? null : _start,
            child: Text(l.chatStartChat),
          ),
        ],
      ),
    );
  }
}

/// The camera, until it sees a code [accept] takes: that code comes back.
class ChatScanPage extends StatefulWidget {
  const ChatScanPage({super.key, required this.accept, this.title});

  final bool Function(String code) accept;

  /// What the page says at the top; "Scan QR code" when not given.
  final String? title;

  @override
  State<ChatScanPage> createState() => _ChatScanPageState();
}

class _ChatScanPageState extends State<ChatScanPage> {
  final GlobalKey _key = GlobalKey(debugLabel: 'chat-qr');
  bool _done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title ?? context.l10n.chatScanQr)),
    body: QRView(
      key: _key,
      overlay: QrScannerOverlayShape(
        borderColor: Theme.of(context).colorScheme.primary,
        borderRadius: 12,
        borderLength: 32,
        borderWidth: 8,
        cutOutSize: 260,
      ),
      onQRViewCreated: (QRViewController controller) {
        controller.scannedDataStream.listen((Barcode b) {
          final String? code = b.code;
          if (_done || code == null || !widget.accept(code)) return;
          _done = true;
          controller.pauseCamera();
          if (context.mounted) Navigator.of(context).pop(code);
        });
      },
    ),
  );
}
