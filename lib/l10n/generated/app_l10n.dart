import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_l10n_en.dart';
import 'app_l10n_he.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppL10n
/// returned by `AppL10n.of(context)`.
///
/// Applications need to include `AppL10n.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_l10n.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppL10n.localizationsDelegates,
///   supportedLocales: AppL10n.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppL10n.supportedLocales
/// property.
abstract class AppL10n {
  AppL10n(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppL10n of(BuildContext context) {
    return Localizations.of<AppL10n>(context, AppL10n)!;
  }

  static const LocalizationsDelegate<AppL10n> delegate = _AppL10nDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('he'),
  ];

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get yesterday;

  /// No description provided for @allow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get allow;

  /// No description provided for @setAsDefault.
  ///
  /// In en, this message translates to:
  /// **'Set as default'**
  String get setAsDefault;

  /// No description provided for @clearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get clearSearch;

  /// No description provided for @searchMessages.
  ///
  /// In en, this message translates to:
  /// **'Search messages'**
  String get searchMessages;

  /// No description provided for @newMessage.
  ///
  /// In en, this message translates to:
  /// **'New message'**
  String get newMessage;

  /// No description provided for @makeDefault.
  ///
  /// In en, this message translates to:
  /// **'Make ZT Messages your Messages app to get and send texts here.'**
  String get makeDefault;

  /// No description provided for @makeDefaultNote.
  ///
  /// In en, this message translates to:
  /// **'Good to know: Android\'s chat features (RCS) only work in Google Messages.'**
  String get makeDefaultNote;

  /// No description provided for @notificationsOff.
  ///
  /// In en, this message translates to:
  /// **'Notifications for ZT Messages are off, so new texts arrive without a sound or a banner.'**
  String get notificationsOff;

  /// No description provided for @showMyMessagesOnly.
  ///
  /// In en, this message translates to:
  /// **'Only show my messages'**
  String get showMyMessagesOnly;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Your texts, in a private app'**
  String get welcomeTitle;

  /// No description provided for @welcomeBody.
  ///
  /// In en, this message translates to:
  /// **'ZT Messages shows the texts already on this phone and, as your Messages app, gets and sends new ones. Texts stay in Android\'s own message store, so nothing is lost if you switch back.'**
  String get welcomeBody;

  /// No description provided for @noMessagesYet.
  ///
  /// In en, this message translates to:
  /// **'No messages yet.\nTexts you send and get show up here.'**
  String get noMessagesYet;

  /// No description provided for @noMessagesMatch.
  ///
  /// In en, this message translates to:
  /// **'No messages match \"{query}\"'**
  String noMessagesMatch(String query);

  /// No description provided for @couldntReadMessages.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the messages on this phone.'**
  String get couldntReadMessages;

  /// No description provided for @unreadCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unread message} other{{count} unread messages}}'**
  String unreadCount(int count);

  /// No description provided for @markAsRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get markAsRead;

  /// No description provided for @deleteConversation.
  ///
  /// In en, this message translates to:
  /// **'Delete conversation'**
  String get deleteConversation;

  /// No description provided for @deleteConversationQuestion.
  ///
  /// In en, this message translates to:
  /// **'Delete the conversation with {name}?'**
  String deleteConversationQuestion(String name);

  /// No description provided for @deleteConversationBody.
  ///
  /// In en, this message translates to:
  /// **'Its texts are removed from this phone, for every app. This can\'t be undone.'**
  String get deleteConversationBody;

  /// No description provided for @needDefaultToChange.
  ///
  /// In en, this message translates to:
  /// **'Only the default Messages app can change or delete texts. Set ZT Messages as default first.'**
  String get needDefaultToChange;

  /// No description provided for @unknownSender.
  ///
  /// In en, this message translates to:
  /// **'Unknown sender'**
  String get unknownSender;

  /// No description provided for @pictureOrGroupMessage.
  ///
  /// In en, this message translates to:
  /// **'Picture or group message'**
  String get pictureOrGroupMessage;

  /// No description provided for @you.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get you;

  /// No description provided for @youPrefix.
  ///
  /// In en, this message translates to:
  /// **'You: {text}'**
  String youPrefix(String text);

  /// No description provided for @textMessage.
  ///
  /// In en, this message translates to:
  /// **'Text message'**
  String get textMessage;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @sending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get sending;

  /// No description provided for @notSentTapToRetry.
  ///
  /// In en, this message translates to:
  /// **'Not sent. Tap to try again.'**
  String get notSentTapToRetry;

  /// No description provided for @couldntSend.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send. Check that the phone has a SIM and signal.'**
  String get couldntSend;

  /// No description provided for @cantReplyToSender.
  ///
  /// In en, this message translates to:
  /// **'This sender can\'t get replies.'**
  String get cantReplyToSender;

  /// No description provided for @noTextsHere.
  ///
  /// In en, this message translates to:
  /// **'No texts in this conversation yet.'**
  String get noTextsHere;

  /// No description provided for @call.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get call;

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copied;

  /// No description provided for @deleteMessageQuestion.
  ///
  /// In en, this message translates to:
  /// **'Delete this message?'**
  String get deleteMessageQuestion;

  /// No description provided for @deleteMessageBody.
  ///
  /// In en, this message translates to:
  /// **'It is removed from this phone, for every app.'**
  String get deleteMessageBody;

  /// No description provided for @nameOrNumber.
  ///
  /// In en, this message translates to:
  /// **'Name or number'**
  String get nameOrNumber;

  /// No description provided for @sendTo.
  ///
  /// In en, this message translates to:
  /// **'Send to {number}'**
  String sendTo(String number);

  /// No description provided for @noContactsMatchTypeNumber.
  ///
  /// In en, this message translates to:
  /// **'No contacts match. Type a number to send to.'**
  String get noContactsMatchTypeNumber;

  /// No description provided for @typeNameOrNumber.
  ///
  /// In en, this message translates to:
  /// **'Type a name from ZT Contacts, or a number.'**
  String get typeNameOrNumber;

  /// No description provided for @defaultMessagesApp.
  ///
  /// In en, this message translates to:
  /// **'Default Messages app'**
  String get defaultMessagesApp;

  /// No description provided for @defaultMessagesAppOn.
  ///
  /// In en, this message translates to:
  /// **'ZT Messages gets and sends your texts'**
  String get defaultMessagesAppOn;

  /// No description provided for @defaultMessagesAppOff.
  ///
  /// In en, this message translates to:
  /// **'Another app handles texts. Tap to switch to ZT Messages'**
  String get defaultMessagesAppOff;

  /// No description provided for @namesFromContacts.
  ///
  /// In en, this message translates to:
  /// **'Names from ZT Contacts'**
  String get namesFromContacts;

  /// No description provided for @namesFromContactsBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 contact, encrypted on this phone. Edit them in ZT Contacts} other{{count} contacts, encrypted on this phone. Edit them in ZT Contacts}}'**
  String namesFromContactsBody(int count);

  /// No description provided for @namesWhileLocked.
  ///
  /// In en, this message translates to:
  /// **'Names on notifications while locked'**
  String get namesWhileLocked;

  /// No description provided for @namesWhileLockedBody.
  ///
  /// In en, this message translates to:
  /// **'Keeps the names from ZT Contacts on this phone, encrypted, so a new text shows who it\'s from before you unlock. When off, a locked ZT Messages shows the number, or the name from the phone\'s own contacts.'**
  String get namesWhileLockedBody;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @notificationsBody.
  ///
  /// In en, this message translates to:
  /// **'Sound, lock screen and more, in Android\'s settings'**
  String get notificationsBody;

  /// No description provided for @simNumber.
  ///
  /// In en, this message translates to:
  /// **'SIM {slot}'**
  String simNumber(int slot);

  /// No description provided for @sendFrom.
  ///
  /// In en, this message translates to:
  /// **'Send from {sim}'**
  String sendFrom(String sim);

  /// No description provided for @sendFromTitle.
  ///
  /// In en, this message translates to:
  /// **'Send from'**
  String get sendFromTitle;

  /// No description provided for @delivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get delivered;

  /// No description provided for @notDelivered.
  ///
  /// In en, this message translates to:
  /// **'Not delivered'**
  String get notDelivered;

  /// No description provided for @deliveryReports.
  ///
  /// In en, this message translates to:
  /// **'Delivery reports'**
  String get deliveryReports;

  /// No description provided for @deliveryReportsBody.
  ///
  /// In en, this message translates to:
  /// **'Asks the network to confirm that each text you send reached the other phone. Works while ZT Messages is the default app. Some carriers don\'t support it.'**
  String get deliveryReportsBody;

  /// No description provided for @bubbles.
  ///
  /// In en, this message translates to:
  /// **'Bubbles'**
  String get bubbles;

  /// No description provided for @bubblesBody.
  ///
  /// In en, this message translates to:
  /// **'Shows a new text as a floating bubble you can open over other apps, and answer there. Android also lists the people you text among ZT Messages\' shortcuts.'**
  String get bubblesBody;

  /// No description provided for @bubblesBlocked.
  ///
  /// In en, this message translates to:
  /// **'Android doesn\'t let ZT Messages show bubbles yet.'**
  String get bubblesBlocked;

  /// No description provided for @bubblesSelected.
  ///
  /// In en, this message translates to:
  /// **'Android shows bubbles only for the conversations you pick.'**
  String get bubblesSelected;

  /// No description provided for @bubblesAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get bubblesAllow;

  /// No description provided for @bubbleOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get bubbleOpen;

  /// No description provided for @more.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get more;

  /// No description provided for @archived.
  ///
  /// In en, this message translates to:
  /// **'Archived'**
  String get archived;

  /// No description provided for @starred.
  ///
  /// In en, this message translates to:
  /// **'Starred'**
  String get starred;

  /// No description provided for @pin.
  ///
  /// In en, this message translates to:
  /// **'Pin to top'**
  String get pin;

  /// No description provided for @unpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get unpin;

  /// No description provided for @pinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get pinned;

  /// No description provided for @archive.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get archive;

  /// No description provided for @unarchive.
  ///
  /// In en, this message translates to:
  /// **'Move back to the list'**
  String get unarchive;

  /// No description provided for @mute.
  ///
  /// In en, this message translates to:
  /// **'Mute notifications'**
  String get mute;

