// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_l10n.dart';

// ignore_for_file: type=lint

/// The translations for Hebrew (`he`).
class AppL10nHe extends AppL10n {
  AppL10nHe([String locale = 'he']) : super(locale);

  @override
  String get cancel => 'ביטול';

  @override
  String get delete => 'מחיקה';

  @override
  String get copy => 'העתקה';

  @override
  String get settings => 'הגדרות';

  @override
  String get today => 'היום';

  @override
  String get yesterday => 'אתמול';

  @override
  String get allow => 'אישור';

  @override
  String get setAsDefault => 'הגדרה כברירת מחדל';

  @override
  String get clearSearch => 'ניקוי החיפוש';

  @override
  String get searchMessages => 'חיפוש בהודעות';

  @override
  String get newMessage => 'הודעה חדשה';

  @override
  String get makeDefault =>
      'אפשר להגדיר את ZT Messages כאפליקציית ההודעות כדי לקבל ולשלוח הודעות כאן.';

  @override
  String get makeDefaultNote =>
      'כדאי לדעת: תכונות הצ\'אט של אנדרואיד (RCS) עובדות רק ב-Google Messages.';

  @override
  String get notificationsOff =>
      'ההתראות של ZT Messages כבויות, ולכן הודעות חדשות מגיעות בלי צליל ובלי התראה.';

  @override
  String get showMyMessagesOnly => 'רק להציג את ההודעות שלי';

  @override
  String get welcomeTitle => 'ההודעות שלך, באפליקציה פרטית';

  @override
  String get welcomeBody =>
      'ZT Messages מציגה את ההודעות שכבר נמצאות בטלפון, וכאפליקציית ההודעות שלך היא מקבלת ושולחת הודעות חדשות. ההודעות נשארות במאגר ההודעות של אנדרואיד, כך ששום דבר לא הולך לאיבוד אם חוזרים לאפליקציה הקודמת.';

  @override
  String get noMessagesYet =>
      'אין עדיין הודעות.\nהודעות שנשלחות ומתקבלות יופיעו כאן.';

  @override
  String noMessagesMatch(String query) {
    return 'אין הודעות שמתאימות ל-\"$query\"';
  }

  @override
  String get couldntReadMessages => 'לא ניתן לקרוא את ההודעות בטלפון הזה.';

