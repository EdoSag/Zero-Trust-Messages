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
  String get attachPicture => 'Attach a picture';

  @override
  String get removePicture => 'Remove the picture';

  @override
  String get pictureUnreadable => 'This file can\'t be read as a picture.';

  @override
  String get pictureNeedsDefault =>
      'To send a picture, make ZT Messages your default Messages app.';

  @override
  String get couldntSendPicture =>
      'Couldn\'t send the picture. Check that mobile data is on, then try again.';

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
}