  /// No description provided for @unmute.
  ///
  /// In en, this message translates to:
  /// **'Turn notifications back on'**
  String get unmute;

  /// No description provided for @muted.
  ///
  /// In en, this message translates to:
  /// **'Notifications muted'**
  String get muted;

  /// No description provided for @star.
  ///
  /// In en, this message translates to:
  /// **'Star'**
  String get star;

  /// No description provided for @unstar.
  ///
  /// In en, this message translates to:
  /// **'Remove star'**
  String get unstar;

  /// No description provided for @starredText.
  ///
  /// In en, this message translates to:
  /// **'Starred'**
  String get starredText;

  /// No description provided for @noArchived.
  ///
  /// In en, this message translates to:
  /// **'No archived conversations.\nAn archived conversation comes back to the list when a new text arrives in it.'**
  String get noArchived;

  /// No description provided for @noStarred.
  ///
  /// In en, this message translates to:
  /// **'No starred messages.\nPress and hold a text to star it.'**
  String get noStarred;

  /// No description provided for @conversations.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get conversations;

  /// No description provided for @messages.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get messages;

  /// No description provided for @showingOlder.
  ///
  /// In en, this message translates to:
  /// **'Showing older messages'**
  String get showingOlder;

  /// No description provided for @latest.
  ///
  /// In en, this message translates to:
  /// **'Go to newest'**
  String get latest;

  /// No description provided for @picture.
  ///
  /// In en, this message translates to:
  /// **'Picture'**
  String get picture;

  /// No description provided for @pictureCantShow.
  ///
  /// In en, this message translates to:
  /// **'This picture can\'t be shown.'**
  String get pictureCantShow;

  /// No description provided for @video.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get video;

  /// No description provided for @sound.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get sound;

  /// No description provided for @contactCard.
  ///
  /// In en, this message translates to:
  /// **'Contact card'**
  String get contactCard;

  /// No description provided for @file.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get file;

  /// No description provided for @noAppToOpen.
  ///
  /// In en, this message translates to:
  /// **'No app on this phone can open this file.'**
  String get noAppToOpen;

  /// No description provided for @notDownloaded.
  ///
  /// In en, this message translates to:
  /// **'A picture message is waiting to be downloaded.'**
  String get notDownloaded;

  /// No description provided for @attachPicture.
  ///
  /// In en, this message translates to:
  /// **'Attach a picture, video or file'**
  String get attachPicture;

  /// No description provided for @removePicture.
  ///
  /// In en, this message translates to:
  /// **'Remove the picture'**
  String get removePicture;

  /// No description provided for @pictureUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This file can\'t be read as a picture.'**
  String get pictureUnreadable;

  /// No description provided for @attachVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get attachVideo;

  /// No description provided for @attachVideoHint.
  ///
  /// In en, this message translates to:
  /// **'Made smaller on your phone so it fits a picture message. Only short clips fit.'**
  String get attachVideoHint;

  /// No description provided for @attachFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get attachFile;

  /// No description provided for @attachFileHint.
  ///
  /// In en, this message translates to:
  /// **'Only small files fit a picture message.'**
  String get attachFileHint;

  /// No description provided for @fileUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This file can\'t be read.'**
  String get fileUnreadable;

  /// No description provided for @fileTooBig.
  ///
  /// In en, this message translates to:
  /// **'This file is too big for a picture message. At most {size} fits.'**
  String fileTooBig(String size);

  /// No description provided for @videoTooBig.
  ///
  /// In en, this message translates to:
  /// **'This video couldn\'t be made small enough. At most {size} fits.'**
  String videoTooBig(String size);

  /// No description provided for @videoTooLong.
  ///
  /// In en, this message translates to:
  /// **'This video is too long for a picture message. About {seconds} seconds fit.'**
  String videoTooLong(int seconds);

  /// No description provided for @makingVideoSmaller.
  ///
  /// In en, this message translates to:
  /// **'Making the video smaller…'**
  String get makingVideoSmaller;

  /// No description provided for @pictureNeedsDefault.
  ///
  /// In en, this message translates to:
  /// **'To send a picture, make ZT Messages your default Messages app.'**
  String get pictureNeedsDefault;

  /// No description provided for @couldntSendPicture.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send the picture. Check that mobile data is on, then try again.'**
  String get couldntSendPicture;

  /// No description provided for @voiceNeedsDefault.
  ///
  /// In en, this message translates to:
  /// **'To send a voice message, make ZT Messages your default Messages app.'**
  String get voiceNeedsDefault;

  /// No description provided for @couldntSendVoice.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send the voice message. Check that mobile data is on, then try again.'**
  String get couldntSendVoice;

  /// No description provided for @recordVoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Record a voice message'**
  String get recordVoiceMessage;

  /// No description provided for @playSound.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get playSound;

  /// No description provided for @stopSound.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stopSound;

  /// No description provided for @download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get download;

  /// No description provided for @downloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading…'**
  String get downloading;

  /// No description provided for @downloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t download this picture message. Check that mobile data is on, then try again.'**
  String get downloadFailed;

  /// No description provided for @pictureMessage.
  ///
  /// In en, this message translates to:
  /// **'Picture message'**
  String get pictureMessage;

  /// No description provided for @notSent.
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get notSent;

  /// No description provided for @peopleCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person} other{{count} people}}'**
  String peopleCount(int count);

  /// No description provided for @groupPeople.
  ///
  /// In en, this message translates to:
  /// **'People in this conversation'**
  String get groupPeople;

  /// No description provided for @groupNeedsDefault.
  ///
  /// In en, this message translates to:
  /// **'To write to a group, make ZT Messages your default Messages app.'**
  String get groupNeedsDefault;

  /// No description provided for @groupNeedsNumber.
  ///
  /// In en, this message translates to:
  /// **'ZT Messages doesn\'t know your number, so answers may show up outside this group. Add it in Settings.'**
  String get groupNeedsNumber;

  /// No description provided for @continueLabel.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueLabel;

  /// No description provided for @removePerson.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removePerson;

  /// No description provided for @addToGroup.
  ///
  /// In en, this message translates to:
  /// **'Add to a group message'**
  String get addToGroup;

  /// No description provided for @addMorePeople.
  ///
  /// In en, this message translates to:
  /// **'Add more people, then tap Continue.'**
  String get addMorePeople;

  /// No description provided for @yourNumber.
  ///
  /// In en, this message translates to:
  /// **'Your number'**
  String get yourNumber;

  /// No description provided for @yourNumberOnSim.
  ///
  /// In en, this message translates to:
  /// **'Your number on {sim}'**
  String yourNumberOnSim(String sim);

  /// No description provided for @yourNumberMissing.
  ///
  /// In en, this message translates to:
  /// **'The SIM doesn\'t say its number. Tap to type it, so group messages land in the right conversation. It stays on this phone.'**
  String get yourNumberMissing;

  /// No description provided for @yourNumberFromSim.
  ///
  /// In en, this message translates to:
  /// **'{number}, read from the SIM. It stays on this phone and tells you apart from the others in a group message.'**
  String yourNumberFromSim(String number);

  /// No description provided for @yourNumberTyped.
  ///
  /// In en, this message translates to:
  /// **'{number}, typed by you. It stays on this phone and tells you apart from the others in a group message. Tap to change.'**
  String yourNumberTyped(String number);

  /// No description provided for @yourNumberWhy.
  ///
  /// In en, this message translates to:
  /// **'A group message lists everyone it went to, you included. Your number lets ZT Messages tell you apart from the others. It stays on this phone.'**
  String get yourNumberWhy;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @notAPhoneNumber.
  ///
  /// In en, this message translates to:
  /// **'That doesn\'t look like a phone number.'**
  String get notAPhoneNumber;

  /// No description provided for @nativeMessagesChannel.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get nativeMessagesChannel;

  /// No description provided for @nativeNotSentChannel.
  ///
  /// In en, this message translates to:
  /// **'Messages not sent'**
  String get nativeNotSentChannel;

  /// No description provided for @nativeNewMessage.
  ///
  /// In en, this message translates to:
  /// **'New message'**
  String get nativeNewMessage;

  /// No description provided for @nativeReply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get nativeReply;

  /// No description provided for @nativeNotSent.
  ///
  /// In en, this message translates to:
  /// **'Message not sent'**
  String get nativeNotSent;

  /// No description provided for @nativeNotSentTo.
  ///
  /// In en, this message translates to:
  /// **'To %s. Tap to try again.'**
  String get nativeNotSentTo;

  /// No description provided for @nativeMmsWaiting.
  ///
  /// In en, this message translates to:
  /// **'A picture message is waiting. Open the conversation to download it.'**
  String get nativeMmsWaiting;

  /// No description provided for @scheduleSend.
  ///
  /// In en, this message translates to:
  /// **'Send later'**
  String get scheduleSend;

  /// No description provided for @scheduleTitle.
  ///
  /// In en, this message translates to:
  /// **'When should it go out?'**
  String get scheduleTitle;

  /// No description provided for @in1Hour.
  ///
  /// In en, this message translates to:
  /// **'In 1 hour'**
  String get in1Hour;

  /// No description provided for @tonight.
  ///
  /// In en, this message translates to:
  /// **'Tonight'**
  String get tonight;

  /// No description provided for @tomorrowMorning.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow morning'**
  String get tomorrowMorning;

  /// No description provided for @pickDateAndTime.
  ///
  /// In en, this message translates to:
  /// **'Pick date and time'**
  String get pickDateAndTime;

  /// No description provided for @scheduleNote.
  ///
  /// In en, this message translates to:
  /// **'It waits on this phone and goes out at its time, also while ZT Messages is locked.'**
  String get scheduleNote;

  /// No description provided for @scheduleMayBeLate.
  ///
  /// In en, this message translates to:
  /// **'May be a few minutes late'**
  String get scheduleMayBeLate;

  /// No description provided for @scheduleMayBeLateBody.
  ///
  /// In en, this message translates to:
  /// **'Tap to allow \"Alarms & reminders\" for exact times'**
  String get scheduleMayBeLateBody;

  /// No description provided for @scheduleWriteFirst.
  ///
  /// In en, this message translates to:
  /// **'Write the message first, then pick when it goes out.'**
  String get scheduleWriteFirst;