  @override
  String unreadCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count הודעות שלא נקראו',
      one: 'הודעה אחת שלא נקראה',
    );
    return '$_temp0';
  }

  @override
  String get markAsRead => 'סימון כנקראה';

  @override
  String get deleteConversation => 'מחיקת השיחה';

  @override
  String deleteConversationQuestion(String name) {
    return 'למחוק את השיחה עם $name?';
  }

  @override
  String get deleteConversationBody =>
      'ההודעות שבה יימחקו מהטלפון הזה, בכל האפליקציות. אי אפשר לבטל את הפעולה.';

  @override
  String get needDefaultToChange =>
      'רק אפליקציית ההודעות שמוגדרת כברירת מחדל יכולה לשנות או למחוק הודעות. צריך קודם להגדיר את ZT Messages כברירת מחדל.';

  @override
  String get unknownSender => 'שולח לא ידוע';

  @override
  String get pictureOrGroupMessage => 'הודעת תמונה או הודעה קבוצתית';

  @override
  String get you => 'אני';

  @override
  String youPrefix(String text) {
    return 'אני: $text';
  }

  @override
  String get textMessage => 'הודעת טקסט';

  @override
  String get send => 'שליחה';

  @override
  String get sending => 'נשלחת…';

  @override
  String get notSentTapToRetry => 'לא נשלחה. אפשר להקיש כדי לנסות שוב.';

  @override
  String get couldntSend => 'השליחה נכשלה. כדאי לבדוק שיש בטלפון SIM וקליטה.';

  @override
  String get cantReplyToSender => 'אי אפשר להשיב לשולח הזה.';

  @override
  String get noTextsHere => 'אין עדיין הודעות בשיחה הזו.';

  @override
  String get call => 'חיוג';

  @override
  String get copied => 'הועתק';

  @override
  String get deleteMessageQuestion => 'למחוק את ההודעה?';

  @override
  String get deleteMessageBody => 'היא תימחק מהטלפון הזה, בכל האפליקציות.';

  @override
  String get nameOrNumber => 'שם או מספר';

  @override
  String sendTo(String number) {
    return 'שליחה אל $number';
  }

  @override
  String get noContactsMatchTypeNumber =>
      'אין אנשי קשר מתאימים. אפשר להקליד מספר.';

  @override
  String get typeNameOrNumber => 'אפשר להקליד שם מ-ZT Contacts או מספר.';

  @override
  String get defaultMessagesApp => 'אפליקציית ההודעות';

  @override
  String get defaultMessagesAppOn => 'ZT Messages מקבלת ושולחת את ההודעות שלך';

  @override
  String get defaultMessagesAppOff =>
      'אפליקציה אחרת מטפלת בהודעות. אפשר להקיש כדי לעבור ל-ZT Messages';

  @override
  String get namesFromContacts => 'שמות מ-ZT Contacts';

  @override
  String namesFromContactsBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count אנשי קשר, מוצפנים בטלפון הזה. עורכים ב-ZT Contacts',
      one: 'איש קשר אחד, מוצפן בטלפון הזה. עורכים ב-ZT Contacts',
    );
    return '$_temp0';
  }

  @override
  String get namesWhileLocked => 'שמות בהתראות כשהאפליקציה נעולה';

  @override
  String get namesWhileLockedBody =>
      'שומר את השמות מ-ZT Contacts בטלפון הזה, מוצפנים, כך שהודעה חדשה מציגה ממי היא עוד לפני פתיחת הנעילה. כשזה כבוי, ZT Messages נעולה מציגה את המספר, או את השם מאנשי הקשר של הטלפון.';

  @override
  String get notifications => 'התראות';

  @override
  String get notificationsBody => 'צליל, מסך נעילה ועוד, בהגדרות של אנדרואיד';

  @override
  String simNumber(int slot) {
    return 'SIM $slot';
  }

  @override
  String sendFrom(String sim) {
    return 'שליחה מ-$sim';
  }

  @override
  String get sendFromTitle => 'שליחה מ';

  @override
  String get delivered => 'נמסרה';

  @override
  String get notDelivered => 'לא נמסרה';

  @override
  String get deliveryReports => 'אישורי מסירה';

  @override
  String get deliveryReportsBody =>
      'מבקש מהרשת לאשר שכל הודעה ששלחת הגיעה לטלפון השני. פועל כש-ZT Messages היא אפליקציית ברירת המחדל. חלק מהמפעילים לא תומכים בזה.';

  @override
  String get bubbles => 'בועות';

  @override
  String get bubblesBody =>
      'הודעה חדשה מופיעה כבועה צפה שאפשר לפתוח מעל אפליקציות אחרות ולענות בה. אנדרואיד גם מציג את האנשים שאיתם מתכתבים בקיצורי הדרך של ZT Messages.';

  @override
  String get bubblesBlocked =>
      'אנדרואיד עדיין לא מאפשר ל-ZT Messages להציג בועות.';

  @override
  String get bubblesSelected => 'אנדרואיד מציג בועות רק לשיחות שבוחרים.';

  @override
  String get bubblesAllow => 'אישור';

  @override
  String get bubbleOpen => 'פתיחה';

  @override
  String get more => 'עוד';

  @override
  String get archived => 'ארכיון';

  @override
  String get starred => 'מסומנות בכוכב';

  @override
  String get pin => 'הצמדה לראש הרשימה';

  @override
  String get unpin => 'ביטול ההצמדה';

  @override
  String get pinned => 'מוצמדת';

  @override
  String get archive => 'העברה לארכיון';

  @override
  String get unarchive => 'החזרה לרשימה';

  @override
  String get mute => 'השתקת התראות';

  @override
  String get unmute => 'הפעלת ההתראות מחדש';

  @override
  String get muted => 'ההתראות מושתקות';

  @override
  String get star => 'סימון בכוכב';

  @override
  String get unstar => 'הסרת הכוכב';

  @override
  String get starredText => 'מסומנת בכוכב';

  @override
  String get noArchived =>
      'אין שיחות בארכיון.\nשיחה שבארכיון חוזרת לרשימה כשמגיעה בה הודעה חדשה.';

  @override
  String get noStarred =>
      'אין הודעות מסומנות בכוכב.\nלחיצה ארוכה על הודעה מאפשרת לסמן אותה.';

  @override
  String get conversations => 'שיחות';

  @override
  String get messages => 'הודעות';

  @override
  String get showingOlder => 'מוצגות הודעות ישנות יותר';

  @override
  String get latest => 'מעבר לחדשות ביותר';

  @override
  String get picture => 'תמונה';

  @override
  String get pictureCantShow => 'אי אפשר להציג את התמונה הזו.';

  @override
  String get video => 'סרטון';

  @override
  String get sound => 'הקלטה';

  @override
  String get contactCard => 'כרטיס איש קשר';

  @override
  String get file => 'קובץ';

  @override
  String get noAppToOpen => 'אין בטלפון אפליקציה שיכולה לפתוח את הקובץ הזה.';

  @override
  String get notDownloaded => 'הודעת תמונה ממתינה להורדה.';

  @override
  String get attachPicture => 'צירוף תמונה, סרטון או קובץ';

  @override
  String get removePicture => 'הסרת התמונה';

  @override
  String get pictureUnreadable => 'אי אפשר לקרוא את הקובץ הזה כתמונה.';

  @override
  String get attachVideo => 'סרטון';

  @override
  String get attachVideoHint =>
      'מוקטן בטלפון כדי שייכנס להודעת תמונה. רק קטעים קצרים נכנסים.';

  @override
  String get attachFile => 'קובץ';

  @override
  String get attachFileHint => 'רק קבצים קטנים נכנסים להודעת תמונה.';

  @override
  String get fileUnreadable => 'אי אפשר לקרוא את הקובץ הזה.';

  @override
  String fileTooBig(String size) {
    return 'הקובץ גדול מדי להודעת תמונה. נכנס לכל היותר $size.';
  }

  @override
  String videoTooBig(String size) {
    return 'לא ניתן היה להקטין את הסרטון מספיק. נכנס לכל היותר $size.';
  }

  @override
  String videoTooLong(int seconds) {
    return 'הסרטון ארוך מדי להודעת תמונה. נכנסות בערך $seconds שניות.';
  }

  @override
  String get makingVideoSmaller => 'מקטין את הסרטון…';

  @override
  String get pictureNeedsDefault =>
      'כדי לשלוח תמונה צריך להגדיר את ZT Messages כאפליקציית ההודעות המוגדרת.';

  @override
  String get couldntSendPicture =>
      'לא ניתן היה לשלוח את התמונה. כדאי לבדוק שהנתונים הסלולריים פועלים ולנסות שוב.';

  @override
  String get voiceNeedsDefault =>
      'כדי לשלוח הודעה קולית צריך להגדיר את ZT Messages כאפליקציית ההודעות המוגדרת.';

  @override
  String get couldntSendVoice =>
      'לא ניתן היה לשלוח את ההודעה הקולית. כדאי לבדוק שהנתונים הסלולריים פועלים ולנסות שוב.';

  @override
  String get recordVoiceMessage => 'הקלטת הודעה קולית';

  @override
  String get playSound => 'הפעלה';

  @override
  String get stopSound => 'עצירה';

  @override
  String get download => 'הורדה';

  @override
  String get downloading => 'בהורדה…';

  @override
  String get downloadFailed =>
      'לא ניתן היה להוריד את הודעת התמונה. כדאי לבדוק שהנתונים הסלולריים פועלים ולנסות שוב.';

  @override
  String get pictureMessage => 'הודעת תמונה';

  @override
  String get notSent => 'לא נשלחה';

  @override
  String peopleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count אנשים',
      one: 'אדם אחד',
    );
    return '$_temp0';
  }

  @override
  String get groupPeople => 'האנשים בשיחה הזו';

  @override
  String get groupNeedsDefault =>
      'כדי לכתוב לקבוצה צריך להגדיר את ZT Messages כאפליקציית ההודעות המוגדרת.';

  @override
  String get groupNeedsNumber =>
      'ZT Messages לא יודעת מה המספר שלך, ולכן תשובות עלולות להופיע מחוץ לקבוצה הזו. אפשר להוסיף אותו בהגדרות.';

  @override
  String get continueLabel => 'המשך';

  @override
  String get removePerson => 'הסרה';

  @override
  String get addToGroup => 'הוספה להודעה קבוצתית';

  @override
  String get addMorePeople => 'אפשר להוסיף עוד אנשים, ואז להקיש על המשך.';

  @override
  String get yourNumber => 'המספר שלך';

  @override
  String yourNumberOnSim(String sim) {
    return 'המספר שלך ב-$sim';
  }

  @override
  String get yourNumberMissing =>
      'ה-SIM לא אומר מה המספר שלו. אפשר להקיש ולהקליד אותו, כדי שהודעות קבוצתיות יגיעו לשיחה הנכונה. הוא נשאר בטלפון הזה.';

  @override
  String yourNumberFromSim(String number) {
    return '$number, נקרא מה-SIM. הוא נשאר בטלפון הזה ומבדיל בינך לבין האחרים בהודעה קבוצתית.';
  }

  @override
  String yourNumberTyped(String number) {
    return '$number, כפי שהקלדת. הוא נשאר בטלפון הזה ומבדיל בינך לבין האחרים בהודעה קבוצתית. אפשר להקיש כדי לשנות.';
  }

  @override
  String get yourNumberWhy =>
      'הודעה קבוצתית מפרטת את כל מי שהיא נשלחה אליו, כולל אותך. המספר שלך מאפשר ל-ZT Messages להבדיל בינך לבין האחרים. הוא נשאר בטלפון הזה.';

  @override
  String get save => 'שמירה';

  @override
  String get notAPhoneNumber => 'זה לא נראה כמו מספר טלפון.';

  @override
  String get nativeMessagesChannel => 'הודעות';

  @override
  String get nativeNotSentChannel => 'הודעות שלא נשלחו';

  @override
  String get nativeNewMessage => 'הודעה חדשה';

  @override
  String get nativeReply => 'תשובה';

  @override
  String get nativeNotSent => 'ההודעה לא נשלחה';

  @override
  String get nativeNotSentTo => 'אל %s. אפשר להקיש כדי לנסות שוב.';

  @override
  String get nativeMmsWaiting =>
      'הודעת תמונה ממתינה. אפשר לפתוח את השיחה כדי להוריד אותה.';

  @override
  String get scheduleSend => 'שליחה מאוחר יותר';

  @override
  String get scheduleTitle => 'מתי לשלוח?';

  @override
  String get in1Hour => 'בעוד שעה';

  @override
  String get tonight => 'הערב';

  @override
  String get tomorrowMorning => 'מחר בבוקר';

  @override
  String get pickDateAndTime => 'בחירת תאריך ושעה';

  @override
  String get scheduleNote =>
      'ההודעה ממתינה בטלפון הזה ונשלחת בזמן שנקבע, גם כש-ZT Messages נעולה.';

  @override
  String get scheduleMayBeLate => 'ייתכן איחור של כמה דקות';

  @override
  String get scheduleMayBeLateBody =>
      'אפשר להקיש כדי לאשר \"התראות ותזכורות\" לשליחה בזמן המדויק';

  @override
  String get scheduleWriteFirst =>
      'קודם כותבים את ההודעה, ואז בוחרים מתי היא תישלח.';

  @override
  String get scheduleNoPictures =>
      'עדיין אי אפשר לשלוח תמונה מאוחר יותר. אפשר להסיר אותה או לשלוח עכשיו.';

  @override
  String get scheduleInFuture => 'צריך לבחור זמן שעדיין לא עבר.';

  @override
  String get couldntSchedule => 'לא הצלחנו לשמור את ההודעה לשליחה מאוחרת.';

  @override
  String whenToday(String time) {
    return 'היום ב-$time';
  }

  @override
  String whenTomorrow(String time) {
    return 'מחר ב-$time';
  }

  @override
  String whenDay(String day, String time) {
    return '$day ב-$time';
  }

  @override
  String scheduledFor(String when) {
    return 'תישלח $when';
  }

  @override
  String get scheduledMissed =>
      'לא נשלחה: הטלפון היה כבוי בזמן שנקבע. אפשר להקיש כדי לשלוח או למחוק.';

  @override
  String get scheduledFailed =>
      'לא נשלחה בזמן שנקבע. אפשר להקיש כדי לנסות שוב.';

  @override
  String get sendNow => 'שליחה עכשיו';

  @override
  String get changeTime => 'שינוי הזמן';

  @override
  String get editText => 'עריכת הטקסט';

  @override
  String get scheduled => 'מתוזמנות';

  @override
  String get noScheduled =>
      'אין הודעות שממתינות לשליחה. כדי לשלוח הודעה מאוחר יותר, כותבים אותה ומקישים על השעון.';

  @override
  String get exactSchedulingTitle => 'הודעות מתוזמנות בדיוק בזמן';

  @override
  String get exactSchedulingBody =>
      'אנדרואיד עלול לשלוח הודעה מתוזמנת באיחור של כמה דקות. אפשר להקיש כדי לאשר \"התראות ותזכורות\" ל-ZT Messages.';

  @override
  String get nativeScheduledMissed => 'הודעה מתוזמנת לא נשלחה';

  @override
  String get nativeScheduledMissedTo =>
      'אל %s. הטלפון היה כבוי בזמן שנקבע. אפשר להקיש כדי לשלוח אותה עכשיו או למחוק אותה.';

  @override
  String get backup => 'גיבוי';

  @override
  String get backupRowOff => 'כבוי. ההודעות שלך נמצאות רק בטלפון הזה';

  @override
  String get backupRowOn => 'פועל. ההודעות שלך שמורות בחשבון שלך, מוצפנות';

  @override
  String get backupSwitch => 'גיבוי הודעות לחשבון שלי';

  @override
  String get backupSwitchBody =>
      'ההודעות מוצפנות בטלפון הזה עם המפתח של החשבון שלך לפני שהן נשלחות, כך שאף אחד אחר לא יכול לקרוא אותן, גם לא אנחנו. הודעות תמונה והודעות קבוצתיות עדיין לא מגובות.';

  @override
  String get backupWhileOpen => 'הגיבוי פועל כש-ZT Messages פתוחה ולא נעולה.';

  @override
  String get backupNow => 'גיבוי עכשיו';

  @override
  String get backupRunning => 'מגבה…';

  @override
  String backupRunningCount(int done, int total) {
    return 'מגבה… $done מתוך $total שיחות';
  }

  @override
  String get backupUpToDate => 'מעודכן';

  @override
  String backupHolds(int texts, int conversations) {
    String _temp0 = intl.Intl.pluralLogic(
      texts,
      locale: localeName,
      other: '$texts הודעות',
      one: 'הודעה אחת',
    );
    String _temp1 = intl.Intl.pluralLogic(
      conversations,
      locale: localeName,
      other: '$conversations שיחות',
      one: 'שיחה אחת',
    );
    return '$_temp0 ב-$_temp1';
  }

  @override
  String get backupNotYet => 'עדיין לא גובה דבר.';

  @override
  String backupLast(String when) {
    return 'גובה לאחרונה $when';
  }

  @override
  String get backupOffline =>
      'לא ניתן להגיע לחשבון שלך. הגיבוי ימשיך כשיהיה אפשר.';

  @override
  String get backupStorageFull =>
      'האחסון בחשבון שלך מלא. הודעות חדשות לא יגובו עד שיתפנה מקום.';

  @override
  String get backupFailed =>
      'הגיבוי לא הושלם. הוא ינסה שוב כשההודעות ישתנו או כשהאפליקציה תיפתח.';

  @override
  String get backupCantRead =>
      'ל-ZT Messages עדיין אין הרשאה לקרוא הודעות בטלפון הזה.';

  @override
  String get backupDeletedElsewhere =>
      'הגיבוי של הטלפון הזה נמחק ממכשיר אחר, ולכן הגיבוי כובה כאן.';

  @override
  String get backupsInAccount => 'גיבויים בחשבון שלך';

  @override
  String get noBackups => 'אין עדיין גיבויים בחשבון שלך.';

  @override
  String get thisPhone => 'הטלפון הזה';

  @override
  String get backupUnnamed => 'טלפון';

  @override
  String get restoreBackup => 'החזרת ההודעות האלה לטלפון הזה';

  @override
  String get restoreBackupBody => 'הודעות שכבר נמצאות כאן לא יתווספו פעמיים.';

  @override
  String get deleteBackup => 'מחיקת הגיבוי הזה';

  @override
  String get deleteBackupQuestion => 'למחוק את הגיבוי הזה?';

  @override
  String get deleteBackupBody =>
      'הוא יוסר מהחשבון שלך. ההודעות בטלפונים שלך נשארות במקומן.';

  @override
  String get deleteOwnBackupBody =>
      'הוא יוסר מהחשבון שלך, והגיבוי יכובה בטלפון הזה. ההודעות בטלפון הזה נשארות במקומן.';

  @override
  String get restoring => 'מחזיר הודעות…';

  @override
  String restoringCount(int done, int total) {
    return 'מחזיר הודעות… $done מתוך $total שיחות';
  }

  @override
  String restored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count הודעות הוחזרו.',
      one: 'הודעה אחת הוחזרה.',
      zero: 'כל ההודעות בגיבוי הזה כבר נמצאות בטלפון הזה.',
    );
    return '$_temp0';
  }

  @override
  String get restoreNeedsDefault =>
      'רק אפליקציית ההודעות שמוגדרת כברירת מחדל יכולה להוסיף הודעות. צריך קודם להגדיר את ZT Messages כברירת מחדל.';

  @override
  String get restoreFailed => 'לא ניתן היה להחזיר את ההודעות.';

  @override
  String get backupDeleted => 'הגיבוי נמחק.';

  @override
  String get backupDeletedLater =>
      'נמחק בטלפון הזה. הוא יוסר מהחשבון כשהדף הזה ייפתח עם חיבור.';

  @override
  String get private => 'פרטי';

  @override
  String get makePrivate => 'הפיכה לפרטית';

  @override
  String makePrivateQuestion(String name) {
    return 'להפוך את השיחה עם $name לפרטית?';
  }

  @override
  String get makePrivateBody =>
      'ההודעות שלה עוברות ממאגר ההודעות של הטלפון, שאפליקציות אחרות יכולות לקרוא, אל חשבון Zero-Trust שלך, מוצפנות כך שאף אחד אחר לא יכול לקרוא אותן. הן נמצאות תחת \"פרטי\", מאחורי נעילת האפליקציה, וההתראות כבר לא מציגות מי כתב ומה.\n\nההודעות עדיין נמצאות אצל חברת הסלולר ואצל הצד השני. הודעות תמונה והודעות קבוצתיות נשארות במקומן.';

  @override
  String get movingTexts => 'ההודעות מועברות…';

  @override
  String movingTextsCount(int count) {
    return 'ההודעות מועברות… $count';
  }

  @override
  String get privateOfflineNothing => 'לא ניתן להגיע לחשבון. שום דבר לא השתנה.';

  @override
  String get privateFullNothing => 'האחסון בחשבון מלא. שום דבר לא השתנה.';

  @override
  String get privateTooManyPhones => 'בחשבון כבר יש שיחות פרטיות ב-16 טלפונים.';

  @override
  String get privateFailed => 'זה לא הצליח. שום דבר לא אבד. אפשר לנסות שוב.';

  @override
  String get privateEmpty => 'אין שיחות פרטיות';

  @override
  String get privateEmptyBody =>
      'אפשר לפתוח שיחה ולבחור \"הפיכה לפרטית\" בתפריט שלה. ההודעות שלה נשמרות אז מוצפנות בחשבון Zero-Trust שלך, ולא במאגר ההודעות של הטלפון.';

  @override
  String get privateLimits =>
      'ההודעות עדיין נמצאות אצל חברת הסלולר ואצל הצד השני. הודעות תמונה והודעות קבוצתיות עדיין לא פרטיות.';

  @override
  String get privateOffline =>
      'לא ניתן להגיע לחשבון. הודעות פרטיות חדשות ממתינות בטלפון הזה.';

  @override
  String get privateStorageFull =>
      'האחסון בחשבון מלא. הודעות פרטיות חדשות נשארות רק בטלפון הזה עד שיתפנה מקום.';

  @override
  String get makeNotPrivate => 'ביטול הפרטיות';

  @override
  String makeNotPrivateQuestion(String name) {
    return 'לבטל את הפרטיות של השיחה עם $name?';
  }

  @override
  String get makeNotPrivateBody =>
      'ההודעות שלה חוזרות למאגר ההודעות של הטלפון הזה, שאפליקציות אחרות יכולות לקרוא, ויוצאות מהחשבון שלך.';

  @override
  String get privateBanner => 'ההודעות עם האדם הזה פרטיות.';

  @override
  String get openPrivate => 'פתיחה';

  @override
  String get deletePrivateBody =>
      'ההודעות שלה נמחקות מהחשבון שלך, בכל הטלפונים שלך. אי אפשר לבטל את זה. הודעות חדשות נשארות פרטיות.';

  @override
  String get privateNeedsDefault =>
      'רק אפליקציית ההודעות שמוגדרת כברירת מחדל יכולה לשמור שיחה כפרטית. קודם צריך להגדיר את ZT Messages כברירת מחדל.';

  @override
  String get privateWriteNeedsDefault =>
      'כדי לכתוב כאן צריך להגדיר את ZT Messages כאפליקציית ההודעות שמוגדרת כברירת מחדל.';

  @override
  String get noPrivateTexts => 'אין עדיין הודעות.';

  @override
  String get nativePrivateMessage => 'הודעה פרטית חדשה';

  @override
  String get nativePrivateNotSent => 'הודעה פרטית לא נשלחה';

  @override
  String get nativePrivateOpen => 'אפשר לפתוח את ZT Messages כדי לראות אותה.';

  @override
  String get block => 'חסימה';

  @override
  String get unblock => 'ביטול החסימה';

  @override
  String blockQuestion(String name) {
    return 'לחסום את $name?';
  }

  @override
  String get blockBody =>
      'ההודעות שלו יגיעו בלי התראה, אל \"ספאם וחסומים\". ל-Android יש רשימת מספרים חסומים אחת לכל הטלפון, ולכן גם השיחות ממנו ייחסמו.';

  @override
  String get blockDeleteToo => 'למחוק גם את השיחה הזאת';

  @override
  String get blockedNow => 'נחסם. ההודעות שלו נמצאות ב\"ספאם וחסומים\".';

  @override
  String get unblockedNow => 'החסימה בוטלה.';

  @override
  String get couldntBlock => 'Android לא שינה את רשימת המספרים החסומים.';

  @override
  String get needDefaultToBlock =>
      'רק אפליקציית ההודעות שמוגדרת כברירת מחדל יכולה לחסום מספרים. צריך קודם להגדיר את ZT Messages כברירת מחדל.';

  @override
  String get blockedBanner =>
      'חסמת את השולח הזה. הודעות חדשות מגיעות לכאן בלי התראה.';

  @override
  String get spamBanner =>
      'אחד הכללים שלך תפס כאן הודעה. הודעות חדשות מגיעות בלי התראה.';

  @override
  String get notSpam => 'לא ספאם';

  @override
  String get spamAndBlocked => 'ספאם וחסומים';

  @override
  String get noSpam =>
      'אין כאן כלום.\nהודעות ממספרים חסומים והודעות שהכללים שלך תופסים נשמרות כאן, בלי התראה. שום דבר לא נמחק.';

  @override
  String get spamProtection => 'הגנה מספאם';

  @override
  String get spamProtectionBody =>
      'שולחים לא מוכרים, הכללים שלך ומספרים חסומים. הכול בטלפון הזה.';

  @override
  String get unknownApart => 'שולחים לא מוכרים בנפרד';

  @override
  String get unknownApartBody =>
      'שיחות עם מי שלא נמצא באנשי הקשר שלך מקבלות רשימה משלהן. הן עדיין מתריעות.';

  @override
  String get unknownSenders => 'שולחים לא מוכרים';

  @override
  String unknownSendersCount(int count) {
    return 'שולחים לא מוכרים · $count';
  }

  @override
  String get noUnknownSenders => 'אין שיחות עם שולחים לא מוכרים.';

  @override
  String get blockedNumbers => 'מספרים חסומים';

  @override
  String get blockedNumbersBody =>
      'הרשימה של הטלפון עצמו, משותפת עם אפליקציית הטלפון.';

  @override
  String get spamRules => 'הכללים שלך';

  @override
  String get spamRulesBody =>
      'הודעה שכלל תופס מגיעה בלי התראה ונשמרת ב\"ספאם וחסומים\". שום דבר לא נמחק, ושום דבר על ההודעות שלך לא יוצא מהטלפון. כלל אף פעם לא תופס את אנשי הקשר שלך, אנשים שכתבת להם, או שולחים שסימנת כלא ספאם.';

  @override
  String get ruleNames => 'שולחים עם שם במקום מספר';

  @override
  String get ruleNamesBody =>
      'למשל \"MyBank\" במקום מספר. בנקים, שליחים וקודי כניסה מגיעים כך לעיתים קרובות.';

  @override
  String get ruleShortCodes => 'מספרים קצרים';

  @override
  String get ruleShortCodesBody =>
      'שולחים עם עד שש ספרות. קודי כניסה והודעות שירות מגיעים כך לעיתים קרובות.';

  @override
  String get ruleAbroad => 'מספרים מחו\"ל';

  @override
  String ruleAbroadBody(String code) {
    return 'מספרים עם קידומת מדינה אחרת משלך ($code).';
  }

  @override
  String get ruleAbroadNeedsNumber =>
      'לשם כך האפליקציה צריכה את המספר שלך עם קידומת המדינה. אפשר להקליד אותו בהגדרות, תחת המספר שלך.';

  @override
  String get ruleWords => 'מילים';

  @override
  String get ruleWordsBody => 'הודעה שאחת מהמילים האלה מופיעה בה נתפסת.';

  @override
  String get ruleWordHint => 'מילה או ביטוי';

  @override
  String get add => 'הוספה';

  @override
  String get remove => 'הסרה';

  @override
  String get allowedSenders => 'לא ספאם';

  @override
  String get allowedSendersBody =>
      'שולחים שסימנת כלא ספאם. אף כלל לא תופס אותם.';

  @override
  String get linkFromUnknown => 'קישור משולח לא מוכר';

  @override
  String get showLink => 'הצגת הקישור';

  @override
  String copyCode(String code) {
    return 'העתקת $code';
  }

  @override
  String get codeCopied => 'הקוד הועתק';

  @override
  String get nativeCopyCode => 'העתקת %s';

  @override
  String get kindAll => 'הכול';

  @override
  String get kindPersonal => 'אישי';

  @override
  String get kindTransactions => 'עסקאות';

  @override
  String get kindCodes => 'קודים';

  @override
  String get kindOffers => 'מבצעים';

  @override
  String get nothingOfKind => 'אין שיחות מהסוג הזה.';

  @override
  String get sortByKind => 'מיון שיחות לפי סוג';

  @override
  String get sortByKindBody =>
      'מוסיף לשוניות מעל הרשימה: אישי, עסקאות, קודים ומבצעים. נקבע בטלפון הזה, לפי ההודעה האחרונה בכל שיחה.';

  @override
  String get deleteCodes => 'מחיקת קודים חד-פעמיים אחרי יום';

  @override
  String get deleteCodesBody =>
      'הודעה עם קוד חד-פעמי נמחקת 24 שעות אחרי שהגיעה, אלא אם סימנת אותה בכוכב. רק קודים שיגיעו מעכשיו, ורק כש-ZT Messages היא אפליקציית ברירת המחדל.';

  @override
  String get privateChat => 'צ\'אט פרטי';

  @override
  String get privateChatOn => 'פועל בטלפון הזה';

  @override
  String get privateChatOff => 'כבוי';

  @override
  String get privateChatIntro =>
      'הצ\'אט הפרטי מעביר הודעות בין משתמשי Zero-Trust בהצפנה מקצה לקצה, דרך האינטרנט ולא כהודעות SMS, בפרוטוקול Signal. כדי להתחיל צ\'אט, שלחו למישהו את ההזמנה שלכם (קישור או קוד QR), או השתמשו בהזמנה שלו.';

  @override
  String get privateChatSwitch => 'צ\'אט פרטי בטלפון הזה';

  @override
  String get privateChatSwitchBody =>
      'יוצר את מפתחות הצ\'אט של הטלפון ורושם את החצי הציבורי שלהם תחת החשבון שלך, כדי שאפשר יהיה לפתוח איתך שיחה פרטית. החצי הפרטי לא יוצא מהטלפון.';

  @override
  String chatKeysListed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'המפתחות של הטלפון רשומים. $count מפתחות חד-פעמיים ממתינים לשימוש.',
      one: 'המפתחות של הטלפון רשומים. מפתח חד-פעמי אחד ממתין לשימוש.',
    );
    return '$_temp0';
  }

  @override
  String get chatKeysNotListed =>
      'המפתחות נמצאים בטלפון אבל עדיין לא רשומים תחת החשבון שלך.';

  @override
  String get chatTryAgain => 'ניסיון נוסף';

  @override
  String get chatProblemOffline =>
      'לא הצלחנו להגיע לחשבון שלך. כדאי לבדוק את החיבור ולנסות שוב.';

  @override
  String get chatProblemNotSetUp =>
      'הצ\'אט הפרטי עדיין לא פתוח לחשבונות. אפשר לנסות שוב אחרי העדכון הבא.';

  @override
  String get chatProblemTooManyDevices =>
      'הצ\'אט הפרטי כבר פועל בחמישה טלפונים של החשבון הזה. צריך לכבות אותו באחד מהם קודם.';

  @override
  String get chatProblemPhone => 'הצ\'אט הפרטי לא הצליח לעלות בטלפון הזה.';

  @override
  String get chatTurnOffTitle => 'לכבות את הצ\'אט הפרטי?';

  @override
  String get chatTurnOffBody =>
      'מפתחות הצ\'אט של הטלפון יימחקו ויוסרו מהרשימה של החשבון. אי אפשר יהיה לפתוח שיחה פרטית עם הטלפון הזה עד שהצ\'אט יופעל שוב, ואז הוא יקבל מפתחות חדשים.';

  @override
  String get chatTurnOff => 'כיבוי';

  @override
  String get chatWhatServerKeeps =>
      'מה נשמר בשרת לשם כך: המפתחות הציבוריים, לאיזה חשבון וטלפון הם שייכים, ומתי הטלפון התחבר לאחרונה. אי אפשר לקרוא איתם הודעה.';

  @override
  String get privateChats => 'צ\'אטים פרטיים';

  @override
  String privateChatsNew(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count חדשות',
      one: 'חדשה אחת',
    );
    return '$_temp0';
  }

  @override
  String get privateChatEncrypted => 'צ\'אט פרטי · מוצפן מקצה לקצה';

  @override
  String get ztUser => 'משתמש ZT';

  @override
  String get chatNoneYet => 'אין עדיין צ\'אטים פרטיים';

  @override
  String get chatNoneYetBody =>
      'צ\'אטים פרטיים עוברים בין אנשים שמשתמשים ב-ZT Messages עם צ\'אט פרטי פעיל. כדי להתחיל צ\'אט, הקישו על \"צ\'אט חדש\" ושלחו את ההזמנה שלכם, או השתמשו בהזמנה של מישהו אחר. ההודעות עוברות דרך האינטרנט, מוצפנות בטלפון הזה, ורק הטלפונים של האדם השני יכולים לפתוח אותן.';

  @override
  String get chatNeedsNewer =>
      'כדי להציג את ההודעה הזו צריך גרסה חדשה יותר של ZT Messages.';

  @override
  String get chatKeyChanged =>
      'ההודעה הגיעה ממפתח חשבון חדש של האדם הזה. השוו איתו מפתחות לפני שאתם סומכים עליה.';

  @override
  String get chatNotRunning =>
      'הצ\'אט הפרטי כבוי בטלפון הזה, או שהאפליקציה נעולה.';

  @override
  String get chatWriteHint => 'הודעה פרטית';

  @override
  String get chatTooLong => 'ההודעה ארוכה מדי.';

  @override
  String get chatProblemNoPrivateChat => 'הם לא משתמשים בצ\'אט פרטי (יותר).';

  @override
  String get chatProblemIdentityChanged =>
      'מפתח החשבון שלהם השתנה, ולכן שום דבר לא נשלח. השוו איתם מפתחות קודם.';

  @override
  String get chatProblemTooMany => 'יותר מדי הודעות כרגע. נסו שוב מאוחר יותר.';

  @override
  String get chatProblemNotOn => 'הצ\'אט הפרטי כבוי בטלפון הזה.';

  @override
  String get chatProblemFailed => 'אין חיבור.';

  @override
  String chatYou(String text) {
    return 'אני: $text';
  }

  @override
  String get chatNewChat => 'צ\'אט חדש';

  @override
  String get chatMyInvite => 'הצגת ההזמנה שלי';

  @override
  String get chatMyInviteHint =>
      'קישור או קוד QR שאחרים משתמשים בו כדי לכתוב לכם באופן פרטי';

  @override
  String get chatUseInvite => 'שימוש בהזמנה';

  @override
  String get chatUseInviteHint => 'הדביקו קישור הזמנה שקיבלתם, או סרקו קוד QR.';

  @override
  String get chatInviteTitle => 'ההזמנה שלי';

  @override
  String get chatInviteName => 'השם שלכם בהזמנה';

  @override
  String get chatInviteNameHint => 'לא חובה. מי שפותח את ההזמנה רואה אותו.';

  @override
  String get chatInviteQr => 'ההזמנה שלכם כקוד QR';

  @override
  String get chatInviteCopy => 'העתקת הקישור';

  @override
  String get chatInviteCopied => 'הקישור הועתק';

  @override
  String get chatInviteSend => 'שליחת הקישור';

  @override
  String chatInviteMessage(String link) {
    return 'כתבו לי באופן פרטי ב-ZT Messages: $link';
  }

  @override
  String get chatInviteExplain =>
      'כל מי שפותח את הקישור הזה או סורק את הקוד יכול לכתוב לכם באופן פרטי ב-ZT Messages. הקישור נושא את המפתח של החשבון שלכם, כך שהצ\'אט איתכם נבדק כבר מההודעה הראשונה. שלחו אותו רק למי שאתם רוצים לשמוע ממנו.';

  @override
  String get chatInviteLink => 'קישור ההזמנה';

  @override
  String get chatScanQr => 'סריקת קוד QR';

  @override
  String chatInviteFrom(String name) {
    return 'הזמנה מ-$name';
  }

  @override
  String get chatStartChat => 'התחלת צ\'אט';

  @override
  String get chatInviteInvalid =>
      'זו לא הזמנה של ZT Messages. בדקו שהקישור הועתק במלואו.';

  @override
  String get chatInviteOwn =>
      'זו ההזמנה שלכם. שלחו אותה למי שאתם רוצים לשוחח איתו.';

  @override
  String get chatInviteNoChat =>
      'הצ\'אט הפרטי לא פעיל אצלם כרגע. בקשו מהם להפעיל אותו ב-ZT Messages ונסו שוב.';

  @override
  String get chatInviteKeysDiffer =>
      'המפתח שיש לשרת עבורם לא תואם להזמנה הזו, ולכן הצ\'אט לא התחיל. בקשו מהם הזמנה חדשה, אם אפשר פנים אל פנים.';

  @override
  String get chatInviteFailed =>
      'לא הצלחנו לבדוק את ההזמנה. בדקו את החיבור ונסו שוב.';

  @override
  String get chatVerified => 'המפתח נבדק מול ההזמנה שלהם';

  @override
  String get chatVerifiedEncrypted => 'צ\'אט פרטי · המפתח נבדק';

  @override
  String get chatRename => 'שם';

  @override
  String get chatRenameTitle => 'איך לקרוא להם';

  @override
  String get chatFindMe => 'לאפשר למצוא אותי לפי המספר';

  @override
  String get chatFindMeOn =>
      'פעיל: מי שיש לו את המספר שלכם יכול לפתוח צ\'אט פרטי';

  @override
  String get chatFindMeOff => 'כבוי: רק מי שקיבל הזמנה מכם יכול למצוא אתכם';

  @override
  String get chatFindMeIntro =>
      'הפעילו כדי שמי שכבר יש לו את מספר הטלפון שלכם יוכל למצוא אתכם בצ\'אט הפרטי בלי הזמנה. נשלח לכם קוד חד-פעמי ב-SMS כדי לבדוק שהמספר שלכם.';

  @override
  String get chatFindMeNumber => 'מספר טלפון';

  @override
  String get chatFindMeSend => 'שלחו לי קוד';

  @override
  String chatFindMeCodeSent(String number) {
    return 'שלחנו קוד אל $number. הוא תקף ל-10 דקות.';
  }

  @override
  String get chatFindMeCode => 'קוד';

  @override
  String get chatFindMeCheck => 'בדיקת הקוד';

  @override
  String get chatFindMeOtherNumber => 'מספר אחר';

  @override
  String get chatFindMeListed =>
      'מי שיש לו את המספר שלכם יכול למצוא אתכם בצ\'אט הפרטי. ההודעות נשארות מוצפנות מקצה לקצה בכל מקרה.';

  @override
  String get chatFindMeStop => 'הפסקה ומחיקת המספר';

  @override
  String get chatFindMeLimits =>
      'מה זה אומר: Zero Trust שומרת צורה מעורבלת של המספר (גיבוב עם מפתח), אף פעם לא את המספר עצמו. מספרי טלפון הם מעטים, ולכן מי שישיג גם את המפתח הסודי שלנו יוכל לשחזר את המספר; זה מגן מפני העתק גנוב של הטבלה, לא מפנינו. Twilio, החברה ששולחת את הקוד, רואה את המספר כשהיא שולחת אותו. כל מי שיש לו את המספר שלכם יכול לראות שאתם משתמשים בצ\'אט הפרטי. בינתיים הקודים נשלחים רק למספרים ישראליים, עד 3 ביום. הפסקה מוחקת את המספר המעורבל מיד.';

  @override
  String get chatFindNumber => 'חיפוש לפי מספר טלפון';

  @override
  String get chatFindNumberHint => 'למי שמאפשרים למצוא אותם לפי המספר';

  @override
  String get chatFindNumberIntro =>
      'הקלידו את המספר. תמצאו אותם רק אם הפעילו \"לאפשר למצוא אותי לפי המספר\"; אם לא, שלחו להם את ההזמנה שלכם. עד 200 חיפושים ביום, יחד עם \"מציאת אנשי הקשר שלי ב־ZT\".';

  @override
  String get chatFindNumberGo => 'חיפוש';

  @override
  String get chatFindNumberNone =>
      'אף אחד עם המספר הזה עדיין לא מאפשר למצוא אותו. שלחו לו את ההזמנה שלכם.';

  @override
  String get chatFindNotSetUp => 'החיפוש לפי מספר עוד לא הוגדר בשרת.';

  @override
  String get chatFindBadNumber => 'זה לא נראה כמו מספר טלפון.';

  @override
  String get chatFindNotAllowed => 'בינתיים הקודים נשלחים רק למספרים ישראליים.';

  @override
  String get chatFindTooMany => 'הגעתם למגבלה של היום. נסו שוב מחר.';

  @override
  String get chatFindWrongCode =>
      'הקוד שגוי או שפג תוקפו. בדקו אותו או בקשו קוד חדש.';

  @override
  String get chatFindFailed => 'לא הצלחנו להגיע לשרת. בדקו את החיבור ונסו שוב.';

  @override
  String get chatReply => 'השב';

  @override
  String get chatEdit => 'עריכה';

  @override
  String get chatEditing => 'עריכת הודעה';

  @override
  String get chatEdited => 'נערכה';

  @override
  String get chatDeleteForEveryone => 'מחיקה אצל כולם';

  @override
  String get chatDeleteForMe => 'מחיקה אצלי';

  @override
  String get chatDeleteEveryoneTitle => 'למחוק אצל כולם?';

  @override
  String get chatDeleteEveryoneBody =>
      'ההודעה תימחק גם מהטלפונים שלהם. הם יראו שהודעה נמחקה.';

  @override
  String get chatDeleteMeTitle => 'למחוק אצלך?';

  @override
  String get chatDeleteMeBody =>
      'ההודעה תימחק רק מהטלפונים שלך. אצלם היא נשארת.';

  @override
  String get chatDeleted => 'ההודעה נמחקה';

  @override
  String get chatTyping => 'מקלידים…';

  @override
  String chatReplyingTo(String name) {
    return 'תשובה ל־$name';
  }

  @override
  String get chatYouName => 'את/ה';

  @override
  String get chatChangeFailed => 'לא הצלחנו לשלוח. בדקו את החיבור ונסו שוב.';

  @override
  String get chatTickSent => 'נשלחה';

  @override
  String get chatTickDelivered => 'נמסרה';

  @override
  String get chatTickRead => 'נקראה';

  @override
  String get chatReadReceipts => 'אישורי קריאה';

  @override
  String get chatReadReceiptsBody =>
      'אנשים יראו מתי קראתם את ההודעות שלהם. כשזה כבוי, גם אתם לא תראו מתי הם קראו את שלכם.';

  @override
  String get chatTypingSetting => 'חיווי הקלדה';

  @override
  String get chatTypingSettingBody =>
      'אנשים יראו מתי אתם כותבים להם. כשזה כבוי, גם אתם לא תראו מתי הם כותבים.';

  @override
  String get chatCompareKeys => 'השוואת מפתחות';

  @override
  String chatCompareIntro(String name) {
    return 'השוו את המספרים האלה עם $name, פנים אל פנים או בשיחה שאתם סומכים עליה, או סרקו את הקוד בטלפון שלהם. אם הם תואמים, ההודעות שלכם מגיעות רק אליהם.';
  }

  @override
  String get chatCompareScan => 'סריקת הקוד שלהם';

  @override
  String get chatCompareMatch => 'המפתחות תואמים. השיחה סומנה כנבדקה.';

  @override
  String get chatCompareNoMatch =>
      'המפתחות לא תואמים. אל תסמכו על השיחה הזו עד שתדברו איתם.';

  @override
  String get chatCompareMarkChecked => 'הם תואמים: סימון כנבדק';

  @override
  String get chatCompareChecked => 'בדקתם את המפתח הזה.';

  @override
  String get chatCompareNoKey => 'עדיין אין מפתח להשוואה. נסו שוב כשיש חיבור.';

  @override
  String get chatMarkCheckedTitle => 'לסמן כנבדק?';

  @override
  String get chatMarkCheckedBody =>
      'עשו זאת רק אם כל 60 הספרות זהות בשני הטלפונים.';

  @override
  String chatNoteBroken(String name) {
    return 'לא הצלחנו לפתוח בטלפון הזה הודעה מ־$name. הטלפון שלהם התבקש להתחיל מחדש: בקשו שישלחו אותה שוב.';
  }

  @override
  String chatNoteReset(String name) {
    return 'הטלפון של $name לא הצליח לפתוח הודעה ממך. עכשיו זה עובד שוב: שלחו שוב את מה שלא הגיע.';
  }

  @override
  String get chatWake => 'בדיקת הודעות כשהאפליקציה סגורה';

  @override
  String get chatWakeBody =>
      'בערך כל 15 דקות הטלפון שואל את השרת אם מחכה לו הודעה פרטית, עם סוד שלא יכול לקרוא שום דבר. ההתראה לא מציינת אף אחד.';

  @override
  String get chatPush => 'מיידי, עם UnifiedPush';

  @override
  String get chatPushNone =>
      'התקינו אפליקציית UnifiedPush, למשל ntfy, כדי לקבל הודעות פרטיות מיד. שירות הדחיפה של Google לא משמש אף פעם.';

  @override
  String chatPushUsing(String name) {
    return 'בשימוש: $name. השרת שולח לה דחיפה ריקה כשמחכה הודעה.';
  }

  @override
  String get chatPushPick => 'הקישו כדי לבחור את אפליקציית ה־UnifiedPush שלכם.';

  @override
  String get chatPushOff => 'בלי';

  @override
  String get chatFindContacts => 'מציאת אנשי הקשר שלי ב־ZT';

  @override
  String get chatFindContactsBody =>
      'בדיקה אילו מספרים ב־ZT Contacts שייכים לאנשים בצ\'אט פרטי שמאפשרים למצוא אותם לפי המספר. המספרים נשלחים לשרת מגובבים. השרת לא שומר רשימה שלהם, אבל יכול לגלות מספר מהגיבוב שלו. עד 150 מספרים ביום.';

  @override
  String get chatContactsTitle => 'אנשי הקשר שלכם בצ\'אט פרטי';

  @override
  String get chatContactsHint => 'אנשים מ־ZT Contacts שאפשר לכתוב להם כאן';

  @override
  String get chatContactsOff =>
      '\"מציאת אנשי הקשר שלי ב־ZT\" כבוי. הפעילו אותו כדי לראות לאילו מאנשי הקשר שלכם אפשר לכתוב בצ\'אט פרטי.';

  @override
  String get chatContactsTurnOn => 'הפעלה';

  @override
  String get chatContactsNone =>
      'עדיין אי אפשר למצוא אף אחד מאנשי הקשר שלכם. המספרים שלהם נבדקים שוב אחרי שבוע.';

  @override
  String chatContactsLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'עוד $count מספרים ייבדקו בימים הקרובים.',
      one: 'עוד מספר אחד ייבדק בימים הקרובים.',
    );
    return '$_temp0';
  }

  @override
  String get chatProblemMediaNotSetUp =>
      'תמונות והודעות קוליות עדיין לא הוגדרו בשרת.';

  @override
  String get chatProblemMediaFull =>
      'מקום התמונות וההודעות הקוליות ששלחתם מלא (300MB). הן נמחקות אחרי 30 יום.';

  @override
  String get chatPicture => 'תמונה';

  @override
  String get chatVoiceNote => 'הודעה קולית';

  @override
  String get chatSendPicture => 'שליחת תמונה';

  @override
  String get chatRecordVoice => 'הקלטת הודעה קולית';

  @override
  String get chatRecording => 'מקליט';

  @override
  String get chatSendVoice => 'שליחת ההודעה הקולית';

  @override
  String get chatCancelVoice => 'מחיקה';

  @override
  String get chatMicNeeded => 'אפשרו גישה למיקרופון כדי להקליט הודעות קוליות.';

  @override
  String get chatMediaGone => 'הקובץ כבר לא בשרת (קבצים נשמרים 30 יום).';

  @override
  String get chatMediaFailed => 'לא ניתן לפתוח את הקובץ. הקישו כדי לנסות שוב.';

  @override
  String get chatPlay => 'ניגון';

  @override
  String get chatStop => 'עצירה';

  @override
  String get chatPictureUnreadable => 'אי אפשר לקרוא את הקובץ כתמונה.';

  @override
  String get chatAttachVideoHint =>
      'עד 8 MB. סרטון גדול יותר מוקטן קודם בטלפון.';

  @override
  String get chatAttachFileHint => 'כל קובץ עד 8 MB.';

  @override
  String chatFileTooBig(String size) {
    return 'הקובץ גדול מדי לצ\'אט פרטי. נכנס לכל היותר $size.';
  }

  @override
  String chatVideoTooLong(int minutes) {
    return 'הסרטון ארוך מדי לצ\'אט פרטי. נכנסות בערך $minutes דקות.';
  }

  @override
  String get chatNoAppOpens => 'אין בטלפון אפליקציה שפותחת את הקובץ הזה.';

  @override
  String get webLink => 'גרסת הדפדפן';

  @override
  String get webLinkOff => 'כבוי';

  @override
  String get webLinkOn => 'פועל. פתחו את messages.zerotrust.bz במחשב.';

  @override
  String webLinkUsed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count לשוניות דפדפן מחוברות עכשיו',
      one: 'דפדפן מחובר עכשיו',
    );
    return '$_temp0';
  }

  @override
  String get webLinkSwitch => 'שימוש ב-ZT Messages בדפדפן';

  @override
  String get webLinkIntro =>
      'קריאה ושליחה של הודעות הטקסט והצ\'אטים הפרטיים מהמחשב, בכתובת messages.zerotrust.bz. נכנסים שם עם חשבון Zero-Trust. בלי קוד לסריקה.';

  @override
  String get webLinkHowTitle => 'איך זה עובד';

  @override
  String get webLinkHow =>
      'הדפדפן מבקש, והטלפון הזה עונה. כל מה שעובר ביניהם מוצפן במפתח שיש רק לחשבון שלכם, כך שהשרת מעביר בייטים שהוא לא יכול לקרוא ולא שומר אותם. ההודעות נשארות בטלפון הזה.';

  @override
  String get webLinkNeedsTitle => 'מה נדרש';

  @override
  String get webLinkNeeds =>
      'הטלפון צריך להיות דלוק ומחובר לרשת, ו-ZT Messages פתוחה מנעילה. כל עוד דפדפן מחובר מוצגת התראה והאפליקציה נשארת פתוחה מנעילה. שיחות ספאם, חסומות ופרטיות לא מוצגות בדפדפן אף פעם.';

  @override
  String get webLinkAddress => 'messages.zerotrust.bz';

  @override
  String get webLinkCopy => 'העתקת הכתובת';

  @override
  String get webLinkCopied => 'הכתובת הועתקה.';

  @override
  String get webLinkNoConnection => 'אין חיבור כרגע. מנסה שוב.';

  @override
  String get webLinkNeedsAccount => 'נדרש חשבון Zero-Trust.';

  @override
  String get nativeWebLinkTitle => 'דפדפן משתמש ב-ZT Messages';

  @override
  String get nativeWebLinkText => 'הוא מציג ושולח הודעות דרך הטלפון הזה.';

  @override
  String get webTexts => 'הודעות טקסט';

  @override
  String get webChats => 'צ\'אטים פרטיים';

  @override
  String webPhoneThere(String name) {
    return 'מחובר אל $name';
  }

  @override
  String get webPhoneThereNoName => 'מחובר לטלפון שלכם';

  @override
  String get webPhoneConnecting => 'מחפש את הטלפון שלכם…';

  @override
  String get webPhoneAway => 'אין קשר עם הטלפון';

  @override
  String get webPhoneAwayHelp =>
      'בטלפון, פתחו את ZT Messages, בטלו את הנעילה והפעילו את הגדרות > גרסת הדפדפן. הטלפון צריך להיות מחובר לרשת ולאותו חשבון.';

  @override
  String get webTryAgain => 'לנסות שוב';

  @override
  String get webNoTexts => 'אין הודעות';

  @override
  String get webNoChats => 'אין עדיין צ\'אטים פרטיים. התחילו אחד בטלפון.';

  @override
  String get webNeedsRead =>
      'ZT Messages עדיין לא יכולה לקרוא הודעות בטלפון. הגדירו אותה שם כאפליקציית ה-SMS הראשית.';

  @override
  String get webNoChat => 'הצ\'אט הפרטי כבוי בטלפון.';

  @override
  String get webPick => 'בחרו שיחה';

  @override
  String get webWrite => 'כתבו הודעה';

  @override
  String get webSend => 'שליחה';

  @override
  String get webNewText => 'הודעה חדשה';

  @override
  String get webNumber => 'מספר טלפון';

  @override
  String get webCouldntSend => 'השליחה נכשלה. בדקו את הטלפון.';

  @override
  String get webNotDefault =>
      'כדי לשלוח הודעות מכאן, הגדירו את ZT Messages כאפליקציית ה-SMS הראשית בטלפון.';

  @override
  String get webCouldntLoad => 'לא ניתן לטעון את זה מהטלפון.';

  @override
  String get webEarlier => 'הודעות קודמות';

  @override
  String get webShowPicture => 'הצגת התמונה';

  @override
  String get webOnPhone => 'פתחו אותו בטלפון';

  @override
  String get webTooBig => 'גדול מדי להצגה כאן. פתחו אותו בטלפון.';

  @override
  String get webSettings => 'הגדרות';

  @override
  String get webDeleted => 'הודעה שנמחקה';

  @override
  String get webNewer => 'להודעה הזאת נדרשת גרסה חדשה יותר של הדף.';

  @override
  String get webPicture => 'תמונה';

  @override
  String get webVideo => 'סרטון';

  @override
  String get webVoice => 'הודעה קולית';

  @override
  String get webFile => 'קובץ';

  @override
  String get webNotSent => 'לא נשלחה';

  @override
  String get webSending => 'שולח…';

  @override
  String get webWaiting => 'עדיין לא הורדה. פתחו אותה בטלפון.';

  @override
  String get webBack => 'חזרה';

  @override
  String get webThroughPhone =>
      'ההודעות מוצגות ונשלחות דרך הטלפון שלכם, מוצפנות בדרך. שום דבר לא נשמר בדפדפן הזה.';

  @override
  String get chatNewGroup => 'קבוצה חדשה';

  @override
  String get chatNewGroupHint => 'כמה אנשים מהצ\'אטים הפרטיים';

  @override
  String get chatGroupName => 'שם הקבוצה';

  @override
  String get chatGroupPick => 'מי בקבוצה';

  @override
  String get chatGroupNoPeople =>
      'קודם צריך לפתוח צ\'אט פרטי עם מישהו: קבוצה נבנית מאנשים שכבר מדברים איתם.';

  @override
  String get chatGroupCreate => 'יצירת קבוצה';

  @override
  String get chatGroupCreateFailed =>
      'לא ניתן ליצור את הקבוצה. בדקו את החיבור ונסו שוב.';

  @override
  String get chatGroupInfo => 'קבוצה';

  @override
  String get chatGroupPeople => 'אנשים';

  @override
  String get chatGroupAdd => 'הוספת אנשים';

  @override
  String get chatGroupRemove => 'הוצאה מהקבוצה';

  @override
  String get chatGroupLeave => 'יציאה מהקבוצה';

  @override
  String get chatGroupLeaveTitle => 'לצאת מהקבוצה?';

  @override
  String get chatGroupLeaveBody =>
      'ההודעות שלה לא יגיעו יותר. מה שנאמר נשאר בטלפונים שלך.';

  @override
  String get chatGroupRenameTitle => 'שם הקבוצה';

  @override
  String get chatGroupMaker => 'יצר/ה את הקבוצה';

  @override
  String get chatGroupYouLeft => 'כבר לא בקבוצה הזו.';

  @override
  String get chatGroupHowItWorks =>
      'כל הודעה מוצפנת בנפרד לכל אחד בקבוצה. השרת לא יודע שהקבוצה קיימת.';

  @override
  String chatGroupMade(String who, String name) {
    return 'יצירת הקבוצה \"$name\": $who';
  }

  @override
  String chatGroupAdded(String who, String people) {
    return 'הוספה לקבוצה: $people (על ידי $who)';
  }

  @override
  String chatGroupRemoved(String who, String people) {
    return 'הוצאה מהקבוצה: $people (על ידי $who)';
  }

  @override
  String chatGroupLeft(String who) {
    return 'עזיבת הקבוצה: $who';
  }

  @override
  String chatGroupRenamed(String who, String name) {
    return 'שם הקבוצה שונה ל\"$name\" (על ידי $who)';
  }

  @override
  String get chatGroupChanged => 'הקבוצה השתנתה';

  @override
  String chatFrom(String name, String text) {
    return '$name: $text';
  }

  @override
  String get smsReactHint =>
      'נשלח כהודעת טקסט, שאייפונים ורוב הטלפונים מציגים כתגובה.';

  @override
  String get quickReplies => 'תשובות מהירות';

  @override
  String get quickRepliesBody =>
      'תשובות קצרות שמוצעות בהתראה על הודעה וליד תיבת הכתיבה.';

  @override
  String get quickRepliesDefault =>
      'בדרך\nלא יכול/ה לדבר עכשיו, אחזור אליך\nתודה!\nבסדר, מתאים\nמתעכב/ת, סליחה';

  @override
  String get quickReplyAdd => 'הוספה';

  @override
  String get quickReplyNew => 'תשובה מהירה חדשה';

  @override
  String get quickRepliesReset => 'חזרה לתשובות הרגילות';

  @override
  String get quickRepliesFull =>
      'אפשר עד 10 תשובות מהירות. הסירו אחת כדי להוסיף.';

  @override
  String get quickRepliesNone => 'אין תשובות מהירות.';

  @override
  String get quickReplyPick => 'תשובה מהירה';

  @override
  String get quickRepliesEdit => 'עריכת התשובות המהירות';

  @override
  String get settingsTexts => 'הודעות';

  @override
  String get settingsSpam => 'ספאם ומיון';

  @override
  String get settingsChat => 'צ\'אט פרטי וגרסת הדפדפן';

  @override
  String get summaryDefaultApp => 'אפליקציית ברירת המחדל להודעות';

  @override
  String get summaryNotDefaultApp => 'לא אפליקציית ברירת המחדל להודעות';
}
