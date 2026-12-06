import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_messages/app/auth_providers.dart';
import 'package:zerotrust_messages/app/email_links.dart';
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

/// Routes between the shared account screens and the conversations.
///
/// Signed out: sign in or create an account. Signed in but locked (cold
/// start, auto-lock): unlock with the account password or biometrics. A new
/// recovery key is always shown, and confirmed, before the vault opens.
///
/// Texts still arrive, notify and can be answered from the notification
/// while this screen is locked or the app is closed: that part runs in
/// Android code and needs no account (see SmsReceiver.kt).
class AppGate extends ConsumerStatefulWidget {
  const AppGate({super.key});

  @override
  ConsumerState<AppGate> createState() => _AppGateState();
}

class _AppGateState extends ConsumerState<AppGate> with WidgetsBindingObserver {
  /// Stays on the sign-in screen until it hands back a result, even though
  /// Supabase reports the session a moment earlier.
  late bool _signingIn = ref.read(currentUserProvider) == null;
  UnlockResult? _awaitingRecoveryKey;

  late final SmsPlatform _platform = ref.read(smsPlatformProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _platform.listen();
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
  /// messages are received while the app is unlocked.
  void _chatUnlocked() {
    ref
        .read(chatKeysProvider.notifier)
        .unlocked()
        .whenComplete(() => ref.read(chatServiceProvider.notifier).update())
        .ignore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A key still waiting behind the recovery-key screen is zeroed when the
  /// app leaves the foreground, so coming back asks for the password.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      final UnlockResult? pending = _awaitingRecoveryKey;
      if (pending != null) {
        pending.dek.fillRange(0, pending.dek.length, 0);
        setState(() => _awaitingRecoveryKey = null);
      }
    }
  }

  Future<void> _onUnlocked(UnlockResult result) async {
    // Messages reads the address book ZT Contacts keeps in the same
    // account, so it also derives the Contacts key while it holds the
    // account key.
    await ref.read(contactsKeyProvider.notifier).deriveFrom(result.dek);
    if (!mounted) return;
    if (result.newRecoveryKey != null) {
      setState(() {
        _signingIn = false;
        _awaitingRecoveryKey = result;
      });
      return;
    }
    setState(() => _signingIn = false);
    ref
        .read(vaultControllerProvider.notifier)
        .unlock(result.dek, legacyDek: result.legacyDek);
  }

  void _forgotPassword() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          ZtForgotPasswordScreen(redirectTo: EmailLinks.passwordReset),
    ),
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(vaultControllerProvider, (VaultState? before, VaultState next) {
      if (next is VaultLocked) {
        // Don't leave a conversation open over a locked vault, and drop
        // the names held in memory for notifications.
        Navigator.of(context).popUntil((Route<dynamic> r) => r.isFirst);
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
        // account's items.
        ref.read(privateProvider.notifier).unlocked().ignore();
        // Private chat, when it is on: this phone's keys check in, and
        // messages are received.
        _chatUnlocked();
      }
    });
    ref.listen(currentUserProvider, (_, user) {
      if (user == null) {
        // The names kept for locked notifications go with the account.
        _platform.clearNames().ignore();
        ref.read(vaultControllerProvider.notifier).lock();
        setState(() => _signingIn = true);
      }
    });

    final UnlockResult? pending = _awaitingRecoveryKey;
    if (pending != null) {
      return ZtRecoveryKeyScreen(
        recoveryKey: pending.newRecoveryKey!,
        onDone: () {
          setState(() => _awaitingRecoveryKey = null);
          ref
              .read(vaultControllerProvider.notifier)
              .unlock(pending.dek, legacyDek: pending.legacyDek);
        },
      );
    }

    if (ref.watch(passwordRecoveryProvider)) {
      return ZtResetPasswordScreen(
        onUnlocked: (UnlockResult result) {
          ref.read(passwordRecoveryProvider.notifier).done();
          _onUnlocked(result);
        },
      );
    }

    final user = ref.watch(currentUserProvider);
    if (user == null || _signingIn) {
      return ZtSignInScreen(
        emailRedirectTo: EmailLinks.confirmed,
        onUnlocked: _onUnlocked,
        onForgotPassword: _forgotPassword,
      );
    }

    if (ref.watch(vaultControllerProvider) is VaultLocked) {
      return ZtUnlockScreen(
        email: user.email,
        onUnlocked: _onUnlocked,
        onSignOut: () => ref.read(accountServiceProvider).signOut(),
        onForgotPassword: _forgotPassword,
      );
    }

    // Touches count as activity for auto-lock: see ZeroTrustMessagesApp.
    return const _MessagesHome();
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