  /// No description provided for @scheduleNoPictures.
  ///
  /// In en, this message translates to:
  /// **'A picture can\'t be sent later yet. Remove it, or send it now.'**
  String get scheduleNoPictures;

  /// No description provided for @scheduleInFuture.
  ///
  /// In en, this message translates to:
  /// **'Pick a time that hasn\'t passed yet.'**
  String get scheduleInFuture;

  /// No description provided for @couldntSchedule.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t keep the message for later.'**
  String get couldntSchedule;

  /// No description provided for @whenToday.
  ///
  /// In en, this message translates to:
  /// **'today at {time}'**
  String whenToday(String time);

  /// No description provided for @whenTomorrow.
  ///
  /// In en, this message translates to:
  /// **'tomorrow at {time}'**
  String whenTomorrow(String time);

  /// No description provided for @whenDay.
  ///
  /// In en, this message translates to:
  /// **'{day} at {time}'**
  String whenDay(String day, String time);

  /// No description provided for @scheduledFor.
  ///
  /// In en, this message translates to:
  /// **'Goes out {when}'**
  String scheduledFor(String when);

  /// No description provided for @scheduledMissed.
  ///
  /// In en, this message translates to:
  /// **'Not sent: the phone was off at its time. Tap to send or delete.'**
  String get scheduledMissed;

  /// No description provided for @scheduledFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t be sent at its time. Tap to try again.'**
  String get scheduledFailed;

  /// No description provided for @sendNow.
  ///
  /// In en, this message translates to:
  /// **'Send now'**
  String get sendNow;

  /// No description provided for @changeTime.
  ///
  /// In en, this message translates to:
  /// **'Change time'**
  String get changeTime;

  /// No description provided for @editText.
  ///
  /// In en, this message translates to:
  /// **'Edit text'**
  String get editText;

  /// No description provided for @scheduled.
  ///
  /// In en, this message translates to:
  /// **'Scheduled'**
  String get scheduled;

  /// No description provided for @noScheduled.
  ///
  /// In en, this message translates to:
  /// **'No messages waiting to go out. To send one later, write it and tap the clock.'**
  String get noScheduled;

  /// No description provided for @exactSchedulingTitle.
  ///
  /// In en, this message translates to:
  /// **'Scheduled messages on the minute'**
  String get exactSchedulingTitle;

  /// No description provided for @exactSchedulingBody.
  ///
  /// In en, this message translates to:
  /// **'Android can send a scheduled message a few minutes late. Tap to allow \"Alarms & reminders\" for ZT Messages.'**
  String get exactSchedulingBody;

  /// No description provided for @nativeScheduledMissed.
  ///
  /// In en, this message translates to:
  /// **'Scheduled message not sent'**
  String get nativeScheduledMissed;

  /// No description provided for @nativeScheduledMissedTo.
  ///
  /// In en, this message translates to:
  /// **'To %s. The phone was off at its time. Tap to send it now or delete it.'**
  String get nativeScheduledMissedTo;

  /// No description provided for @backup.
  ///
  /// In en, this message translates to:
  /// **'Backup'**
  String get backup;

  /// No description provided for @backupRowOff.
  ///
  /// In en, this message translates to:
  /// **'Off. Your texts are only on this phone'**
  String get backupRowOff;

  /// No description provided for @backupRowOn.
  ///
  /// In en, this message translates to:
  /// **'On. Your texts are kept in your account, encrypted'**
  String get backupRowOn;

  /// No description provided for @backupSwitch.
  ///
  /// In en, this message translates to:
  /// **'Back up texts to my account'**
  String get backupSwitch;

  /// No description provided for @backupSwitchBody.
  ///
  /// In en, this message translates to:
  /// **'Your texts are encrypted on this phone with your account\'s key before they are sent, so nobody else can read them, not even us. Picture and group messages aren\'t backed up yet.'**
  String get backupSwitchBody;

  /// No description provided for @backupWhileOpen.
  ///
  /// In en, this message translates to:
  /// **'The backup runs while ZT Messages is open and unlocked.'**
  String get backupWhileOpen;

  /// No description provided for @backupNow.
  ///
  /// In en, this message translates to:
  /// **'Back up now'**
  String get backupNow;

  /// No description provided for @backupRunning.
  ///
  /// In en, this message translates to:
  /// **'Backing up…'**
  String get backupRunning;

  /// No description provided for @backupRunningCount.
  ///
  /// In en, this message translates to:
  /// **'Backing up… {done} of {total} conversations'**
  String backupRunningCount(int done, int total);

  /// No description provided for @backupUpToDate.
  ///
  /// In en, this message translates to:
  /// **'Up to date'**
  String get backupUpToDate;

  /// No description provided for @backupHolds.
  ///
  /// In en, this message translates to:
  /// **'{texts, plural, =1{1 text} other{{texts} texts}} in {conversations, plural, =1{1 conversation} other{{conversations} conversations}}'**
  String backupHolds(int texts, int conversations);

  /// No description provided for @backupNotYet.
  ///
  /// In en, this message translates to:
  /// **'Nothing backed up yet.'**
  String get backupNotYet;

  /// No description provided for @backupLast.
  ///
  /// In en, this message translates to:
  /// **'Last backed up {when}'**
  String backupLast(String when);

  /// No description provided for @backupOffline.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach your account. The backup goes on when it can.'**
  String get backupOffline;

  /// No description provided for @backupStorageFull.
  ///
  /// In en, this message translates to:
  /// **'Your account\'s storage is full. New texts aren\'t backed up until there is room.'**
  String get backupStorageFull;

  /// No description provided for @backupFailed.
  ///
  /// In en, this message translates to:
  /// **'The backup couldn\'t finish. It tries again when your texts change or the app opens.'**
  String get backupFailed;

  /// No description provided for @backupCantRead.
  ///
  /// In en, this message translates to:
  /// **'ZT Messages isn\'t allowed to read texts on this phone yet.'**
  String get backupCantRead;

  /// No description provided for @backupDeletedElsewhere.
  ///
  /// In en, this message translates to:
  /// **'This phone\'s backup was deleted from another device, so the backup was turned off here.'**
  String get backupDeletedElsewhere;

  /// No description provided for @backupsInAccount.
  ///
  /// In en, this message translates to:
  /// **'Backups in your account'**
  String get backupsInAccount;

  /// No description provided for @noBackups.
  ///
  /// In en, this message translates to:
  /// **'No backups in your account yet.'**
  String get noBackups;

  /// No description provided for @thisPhone.
  ///
  /// In en, this message translates to:
  /// **'This phone'**
  String get thisPhone;

  /// No description provided for @backupUnnamed.
  ///
  /// In en, this message translates to:
  /// **'A phone'**
  String get backupUnnamed;

  /// No description provided for @restoreBackup.
  ///
  /// In en, this message translates to:
  /// **'Bring these texts back to this phone'**
  String get restoreBackup;

  /// No description provided for @restoreBackupBody.
  ///
  /// In en, this message translates to:
  /// **'Texts that are already here aren\'t added twice.'**
  String get restoreBackupBody;

  /// No description provided for @deleteBackup.
  ///
  /// In en, this message translates to:
  /// **'Delete this backup'**
  String get deleteBackup;

  /// No description provided for @deleteBackupQuestion.
  ///
  /// In en, this message translates to:
  /// **'Delete this backup?'**
  String get deleteBackupQuestion;

  /// No description provided for @deleteBackupBody.
  ///
  /// In en, this message translates to:
  /// **'It is removed from your account. The texts on your phones stay where they are.'**
  String get deleteBackupBody;

  /// No description provided for @deleteOwnBackupBody.
  ///
  /// In en, this message translates to:
  /// **'It is removed from your account, and the backup is turned off on this phone. The texts on this phone stay where they are.'**
  String get deleteOwnBackupBody;

  /// No description provided for @restoring.
  ///
  /// In en, this message translates to:
  /// **'Bringing texts back…'**
  String get restoring;

  /// No description provided for @restoringCount.
  ///
  /// In en, this message translates to:
  /// **'Bringing texts back… {done} of {total} conversations'**
  String restoringCount(int done, int total);

  /// No description provided for @restored.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Every text in this backup is already on this phone.} =1{1 text brought back.} other{{count} texts brought back.}}'**
  String restored(int count);

  /// No description provided for @restoreNeedsDefault.
  ///
  /// In en, this message translates to:
  /// **'Only the default Messages app can add texts. Set ZT Messages as default first.'**
  String get restoreNeedsDefault;

  /// No description provided for @restoreFailed.
  ///
  /// In en, this message translates to:
  /// **'The texts couldn\'t be brought back.'**
  String get restoreFailed;

  /// No description provided for @backupDeleted.
  ///
  /// In en, this message translates to:
  /// **'Backup deleted.'**
  String get backupDeleted;

  /// No description provided for @backupDeletedLater.
  ///
  /// In en, this message translates to:
  /// **'Deleted on this phone. It leaves your account when this page is opened with a connection.'**
  String get backupDeletedLater;

  /// No description provided for @private.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get private;

  /// No description provided for @makePrivate.
  ///
  /// In en, this message translates to:
  /// **'Make private'**
  String get makePrivate;

  /// No description provided for @makePrivateQuestion.
  ///
  /// In en, this message translates to:
  /// **'Make the conversation with {name} private?'**
  String makePrivateQuestion(String name);

  /// No description provided for @makePrivateBody.
  ///
  /// In en, this message translates to:
  /// **'Its texts move out of the phone\'s message store, where other apps can read them, into your Zero-Trust account, encrypted so that only you can read them. You find them under Private, behind the app\'s lock, and notifications no longer show who wrote or what.\n\nYour carrier and the other person still have these messages. Picture and group messages stay where they are.'**
  String get makePrivateBody;

  /// No description provided for @movingTexts.
  ///
  /// In en, this message translates to:
  /// **'Moving texts…'**
  String get movingTexts;

  /// No description provided for @movingTextsCount.
  ///
  /// In en, this message translates to:
  /// **'Moving texts… {count}'**
  String movingTextsCount(int count);

  /// No description provided for @privateOfflineNothing.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach your account. Nothing was changed.'**
  String get privateOfflineNothing;

