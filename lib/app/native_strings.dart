import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../sms/sms.dart';

/// The words Android shows for ZT Messages outside the app (message
/// notifications and their channel names), in the language picked in
/// settings. Keys match the NativeStrings.get calls in the Android code.
Map<String, String> nativeStrings(AppL10n l) => <String, String>{
  'nativeMessagesChannel': l.nativeMessagesChannel,
  'nativeNotSentChannel': l.nativeNotSentChannel,
  'nativeNewMessage': l.nativeNewMessage,
  'nativeReply': l.nativeReply,
  'nativeMarkAsRead': l.markAsRead,
  'nativeYou': l.you,
  'nativeNotSent': l.nativeNotSent,
  'nativeNotSentTo': l.nativeNotSentTo,
  'nativeMmsWaiting': l.nativeMmsWaiting,
  'nativePictureMessage': l.pictureMessage,
  'nativeUnknownSender': l.unknownSender,
  'nativeScheduledMissed': l.nativeScheduledMissed,
  'nativeScheduledMissedTo': l.nativeScheduledMissedTo,
  'nativePrivateMessage': l.nativePrivateMessage,
  'nativePrivateNotSent': l.nativePrivateNotSent,
  'nativePrivateOpen': l.nativePrivateOpen,
  'nativeCopyCode': l.nativeCopyCode,
  'nativeCodeCopied': l.codeCopied,
  'nativeQuickReplies': l.quickRepliesDefault,
  'nativeOpenApp': l.bubbleOpen,
  'nativeSend': l.send,
  'nativeTextMessage': l.textMessage,
  'nativeWebLinkChannel': l.webLink,
  'nativeWebLinkTitle': l.nativeWebLinkTitle,
  'nativeWebLinkText': l.nativeWebLinkText,
};

/// Sends [nativeStrings] to Android whenever the app's language changes.
class NativeStringsSync extends ConsumerStatefulWidget {
  const NativeStringsSync({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<NativeStringsSync> createState() => _NativeStringsSyncState();
}

class _NativeStringsSyncState extends ConsumerState<NativeStringsSync> {
  String? _sent;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final AppL10n l = AppL10n.of(context);
    if (l.localeName == _sent) return;
    _sent = l.localeName;
    ref.read(smsPlatformProvider).setNativeStrings(nativeStrings(l)).ignore();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
