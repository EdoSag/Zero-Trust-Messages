import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/web_link/web_link_host.dart';
import 'package:zerotrust_messages/app/locked_names.dart';
import 'package:zerotrust_messages/backup/backup_controller.dart';
import 'package:zerotrust_messages/chat/chat_find_pages.dart';
import 'package:zerotrust_messages/chat/chat_keys_controller.dart';
import 'package:zerotrust_messages/chat/chat_pages.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/contacts/vault_contacts.dart';
import 'package:zerotrust_messages/pages/home_page.dart';
import 'package:zerotrust_messages/pages/new_message_page.dart';
import 'package:zerotrust_messages/pages/private_pages.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/private/private_controller.dart';
import 'package:zerotrust_messages/sms/sms.dart';

/// The shared account gate ([ZtAccountGate]) around the conversations.
///
/// With an account: sign in, unlock with the password or biometrics,
/// recovery key first. Without one ("Use without an account"): texts,
/// their backup and private conversations stay on this device under a key
/// made on the device, and unlock with the phone's screen lock or the app
/// passcode. Signing in later offers to move them into the account.
/// Private chat and the ZT Contacts address book go through the account,
/// so they need one.
///
/// Texts still arrive, notify and can be answered from the notification
/// while this screen is locked or the app is closed: that part runs in
/// Android code and needs no account (see SmsReceiver.kt).
class AppGate extends ConsumerStatefulWidget {
  const AppGate({super.key});

  @override
  ConsumerState<AppGate> createState() => _AppGateState();
}

class _AppGateState extends ConsumerState<AppGate> {
  late final SmsPlatform _platform = ref.read(smsPlatformProvider);

  @override
  void initState() {
    super.initState();
    _platform.listen();
    // Scheduled messages go out on the core's alarms (ZtAlarms): this sets
    // every waiting one, including those an older version set itself.
    _platform.armScheduled().ignore();
    // Already unlocked when this screen starts (it is told about every
    // later unlock in build): the backup catches up now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(vaultControllerProvider) is VaultUnlocked) {
        ref.read(backupProvider.notifier).unlocked().ignore();
        ref.read(privateProvider.notifier).unlocked().ignore();
        _chatUnlocked();
      }
    });
  }

  /// Private chat, when it is on: this phone's keys check in, then
  /// messages are received while the app is unlocked. Without an account
  /// there is none.
  void _chatUnlocked() {
    if (ref.read(ztLocalVaultOpenProvider)) return;
    ref
        .read(chatKeysProvider.notifier)
        .unlocked()
        .whenComplete(() => ref.read(chatServiceProvider.notifier).update())
        .ignore();
  }

  /// Messages reads the address book ZT Contacts keeps in the same
  /// account, so it also derives the Contacts key while it holds the
  /// account key. Without an account there is none to read.
  Future<void> _beforeOpen(UnlockResult result) async {
    if (result.local) {
      ref.read(siblingKeysProvider.notifier).clear();
      return;
    }
    await ref.read(siblingKeysProvider.notifier).deriveFrom(result.dek);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(vaultControllerProvider, (VaultState? before, VaultState next) {
      if (next is VaultLocked) {
        // Drop the names held in memory for notifications.
        _platform.setVisibleThread(null).ignore();
        _platform.lockNames().ignore();
        _platform.setPrivateVisible(false).ignore();
        ref.read(backupProvider.notifier).locked();
        ref.read(privateProvider.notifier).locked();
      } else if (next is VaultUnlocked && before is! VaultUnlocked) {
        // The backup, when it is on, catches up with the texts that came
        // in while the app was closed.
        ref.read(backupProvider.notifier).unlocked().ignore();
        // The private texts the phone held back meanwhile move into the
        // vault's items.
        ref.read(privateProvider.notifier).unlocked().ignore();
        // Private chat, when it is on: this phone's keys check in, and
        // messages are received.
        _chatUnlocked();
      }
    });
    // The web companion, when it is on, listens while unlocked.
    ref.listen(webLinkHostProvider, (_, _) {});
    return ZtAccountGate(
      emailRedirectTo: ZtEmailLinks.confirmed,
      passwordResetRedirectTo: ZtEmailLinks.passwordResetFor('messages'),
      beforeOpen: _beforeOpen,
      // The names kept for locked notifications go with the account.
      onSignedOut: () => _platform.clearNames().ignore(),
      // Touches count as activity for auto-lock: see ZtAppFrame.
      home: (_) => const _MessagesHome(),
    );
  }
}