  /// No description provided for @privateFullNothing.
  ///
  /// In en, this message translates to:
  /// **'Your account\'s storage is full. Nothing was changed.'**
  String get privateFullNothing;

  /// No description provided for @privateTooManyPhones.
  ///
  /// In en, this message translates to:
  /// **'Your account already has private conversations on 16 phones.'**
  String get privateTooManyPhones;

  /// No description provided for @privateFailed.
  ///
  /// In en, this message translates to:
  /// **'That didn\'t work. Nothing was lost. Try again.'**
  String get privateFailed;

  /// No description provided for @privateEmpty.
  ///
  /// In en, this message translates to:
  /// **'No private conversations'**
  String get privateEmpty;

  /// No description provided for @privateEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Open a conversation and choose \"Make private\" from its menu. Its texts are then kept encrypted in your Zero-Trust account, and not in the phone\'s message store.'**
  String get privateEmptyBody;

  /// No description provided for @privateLimits.
  ///
  /// In en, this message translates to:
  /// **'Your carrier and the other person still have these messages. Picture and group messages are not private yet.'**
  String get privateLimits;

  /// No description provided for @privateOffline.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach your account. New private texts wait on this phone.'**
  String get privateOffline;

  /// No description provided for @privateStorageFull.
  ///
  /// In en, this message translates to:
  /// **'Your account\'s storage is full. New private texts stay on this phone only until there is room.'**
  String get privateStorageFull;

  /// No description provided for @makeNotPrivate.
  ///
  /// In en, this message translates to:
  /// **'Make not private'**
  String get makeNotPrivate;

  /// No description provided for @makeNotPrivateQuestion.
  ///
  /// In en, this message translates to:
  /// **'Make the conversation with {name} not private?'**
  String makeNotPrivateQuestion(String name);

  /// No description provided for @makeNotPrivateBody.
  ///
  /// In en, this message translates to:
  /// **'Its texts go back into this phone\'s message store, where other apps can read them, and leave your account.'**
  String get makeNotPrivateBody;

  /// No description provided for @privateBanner.
  ///
  /// In en, this message translates to:
  /// **'Texts with this person are private.'**
  String get privateBanner;

  /// No description provided for @openPrivate.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get openPrivate;

  /// No description provided for @deletePrivateBody.
  ///
  /// In en, this message translates to:
  /// **'Its texts are deleted from your account, on all your phones. This can\'t be undone. New texts stay private.'**
  String get deletePrivateBody;

  /// No description provided for @privateNeedsDefault.
  ///
  /// In en, this message translates to:
  /// **'Only the default Messages app can keep a conversation private. Set ZT Messages as default first.'**
  String get privateNeedsDefault;

  /// No description provided for @privateWriteNeedsDefault.
  ///
  /// In en, this message translates to:
  /// **'Set ZT Messages as the default Messages app to write here.'**
  String get privateWriteNeedsDefault;

  /// No description provided for @noPrivateTexts.
  ///
  /// In en, this message translates to:
  /// **'No texts yet.'**
  String get noPrivateTexts;

  /// No description provided for @nativePrivateMessage.
  ///
  /// In en, this message translates to:
  /// **'New private message'**
  String get nativePrivateMessage;

  /// No description provided for @nativePrivateNotSent.
  ///
  /// In en, this message translates to:
  /// **'A private message wasn\'t sent'**
  String get nativePrivateNotSent;

  /// No description provided for @nativePrivateOpen.
  ///
  /// In en, this message translates to:
  /// **'Open ZT Messages to see it.'**
  String get nativePrivateOpen;

  /// No description provided for @block.
  ///
  /// In en, this message translates to:
  /// **'Block'**
  String get block;

  /// No description provided for @unblock.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get unblock;

  /// No description provided for @blockQuestion.
  ///
  /// In en, this message translates to:
  /// **'Block {name}?'**
  String blockQuestion(String name);

  /// No description provided for @blockBody.
  ///
  /// In en, this message translates to:
  /// **'Their texts will arrive without a notification, under Spam and blocked. Android keeps one list of blocked numbers for the whole phone, so their calls are blocked too.'**
  String get blockBody;

  /// No description provided for @blockDeleteToo.
  ///
  /// In en, this message translates to:
  /// **'Delete this conversation too'**
  String get blockDeleteToo;

  /// No description provided for @blockedNow.
  ///
  /// In en, this message translates to:
  /// **'Blocked. Their texts are under Spam and blocked.'**
  String get blockedNow;

  /// No description provided for @unblockedNow.
  ///
  /// In en, this message translates to:
  /// **'Unblocked.'**
  String get unblockedNow;

  /// No description provided for @couldntBlock.
  ///
  /// In en, this message translates to:
  /// **'Android didn\'t change the list of blocked numbers.'**
  String get couldntBlock;

  /// No description provided for @needDefaultToBlock.
  ///
  /// In en, this message translates to:
  /// **'Only the default Messages app can block numbers. Set ZT Messages as default first.'**
  String get needDefaultToBlock;

  /// No description provided for @blockedBanner.
  ///
  /// In en, this message translates to:
  /// **'You blocked this sender. New texts arrive here without a notification.'**
  String get blockedBanner;

  /// No description provided for @spamBanner.
  ///
  /// In en, this message translates to:
  /// **'One of your rules caught a text here. New texts arrive without a notification.'**
  String get spamBanner;

  /// No description provided for @notSpam.
  ///
  /// In en, this message translates to:
  /// **'Not spam'**
  String get notSpam;

  /// No description provided for @spamAndBlocked.
  ///
  /// In en, this message translates to:
  /// **'Spam and blocked'**
  String get spamAndBlocked;

  /// No description provided for @noSpam.
  ///
  /// In en, this message translates to:
  /// **'Nothing here.\nTexts from blocked numbers and texts your rules catch are kept here, without a notification. Nothing is deleted.'**
  String get noSpam;

  /// No description provided for @spamProtection.
  ///
  /// In en, this message translates to:
  /// **'Spam protection'**
  String get spamProtection;

  /// No description provided for @spamProtectionBody.
  ///
  /// In en, this message translates to:
  /// **'Unknown senders, your own rules and blocked numbers. All on this phone.'**
  String get spamProtectionBody;

  /// No description provided for @unknownApart.
  ///
  /// In en, this message translates to:
  /// **'Keep unknown senders apart'**
  String get unknownApart;

  /// No description provided for @unknownApartBody.
  ///
  /// In en, this message translates to:
  /// **'Conversations with people who aren\'t in your contacts get a list of their own. They still notify you.'**
  String get unknownApartBody;

  /// No description provided for @unknownSenders.
  ///
  /// In en, this message translates to:
  /// **'Unknown senders'**
  String get unknownSenders;

  /// No description provided for @unknownSendersCount.
  ///
  /// In en, this message translates to:
  /// **'Unknown senders · {count}'**
  String unknownSendersCount(int count);

  /// No description provided for @noUnknownSenders.
  ///
  /// In en, this message translates to:
  /// **'No conversations with unknown senders.'**
  String get noUnknownSenders;

  /// No description provided for @blockedNumbers.
  ///
  /// In en, this message translates to:
  /// **'Blocked numbers'**
  String get blockedNumbers;

  /// No description provided for @blockedNumbersBody.
  ///
  /// In en, this message translates to:
  /// **'The phone\'s own list, shared with the Phone app.'**
  String get blockedNumbersBody;

  /// No description provided for @spamRules.
  ///
  /// In en, this message translates to:
  /// **'Your rules'**
  String get spamRules;

  /// No description provided for @spamRulesBody.
  ///
  /// In en, this message translates to:
  /// **'A text a rule catches arrives without a notification and is kept under Spam and blocked. Nothing is deleted, and nothing about your texts leaves this phone. A rule never catches your contacts, people you wrote to, or senders you marked as not spam.'**
  String get spamRulesBody;

  /// No description provided for @ruleNames.
  ///
  /// In en, this message translates to:
  /// **'Senders that are a name'**
  String get ruleNames;

  /// No description provided for @ruleNamesBody.
  ///
  /// In en, this message translates to:
  /// **'Like \"MyBank\" instead of a number. Banks, couriers and login codes often come this way.'**
  String get ruleNamesBody;

  /// No description provided for @ruleShortCodes.
  ///
  /// In en, this message translates to:
  /// **'Short numbers'**
  String get ruleShortCodes;

  /// No description provided for @ruleShortCodesBody.
  ///
  /// In en, this message translates to:
  /// **'Senders with up to six digits. Login codes and service notices often come this way.'**
  String get ruleShortCodesBody;

  /// No description provided for @ruleAbroad.
  ///
  /// In en, this message translates to:
  /// **'Numbers from abroad'**
  String get ruleAbroad;

  /// No description provided for @ruleAbroadBody.
  ///
  /// In en, this message translates to:
  /// **'Numbers with another country code than yours ({code}).'**
  String ruleAbroadBody(String code);

  /// No description provided for @ruleAbroadNeedsNumber.
  ///
  /// In en, this message translates to:
  /// **'For this the app needs your own number with its country code. Type it in Settings, under Your number.'**
  String get ruleAbroadNeedsNumber;

  /// No description provided for @ruleWords.
  ///
  /// In en, this message translates to:
  /// **'Words'**
  String get ruleWords;

  /// No description provided for @ruleWordsBody.
  ///
  /// In en, this message translates to:
  /// **'A text with one of these words in it is caught.'**
  String get ruleWordsBody;

  /// No description provided for @ruleWordHint.
  ///
  /// In en, this message translates to:
  /// **'A word or a phrase'**
  String get ruleWordHint;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @allowedSenders.
  ///
  /// In en, this message translates to:
  /// **'Not spam'**
  String get allowedSenders;

  /// No description provided for @allowedSendersBody.
  ///
  /// In en, this message translates to:
  /// **'Senders you marked as not spam. No rule catches them.'**
  String get allowedSendersBody;

  /// No description provided for @linkFromUnknown.
  ///
  /// In en, this message translates to:
  /// **'Link from an unknown sender'**
  String get linkFromUnknown;

  /// No description provided for @showLink.
  ///
  /// In en, this message translates to:
  /// **'Show link'**
  String get showLink;

  /// No description provided for @copyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy {code}'**
  String copyCode(String code);

