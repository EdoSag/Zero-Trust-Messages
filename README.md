# Zero-Trust Messages

A private texting app for Android. It replaces the built-in Messages app
for SMS, with names from your end-to-end encrypted [ZT
Contacts](https://github.com/EdoSag/Zero-Trust-Contacts) instead of Google's
contacts. On the phone it is called **ZT Messages**; in stores and on
release pages, **Zero-Trust Messages**. Same account, settings and look as
the other Zero-Trust apps, built on
[Zero-Trust-Core](https://github.com/EdoSag/Zero-Trust-Core). Part of the
[Zero-Trust suite](https://zerotrust.bz).

Android only: iOS doesn't let an app replace the Messages app.

## What this version does

This is the first step (S0 in the plan): texting, nothing else.

- **Default Messages app.** ZT Messages asks for Android's SMS role
  (`RoleManager.ROLE_SMS`). It can also be used without the role, to read
  texts only; sending, deleting and marking as read need the role.
- **Your texts stay where they are.** Android's own message store is the
  source of truth. Nothing is copied, so switching to ZT Messages (or
  back) loses nothing, and no text is uploaded anywhere.
- **Conversations and threads.** Search by name, number or text; unread
  counts; send, try again when a text didn't go out, copy, delete.
- **Notifications that work while the app is locked.** They are built on
  the Android side (`MessageNotifications.kt`), with Reply and Mark as
  read, and never need the vault.
- **Names.** While the vault is unlocked, names come from ZT Contacts,
  pulled into the app's own encrypted local file with a
  `ReadOnlySyncBackend`, so Messages can never change the address book.
  For notifications while locked, the app keeps a number-to-name list on
  the phone, sealed with an Android Keystore key (`LocalSealer.kt`). The
  "Names on notifications while locked" switch in Settings turns that off; the names
  then come only from the phone's own contacts.
- **Other apps can hand over a text.** `sms:` and `smsto:` links and
  shared text open a new message with the words waiting in the box.
  Nothing is sent until you press send.
- **Blocked numbers.** A text from a number on Android's blocked list is
  saved as read, with no notification.
- **English and Hebrew**, with right-to-left layout.

## Not yet

- **Picture and group messages (MMS).** While ZT Messages is the default
  app they are not downloaded; a notification says one arrived. Next step.
- **RCS** ("chat features"). Android gives RCS only to Google Messages, so
  it is off while another app is the default.
- Two SIMs, delivery reports, scheduled texts, and encrypted backup of
  texts to the account (off by default when it comes).
- **Private chat between ZT Messages users**, end-to-end encrypted, is the
  second track of the plan.

## How it is built

- `lib/sms/sms.dart` is the one door to Android (`zt_messages/sms` method
  channel, `MainActivity.kt`). Tests swap it for
  `test/support/fake_sms_platform.dart`.
- `android/app/src/main/kotlin/…`: `SmsStore` (reading and writing
  Android's message store), `SmsSender`, `SmsReceiver` (incoming texts,
  the MMS notice and the "reply to a call with a text" service),
  `MessageNotifications`, `Names` and `LocalSealer`.
- `lib/app/app_gate.dart`: sign-in, unlock and the recovery key screens
  from Zero-Trust-Core, then the conversation list.
- `lib/contacts/`: the read-only copy of ZT Contacts.

## Building

Flutter 3.47.9 (pinned in the workflow). Put the public Supabase values in
`.env` (`SUPABASE_URL`, `SUPABASE_ANON_KEY`), then:

```sh
flutter pub get
dart run zt_release_checks --app messages
flutter analyze
flutter test test/
flutter build apk --release
```

`.github/workflows/android-apk.yml` runs the same on every pull request,
and on a push to `main` publishes the signed APK as a GitHub release. It
needs the two shared signing secrets, `ANDROID_KEYSTORE_BASE64` and
`ANDROID_KEYSTORE_PASSWORD`.

Launcher icons are drawn from the suite's own artwork:
`flutter test tool/launcher_icon_test.dart`.

## License

[AGPL-3.0](LICENSE).
