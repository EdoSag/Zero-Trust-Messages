import 'package:flutter/foundation.dart';

import 'chat_invite.dart';

/// Private-chat invites that reach the app as links
/// (https://zerotrust.bz/join/messages#zc1…): Android opens them here
/// (App Links: the intent filter in AndroidManifest.xml and the website's
/// /.well-known/assetlinks.json), and the core's link listener
/// (`ZtEmailLinks`, started by `ztRunApp`) hands them to [take]. The link
/// waits in [pending] until the conversation list is on screen (after
/// unlocking), which opens it.
abstract final class ChatInviteLinks {
  static final ValueNotifier<String?> pending = ValueNotifier<String?>(null);

  /// Takes [uri] when it is a chat invite (a link handler for
  /// `ZtEmailLinks`). False for anything else.
  static bool take(Uri uri) {
    if (uri.host != 'zerotrust.bz' || !uri.path.startsWith('/join/messages')) {
      return false;
    }
    final String link = uri.toString();
    if (ChatInviteLink.isInvite(link)) pending.value = link;
    return true;
  }

  /// The waiting invite, once: null when there is none.
  static String? claim() {
    final String? link = pending.value;
    pending.value = null;
    return link;
  }
}