  /// No description provided for @codeCopied.
  ///
  /// In en, this message translates to:
  /// **'Code copied'**
  String get codeCopied;

  /// No description provided for @nativeCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy %s'**
  String get nativeCopyCode;

  /// No description provided for @kindAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get kindAll;

  /// No description provided for @kindPersonal.
  ///
  /// In en, this message translates to:
  /// **'Personal'**
  String get kindPersonal;

  /// No description provided for @kindTransactions.
  ///
  /// In en, this message translates to:
  /// **'Transactions'**
  String get kindTransactions;

  /// No description provided for @kindCodes.
  ///
  /// In en, this message translates to:
  /// **'Codes'**
  String get kindCodes;

  /// No description provided for @kindOffers.
  ///
  /// In en, this message translates to:
  /// **'Offers'**
  String get kindOffers;

  /// No description provided for @nothingOfKind.
  ///
  /// In en, this message translates to:
  /// **'No conversations of this kind.'**
  String get nothingOfKind;

  /// No description provided for @sortByKind.
  ///
  /// In en, this message translates to:
  /// **'Sort conversations by kind'**
  String get sortByKind;

  /// No description provided for @sortByKindBody.
  ///
  /// In en, this message translates to:
  /// **'Adds tabs above the list: Personal, Transactions, Codes and Offers. Decided on this phone, by the newest text of each conversation.'**
  String get sortByKindBody;

  /// No description provided for @deleteCodes.
  ///
  /// In en, this message translates to:
  /// **'Delete one-time codes after a day'**
  String get deleteCodes;

  /// No description provided for @deleteCodesBody.
  ///
  /// In en, this message translates to:
  /// **'A text with a one-time code is deleted 24 hours after it arrives, unless you starred it. Only codes that arrive from now on, and only while ZT Messages is the default app.'**
  String get deleteCodesBody;

  /// No description provided for @privateChat.
  ///
  /// In en, this message translates to:
  /// **'Private chat'**
  String get privateChat;

  /// No description provided for @privateChatOn.
  ///
  /// In en, this message translates to:
  /// **'On for this phone'**
  String get privateChatOn;

  /// No description provided for @privateChatOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get privateChatOff;

  /// No description provided for @privateChatIntro.
  ///
  /// In en, this message translates to:
  /// **'Private chat carries messages between Zero-Trust users end to end encrypted, over the internet instead of as texts, with the Signal protocol. To start one, send someone your invite (a link or QR code), or use theirs.'**
  String get privateChatIntro;

  /// No description provided for @privateChatSwitch.
  ///
  /// In en, this message translates to:
  /// **'Private chat on this phone'**
  String get privateChatSwitch;

  /// No description provided for @privateChatSwitchBody.
  ///
  /// In en, this message translates to:
  /// **'Makes this phone\'s chat keys and lists their public halves under your account, so people can start a private conversation with you. The private halves never leave this phone.'**
  String get privateChatSwitchBody;

  /// No description provided for @chatKeysListed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This phone\'s keys are listed. 1 one-time key is waiting to be used.} other{This phone\'s keys are listed. {count} one-time keys are waiting to be used.}}'**
  String chatKeysListed(int count);

  /// No description provided for @chatKeysNotListed.
  ///
  /// In en, this message translates to:
  /// **'The keys are on this phone but not listed under your account yet.'**
  String get chatKeysNotListed;

  /// No description provided for @chatTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get chatTryAgain;

  /// No description provided for @chatProblemOffline.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach your account. Check the connection and try again.'**
  String get chatProblemOffline;

  /// No description provided for @chatProblemNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'Private chat isn\'t open for accounts yet. Try again after the next update.'**
  String get chatProblemNotSetUp;

  /// No description provided for @chatProblemTooManyDevices.
  ///
  /// In en, this message translates to:
  /// **'Private chat is on five phones of this account already. Turn it off on one of them first.'**
  String get chatProblemTooManyDevices;

  /// No description provided for @chatProblemPhone.
  ///
  /// In en, this message translates to:
  /// **'Private chat couldn\'t start on this phone.'**
  String get chatProblemPhone;

  /// No description provided for @chatTurnOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn private chat off?'**
  String get chatTurnOffTitle;

  /// No description provided for @chatTurnOffBody.
  ///
  /// In en, this message translates to:
  /// **'This phone\'s chat keys are deleted and taken off your account\'s list. Nobody can start a private conversation with this phone until you turn it on again, and it gets new keys then.'**
  String get chatTurnOffBody;

  /// No description provided for @chatTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get chatTurnOff;

  /// No description provided for @chatWhatServerKeeps.
  ///
  /// In en, this message translates to:
  /// **'What the server keeps for this: the public keys, which account and phone they belong to, and when the phone last checked in. It can\'t read a message with them.'**
  String get chatWhatServerKeeps;

  /// No description provided for @privateChats.
  ///
  /// In en, this message translates to:
  /// **'Private chats'**
  String get privateChats;

  /// No description provided for @privateChatsNew.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new} other{{count} new}}'**
  String privateChatsNew(int count);

  /// No description provided for @privateChatEncrypted.
  ///
  /// In en, this message translates to:
  /// **'Private chat · end-to-end encrypted'**
  String get privateChatEncrypted;

  /// No description provided for @ztUser.
  ///
  /// In en, this message translates to:
  /// **'ZT user'**
  String get ztUser;

  /// No description provided for @chatNoneYet.
  ///
  /// In en, this message translates to:
  /// **'No private chats yet'**
  String get chatNoneYet;

  /// No description provided for @chatNoneYetBody.
  ///
  /// In en, this message translates to:
  /// **'Private chats go between people who use ZT Messages with private chat on. To start one, tap New chat and send your invite, or use someone else\'s. Messages travel over the internet, encrypted on this phone, and only the other person\'s phones can open them.'**
  String get chatNoneYetBody;

  /// No description provided for @chatNeedsNewer.
  ///
  /// In en, this message translates to:
  /// **'This message needs a newer version of ZT Messages.'**
  String get chatNeedsNewer;

  /// No description provided for @chatKeyChanged.
  ///
  /// In en, this message translates to:
  /// **'This came from a new account key for this person. Compare keys with them before you trust it.'**
  String get chatKeyChanged;

  /// No description provided for @chatNotRunning.
  ///
  /// In en, this message translates to:
  /// **'Private chat is off on this phone, or the app is locked.'**
  String get chatNotRunning;

  /// No description provided for @chatWriteHint.
  ///
  /// In en, this message translates to:
  /// **'Private message'**
  String get chatWriteHint;

  /// No description provided for @chatTooLong.
  ///
  /// In en, this message translates to:
  /// **'This message is too long.'**
  String get chatTooLong;

  /// No description provided for @chatProblemNoPrivateChat.
  ///
  /// In en, this message translates to:
  /// **'They don\'t use private chat (any more).'**
  String get chatProblemNoPrivateChat;

  /// No description provided for @chatProblemIdentityChanged.
  ///
  /// In en, this message translates to:
  /// **'Their account key changed, so nothing was sent. Compare keys with them first.'**
  String get chatProblemIdentityChanged;

  /// No description provided for @chatProblemTooMany.
  ///
  /// In en, this message translates to:
  /// **'Too many messages right now. Try again later.'**
  String get chatProblemTooMany;

  /// No description provided for @chatProblemNotOn.
  ///
  /// In en, this message translates to:
  /// **'Private chat is off on this phone.'**
  String get chatProblemNotOn;

  /// No description provided for @chatProblemFailed.
  ///
  /// In en, this message translates to:
  /// **'No connection.'**
  String get chatProblemFailed;

  /// No description provided for @chatYou.
  ///
  /// In en, this message translates to:
  /// **'You: {text}'**
  String chatYou(String text);

  /// No description provided for @chatNewChat.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get chatNewChat;

  /// No description provided for @chatMyInvite.
  ///
  /// In en, this message translates to:
  /// **'Show my invite'**
  String get chatMyInvite;

  /// No description provided for @chatMyInviteHint.
  ///
  /// In en, this message translates to:
  /// **'A link or QR code others use to write to you privately'**
  String get chatMyInviteHint;

  /// No description provided for @chatUseInvite.
  ///
  /// In en, this message translates to:
  /// **'Use an invite'**
  String get chatUseInvite;

  /// No description provided for @chatUseInviteHint.
  ///
  /// In en, this message translates to:
  /// **'Paste someone\'s invite link, or scan their QR code.'**
  String get chatUseInviteHint;

  /// No description provided for @chatInviteTitle.
  ///
  /// In en, this message translates to:
  /// **'My invite'**
  String get chatInviteTitle;

  /// No description provided for @chatInviteName.
  ///
  /// In en, this message translates to:
  /// **'Your name in the invite'**
  String get chatInviteName;

  /// No description provided for @chatInviteNameHint.
  ///
  /// In en, this message translates to:
  /// **'Optional. Whoever opens the invite sees it.'**
  String get chatInviteNameHint;

  /// No description provided for @chatInviteQr.
  ///
  /// In en, this message translates to:
  /// **'Your invite as a QR code'**
  String get chatInviteQr;

  /// No description provided for @chatInviteCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get chatInviteCopy;

  /// No description provided for @chatInviteCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get chatInviteCopied;

  /// No description provided for @chatInviteSend.
  ///
  /// In en, this message translates to:
  /// **'Send link'**
  String get chatInviteSend;

  /// No description provided for @chatInviteMessage.
  ///
  /// In en, this message translates to:
  /// **'Write to me privately in ZT Messages: {link}'**
  String chatInviteMessage(String link);

  /// No description provided for @chatInviteExplain.
  ///
  /// In en, this message translates to:
  /// **'Whoever opens this link or scans this code can write to you privately in ZT Messages. It carries your account\'s key, so their chat with you is checked from the first message. Send it only to people you want to hear from.'**
  String get chatInviteExplain;

  /// No description provided for @chatInviteLink.
  ///
  /// In en, this message translates to:
  /// **'Invite link'**
  String get chatInviteLink;

  /// No description provided for @chatScanQr.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get chatScanQr;

  /// No description provided for @chatInviteFrom.
  ///
  /// In en, this message translates to:
  /// **'Invite from {name}'**
  String chatInviteFrom(String name);