/// The conversations once unlocked: hands the Contacts names to the
/// notifications, and opens what a notification or another app asked for.
class _MessagesHome extends ConsumerStatefulWidget {
  const _MessagesHome();

  @override
  ConsumerState<_MessagesHome> createState() => _MessagesHomeState();
}

class _MessagesHomeState extends ConsumerState<_MessagesHome>
    with WidgetsBindingObserver {
  late final SmsPlatform _platform = ref.read(smsPlatformProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _platform.threadRequests.addListener(_onThreadRequest);
    _platform.composeRequests.addListener(_onComposeRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    await ref.read(lockedNamesProvider.notifier).loaded;
    if (!mounted) return;
    _syncNames();
    // Made default from Android's settings: the notification permission
    // was never asked for.
    if (await _platform.isDefaultSmsApp()) {
      await _platform.requestPermissions();
      if (!mounted) return;
      ref.invalidate(defaultSmsAppProvider);
    }
    await _onThreadRequest();
    await _onComposeRequest();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _platform.threadRequests.removeListener(_onThreadRequest);
    _platform.composeRequests.removeListener(_onComposeRequest);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The default app or a permission may have changed in Android's
      // settings, and texts may have arrived meanwhile.
      ref.invalidate(defaultSmsAppProvider);
      _platform.changes.value++;
      // Private messages that waited while the app was away.
      final ChatService chat = ref.read(chatServiceProvider.notifier);
      chat.fetch().ignore();
      chat.resumed();
    }
  }

  /// A message notification was tapped: its conversation opens.
  Future<void> _onThreadRequest() async {
    final ThreadRequest? request = await _platform.consumeThread();
    if (request == null || !mounted) return;
    final NavigatorState navigator = Navigator.of(context);
    navigator.popUntil((Route<dynamic> r) => r.isFirst);
    if (request.chatNumber) {
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => ChatFindNumberPage(number: request.address),
        ),
      );
      return;
    }
    if (request.chat) {
      await navigator.push(
        MaterialPageRoute<void>(builder: (_) => const ChatListPage()),
      );
      return;
    }
    if (request.private) {
      // Its notification named nobody: the private conversations open.
      await navigator.push(
        MaterialPageRoute<void>(builder: (_) => const PrivatePage()),
      );
      return;
    }
    final int? threadId = request.threadId;
    if (threadId == null) return;
    // The notification names who wrote; a group is more people than that.
    List<String> people = const <String>[];
    try {
      people = await _platform.addressesOf(threadId);
    } on Object {
      // Not known: the writer alone.
    }
    if (!mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ThreadPage(
          threadId: threadId,
          addresses: people.isNotEmpty
              ? people
              : <String>[if (request.address.isNotEmpty) request.address],
        ),
      ),
    );
  }

  /// Another app asked to write a text: to a number, or with a text to
  /// send to someone still to pick.
  Future<void> _onComposeRequest() async {
    final ComposeRequest? request = await _platform.consumeCompose();
    if (request == null || !mounted) return;
    final NavigatorState navigator = Navigator.of(context);
    navigator.popUntil((Route<dynamic> r) => r.isFirst);
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => request.address.isEmpty
            ? NewMessagePage(initialBody: request.body)
            : conversationPage(ref.read(privateProvider), <String>[
                request.address,
              ], initialBody: request.body),
      ),
    );
  }

  String? _sentNames;

  /// The names from ZT Contacts, for message notifications.
  void _syncNames() {
    final bool keep = ref.read(lockedNamesProvider);
    // Wait for the address book, so a half-loaded state never wipes the
    // names kept for locked notifications. Turning the setting off wipes
    // them at once.
    if (keep && !ref.read(contactsProvider).hasValue) return;
    final Map<String, String> names = ref
        .read(contactDirectoryProvider)
        .namesByKey;
    final String sent =
        '$keep|${names.length}|${Object.hashAll(<Object>[
          for (final MapEntry<String, String> e in names.entries) ...<Object>[e.key, e.value],
        ])}';
    if (sent == _sentNames) return;
    _sentNames = sent;
    _platform.setNames(names, keep: keep).ignore();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<List<Contact>>>(
      contactsProvider,
      (_, _) => _syncNames(),
    );
    ref.listen(lockedNamesProvider, (_, _) => _syncNames());
    return const HomePage();
  }
}
