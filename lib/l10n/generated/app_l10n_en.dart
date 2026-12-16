// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_l10n.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppL10nEn extends AppL10n {
  AppL10nEn([String locale = 'en']) : super(locale);

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get copy => 'Copy';

  @override
  String get settings => 'Settings';

  @override
  String get today => 'Today';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get allow => 'Allow';

  @override
  String get setAsDefault => 'Set as default';

  @override
  String get clearSearch => 'Clear search';

  @override
  String get searchMessages => 'Search messages';

  @override
  String get newMessage => 'New message';

  @override
  String get makeDefault =>
      'Make ZT Messages your Messages app to get and send texts here.';

  @override
  String get makeDefaultNote =>
      'Good to know: Android\'s chat features (RCS) only work in Google Messages.';

  @override
  String get notificationsOff =>
      'Notifications for ZT Messages are off, so new texts arrive without a sound or a banner.';

  @override
  String get showMyMessagesOnly => 'Only show my messages';

  @override
  String get welcomeTitle => 'Your texts, in a private app';

  @override
  String get welcomeBody =>
      'ZT Messages shows the texts already on this phone and, as your Messages app, gets and sends new ones. Texts stay in Android\'s own message store, so nothing is lost if you switch back.';

  @override
  String get noMessagesYet =>
      'No messages yet.\nTexts you send and get show up here.';

  @override
  String noMessagesMatch(String query) {
    return 'No messages match \"$query\"';
  }

  @override
  String get couldntReadMessages =>
      'Couldn\'t read the messages on this phone.';

  @override
  String unreadCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count unread messages',
      one: '1 unread message',
    );
    return '$_temp0';
  }

  @override
  String get markAsRead => 'Mark as read';

  @override
  String get deleteConversation => 'Delete conversation';

  @override
  String deleteConversationQuestion(String name) {
    return 'Delete the conversation with $name?';
  }

  @override
  String get deleteConversationBody =>
      'Its texts are removed from this phone, for every app. This can\'t be undone.';

  @override
  String get needDefaultToChange =>
      'Only the default Messages app can change or delete texts. Set ZT Messages as default first.';

  @override
  String get unknownSender => 'Unknown sender';

  @override
  String get pictureOrGroupMessage => 'Picture or group message';

  @override
  String get you => 'You';

  @override
  String youPrefix(String text) {
    return 'You: $text';
  }

  @override
  String get textMessage => 'Text message';

  @override
  String get send => 'Send';

  @override
  String get sending => 'Sending…';

  @override
  String get notSentTapToRetry => 'Not sent. Tap to try again.';

  @override
  String get couldntSend =>
      'Couldn\'t send. Check that the phone has a SIM and signal.';

  @override
  String get cantReplyToSender => 'This sender can\'t get replies.';

  @override
  String get noTextsHere => 'No texts in this conversation yet.';

  @override
  String get call => 'Call';

  @override
  String get copied => 'Copied';

  @override
  String get deleteMessageQuestion => 'Delete this message?';

  @override
  String get deleteMessageBody =>
      'It is removed from this phone, for every app.';

  @override
  String get nameOrNumber => 'Name or number';

  @override
  String sendTo(String number) {
    return 'Send to $number';
  }

  @override
  String get noContactsMatchTypeNumber =>
      'No contacts match. Type a number to send to.';

  @override
  String get typeNameOrNumber => 'Type a name from ZT Contacts, or a number.';

  @override
  String get defaultMessagesApp => 'Default Messages app';

  @override
  String get defaultMessagesAppOn => 'ZT Messages gets and sends your texts';

  @override
  String get defaultMessagesAppOff =>
      'Another app handles texts. Tap to switch to ZT Messages';

  @override
  String get namesFromContacts => 'Names from ZT Contacts';

  @override
  String namesFromContactsBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count contacts, encrypted on this phone. Edit them in ZT Contacts',
      one: '1 contact, encrypted on this phone. Edit them in ZT Contacts',
    );
    return '$_temp0';
  }

  @override
  String get namesWhileLocked => 'Names on notifications while locked';

  @override
  String get namesWhileLockedBody =>
      'Keeps the names from ZT Contacts on this phone, encrypted, so a new text shows who it\'s from before you unlock. When off, a locked ZT Messages shows the number, or the name from the phone\'s own contacts.';

  @override
  String get notifications => 'Notifications';

  @override
  String get notificationsBody =>
      'Sound, lock screen and more, in Android\'s settings';

  @override
  String simNumber(int slot) {
    return 'SIM $slot';
  }

  @override
  String sendFrom(String sim) {
    return 'Send from $sim';
  }

  @override
  String get sendFromTitle => 'Send from';

  @override
  String get delivered => 'Delivered';

  @override
  String get notDelivered => 'Not delivered';

  @override
  String get deliveryReports => 'Delivery reports';

  @override
  String get deliveryReportsBody =>
      'Asks the network to confirm that each text you send reached the other phone. Works while ZT Messages is the default app. Some carriers don\'t support it.';

  @override
  String get bubbles => 'Bubbles';

  @override
  String get bubblesBody =>
      'Shows a new text as a floating bubble you can open over other apps, and answer there. Android also lists the people you text among ZT Messages\' shortcuts.';

  @override
  String get bubblesBlocked =>
      'Android doesn\'t let ZT Messages show bubbles yet.';

  @override
  String get bubblesSelected =>
      'Android shows bubbles only for the conversations you pick.';

  @override
  String get bubblesAllow => 'Allow';

  @override
  String get bubbleOpen => 'Open';

  @override
  String get more => 'More';

  @override
  String get archived => 'Archived';

  @override
  String get starred => 'Starred';

  @override
  String get pin => 'Pin to top';

  @override
  String get unpin => 'Unpin';

  @override
  String get pinned => 'Pinned';

  @override
  String get archive => 'Archive';

  @override
  String get unarchive => 'Move back to the list';

  @override
  String get mute => 'Mute notifications';

  @override
  String get unmute => 'Turn notifications back on';

  @override
  String get muted => 'Notifications muted';

  @override
  String get star => 'Star';

  @override
  String get unstar => 'Remove star';

  @override
  String get starredText => 'Starred';

  @override
  String get noArchived =>
      'No archived conversations.\nAn archived conversation comes back to the list when a new text arrives in it.';

  @override
  String get noStarred =>
      'No starred messages.\nPress and hold a text to star it.';

  @override
  String get conversations => 'Conversations';

  @override
  String get messages => 'Messages';

  @override
  String get showingOlder => 'Showing older messages';

  @override
  String get latest => 'Go to newest';

  @override
  String get picture => 'Picture';

  @override
  String get pictureCantShow => 'This picture can\'t be shown.';

  @override
  String get video => 'Video';

  @override
  String get sound => 'Sound';

  @override
  String get contactCard => 'Contact card';

  @override
  String get file => 'File';

  @override
  String get noAppToOpen => 'No app on this phone can open this file.';

  @override
  String get notDownloaded => 'A picture message is waiting to be downloaded.';

  @override
  String get attachPicture => 'Attach a picture, video or file';

  @override
  String get removePicture => 'Remove the picture';

  @override
  String get pictureUnreadable => 'This file can\'t be read as a picture.';

  @override
  String get attachVideo => 'Video';

  @override
  String get attachVideoHint =>
      'Made smaller on your phone so it fits a picture message. Only short clips fit.';

  @override
  String get attachFile => 'File';

  @override
  String get attachFileHint => 'Only small files fit a picture message.';

  @override
  String get fileUnreadable => 'This file can\'t be read.';

  @override
  String fileTooBig(String size) {
    return 'This file is too big for a picture message. At most $size fits.';
  }

  @override
  String videoTooBig(String size) {
    return 'This video couldn\'t be made small enough. At most $size fits.';
  }

  @override
  String videoTooLong(int seconds) {
    return 'This video is too long for a picture message. About $seconds seconds fit.';
  }

  @override
  String get makingVideoSmaller => 'Making the video smaller…';

  @override
  String get pictureNeedsDefault =>
      'To send a picture, make ZT Messages your default Messages app.';

  @override
  String get couldntSendPicture =>
      'Couldn\'t send the picture. Check that mobile data is on, then try again.';

  @override
  String get voiceNeedsDefault =>
      'To send a voice message, make ZT Messages your default Messages app.';

  @override
  String get couldntSendVoice =>
      'Couldn\'t send the voice message. Check that mobile data is on, then try again.';

  @override
  String get recordVoiceMessage => 'Record a voice message';

  @override
  String get playSound => 'Play';

  @override
  String get stopSound => 'Stop';

  @override
  String get download => 'Download';

  @override
  String get downloading => 'Downloading…';

  @override
  String get downloadFailed =>
      'Couldn\'t download this picture message. Check that mobile data is on, then try again.';

  @override
  String get pictureMessage => 'Picture message';

  @override
  String get notSent => 'Not sent';

  @override
  String peopleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count people',
      one: '1 person',
    );
    return '$_temp0';
  }

  @override
  String get groupPeople => 'People in this conversation';

  @override
  String get groupNeedsDefault =>
      'To write to a group, make ZT Messages your default Messages app.';

  @override
  String get groupNeedsNumber =>
      'ZT Messages doesn\'t know your number, so answers may show up outside this group. Add it in Settings.';

  @override
  String get continueLabel => 'Continue';

  @override
  String get removePerson => 'Remove';

  @override
  String get addToGroup => 'Add to a group message';

  @override
  String get addMorePeople => 'Add more people, then tap Continue.';

  @override
  String get yourNumber => 'Your number';

  @override
  String yourNumberOnSim(String sim) {
    return 'Your number on $sim';
  }

  @override
  String get yourNumberMissing =>
      'The SIM doesn\'t say its number. Tap to type it, so group messages land in the right conversation. It stays on this phone.';

  @override
  String yourNumberFromSim(String number) {
    return '$number, read from the SIM. It stays on this phone and tells you apart from the others in a group message.';
  }

  @override
  String yourNumberTyped(String number) {
    return '$number, typed by you. It stays on this phone and tells you apart from the others in a group message. Tap to change.';
  }

  @override
  String get yourNumberWhy =>
      'A group message lists everyone it went to, you included. Your number lets ZT Messages tell you apart from the others. It stays on this phone.';

  @override
  String get save => 'Save';

  @override
  String get notAPhoneNumber => 'That doesn\'t look like a phone number.';

  @override
  String get nativeMessagesChannel => 'Messages';

  @override
  String get nativeNotSentChannel => 'Messages not sent';

  @override
  String get nativeNewMessage => 'New message';

  @override
  String get nativeReply => 'Reply';

  @override
  String get nativeNotSent => 'Message not sent';

  @override
  String get nativeNotSentTo => 'To %s. Tap to try again.';

  @override
  String get nativeMmsWaiting =>
      'A picture message is waiting. Open the conversation to download it.';

  @override
  String get scheduleSend => 'Send later';

  @override
  String get scheduleTitle => 'When should it go out?';

  @override
  String get in1Hour => 'In 1 hour';

  @override
  String get tonight => 'Tonight';

  @override
  String get tomorrowMorning => 'Tomorrow morning';

  @override
  String get pickDateAndTime => 'Pick date and time';

  @override
  String get scheduleNote =>
      'It waits on this phone and goes out at its time, also while ZT Messages is locked.';

  @override
  String get scheduleMayBeLate => 'May be a few minutes late';

  @override
  String get scheduleMayBeLateBody =>
      'Tap to allow \"Alarms & reminders\" for exact times';

  @override
  String get scheduleWriteFirst =>
      'Write the message first, then pick when it goes out.';

  @override
  String get scheduleNoPictures =>
      'A picture can\'t be sent later yet. Remove it, or send it now.';

  @override
  String get scheduleInFuture => 'Pick a time that hasn\'t passed yet.';

  @override
  String get couldntSchedule => 'Couldn\'t keep the message for later.';

  @override
  String whenToday(String time) {
    return 'today at $time';
  }

  @override
  String whenTomorrow(String time) {
    return 'tomorrow at $time';
  }

  @override
  String whenDay(String day, String time) {
    return '$day at $time';
  }

  @override
  String scheduledFor(String when) {
    return 'Goes out $when';
  }

  @override
  String get scheduledMissed =>
      'Not sent: the phone was off at its time. Tap to send or delete.';

  @override
  String get scheduledFailed =>
      'Couldn\'t be sent at its time. Tap to try again.';

  @override
  String get sendNow => 'Send now';

  @override
  String get changeTime => 'Change time';

  @override
  String get editText => 'Edit text';

  @override
  String get scheduled => 'Scheduled';

  @override
  String get noScheduled =>
      'No messages waiting to go out. To send one later, write it and tap the clock.';

  @override
  String get exactSchedulingTitle => 'Scheduled messages on the minute';

  @override
  String get exactSchedulingBody =>
      'Android can send a scheduled message a few minutes late. Tap to allow \"Alarms & reminders\" for ZT Messages.';

  @override
  String get nativeScheduledMissed => 'Scheduled message not sent';

  @override
  String get nativeScheduledMissedTo =>
      'To %s. The phone was off at its time. Tap to send it now or delete it.';

  @override
  String get backup => 'Backup';

  @override
  String get backupRowOff => 'Off. Your texts are only on this phone';

  @override
  String get backupRowOn =>
      'On. Your texts are kept in your account, encrypted';

  @override
  String get backupSwitch => 'Back up texts to my account';

  @override
  String get backupSwitchBody =>
      'Your texts are encrypted on this phone with your account\'s key before they are sent, so nobody else can read them, not even us. Picture and group messages aren\'t backed up yet.';

  @override
  String get backupWhileOpen =>
      'The backup runs while ZT Messages is open and unlocked.';

  @override
  String get backupNow => 'Back up now';

  @override
  String get backupRunning => 'Backing up…';

  @override
  String backupRunningCount(int done, int total) {
    return 'Backing up… $done of $total conversations';
  }

  @override
  String get backupUpToDate => 'Up to date';

  @override
  String backupHolds(int texts, int conversations) {
    String _temp0 = intl.Intl.pluralLogic(
      texts,
      locale: localeName,
      other: '$texts texts',
      one: '1 text',
    );
    String _temp1 = intl.Intl.pluralLogic(
      conversations,
      locale: localeName,
      other: '$conversations conversations',
      one: '1 conversation',
    );
    return '$_temp0 in $_temp1';
  }

  @override
  String get backupNotYet => 'Nothing backed up yet.';

  @override
  String backupLast(String when) {
    return 'Last backed up $when';
  }

  @override
  String get backupOffline =>
      'Couldn\'t reach your account. The backup goes on when it can.';

  @override
  String get backupStorageFull =>
      'Your account\'s storage is full. New texts aren\'t backed up until there is room.';

  @override
  String get backupFailed =>
      'The backup couldn\'t finish. It tries again when your texts change or the app opens.';

  @override
  String get backupCantRead =>
      'ZT Messages isn\'t allowed to read texts on this phone yet.';

  @override
  String get backupDeletedElsewhere =>
      'This phone\'s backup was deleted from another device, so the backup was turned off here.';

  @override
  String get backupsInAccount => 'Backups in your account';

  @override
  String get noBackups => 'No backups in your account yet.';

  @override
  String get thisPhone => 'This phone';

  @override
  String get backupUnnamed => 'A phone';

  @override
  String get restoreBackup => 'Bring these texts back to this phone';

  @override
  String get restoreBackupBody =>
      'Texts that are already here aren\'t added twice.';

  @override
  String get deleteBackup => 'Delete this backup';

  @override
  String get deleteBackupQuestion => 'Delete this backup?';

  @override
  String get deleteBackupBody =>
      'It is removed from your account. The texts on your phones stay where they are.';

  @override
  String get deleteOwnBackupBody =>
      'It is removed from your account, and the backup is turned off on this phone. The texts on this phone stay where they are.';

  @override
  String get restoring => 'Bringing texts back…';

  @override
  String restoringCount(int done, int total) {
    return 'Bringing texts back… $done of $total conversations';
  }

  @override
  String restored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count texts brought back.',
      one: '1 text brought back.',
      zero: 'Every text in this backup is already on this phone.',
    );
    return '$_temp0';
  }

  @override
  String get restoreNeedsDefault =>
      'Only the default Messages app can add texts. Set ZT Messages as default first.';

  @override
  String get restoreFailed => 'The texts couldn\'t be brought back.';

  @override
  String get backupDeleted => 'Backup deleted.';

  @override
  String get backupDeletedLater =>
      'Deleted on this phone. It leaves your account when this page is opened with a connection.';

  @override
  String get private => 'Private';

  @override
  String get makePrivate => 'Make private';

  @override
  String makePrivateQuestion(String name) {
    return 'Make the conversation with $name private?';
  }

  @override
  String get makePrivateBody =>
      'Its texts move out of the phone\'s message store, where other apps can read them, into your Zero-Trust account, encrypted so that only you can read them. You find them under Private, behind the app\'s lock, and notifications no longer show who wrote or what.\n\nYour carrier and the other person still have these messages. Picture and group messages stay where they are.';

  @override
  String get movingTexts => 'Moving texts…';

  @override
  String movingTextsCount(int count) {
    return 'Moving texts… $count';
  }

  @override
  String get privateOfflineNothing =>
      'Couldn\'t reach your account. Nothing was changed.';

  @override
  String get privateFullNothing =>
      'Your account\'s storage is full. Nothing was changed.';

  @override
  String get privateTooManyPhones =>
      'Your account already has private conversations on 16 phones.';

  @override
  String get privateFailed => 'That didn\'t work. Nothing was lost. Try again.';

  @override
  String get privateEmpty => 'No private conversations';

  @override
  String get privateEmptyBody =>
      'Open a conversation and choose \"Make private\" from its menu. Its texts are then kept encrypted in your Zero-Trust account, and not in the phone\'s message store.';

  @override
  String get privateLimits =>
      'Your carrier and the other person still have these messages. Picture and group messages are not private yet.';

  @override
  String get privateOffline =>
      'Couldn\'t reach your account. New private texts wait on this phone.';

  @override
  String get privateStorageFull =>
      'Your account\'s storage is full. New private texts stay on this phone only until there is room.';

  @override
  String get makeNotPrivate => 'Make not private';

  @override
  String makeNotPrivateQuestion(String name) {
    return 'Make the conversation with $name not private?';
  }

  @override
  String get makeNotPrivateBody =>
      'Its texts go back into this phone\'s message store, where other apps can read them, and leave your account.';

  @override
  String get privateBanner => 'Texts with this person are private.';

  @override
  String get openPrivate => 'Open';

  @override
  String get deletePrivateBody =>
      'Its texts are deleted from your account, on all your phones. This can\'t be undone. New texts stay private.';

  @override
  String get privateNeedsDefault =>
      'Only the default Messages app can keep a conversation private. Set ZT Messages as default first.';

  @override
  String get privateWriteNeedsDefault =>
      'Set ZT Messages as the default Messages app to write here.';

  @override
  String get noPrivateTexts => 'No texts yet.';

  @override
  String get nativePrivateMessage => 'New private message';

  @override
  String get nativePrivateNotSent => 'A private message wasn\'t sent';

  @override
  String get nativePrivateOpen => 'Open ZT Messages to see it.';

  @override
  String get block => 'Block';

  @override
  String get unblock => 'Unblock';

  @override
  String blockQuestion(String name) {
    return 'Block $name?';
  }

  @override
  String get blockBody =>
      'Their texts will arrive without a notification, under Spam and blocked. Android keeps one list of blocked numbers for the whole phone, so their calls are blocked too.';

  @override
  String get blockDeleteToo => 'Delete this conversation too';

  @override
  String get blockedNow => 'Blocked. Their texts are under Spam and blocked.';

  @override
  String get unblockedNow => 'Unblocked.';

  @override
  String get couldntBlock =>
      'Android didn\'t change the list of blocked numbers.';

  @override
  String get needDefaultToBlock =>
      'Only the default Messages app can block numbers. Set ZT Messages as default first.';

  @override
  String get blockedBanner =>
      'You blocked this sender. New texts arrive here without a notification.';

  @override
  String get spamBanner =>
      'One of your rules caught a text here. New texts arrive without a notification.';

  @override
  String get notSpam => 'Not spam';

  @override
  String get spamAndBlocked => 'Spam and blocked';

  @override
  String get noSpam =>
      'Nothing here.\nTexts from blocked numbers and texts your rules catch are kept here, without a notification. Nothing is deleted.';

  @override
  String get spamProtection => 'Spam protection';

  @override
  String get spamProtectionBody =>
      'Unknown senders, your own rules and blocked numbers. All on this phone.';

  @override
  String get unknownApart => 'Keep unknown senders apart';

  @override
  String get unknownApartBody =>
      'Conversations with people who aren\'t in your contacts get a list of their own. They still notify you.';

  @override
  String get unknownSenders => 'Unknown senders';

  @override
  String unknownSendersCount(int count) {
    return 'Unknown senders · $count';
  }

  @override
  String get noUnknownSenders => 'No conversations with unknown senders.';

  @override
  String get blockedNumbers => 'Blocked numbers';

  @override
  String get blockedNumbersBody =>
      'The phone\'s own list, shared with the Phone app.';

  @override
  String get spamRules => 'Your rules';

  @override
  String get spamRulesBody =>
      'A text a rule catches arrives without a notification and is kept under Spam and blocked. Nothing is deleted, and nothing about your texts leaves this phone. A rule never catches your contacts, people you wrote to, or senders you marked as not spam.';

  @override
  String get ruleNames => 'Senders that are a name';

  @override
  String get ruleNamesBody =>
      'Like \"MyBank\" instead of a number. Banks, couriers and login codes often come this way.';

  @override
  String get ruleShortCodes => 'Short numbers';

  @override
  String get ruleShortCodesBody =>
      'Senders with up to six digits. Login codes and service notices often come this way.';

  @override
  String get ruleAbroad => 'Numbers from abroad';

  @override
  String ruleAbroadBody(String code) {
    return 'Numbers with another country code than yours ($code).';
  }

  @override
  String get ruleAbroadNeedsNumber =>
      'For this the app needs your own number with its country code. Type it in Settings, under Your number.';

  @override
  String get ruleWords => 'Words';

  @override
  String get ruleWordsBody => 'A text with one of these words in it is caught.';

  @override
  String get ruleWordHint => 'A word or a phrase';

  @override
  String get add => 'Add';

  @override
  String get remove => 'Remove';

  @override
  String get allowedSenders => 'Not spam';

  @override
  String get allowedSendersBody =>
      'Senders you marked as not spam. No rule catches them.';

  @override
  String get linkFromUnknown => 'Link from an unknown sender';

  @override
  String get showLink => 'Show link';

  @override
  String copyCode(String code) {
    return 'Copy $code';
  }

  @override
  String get codeCopied => 'Code copied';

  @override
  String get nativeCopyCode => 'Copy %s';

  @override
  String get kindAll => 'All';

  @override
  String get kindPersonal => 'Personal';

  @override
  String get kindTransactions => 'Transactions';

  @override
  String get kindCodes => 'Codes';

  @override
  String get kindOffers => 'Offers';

  @override
  String get nothingOfKind => 'No conversations of this kind.';

  @override
  String get sortByKind => 'Sort conversations by kind';

  @override
  String get sortByKindBody =>
      'Adds tabs above the list: Personal, Transactions, Codes and Offers. Decided on this phone, by the newest text of each conversation.';

  @override
  String get deleteCodes => 'Delete one-time codes after a day';

  @override
  String get deleteCodesBody =>
      'A text with a one-time code is deleted 24 hours after it arrives, unless you starred it. Only codes that arrive from now on, and only while ZT Messages is the default app.';

  @override
  String get privateChat => 'Private chat';

  @override
  String get privateChatOn => 'On for this phone';

  @override
  String get privateChatOff => 'Off';

  @override
  String get privateChatIntro =>
      'Private chat carries messages between Zero-Trust users end to end encrypted, over the internet instead of as texts, with the Signal protocol. To start one, send someone your invite (a link or QR code), or use theirs.';

  @override
  String get privateChatSwitch => 'Private chat on this phone';

  @override
  String get privateChatSwitchBody =>
      'Makes this phone\'s chat keys and lists their public halves under your account, so people can start a private conversation with you. The private halves never leave this phone.';

  @override
  String chatKeysListed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'This phone\'s keys are listed. $count one-time keys are waiting to be used.',
      one:
          'This phone\'s keys are listed. 1 one-time key is waiting to be used.',
    );
    return '$_temp0';
  }

  @override
  String get chatKeysNotListed =>
      'The keys are on this phone but not listed under your account yet.';

  @override
  String get chatTryAgain => 'Try again';

  @override
  String get chatProblemOffline =>
      'Couldn\'t reach your account. Check the connection and try again.';

  @override
  String get chatProblemNotSetUp =>
      'Private chat isn\'t open for accounts yet. Try again after the next update.';

  @override
  String get chatProblemTooManyDevices =>
      'Private chat is on five phones of this account already. Turn it off on one of them first.';

  @override
  String get chatProblemPhone => 'Private chat couldn\'t start on this phone.';

  @override
  String get chatTurnOffTitle => 'Turn private chat off?';

  @override
  String get chatTurnOffBody =>
      'This phone\'s chat keys are deleted and taken off your account\'s list. Nobody can start a private conversation with this phone until you turn it on again, and it gets new keys then.';

  @override
  String get chatTurnOff => 'Turn off';

  @override
  String get chatWhatServerKeeps =>
      'What the server keeps for this: the public keys, which account and phone they belong to, and when the phone last checked in. It can\'t read a message with them.';

  @override
  String get privateChats => 'Private chats';

  @override
  String privateChatsNew(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new',
      one: '1 new',
    );
    return '$_temp0';
  }

  @override
  String get privateChatEncrypted => 'Private chat · end-to-end encrypted';

  @override
  String get ztUser => 'ZT user';

  @override
  String get chatNoneYet => 'No private chats yet';

  @override
  String get chatNoneYetBody =>
      'Private chats go between people who use ZT Messages with private chat on. To start one, tap New chat and send your invite, or use someone else\'s. Messages travel over the internet, encrypted on this phone, and only the other person\'s phones can open them.';

  @override
  String get chatNeedsNewer =>
      'This message needs a newer version of ZT Messages.';

  @override
  String get chatKeyChanged =>
      'This came from a new account key for this person. Compare keys with them before you trust it.';

  @override
  String get chatNotRunning =>
      'Private chat is off on this phone, or the app is locked.';

  @override
  String get chatWriteHint => 'Private message';

  @override
  String get chatTooLong => 'This message is too long.';

  @override
  String get chatProblemNoPrivateChat =>
      'They don\'t use private chat (any more).';

  @override
  String get chatProblemIdentityChanged =>
      'Their account key changed, so nothing was sent. Compare keys with them first.';

  @override
  String get chatProblemTooMany =>
      'Too many messages right now. Try again later.';

  @override
  String get chatProblemNotOn => 'Private chat is off on this phone.';

  @override
  String get chatProblemFailed => 'No connection.';

  @override
  String chatYou(String text) {
    return 'You: $text';
  }

  @override
  String get chatNewChat => 'New chat';

  @override
  String get chatMyInvite => 'Show my invite';

  @override
  String get chatMyInviteHint =>
      'A link or QR code others use to write to you privately';

  @override
  String get chatUseInvite => 'Use an invite';

  @override
  String get chatUseInviteHint =>
      'Paste someone\'s invite link, or scan their QR code.';

  @override
  String get chatInviteTitle => 'My invite';

  @override
  String get chatInviteName => 'Your name in the invite';

  @override
  String get chatInviteNameHint =>
      'Optional. Whoever opens the invite sees it.';

  @override
  String get chatInviteQr => 'Your invite as a QR code';

  @override
  String get chatInviteCopy => 'Copy link';

  @override
  String get chatInviteCopied => 'Link copied';

  @override
  String get chatInviteSend => 'Send link';

  @override
  String chatInviteMessage(String link) {
    return 'Write to me privately in ZT Messages: $link';
  }

  @override
  String get chatInviteExplain =>
      'Whoever opens this link or scans this code can write to you privately in ZT Messages. It carries your account\'s key, so their chat with you is checked from the first message. Send it only to people you want to hear from.';

  @override
  String get chatInviteLink => 'Invite link';

  @override
  String get chatScanQr => 'Scan QR code';

  @override
  String chatInviteFrom(String name) {
    return 'Invite from $name';
  }

  @override
  String get chatStartChat => 'Start chat';

  @override
  String get chatInviteInvalid =>
      'This isn\'t a ZT Messages invite. Check that the whole link was copied.';

  @override
  String get chatInviteOwn =>
      'This is your own invite. Send it to the person you want to chat with.';

  @override
  String get chatInviteNoChat =>
      'They don\'t have private chat on right now. Ask them to turn it on in ZT Messages, then try again.';

  @override
  String get chatInviteKeysDiffer =>
      'The key the server has for them doesn\'t match this invite, so the chat wasn\'t started. Ask them for a new invite, in person if you can.';

  @override
  String get chatInviteFailed =>
      'Couldn\'t check the invite. Check the connection and try again.';

  @override
  String get chatVerified => 'Key checked with their invite';

  @override
  String get chatVerifiedEncrypted => 'Private chat · key checked';

  @override
  String get chatRename => 'Name';

  @override
  String get chatRenameTitle => 'What to call them';

  @override
  String get chatFindMe => 'Let people find me by my number';

  @override
  String get chatFindMeOn =>
      'On: people who have your number can start a private chat';

  @override
  String get chatFindMeOff => 'Off: only people with your invite can find you';

  @override
  String get chatFindMeIntro =>
      'Turn this on so people who already have your phone number can find you in private chat, without an invite. We text you a one-time code to check the number is yours.';

  @override
  String get chatFindMeNumber => 'Phone number';

  @override
  String get chatFindMeSend => 'Text me a code';

  @override
  String chatFindMeCodeSent(String number) {
    return 'We texted a code to $number. It works for 10 minutes.';
  }

  @override
  String get chatFindMeCode => 'Code';

  @override
  String get chatFindMeCheck => 'Check the code';

  @override
  String get chatFindMeOtherNumber => 'Use another number';

  @override
  String get chatFindMeListed =>
      'People who have your number can find you in private chat. Your messages stay end-to-end encrypted either way.';

  @override
  String get chatFindMeStop => 'Stop and delete my number';

  @override
  String get chatFindMeLimits =>
      'What this means: Zero Trust keeps a scrambled form of your number (a keyed hash), never the number itself. Phone numbers are few, so anyone who also got our secret key could work the number back out; it guards against a stolen copy of the table, not against us. Twilio, the company that texts the code, sees your number when it sends it. Anyone who has your number can see that you use private chat. Codes go to Israeli numbers only for now, at most 3 a day. Stopping deletes the scrambled number at once.';

  @override
  String get chatFindNumber => 'Find by phone number';

  @override
  String get chatFindNumberHint =>
      'For people who let others find them by number';

  @override
  String get chatFindNumberIntro =>
      'Type their number. You find them only if they turned on \"Let people find me by my number\"; if not, send them your invite instead. Up to 200 lookups a day, together with Find my ZT Contacts.';

  @override
  String get chatFindNumberGo => 'Find';

  @override
  String get chatFindNumberNone =>
      'Nobody with that number lets others find them yet. Send them your invite instead.';

  @override
  String get chatFindNotSetUp =>
      'Finding people by number isn\'t set up on the server yet.';

  @override
  String get chatFindBadNumber => 'That doesn\'t look like a phone number.';

  @override
  String get chatFindNotAllowed => 'Codes go to Israeli numbers only, for now.';

  @override
  String get chatFindTooMany => 'That\'s today\'s limit. Try again tomorrow.';

  @override
  String get chatFindWrongCode =>
      'That code is wrong or ran out. Check it, or ask for a new one.';

  @override
  String get chatFindFailed =>
      'Couldn\'t reach the server. Check the connection and try again.';

  @override
  String get chatReply => 'Reply';

  @override
  String get chatEdit => 'Edit';

  @override
  String get chatEditing => 'Editing message';

  @override
  String get chatEdited => 'edited';

  @override
  String get chatDeleteForEveryone => 'Delete for everyone';

  @override
  String get chatDeleteForMe => 'Delete for me';

  @override
  String get chatDeleteEveryoneTitle => 'Delete for everyone?';

  @override
  String get chatDeleteEveryoneBody =>
      'It goes from their phones too. They\'ll see that a message was deleted.';

  @override
  String get chatDeleteMeTitle => 'Delete for you?';

  @override
  String get chatDeleteMeBody =>
      'It goes from your phones only. They keep their copy.';

  @override
  String get chatDeleted => 'This message was deleted';

  @override
  String get chatTyping => 'typing…';

  @override
  String chatReplyingTo(String name) {
    return 'Replying to $name';
  }

  @override
  String get chatYouName => 'You';

  @override
  String get chatChangeFailed =>
      'Couldn\'t send that. Check the connection and try again.';

  @override
  String get chatTickSent => 'Sent';

  @override
  String get chatTickDelivered => 'Delivered';

  @override
  String get chatTickRead => 'Read';

  @override
  String get chatReadReceipts => 'Read receipts';

  @override
  String get chatReadReceiptsBody =>
      'Let people see when you read their messages. When it\'s off, you don\'t see when they read yours either.';

  @override
  String get chatTypingSetting => 'Typing indicator';

  @override
  String get chatTypingSettingBody =>
      'Let people see when you\'re writing to them. When it\'s off, you don\'t see when they write either.';

  @override
  String get chatCompareKeys => 'Compare keys';

  @override
  String chatCompareIntro(String name) {
    return 'Compare these numbers with $name, in person or on a call you trust, or scan the code on their phone. If they match, your messages go only to them.';
  }

  @override
  String get chatCompareScan => 'Scan their code';

  @override
  String get chatCompareMatch =>
      'The keys match. This chat is marked as checked.';

  @override
  String get chatCompareNoMatch =>
      'These keys don\'t match. Don\'t trust this chat until you\'ve talked to them.';

  @override
  String get chatCompareMarkChecked => 'They match: mark as checked';

  @override
  String get chatCompareChecked => 'You checked this key.';

  @override
  String get chatCompareNoKey =>
      'There\'s no key to compare yet. Try again when you\'re online.';

  @override
  String get chatMarkCheckedTitle => 'Mark as checked?';

  @override
  String get chatMarkCheckedBody =>
      'Only do this if all 60 digits are the same on both phones.';

  @override
  String chatNoteBroken(String name) {
    return 'A message from $name couldn\'t be opened on this phone. Their phone was asked to start over: ask them to send it again.';
  }

  @override
  String chatNoteReset(String name) {
    return '$name\'s phone couldn\'t open a message from you. It works again now: send again anything that didn\'t arrive.';
  }

  @override
  String get chatWake => 'Check for messages while closed';

  @override
  String get chatWakeBody =>
      'About every 15 minutes, this phone asks the server whether a private message waits for it, with a secret that can\'t read anything. The notification names nobody.';

  @override
  String get chatPush => 'Instant, with UnifiedPush';

  @override
  String get chatPushNone =>
      'Install a UnifiedPush app, such as ntfy, to get private messages at once. Google\'s push service is never used.';

  @override
  String chatPushUsing(String name) {
    return 'Using $name. The server sends it an empty push when a message waits.';
  }

  @override
  String get chatPushPick => 'Tap to choose your UnifiedPush app.';

  @override
  String get chatPushOff => 'Don\'t use one';

  @override
  String get chatFindContacts => 'Find my ZT Contacts';

  @override
  String get chatFindContactsBody =>
      'Check which numbers in ZT Contacts belong to people on private chat who let others find them by number. Numbers go to the server hashed. It keeps no list of them, but it could work a number out from its hash. Up to 150 numbers a day.';

  @override
  String get chatContactsTitle => 'Your contacts on private chat';

  @override
  String get chatContactsHint => 'People in ZT Contacts you can write to here';

  @override
  String get chatContactsOff =>
      'Find my ZT Contacts is off. Turn it on to see which of your contacts you can write to in private chat.';

  @override
  String get chatContactsTurnOn => 'Turn on';

  @override
  String get chatContactsNone =>
      'None of your contacts can be found yet. Their numbers are checked again after a week.';

  @override
  String chatContactsLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more numbers will be checked in the next days.',
      one: '1 more number will be checked in the next days.',
    );
    return '$_temp0';
  }

  @override
  String get chatProblemMediaNotSetUp =>
      'Pictures and voice notes aren\'t set up on the server yet.';

  @override
  String get chatProblemMediaFull =>
      'Your sent pictures and voice notes are full (300 MB). They go after 30 days.';

  @override
  String get chatPicture => 'Picture';

  @override
  String get chatVoiceNote => 'Voice note';

  @override
  String get chatSendPicture => 'Send a picture';

  @override
  String get chatRecordVoice => 'Record a voice note';

  @override
  String get chatRecording => 'Recording';

  @override
  String get chatSendVoice => 'Send voice note';

  @override
  String get chatCancelVoice => 'Throw away';

  @override
  String get chatMicNeeded => 'Allow the microphone to record voice notes.';

  @override
  String get chatMediaGone =>
      'This file is no longer on the server (files stay 30 days).';

  @override
  String get chatMediaFailed => 'Couldn\'t open this file. Tap to try again.';

  @override
  String get chatPlay => 'Play';

  @override
  String get chatStop => 'Stop';

  @override
  String get chatPictureUnreadable => 'That file can\'t be read as a picture.';

  @override
  String get chatAttachVideoHint =>
      'Up to 8 MB. A bigger video is made smaller on your phone first.';

  @override
  String get chatAttachFileHint => 'Any file up to 8 MB.';

  @override
  String chatFileTooBig(String size) {
    return 'This file is too big for private chat. At most $size fits.';
  }

  @override
  String chatVideoTooLong(int minutes) {
    return 'This video is too long for private chat. About $minutes minutes fit.';
  }

  @override
  String get chatNoAppOpens => 'No app on this phone opens this file.';

  @override
  String get webLink => 'Web companion';

  @override
  String get webLinkOff => 'Off';

  @override
  String get webLinkOn => 'On. Open messages.zerotrust.bz on your computer.';

  @override
  String webLinkUsed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count browser tabs are connected now',
      one: 'A browser is connected now',
    );
    return '$_temp0';
  }

  @override
  String get webLinkSwitch => 'Use ZT Messages in a browser';

  @override
  String get webLinkIntro =>
      'Read and send your texts and private chats from a computer, at messages.zerotrust.bz. Sign in there with your Zero-Trust account. No code to scan.';

  @override
  String get webLinkHowTitle => 'How it works';

  @override
  String get webLinkHow =>
      'The browser asks, and this phone answers. Everything between them is encrypted with a key only your account has, so the server passes on bytes it can\'t read and keeps none of them. Your messages stay on this phone.';

  @override
  String get webLinkNeedsTitle => 'What it needs';

  @override
  String get webLinkNeeds =>
      'This phone must be on, online, and ZT Messages unlocked. While a browser is connected, a notification shows and the app stays unlocked. Spam, blocked and private conversations are never shown in the browser.';

  @override
  String get webLinkAddress => 'messages.zerotrust.bz';

  @override
  String get webLinkCopy => 'Copy the address';

  @override
  String get webLinkCopied => 'Address copied.';

  @override
  String get webLinkNoConnection => 'Can\'t connect right now. Trying again.';

  @override
  String get webLinkNeedsAccount => 'Needs a Zero-Trust account.';

  @override
  String get nativeWebLinkTitle => 'A browser is using ZT Messages';

  @override
  String get nativeWebLinkText =>
      'It shows and sends messages through this phone.';

  @override
  String get webTexts => 'Texts';

  @override
  String get webChats => 'Private chats';

  @override
  String webPhoneThere(String name) {
    return 'Connected to $name';
  }

  @override
  String get webPhoneThereNoName => 'Connected to your phone';

  @override
  String get webPhoneConnecting => 'Looking for your phone…';

  @override
  String get webPhoneAway => 'Can\'t reach your phone';

  @override
  String get webPhoneAwayHelp =>
      'On your phone, open ZT Messages, unlock it, and turn on Settings > Web companion. The phone must be online and signed in to this account.';

  @override
  String get webTryAgain => 'Try again';

  @override
  String get webNoTexts => 'No texts';

  @override
  String get webNoChats => 'No private chats yet. Start one on your phone.';

  @override
  String get webNeedsRead =>
      'ZT Messages can\'t read texts on your phone yet. Make it the default SMS app there.';

  @override
  String get webNoChat => 'Private chat is off on your phone.';

  @override
  String get webPick => 'Pick a conversation';

  @override
  String get webWrite => 'Write a message';

  @override
  String get webSend => 'Send';

  @override
  String get webNewText => 'New text';

  @override
  String get webNumber => 'Phone number';

  @override
  String get webCouldntSend => 'Couldn\'t send. Check your phone.';

  @override
  String get webNotDefault =>
      'To send texts from here, make ZT Messages the default SMS app on your phone.';

  @override
  String get webCouldntLoad => 'Couldn\'t load this from your phone.';

  @override
  String get webEarlier => 'Earlier messages';

  @override
  String get webShowPicture => 'Show picture';

  @override
  String get webOnPhone => 'Open it on your phone';

  @override
  String get webTooBig => 'Too big to show here. Open it on your phone.';

  @override
  String get webSettings => 'Settings';

  @override
  String get webDeleted => 'Deleted message';

  @override
  String get webNewer => 'This message needs a newer version of this page.';

  @override
  String get webPicture => 'Picture';

  @override
  String get webVideo => 'Video';

  @override
  String get webVoice => 'Voice message';

  @override
  String get webFile => 'File';

  @override
  String get webNotSent => 'Not sent';

  @override
  String get webSending => 'Sending…';

  @override
  String get webWaiting => 'Not downloaded yet. Open it on your phone.';

  @override
  String get webBack => 'Back';

  @override
  String get webThroughPhone =>
      'Messages are shown and sent through your phone, encrypted on the way. Nothing is kept in this browser.';

  @override
  String get chatNewGroup => 'New group';

  @override
  String get chatNewGroupHint => 'Several people from your private chats';

  @override
  String get chatGroupName => 'Group name';

  @override
  String get chatGroupPick => 'Who is in it';

  @override
  String get chatGroupNoPeople =>
      'Start a private chat with someone first: a group is made from people you already chat with.';

  @override
  String get chatGroupCreate => 'Make group';

  @override
  String get chatGroupCreateFailed =>
      'The group couldn\'t be made. Check the connection and try again.';

  @override
  String get chatGroupInfo => 'Group';

  @override
  String get chatGroupPeople => 'People';

  @override
  String get chatGroupAdd => 'Add people';

  @override
  String get chatGroupRemove => 'Take out of the group';

  @override
  String get chatGroupLeave => 'Leave group';

  @override
  String get chatGroupLeaveTitle => 'Leave this group?';

  @override
  String get chatGroupLeaveBody =>
      'You won\'t get its messages any more. What was said stays on your phones.';

  @override
  String get chatGroupRenameTitle => 'Group name';

  @override
  String get chatGroupMaker => 'Made the group';

  @override
  String get chatGroupYouLeft => 'You\'re no longer in this group.';

  @override
  String get chatGroupHowItWorks =>
      'Each message is encrypted separately for each person in the group. The server doesn\'t know the group exists.';

  @override
  String chatGroupMade(String who, String name) {
    return '$who made the group \"$name\"';
  }

  @override
  String chatGroupAdded(String who, String people) {
    return '$who added $people';
  }

  @override
  String chatGroupRemoved(String who, String people) {
    return '$who took out $people';
  }

  @override
  String chatGroupLeft(String who) {
    return '$who left';
  }

  @override
  String chatGroupRenamed(String who, String name) {
    return '$who named the group \"$name\"';
  }

  @override
  String get chatGroupChanged => 'The group changed';

  @override
  String chatFrom(String name, String text) {
    return '$name: $text';
  }

  @override
  String get smsReactHint =>
      'Sent as a text, which iPhones and most phones show as a reaction.';

  @override
  String get quickReplies => 'Quick replies';

  @override
  String get quickRepliesBody =>
      'Short answers offered under a text\'s notification and next to the box to write.';

  @override
  String get quickRepliesDefault =>
      'On my way\nCan\'t talk now, I\'ll call you later\nThanks!\nOK, sounds good\nRunning late, sorry';

  @override
  String get quickReplyAdd => 'Add';

  @override
  String get quickReplyNew => 'New quick reply';

  @override
  String get quickRepliesReset => 'Back to the usual ones';

  @override
  String get quickRepliesFull =>
      'There can be 10 quick replies. Remove one to add another.';

  @override
  String get quickRepliesNone => 'No quick replies.';

  @override
  String get quickReplyPick => 'Quick reply';

  @override
  String get quickRepliesEdit => 'Change quick replies';

  @override
  String get settingsTexts => 'Texts';

  @override
  String get settingsSpam => 'Spam and sorting';

  @override
  String get settingsChat => 'Private chat and the web';

  @override
  String get summaryDefaultApp => 'Default app for texts';

  @override
  String get summaryNotDefaultApp => 'Not the default app for texts';
}