  /// No description provided for @chatStartChat.
  ///
  /// In en, this message translates to:
  /// **'Start chat'**
  String get chatStartChat;

  /// No description provided for @chatInviteInvalid.
  ///
  /// In en, this message translates to:
  /// **'This isn\'t a ZT Messages invite. Check that the whole link was copied.'**
  String get chatInviteInvalid;

  /// No description provided for @chatInviteOwn.
  ///
  /// In en, this message translates to:
  /// **'This is your own invite. Send it to the person you want to chat with.'**
  String get chatInviteOwn;

  /// No description provided for @chatInviteNoChat.
  ///
  /// In en, this message translates to:
  /// **'They don\'t have private chat on right now. Ask them to turn it on in ZT Messages, then try again.'**
  String get chatInviteNoChat;

  /// No description provided for @chatInviteKeysDiffer.
  ///
  /// In en, this message translates to:
  /// **'The key the server has for them doesn\'t match this invite, so the chat wasn\'t started. Ask them for a new invite, in person if you can.'**
  String get chatInviteKeysDiffer;

  /// No description provided for @chatInviteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t check the invite. Check the connection and try again.'**
  String get chatInviteFailed;

  /// No description provided for @chatVerified.
  ///
  /// In en, this message translates to:
  /// **'Key checked with their invite'**
  String get chatVerified;

  /// No description provided for @chatVerifiedEncrypted.
  ///
  /// In en, this message translates to:
  /// **'Private chat · key checked'**
  String get chatVerifiedEncrypted;

  /// No description provided for @chatRename.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get chatRename;

  /// No description provided for @chatRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'What to call them'**
  String get chatRenameTitle;

  /// No description provided for @chatFindMe.
  ///
  /// In en, this message translates to:
  /// **'Let people find me by my number'**
  String get chatFindMe;

  /// No description provided for @chatFindMeOn.
  ///
  /// In en, this message translates to:
  /// **'On: people who have your number can start a private chat'**
  String get chatFindMeOn;

  /// No description provided for @chatFindMeOff.
  ///
  /// In en, this message translates to:
  /// **'Off: only people with your invite can find you'**
  String get chatFindMeOff;

  /// No description provided for @chatFindMeIntro.
  ///
  /// In en, this message translates to:
  /// **'Turn this on so people who already have your phone number can find you in private chat, without an invite. We text you a one-time code to check the number is yours.'**
  String get chatFindMeIntro;

  /// No description provided for @chatFindMeNumber.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get chatFindMeNumber;

  /// No description provided for @chatFindMeSend.
  ///
  /// In en, this message translates to:
  /// **'Text me a code'**
  String get chatFindMeSend;

  /// No description provided for @chatFindMeCodeSent.
  ///
  /// In en, this message translates to:
  /// **'We texted a code to {number}. It works for 10 minutes.'**
  String chatFindMeCodeSent(String number);

  /// No description provided for @chatFindMeCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get chatFindMeCode;

  /// No description provided for @chatFindMeCheck.
  ///
  /// In en, this message translates to:
  /// **'Check the code'**
  String get chatFindMeCheck;

  /// No description provided for @chatFindMeOtherNumber.
  ///
  /// In en, this message translates to:
  /// **'Use another number'**
  String get chatFindMeOtherNumber;

  /// No description provided for @chatFindMeListed.
  ///
  /// In en, this message translates to:
  /// **'People who have your number can find you in private chat. Your messages stay end-to-end encrypted either way.'**
  String get chatFindMeListed;

  /// No description provided for @chatFindMeStop.
  ///
  /// In en, this message translates to:
  /// **'Stop and delete my number'**
  String get chatFindMeStop;

  /// No description provided for @chatFindMeLimits.
  ///
  /// In en, this message translates to:
  /// **'What this means: Zero Trust keeps a scrambled form of your number (a keyed hash), never the number itself. Phone numbers are few, so anyone who also got our secret key could work the number back out; it guards against a stolen copy of the table, not against us. Twilio, the company that texts the code, sees your number when it sends it. Anyone who has your number can see that you use private chat. Codes go to Israeli numbers only for now, at most 3 a day. Stopping deletes the scrambled number at once.'**
  String get chatFindMeLimits;

  /// No description provided for @chatFindNumber.
  ///
  /// In en, this message translates to:
  /// **'Find by phone number'**
  String get chatFindNumber;

  /// No description provided for @chatFindNumberHint.
  ///
  /// In en, this message translates to:
  /// **'For people who let others find them by number'**
  String get chatFindNumberHint;

  /// No description provided for @chatFindNumberIntro.
  ///
  /// In en, this message translates to:
  /// **'Type their number. You find them only if they turned on \"Let people find me by my number\"; if not, send them your invite instead. Up to 200 lookups a day, together with Find my ZT Contacts.'**
  String get chatFindNumberIntro;

  /// No description provided for @chatFindNumberGo.
  ///
  /// In en, this message translates to:
  /// **'Find'**
  String get chatFindNumberGo;

  /// No description provided for @chatFindNumberNone.
  ///
  /// In en, this message translates to:
  /// **'Nobody with that number lets others find them yet. Send them your invite instead.'**
  String get chatFindNumberNone;

  /// No description provided for @chatFindNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'Finding people by number isn\'t set up on the server yet.'**
  String get chatFindNotSetUp;

  /// No description provided for @chatFindBadNumber.
  ///
  /// In en, this message translates to:
  /// **'That doesn\'t look like a phone number.'**
  String get chatFindBadNumber;

  /// No description provided for @chatFindNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Codes go to Israeli numbers only, for now.'**
  String get chatFindNotAllowed;

  /// No description provided for @chatFindTooMany.
  ///
  /// In en, this message translates to:
  /// **'That\'s today\'s limit. Try again tomorrow.'**
  String get chatFindTooMany;

  /// No description provided for @chatFindWrongCode.
  ///
  /// In en, this message translates to:
  /// **'That code is wrong or ran out. Check it, or ask for a new one.'**
  String get chatFindWrongCode;

  /// No description provided for @chatFindFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the server. Check the connection and try again.'**
  String get chatFindFailed;

  /// No description provided for @chatReply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get chatReply;

  /// No description provided for @chatEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get chatEdit;

  /// No description provided for @chatEditing.
  ///
  /// In en, this message translates to:
  /// **'Editing message'**
  String get chatEditing;

  /// No description provided for @chatEdited.
  ///
  /// In en, this message translates to:
  /// **'edited'**
  String get chatEdited;

  /// No description provided for @chatDeleteForEveryone.
  ///
  /// In en, this message translates to:
  /// **'Delete for everyone'**
  String get chatDeleteForEveryone;

  /// No description provided for @chatDeleteForMe.
  ///
  /// In en, this message translates to:
  /// **'Delete for me'**
  String get chatDeleteForMe;

  /// No description provided for @chatDeleteEveryoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete for everyone?'**
  String get chatDeleteEveryoneTitle;

  /// No description provided for @chatDeleteEveryoneBody.
  ///
  /// In en, this message translates to:
  /// **'It goes from their phones too. They\'ll see that a message was deleted.'**
  String get chatDeleteEveryoneBody;

  /// No description provided for @chatDeleteMeTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete for you?'**
  String get chatDeleteMeTitle;

  /// No description provided for @chatDeleteMeBody.
  ///
  /// In en, this message translates to:
  /// **'It goes from your phones only. They keep their copy.'**
  String get chatDeleteMeBody;

  /// No description provided for @chatDeleted.
  ///
  /// In en, this message translates to:
  /// **'This message was deleted'**
  String get chatDeleted;

  /// No description provided for @chatTyping.
  ///
  /// In en, this message translates to:
  /// **'typing…'**
  String get chatTyping;

  /// No description provided for @chatReplyingTo.
  ///
  /// In en, this message translates to:
  /// **'Replying to {name}'**
  String chatReplyingTo(String name);

  /// No description provided for @chatYouName.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get chatYouName;

  /// No description provided for @chatChangeFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send that. Check the connection and try again.'**
  String get chatChangeFailed;

  /// No description provided for @chatTickSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get chatTickSent;

  /// No description provided for @chatTickDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get chatTickDelivered;

  /// No description provided for @chatTickRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get chatTickRead;

  /// No description provided for @chatReadReceipts.
  ///
  /// In en, this message translates to:
  /// **'Read receipts'**
  String get chatReadReceipts;

  /// No description provided for @chatReadReceiptsBody.
  ///
  /// In en, this message translates to:
  /// **'Let people see when you read their messages. When it\'s off, you don\'t see when they read yours either.'**
  String get chatReadReceiptsBody;

  /// No description provided for @chatTypingSetting.
  ///
  /// In en, this message translates to:
  /// **'Typing indicator'**
  String get chatTypingSetting;

  /// No description provided for @chatTypingSettingBody.
  ///
  /// In en, this message translates to:
  /// **'Let people see when you\'re writing to them. When it\'s off, you don\'t see when they write either.'**
  String get chatTypingSettingBody;

  /// No description provided for @chatCompareKeys.
  ///
  /// In en, this message translates to:
  /// **'Compare keys'**
  String get chatCompareKeys;

  /// No description provided for @chatCompareIntro.
  ///
  /// In en, this message translates to:
  /// **'Compare these numbers with {name}, in person or on a call you trust, or scan the code on their phone. If they match, your messages go only to them.'**
  String chatCompareIntro(String name);

  /// No description provided for @chatCompareScan.
  ///
  /// In en, this message translates to:
  /// **'Scan their code'**
  String get chatCompareScan;

  /// No description provided for @chatCompareMatch.
  ///
  /// In en, this message translates to:
  /// **'The keys match. This chat is marked as checked.'**
  String get chatCompareMatch;

  /// No description provided for @chatCompareNoMatch.
  ///
  /// In en, this message translates to:
  /// **'These keys don\'t match. Don\'t trust this chat until you\'ve talked to them.'**
  String get chatCompareNoMatch;

  /// No description provided for @chatCompareMarkChecked.
  ///
  /// In en, this message translates to:
  /// **'They match: mark as checked'**
  String get chatCompareMarkChecked;

  /// No description provided for @chatCompareChecked.
  ///
  /// In en, this message translates to:
  /// **'You checked this key.'**
  String get chatCompareChecked;

  /// No description provided for @chatCompareNoKey.
  ///
  /// In en, this message translates to:
  /// **'There\'s no key to compare yet. Try again when you\'re online.'**
  String get chatCompareNoKey;

  /// No description provided for @chatMarkCheckedTitle.
  ///
  /// In en, this message translates to:
  /// **'Mark as checked?'**
  String get chatMarkCheckedTitle;

  /// No description provided for @chatMarkCheckedBody.
  ///
  /// In en, this message translates to:
  /// **'Only do this if all 60 digits are the same on both phones.'**
  String get chatMarkCheckedBody;

  /// No description provided for @chatNoteBroken.
  ///
  /// In en, this message translates to:
  /// **'A message from {name} couldn\'t be opened on this phone. Their phone was asked to start over: ask them to send it again.'**
  String chatNoteBroken(String name);

  /// No description provided for @chatNoteReset.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s phone couldn\'t open a message from you. It works again now: send again anything that didn\'t arrive.'**
  String chatNoteReset(String name);

  /// No description provided for @chatWake.
  ///
  /// In en, this message translates to:
  /// **'Check for messages while closed'**
  String get chatWake;

  /// No description provided for @chatWakeBody.
  ///
  /// In en, this message translates to:
  /// **'About every 15 minutes, this phone asks the server whether a private message waits for it, with a secret that can\'t read anything. The notification names nobody.'**
  String get chatWakeBody;

  /// No description provided for @chatPush.
  ///
  /// In en, this message translates to:
  /// **'Instant, with UnifiedPush'**
  String get chatPush;

  /// No description provided for @chatPushNone.
  ///
  /// In en, this message translates to:
  /// **'Install a UnifiedPush app, such as ntfy, to get private messages at once. Google\'s push service is never used.'**
  String get chatPushNone;

  /// No description provided for @chatPushUsing.
  ///
  /// In en, this message translates to:
  /// **'Using {name}. The server sends it an empty push when a message waits.'**
  String chatPushUsing(String name);

  /// No description provided for @chatPushPick.
  ///
  /// In en, this message translates to:
  /// **'Tap to choose your UnifiedPush app.'**
  String get chatPushPick;

  /// No description provided for @chatPushOff.
  ///
  /// In en, this message translates to:
  /// **'Don\'t use one'**
  String get chatPushOff;

  /// No description provided for @chatFindContacts.
  ///
  /// In en, this message translates to:
  /// **'Find my ZT Contacts'**
  String get chatFindContacts;

  /// No description provided for @chatFindContactsBody.
  ///
  /// In en, this message translates to:
  /// **'Check which numbers in ZT Contacts belong to people on private chat who let others find them by number. Numbers go to the server hashed. It keeps no list of them, but it could work a number out from its hash. Up to 150 numbers a day.'**
  String get chatFindContactsBody;

  /// No description provided for @chatContactsTitle.
  ///
  /// In en, this message translates to:
  /// **'Your contacts on private chat'**
  String get chatContactsTitle;

  /// No description provided for @chatContactsHint.
  ///
  /// In en, this message translates to:
  /// **'People in ZT Contacts you can write to here'**
  String get chatContactsHint;

  /// No description provided for @chatContactsOff.
  ///
  /// In en, this message translates to:
  /// **'Find my ZT Contacts is off. Turn it on to see which of your contacts you can write to in private chat.'**
  String get chatContactsOff;

  /// No description provided for @chatContactsTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get chatContactsTurnOn;

  /// No description provided for @chatContactsNone.
  ///
  /// In en, this message translates to:
  /// **'None of your contacts can be found yet. Their numbers are checked again after a week.'**
  String get chatContactsNone;

  /// No description provided for @chatContactsLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more number will be checked in the next days.} other{{count} more numbers will be checked in the next days.}}'**
  String chatContactsLeft(int count);

  /// No description provided for @chatProblemMediaNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'Pictures and voice notes aren\'t set up on the server yet.'**
  String get chatProblemMediaNotSetUp;

  /// No description provided for @chatProblemMediaFull.
  ///
  /// In en, this message translates to:
  /// **'Your sent pictures and voice notes are full (300 MB). They go after 30 days.'**
  String get chatProblemMediaFull;

  /// No description provided for @chatPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture'**
  String get chatPicture;

  /// No description provided for @chatVoiceNote.
  ///
  /// In en, this message translates to:
  /// **'Voice note'**
  String get chatVoiceNote;

  /// No description provided for @chatSendPicture.
  ///
  /// In en, this message translates to:
  /// **'Send a picture'**
  String get chatSendPicture;

  /// No description provided for @chatRecordVoice.
  ///
  /// In en, this message translates to:
  /// **'Record a voice note'**
  String get chatRecordVoice;

  /// No description provided for @chatRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get chatRecording;

  /// No description provided for @chatSendVoice.
  ///
  /// In en, this message translates to:
  /// **'Send voice note'**
  String get chatSendVoice;

  /// No description provided for @chatCancelVoice.
  ///
  /// In en, this message translates to:
  /// **'Throw away'**
  String get chatCancelVoice;

  /// No description provided for @chatMicNeeded.
  ///
  /// In en, this message translates to:
  /// **'Allow the microphone to record voice notes.'**
  String get chatMicNeeded;

  /// No description provided for @chatMediaGone.
  ///
  /// In en, this message translates to:
  /// **'This file is no longer on the server (files stay 30 days).'**
  String get chatMediaGone;

  /// No description provided for @chatMediaFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this file. Tap to try again.'**
  String get chatMediaFailed;

  /// No description provided for @chatPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get chatPlay;

  /// No description provided for @chatStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get chatStop;

  /// No description provided for @chatPictureUnreadable.
  ///
  /// In en, this message translates to:
  /// **'That file can\'t be read as a picture.'**
  String get chatPictureUnreadable;

  /// No description provided for @chatAttachVideoHint.
  ///
  /// In en, this message translates to:
  /// **'Up to 8 MB. A bigger video is made smaller on your phone first.'**
  String get chatAttachVideoHint;

  /// No description provided for @chatAttachFileHint.
  ///
  /// In en, this message translates to:
  /// **'Any file up to 8 MB.'**
  String get chatAttachFileHint;

  /// No description provided for @chatFileTooBig.
  ///
  /// In en, this message translates to:
  /// **'This file is too big for private chat. At most {size} fits.'**
  String chatFileTooBig(String size);

  /// No description provided for @chatVideoTooLong.
  ///
  /// In en, this message translates to:
  /// **'This video is too long for private chat. About {minutes} minutes fit.'**
  String chatVideoTooLong(int minutes);

  /// No description provided for @chatNoAppOpens.
  ///
  /// In en, this message translates to:
  /// **'No app on this phone opens this file.'**
  String get chatNoAppOpens;

  /// No description provided for @webLink.
  ///
  /// In en, this message translates to:
  /// **'Web companion'**
  String get webLink;

  /// No description provided for @webLinkOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get webLinkOff;

  /// No description provided for @webLinkOn.
  ///
  /// In en, this message translates to:
  /// **'On. Open messages.zerotrust.bz on your computer.'**
  String get webLinkOn;

  /// No description provided for @webLinkUsed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A browser is connected now} other{{count} browser tabs are connected now}}'**
  String webLinkUsed(int count);

  /// No description provided for @webLinkSwitch.
  ///
  /// In en, this message translates to:
  /// **'Use ZT Messages in a browser'**
  String get webLinkSwitch;

  /// No description provided for @webLinkIntro.
  ///
  /// In en, this message translates to:
  /// **'Read and send your texts and private chats from a computer, at messages.zerotrust.bz. Sign in there with your Zero-Trust account. No code to scan.'**
  String get webLinkIntro;

  /// No description provided for @webLinkHowTitle.
  ///
  /// In en, this message translates to:
  /// **'How it works'**
  String get webLinkHowTitle;

  /// No description provided for @webLinkHow.
  ///
  /// In en, this message translates to:
  /// **'The browser asks, and this phone answers. Everything between them is encrypted with a key only your account has, so the server passes on bytes it can\'t read and keeps none of them. Your messages stay on this phone.'**
  String get webLinkHow;

  /// No description provided for @webLinkNeedsTitle.
  ///
  /// In en, this message translates to:
  /// **'What it needs'**
  String get webLinkNeedsTitle;

  /// No description provided for @webLinkNeeds.
  ///
  /// In en, this message translates to:
  /// **'This phone must be on, online, and ZT Messages unlocked. While a browser is connected, a notification shows and the app stays unlocked. Spam, blocked and private conversations are never shown in the browser.'**
  String get webLinkNeeds;

  /// No description provided for @webLinkAddress.
  ///
  /// In en, this message translates to:
  /// **'messages.zerotrust.bz'**
  String get webLinkAddress;

  /// No description provided for @webLinkCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy the address'**
  String get webLinkCopy;

  /// No description provided for @webLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Address copied.'**
  String get webLinkCopied;

  /// No description provided for @webLinkNoConnection.
  ///
  /// In en, this message translates to:
  /// **'Can\'t connect right now. Trying again.'**
  String get webLinkNoConnection;

  /// No description provided for @webLinkNeedsAccount.
  ///
  /// In en, this message translates to:
  /// **'Needs a Zero-Trust account.'**
  String get webLinkNeedsAccount;

  /// No description provided for @nativeWebLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'A browser is using ZT Messages'**
  String get nativeWebLinkTitle;

  /// No description provided for @nativeWebLinkText.
  ///
  /// In en, this message translates to:
  /// **'It shows and sends messages through this phone.'**
  String get nativeWebLinkText;

  /// No description provided for @webTexts.
  ///
  /// In en, this message translates to:
  /// **'Texts'**
  String get webTexts;

  /// No description provided for @webChats.
  ///
  /// In en, this message translates to:
  /// **'Private chats'**
  String get webChats;

  /// No description provided for @webPhoneThere.
  ///
  /// In en, this message translates to:
  /// **'Connected to {name}'**
  String webPhoneThere(String name);

  /// No description provided for @webPhoneThereNoName.
  ///
  /// In en, this message translates to:
  /// **'Connected to your phone'**
  String get webPhoneThereNoName;

  /// No description provided for @webPhoneConnecting.
  ///
  /// In en, this message translates to:
  /// **'Looking for your phone…'**
  String get webPhoneConnecting;

  /// No description provided for @webPhoneAway.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach your phone'**
  String get webPhoneAway;

  /// No description provided for @webPhoneAwayHelp.
  ///
  /// In en, this message translates to:
  /// **'On your phone, open ZT Messages, unlock it, and turn on Settings > Web companion. The phone must be online and signed in to this account.'**
  String get webPhoneAwayHelp;

  /// No description provided for @webTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get webTryAgain;

  /// No description provided for @webNoTexts.
  ///
  /// In en, this message translates to:
  /// **'No texts'**
  String get webNoTexts;

  /// No description provided for @webNoChats.
  ///
  /// In en, this message translates to:
  /// **'No private chats yet. Start one on your phone.'**
  String get webNoChats;

  /// No description provided for @webNeedsRead.
  ///
  /// In en, this message translates to:
  /// **'ZT Messages can\'t read texts on your phone yet. Make it the default SMS app there.'**
  String get webNeedsRead;

  /// No description provided for @webNoChat.
  ///
  /// In en, this message translates to:
  /// **'Private chat is off on your phone.'**
  String get webNoChat;

  /// No description provided for @webPick.
  ///
  /// In en, this message translates to:
  /// **'Pick a conversation'**
  String get webPick;

  /// No description provided for @webWrite.
  ///
  /// In en, this message translates to:
  /// **'Write a message'**
  String get webWrite;

  /// No description provided for @webSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get webSend;

  /// No description provided for @webNewText.
  ///
  /// In en, this message translates to:
  /// **'New text'**
  String get webNewText;

  /// No description provided for @webNumber.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get webNumber;

  /// No description provided for @webCouldntSend.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send. Check your phone.'**
  String get webCouldntSend;

  /// No description provided for @webNotDefault.
  ///
  /// In en, this message translates to:
  /// **'To send texts from here, make ZT Messages the default SMS app on your phone.'**
  String get webNotDefault;

  /// No description provided for @webCouldntLoad.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this from your phone.'**
  String get webCouldntLoad;

  /// No description provided for @webEarlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier messages'**
  String get webEarlier;

  /// No description provided for @webShowPicture.
  ///
  /// In en, this message translates to:
  /// **'Show picture'**
  String get webShowPicture;

  /// No description provided for @webOnPhone.
  ///
  /// In en, this message translates to:
  /// **'Open it on your phone'**
  String get webOnPhone;

  /// No description provided for @webTooBig.
  ///
  /// In en, this message translates to:
  /// **'Too big to show here. Open it on your phone.'**
  String get webTooBig;

  /// No description provided for @webSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get webSettings;

  /// No description provided for @webDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted message'**
  String get webDeleted;

  /// No description provided for @webNewer.
  ///
  /// In en, this message translates to:
  /// **'This message needs a newer version of this page.'**
  String get webNewer;

  /// No description provided for @webPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture'**
  String get webPicture;

  /// No description provided for @webVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get webVideo;

  /// No description provided for @webVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice message'**
  String get webVoice;

  /// No description provided for @webFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get webFile;

  /// No description provided for @webNotSent.
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get webNotSent;

  /// No description provided for @webSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get webSending;

  /// No description provided for @webWaiting.
  ///
  /// In en, this message translates to:
  /// **'Not downloaded yet. Open it on your phone.'**
  String get webWaiting;

  /// No description provided for @webBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get webBack;

  /// No description provided for @webThroughPhone.
  ///
  /// In en, this message translates to:
  /// **'Messages are shown and sent through your phone, encrypted on the way. Nothing is kept in this browser.'**
  String get webThroughPhone;

  /// No description provided for @chatNewGroup.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get chatNewGroup;

  /// No description provided for @chatNewGroupHint.
  ///
  /// In en, this message translates to:
  /// **'Several people from your private chats'**
  String get chatNewGroupHint;

  /// No description provided for @chatGroupName.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get chatGroupName;

  /// No description provided for @chatGroupPick.
  ///
  /// In en, this message translates to:
  /// **'Who is in it'**
  String get chatGroupPick;

  /// No description provided for @chatGroupNoPeople.
  ///
  /// In en, this message translates to:
  /// **'Start a private chat with someone first: a group is made from people you already chat with.'**
  String get chatGroupNoPeople;

  /// No description provided for @chatGroupCreate.
  ///
  /// In en, this message translates to:
  /// **'Make group'**
  String get chatGroupCreate;

  /// No description provided for @chatGroupCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'The group couldn\'t be made. Check the connection and try again.'**
  String get chatGroupCreateFailed;

  /// No description provided for @chatGroupInfo.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get chatGroupInfo;

  /// No description provided for @chatGroupPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get chatGroupPeople;

  /// No description provided for @chatGroupAdd.
  ///
  /// In en, this message translates to:
  /// **'Add people'**
  String get chatGroupAdd;

  /// No description provided for @chatGroupRemove.
  ///
  /// In en, this message translates to:
  /// **'Take out of the group'**
  String get chatGroupRemove;

  /// No description provided for @chatGroupLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave group'**
  String get chatGroupLeave;

  /// No description provided for @chatGroupLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave this group?'**
  String get chatGroupLeaveTitle;

  /// No description provided for @chatGroupLeaveBody.
  ///
  /// In en, this message translates to:
  /// **'You won\'t get its messages any more. What was said stays on your phones.'**
  String get chatGroupLeaveBody;

  /// No description provided for @chatGroupRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get chatGroupRenameTitle;

  /// No description provided for @chatGroupMaker.
  ///
  /// In en, this message translates to:
  /// **'Made the group'**
  String get chatGroupMaker;

  /// No description provided for @chatGroupYouLeft.
  ///
  /// In en, this message translates to:
  /// **'You\'re no longer in this group.'**
  String get chatGroupYouLeft;

  /// No description provided for @chatGroupHowItWorks.
  ///
  /// In en, this message translates to:
  /// **'Each message is encrypted separately for each person in the group. The server doesn\'t know the group exists.'**
  String get chatGroupHowItWorks;

  /// No description provided for @chatGroupMade.
  ///
  /// In en, this message translates to:
  /// **'{who} made the group \"{name}\"'**
  String chatGroupMade(String who, String name);

  /// No description provided for @chatGroupAdded.
  ///
  /// In en, this message translates to:
  /// **'{who} added {people}'**
  String chatGroupAdded(String who, String people);

  /// No description provided for @chatGroupRemoved.
  ///
  /// In en, this message translates to:
  /// **'{who} took out {people}'**
  String chatGroupRemoved(String who, String people);

  /// No description provided for @chatGroupLeft.
  ///
  /// In en, this message translates to:
  /// **'{who} left'**
  String chatGroupLeft(String who);

  /// No description provided for @chatGroupRenamed.
  ///
  /// In en, this message translates to:
  /// **'{who} named the group \"{name}\"'**
  String chatGroupRenamed(String who, String name);

  /// No description provided for @chatGroupChanged.
  ///
  /// In en, this message translates to:
  /// **'The group changed'**
  String get chatGroupChanged;

  /// No description provided for @chatFrom.
  ///
  /// In en, this message translates to:
  /// **'{name}: {text}'**
  String chatFrom(String name, String text);

  /// No description provided for @smsReactHint.
  ///
  /// In en, this message translates to:
  /// **'Sent as a text, which iPhones and most phones show as a reaction.'**
  String get smsReactHint;

  /// No description provided for @quickReplies.
  ///
  /// In en, this message translates to:
  /// **'Quick replies'**
  String get quickReplies;

  /// No description provided for @quickRepliesBody.
  ///
  /// In en, this message translates to:
  /// **'Short answers offered under a text\'s notification and next to the box to write.'**
  String get quickRepliesBody;

  /// No description provided for @quickRepliesDefault.
  ///
  /// In en, this message translates to:
  /// **'On my way\nCan\'t talk now, I\'ll call you later\nThanks!\nOK, sounds good\nRunning late, sorry'**
  String get quickRepliesDefault;

  /// No description provided for @quickReplyAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get quickReplyAdd;

  /// No description provided for @quickReplyNew.
  ///
  /// In en, this message translates to:
  /// **'New quick reply'**
  String get quickReplyNew;

  /// No description provided for @quickRepliesReset.
  ///
  /// In en, this message translates to:
  /// **'Back to the usual ones'**
  String get quickRepliesReset;

  /// No description provided for @quickRepliesFull.
  ///
  /// In en, this message translates to:
  /// **'There can be 10 quick replies. Remove one to add another.'**
  String get quickRepliesFull;

  /// No description provided for @quickRepliesNone.
  ///
  /// In en, this message translates to:
  /// **'No quick replies.'**
  String get quickRepliesNone;

  /// No description provided for @quickReplyPick.
  ///
  /// In en, this message translates to:
  /// **'Quick reply'**
  String get quickReplyPick;

  /// No description provided for @quickRepliesEdit.
  ///
  /// In en, this message translates to:
  /// **'Change quick replies'**
  String get quickRepliesEdit;

  /// No description provided for @settingsTexts.
  ///
  /// In en, this message translates to:
  /// **'Texts'**
  String get settingsTexts;

  /// No description provided for @settingsSpam.
  ///
  /// In en, this message translates to:
  /// **'Spam and sorting'**
  String get settingsSpam;

  /// No description provided for @settingsChat.
  ///
  /// In en, this message translates to:
  /// **'Private chat and the web'**
  String get settingsChat;

  /// No description provided for @summaryDefaultApp.
  ///
  /// In en, this message translates to:
  /// **'Default app for texts'**
  String get summaryDefaultApp;

  /// No description provided for @summaryNotDefaultApp.
  ///
  /// In en, this message translates to:
  /// **'Not the default app for texts'**
  String get summaryNotDefaultApp;
}

class _AppL10nDelegate extends LocalizationsDelegate<AppL10n> {
  const _AppL10nDelegate();

  @override
  Future<AppL10n> load(Locale locale) {
    return SynchronousFuture<AppL10n>(lookupAppL10n(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'he'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppL10nDelegate old) => false;
}

AppL10n lookupAppL10n(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppL10nEn();
    case 'he':
      return AppL10nHe();
  }

  throw FlutterError(
    'AppL10n.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
