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

Texting (SMS), nothing else yet.

- **Default Messages app.** ZT Messages asks for Android's SMS role
  (`RoleManager.ROLE_SMS`). It can also be used without the role, to read
  texts only; sending, deleting and marking as read need the role.
- **Your texts stay where they are.** Android's own message store is the
  source of truth. Nothing is copied, so switching to ZT Messages (or
  back) loses nothing. No text is uploaded anywhere, unless the encrypted
  backup below is turned on.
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
- **Two SIMs.** On a phone with more than one SIM, a small button beside
  the box picks the SIM a text goes out from. A reply goes out from the
  SIM the conversation is on (also from the notification), and each text
  says which SIM it used.
- **Delivery reports** (Settings, off by default). The network confirms
  that a text reached the other phone, and "Delivered" shows under it.
- **Pin, archive, mute.** Press and hold a conversation (or use its
  menu). Pinned ones stay at the top; an archived one moves to the
  Archived page and comes back when a new text arrives or goes out in it;
  a muted one gets its texts without a notification.
- **Stars.** Press and hold a text to star it; the Starred page lists
  them all and opens the conversation at that text.
- **Search inside every text.** From two letters on, the search box also
  looks through the words of all texts, in archived conversations too,
  and a result opens its conversation at that text. Android's message
  store does the looking (`SmsStore.search`); the app builds no index of
  its own, so no second copy of the texts exists.
- **Picture and group messages already on the phone.** They show inside
  their conversations, in order with the texts: pictures in the bubble
  (a tap opens one full screen), videos, sounds and contact cards as a
  row that opens in another app, the subject and the words. In a group,
  each message says who wrote it. They can be starred, deleted and
  found by search like texts. (`MmsStore.kt`; to the app, a picture
  message has a negative id, since Android numbers texts and picture
  messages separately.)
- **New picture messages.** The network pushes a short notice that a
  message waits; ZT Messages saves the notice in the conversation, has
  Android fetch the message, saves it in Android's message store and
  shows the notification. It works while the app is locked or closed.
  A message that couldn't be fetched (no mobile data, a network error)
  stays in the conversation as waiting, with a Download button. Abroad
  (roaming), nothing is fetched until the user taps Download, since it
  can cost money. (`MmsIncoming.kt`; the format code under
  `android/app/src/main/java/…/mms` comes from the Android Open Source
  Project, Apache-2.0, see the README there.)
- **Sending a picture.** The picture button beside the message box
  opens Android's own picture picker (it hands over the one picked
  picture, so no storage permission is needed). The picture is made
  small enough for the mobile network, shown above the box, and goes
  out with or without words as a picture message; it is saved in
  Android's message store as on its way, then sent or not sent.
  (`MmsOutgoing.kt`.) Only while ZT Messages is the default app.
- **Sending a video or a file.** The same button offers Video and File.
  A file goes as it is, so it has to fit what the mobile network takes
  (usually 300 KB, whatever the network says between 100 KB and 2 MB).
  A video that is too big is made smaller on the phone first, by the
  phone's own encoder (`VideoShrink.kt`, AndroidX Media3 Transformer):
  a smaller picture and fewer bits a second, worked out from its
  length. About half a minute fits the usual 300 KB, and it looks
  rough; that is the mobile network's limit, not the app's. Private chat
  is the place for real videos.
- **Sending again.** A picture or group message that didn't go out is
  sent again with a tap, like a text: the same words and files, to the
  same people, from the same SIM (`MmsOutgoing.resend`). The failed one
  is removed once the new one is handed to the phone.
- **Group conversations.** What is written in a group goes to everyone
  in it as one group message (MMS), with or without a picture; they all
  see each other, and their answers come back to the group. A new
  message can go to several people: the add button beside a person
  starts a group, and Continue opens the conversation with all of them.
  The title of a group opens the list of its people. A reply from a
  group's notification goes to the whole group too.
- **The phone's own number.** A group message lists everyone it went
  to, the phone itself among them. To tell the phone from the others,
  and so put the message in the group's conversation, ZT Messages reads
  the phone's number from the SIM (`READ_PHONE_NUMBERS`,
  `OwnNumbers.kt`). Many SIMs don't hold it; then Settings has a "Your
  number" row to type it. Either way the number stays on the phone: it
  is not uploaded, synced or shown to anyone. Without it, a group
  message stays in the conversation with its sender, and a group says
  so above the message box.
- **Send later.** The clock in the message box keeps what is written to
  go out at a time picked: in an hour, tonight, tomorrow morning, or any
  date and time. Until then the message waits in its conversation, after
  the newest text, where a tap sends it now, changes its time, puts it
  back in the box to edit, or deletes it; "Scheduled" in the menu lists
  all of them. Android's message store has no place for a message that
  isn't sent yet, so it waits in the app's own storage on the phone,
  encrypted with a key that never leaves Android's Keystore, and is not
  uploaded or synced. An alarm sends it from Android code
  (`ScheduledMessages.kt`), so it goes out while ZT Messages is locked or
  closed. The alarm is the core's (`ZtAlarms`, which carries only the
  message's id), and the core sets it again after a restart. Going out on the
  minute needs Android's "Alarms & reminders" access
  (`SCHEDULE_EXACT_ALARM`), which the time sheet and Settings offer;
  without it a message can be a few minutes late. A message whose time
  passed more than an hour ago, because the phone was off, is not sent
  by itself: it stays in the conversation as not sent, with a
  notification, to send or delete. Deleting a conversation deletes the
  messages waiting to go out in it. Texts and group messages can be sent
  later; a picture can't yet.
- **Encrypted backup (off by default).** "Backup" in Settings keeps this
  phone's texts in the Zero-Trust account, and brings them back on
  another phone. Texts are sealed on the phone with the account's key
  before they are sent, like every other Zero-Trust item, so the server
  only ever holds rows it can't read; item ids are random, so no number
  shows in them either. While it is off, which it is until the switch is
  turned on, no text leaves the phone. The choice is kept per phone and
  per account: signing in as someone else on the same phone doesn't send
  them the texts.
  - Android's message store stays the one place texts live; the backup
    is a copy that follows it. New texts go in, and texts and
    conversations deleted on the phone leave the backup too.
  - It runs while the app is open and unlocked (the account's key is
    only there then): when the app is unlocked, a few seconds after
    texts change, and from "Back up now".
  - Texts are kept in small items (`lib/backup/text_backup.dart`): one
    per conversation with its newest texts, and one for every 200 older
    texts. A run compares a short mark per conversation, read without
    reading a single word, and only reads and writes the items a change
    falls in. So a text that arrives in a conversation of ten thousand
    costs one small upload, and a first backup of years of texts goes up
    bit by bit, stays out of the way of the screen, and goes on where it
    stopped if the app is closed.
  - Every phone has its own backup, listed with the phone's name. Any of
    them can be brought back to this phone (texts already here aren't
    added twice; this needs the default Messages app role, because only
    that app may write texts) or deleted from the account.
  - It says when it is behind: no connection, the account's storage is
    full, or the backup was deleted from another device (it then turns
    itself off here).
  - Text messages only for now: picture and group messages, drafts and
    messages waiting to be sent are not backed up.
- **Private conversations.** "Make private" in a conversation's menu
  moves that person's texts out of Android's message store, where every
  app with the SMS permission and anyone holding the unlocked phone can
  read them, into the Zero-Trust account, sealed with the account's key
  like every other item. They are then only shown behind the app's lock,
  under "Private" in the main menu.
  - New texts to and from that number never reach Android's store. While
    the app is locked they wait on the phone, sealed with a key from the
    Android Keystore (`PrivateTexts.kt`), and move into the account the
    next time it is unlocked. Their notification says only that a private
    message arrived: no name, no number, no words, and no Reply.
  - A text is deleted from Android's store only after its sealed copy
    reached the account. Without a connection, or with the account's
    storage full, nothing is moved and the conversation stays as it was.
  - Every phone signed in to the account shows the same private
    conversations (`lib/private/private_texts.dart`): each phone writes
    its own items, so two phones never overwrite each other, and a text
    is never shown twice. Up to 16 phones per account.
  - "Make not private" puts the texts back in Android's store. Like
    making a conversation private, it needs the default Messages app
    role, because only that app may write and delete texts. Deleting a
    private conversation deletes its texts from the account on every
    phone; the number stays private, so new texts still arrive there.
  - The limits are said in the app too: the carrier and the other side
    still have the messages. It covers text messages with one person;
    picture and group messages with that person stay in Android's store
    (their notification still hides the name and the words). A private
    conversation has no send later, no SIM choice and no pictures yet,
    and a single text can't be deleted from one. Signing out doesn't
    stop it: the phone goes on holding that account's private texts
    until someone signs in to it again.
- **Blocking, shared with the Phone app.** "Block" in a conversation's
  menu (or after pressing and holding it in the list) puts the number on
  Android's own list of blocked numbers, the same list ZT Phone and the
  phone's settings use: a number blocked in one is blocked in all. It
  asks first, and can delete the conversation with it. A text from a
  blocked number is saved as read, with no notification, and a picture
  message from one is not fetched. Android lets only the default Phone
  and Messages apps read and change that list, so blocking needs the
  default Messages app role.
- **Spam rules (all off by default).** "Spam protection" in Settings
  has four rules of the user's own (`Spam.kt`): senders that are a name
  and not a number, short numbers (six digits or fewer), numbers from
  another country (it needs the phone's own number with its country
  code, read from the SIM or typed in Settings), and words to look for.
  - A text a rule catches is kept like any other, already read and
    without a notification, and its conversation moves to "Spam and
    blocked" in the main menu. A rule never deletes anything.
  - A rule never touches a sender with a name in the contacts, a
    conversation the user wrote in, or a sender the user marked "Not
    spam". "Not spam" brings a conversation back to the list and puts
    its sender on a list of allowed senders, shown on the same page.
  - Everything is decided on the phone. No number, sender or text is
    looked up or reported anywhere, and there is no shared spam list.
  - A picture message is judged by its sender alone: its words aren't
    known when it arrives.
- **Unknown senders apart (off by default).** With it on, the list gets
  two tabs: conversations with people in the contacts (and pinned ones),
  and everyone else. It only sorts the list: unknown senders still
  notify.
- **Links.** A web link in a text (one that starts with `http://`,
  `https://` or `www.`) is underlined and opens in the browser. The app
  never fetches a link by itself and shows no previews, so a sender
  can't learn that a text was seen. In a text from a sender who isn't in
  the contacts and whom the user never wrote to, links stay plain words
  under the line "Link from an unknown sender" until "Show link" is
  tapped.
- **One-time codes.** A text that says it carries a code ("Your code is
  482913", "קוד האימות שלך") gets a "Copy 482913" button: on its
  notification, which works while the app is locked, and under the text
  in the conversation. The code goes to the clipboard marked as
  sensitive, so Android doesn't show it in its "copied" preview.
  - The code is found on the phone by the words of the text alone
    (`Codes.kt` for the notification, `lib/util/codes.dart` for the
    conversation; the two hold the same rules). A number that is part of
    a date, a time, a price or a phone number isn't taken, and of
    several the one nearest to the word "code" is.
  - "Delete one-time codes after a day" in Settings (off by default)
    deletes such a text 24 hours after it arrived, unless it is starred.
    Only codes that arrive after it was turned on, and only while ZT
    Messages is the default Messages app. There is no timer: they go
    when the next text arrives or the app is opened.
- **Tabs by kind (off by default).** "Sort conversations by kind" in
  Settings adds tabs above the list: All, Personal, Transactions, Codes
  and Offers (`lib/util/kinds.dart`). A conversation with someone in the
  contacts, or with several people, is personal. For the others the
  newest text decides, by its words: a one-time code, an offer, or a
  payment or a delivery. Decided on the phone, with what the list holds
  anyway; a conversation that fits no kind shows under All.
- **Private chat, first step: this phone's keys (off by default).**
  Private chat will carry messages between Zero-Trust users end to end
  encrypted, over the internet instead of as texts, with the Signal
  protocol by Signal's own library (`libsignal`). It is built in steps;
  this one gets the keys ready, and nothing is sent or read yet.
  "Private chat" in Settings turns it on for the phone:
  - The phone makes its own chat keys (`android/…/chat/ChatKeys.kt`): an
    identity key, a signed key and a post-quantum key that first messages
    are built on (replaced every week), and 50 one-time keys of each
    kind (topped up when fewer than 20 are left). The private halves
    stay on the phone, in a small database sealed with a key that never
    leaves the Android Keystore (`SqliteChatKeyBox.kt`), and left out of
    Android's own backup. They are not in
    the account's vault: a message must be readable when it arrives,
    also while the app is locked, the way texts are.
  - The account's Ed25519 key, the same one on every device and only
    there while the vault is unlocked, signs the phone's identity key
    (`lib/chat/chat_keys_controller.dart`). So what two people will
    compare is the account, not the phone: a new or reset phone doesn't
    change it, and a phone the account didn't sign is refused
    (`ChatPeerKeys.checked`).
  - The public halves go to a list on the server
    (`supabase/migrations/`): the account's public identity, each phone's
    keys, and its one-time keys, each handed out once and deleted.
    Everyone reads and writes only their own rows; someone else's keys
    come out of two functions, limited per caller so that nobody can use
    up another account's one-time keys. The server also sees which
    account asked for whose keys, kept for one day for that limit, and
    when a phone last checked in. It can't read a message.
  - Turning it off takes the phone off the list and deletes its keys.
    Signing out keeps them for the same account; another account on the
    phone starts without.
- **Private chat, second step: the relay (not used by the app yet).**
  The server part that carries sealed messages from one phone to another
  (`supabase/migrations/20261129200000_chat_relay.sql`,
  `lib/chat/chat_relay.dart`, `lib/chat/chat_inbox.dart`):
  - A message is sealed on the sender's phone once for each phone of the
    recipient, and sent to all of them in one call, or to none: when the
    sender's picture of those phones is out of date (one left out, one
    gone, one set up again) nothing is stored and the answer says which
    phones to fix, so a phone is never silently skipped.
  - It waits until the phone it is for takes it, and is then deleted.
    Only the recipient's account reads it; nobody, the sender included,
    can change it. A phone that leaves the list takes its waiting
    messages with it; what nobody took is deleted after 30 days.
  - A phone with the app open hears at once that something new waits:
    the server rings the account's "bell" (one row with a time, read
    only by that account, over Supabase Realtime), and the phone then
    fetches. The messages themselves are announced to nobody.
  - The inbox hands messages to the app one at a time, in the order they
    were sent, and has the relay delete each one only once the app has
    it safely; one the app can't take now stays, with the ones after it.
  - Limits: 2000 sealed messages an hour per account, and at most 1000
    waiting from one account for one phone.
  - What the server sees: which account and phone a message is from and
    for, when it was sent and how long it is. Never what it says.
- **Private chat, third step: sealing and opening messages (not used by
  the app yet).** Signal's library on the phone, the list of keys and the
  relay put together (`ChatSessions.kt`, `lib/chat/chat_messenger.dart`):
  - Each phone keeps one running conversation (a Signal "session") with
    each phone it writes with, in the same sealed store as its keys. The
    first message to a phone starts it from the keys the list hands out,
    using up one one-time key of each kind; the answer comes back on it.
  - A message goes to every phone of the person, each sealed on its own,
    and a copy to one's own other phones. When the picture of someone's
    phones is out of date (a new one, one gone, one set up again) it is
    fixed and the message goes again; keys that don't hold make the send
    fail, never skip a phone.
  - Only phones the person's account signed are written to or believed.
    The account key seen first is remembered: when another one speaks
    for that account, nothing more is sent to it until the user decides,
    and messages that come from it are marked.
  - Texts are padded to a multiple of 160 bytes before sealing, so the
    relay sees the length only roughly.
  - A message that can never be opened (opened before, from a phone the
    account didn't sign, built on keys that are gone) is let go; one that
    can't be opened now (the library or its store failed) stays on the
    relay.
  - Opening moves the conversation on, so a message opens only once. The
    opened text is kept sealed on the phone until the app has stored it
    and the relay deleted the message (at most 30 days), so a message
    whose storing failed opens again instead of being lost.
- **Private chat, fourth step: conversations kept in the account.** `lib/chat/chat_service.dart`, `chat_history.dart`,
  `chat_content.dart`:
  - While the app is unlocked and private chat is on, the phone listens
    to the relay, opens what arrives and keeps it; it also looks when
    the app comes back to the front.
  - Each message is one encrypted item of the account
    (`chat-m-<person>-<o|i>-<id>`), so it reaches the account's other
    devices and a new phone. Every phone of the account receives each
    message itself and writes the same item; a message that comes again
    is kept once. One item per person (`chat-p-<person>`) holds their
    account key as first seen, their name here, and how far their
    messages were read.
  - What a message carries is a small versioned object: its own id, when
    it was written, the text, and what it answers. A kind this version
    doesn't know is kept and shown as such later.
  - A message is kept as "sending" at once, then "sent", or "failed" with
    the reason; a failed one can be sent again under the same id. What
    is sent is copied to the account's other phones.
- **Private chat screens** (`lib/chat/chat_pages.dart`): while private
  chat runs, a "Private chats" row sits at the top of the conversation
  list, with how many have something new. The list of private chats,
  and a conversation: a lock and "end-to-end encrypted" under the name,
  your messages in the accent colour with a lock beside the time, a
  message that wasn't sent in red with the reason (tap to send it
  again), a note on a message from a new account key, and "needs a
  newer version" for a kind this one can't show. Opening a conversation
  marks it read. The pencil gives a person a name here; until then
  they are "ZT user" and the start of their account id.
- **Private chat invites** (`lib/chat/chat_invite.dart`,
  `chat_invite_pages.dart`): "New chat" on the private chats shows
  this account's invite, a QR code and a link
  (`https://zerotrust.bz/join/messages#zc1.<account>.<fingerprint>[.<name>]`)
  with the name you choose, or opens someone else's (pasted, scanned,
  or tapped as a link: Android opens those in the app). Opening an
  invite fetches their account key from the list and starts the chat
  only when it matches the fingerprint in the invite, so a key the
  server swapped is caught before the first message; the key is kept
  as checked ("key checked" under their name). Nothing is sent until
  you write. An invite can be used any number of times and only lets
  people write to you; it also settles a key that changed. The part
  after `#` never reaches a server. The name is kept in the same
  synced item as the name for shared spaces.
- **Finding people by number** (opt-in; `lib/chat/chat_finder.dart`,
  `chat_find_pages.dart`, edge function `supabase/functions/chat-find`,
  `supabase/migrations/20261130090000_chat_numbers.sql`). "Let people
  find me by my number" on the private chat settings texts a one-time
  code (Twilio Verify, Israeli numbers only for now, 3 codes a day) and,
  on the right code, keeps HMAC-SHA256(server secret, SHA-256(number))
  with the account: never the number. "Find by phone number" under New
  chat sends SHA-256 of the number typed; the server adds its secret and
  answers with the account, at most 200 numbers a day. A chat found this
  way isn't "key checked": only an invite checks the key. Stopping
  deletes the row, and so does turning private chat off. The screen
  says plainly what this protects and what it doesn't (numbers are few,
  so anyone holding the server secret could work them back out; Twilio
  sees the number it texts). Setting it up: run the migration, deploy
  `chat-find`, and add the secrets `TWILIO_ACCOUNT_SID`,
  `TWILIO_API_KEY_SID`, `TWILIO_API_KEY_SECRET`,
  `TWILIO_VERIFY_SERVICE_SID` and `CHAT_NUMBER_PEPPER` (a long random
  string, never changed). Until then both screens say it isn't set up.
- **Find my ZT Contacts** (opt-in, off by default; `ChatService.matchContacts`,
  `lib/chat/chat_contacts_page.dart`). With it on, the numbers in ZT
  Contacts are looked up the same way as "Find by phone number" (SHA-256
  sent, the server adds its secret), in batches of 50 and at most 150 a
  day, leaving room in the server's 200 for typed lookups. A number is
  looked up again after a week. What was found is kept in the
  account's `chat-contact-matches` item, so the account's phones share
  the day's lookups. "Your contacts on private chat" under New chat
  lists them; a tap starts the chat with the contact's name.
- **"Message securely" from ZT Contacts**: ZT Contacts sends the intent
  `dev.sagron.zerotrustmessages.CHAT_NUMBER` with the extra `number`.
  The app opens "Find by phone number" with the number filled in and
  looks it up at once (no lookup when Find my ZT Contacts already found
  it), then opens the chat. Nothing is sent without the user.
- **Receipts, typing, reactions, replies, editing and deleting** in
  private chats (`lib/chat/chat_content.dart`, `chat_service.dart`).
  Each is a small sealed note, marked as "not a message", so a version
  that doesn't know a kind drops it instead of showing it. A message
  shows one tick when the relay took it, two when it reached one of the
  person's phones, and two in colour once they read it. Holding a
  message reacts to it, answers it, copies it, or (one's own, for 24
  hours) changes it or deletes it for everyone; "Delete for me" takes it
  off one's own phones only. A note can only touch its own conversation,
  and an edit or a deletion only its sender's own messages. Read
  receipts and "typing" can each be turned off in the private chat
  settings, for the whole account; whoever turns one off doesn't see
  the other side's either. "Typing" isn't kept anywhere and is ignored
  when it arrives late.
- **Comparing keys** (`lib/chat/chat_safety_number.dart`,
  `chat_compare_page.dart`): the shield at the top of a private chat
  shows 60 digits made from both account keys (each half hashed 5,200
  times with SHA-512, as Signal does), the same on both phones, and a QR
  code holding both keys. Scanning the other phone's code, or reading
  the digits out and tapping "They match", marks the key as checked.
  The key compared is the one the server has now, so comparing also
  settles a changed key.
- **Starting over** when a message can never be opened (the two phones'
  conversation broke, for example after a phone was set up again): the
  phone forgets its conversation with the sender's phone and sends a
  small note in a new one, which replaces the broken one there. Both
  conversations get a line saying what happened, so the sender can send
  again what didn't arrive. At most once in 10 minutes per phone.
- **Notifications for private chat**: while the app runs (on the screen
  or in the background), a message that arrived notifies once per batch,
  unless its conversation is on the screen. Like a private
  conversation's, the notification names nobody and shows nothing of
  the message; tapping it opens the private chats. Reactions, receipts
  and "typing" never notify.
- **Waking a closed app without Google** (`lib/chat/chat_wake.dart`,
  `ChatWake.kt`, `supabase/migrations/20261206090000_chat_wake.sql`):
  once private chat runs, the phone makes a random secret and the
  server keeps only its SHA-256. About every 15 minutes (an inexact
  alarm, set again after a restart) the phone asks `zt_chat_waiting`
  with the secret, without a signed-in session, and gets yes or no;
  "yes" shows the notification that names nobody, once until the app
  is opened. With a UnifiedPush distributor app (ntfy and others), the
  phone hands its push address to the server, which sends an empty
  push through pg_net when something is put on the relay for the phone
  (at most one every 10 seconds), so the notification shows at once.
  A new push address the distributor gives while the app is closed is
  handed over at once with the secret (`zt_chat_set_push`). Receipts,
  "typing", reactions, changes and copies for one's own phones go
  "quiet": they wait on the relay like messages but wake nothing (the
  server sees that flag, which it could mostly tell from the size).
  Both can be turned off in the private chat settings; the row goes
  with the phone's chat keys.
- **Pictures and voice notes in private chat** (`lib/chat/chat_media.dart`,
  `chat_media_views.dart`, `VoiceNotes.kt`,
  `supabase/migrations/20261207090000_chat_media.sql`). The picture
  button picks a picture (made at most 2048 pixels and 2.5 MB, as JPEG);
  the microphone records a voice note (AAC, up to 15 minutes) and sends
  it, or throws it away. The file is encrypted on the phone with its own
  random key (Core's attachment cipher) and put in the bucket
  `zt-chat-media` under the sender's folder; the message carries where
  it is and its key, sealed like any other. The server lets only the
  sender and the people it was sent to read it, holds at most 300 MB
  per sender and 10 MB per file, and the sender's phones delete it after
  30 days (the server drops the reading rights after 35). Each phone
  keeps its encrypted copy, so a picture downloads once. Pictures and
  voice notes can be answered, reacted to and deleted, not changed.
- **Videos and files in private chat.** The same button offers Video and
  File, up to 8 MB each, encrypted and kept like pictures. A bigger
  video is made smaller on the phone first (`VideoShrink.kt`): at 8 MB
  a minute or two still looks good, and about 13 minutes is the most
  that fits. A video or file shows as a row with its name and size; a
  tap downloads it, opens it on the phone and hands it to another app
  (it is written, opened, into the app's cache for that, and replaced
  by the next one). A version before 0.27 shows "needs a newer version"
  in its place.
- **Web companion, the phone's side** (`lib/web_link/`; Settings, "Web
  companion", off by default, needs an account). A browser signed in to
  the same account at messages.zerotrust.bz shows and sends texts and
  private chats **through this phone**: the browser asks, the phone
  answers, and the messages stay on the phone. Both hold the app's key
  from the unlocked vault, so there is no code to scan. Every request
  and answer is JSON sealed with a key made from it (AES-256-GCM,
  `WebLinkProtocol`) and passed over a Supabase Realtime broadcast
  channel whose name is also made from that key: the server passes on
  bytes it can't read, keeps none, and no table or SQL is involved. A
  request is taken once, and only within two minutes of the phone's
  clock. Long answers go in parts. The phone answers only while the app
  is unlocked; each request counts as use, so the app stays unlocked
  while a browser is connected, and a notification says so
  (`WebLinkService`, a foreground service that only keeps the app
  running). Spam, blocked and private conversations are never handed
  to a browser. Limits: the phone must be on and online; closing the
  app from the recents list stops it; Android refuses to start the
  notification when a browser connects while the app is in the
  background, and may then stop the app after a while.
- **Web companion, the page** (`lib/main_web.dart`, `lib/web/`; built
  by `.github/workflows/web.yml` with the suite's web kit and published
  to Cloudflare Pages project `zt-messages`, for messages.zerotrust.bz,
  on a release). It is its own small program: it signs in to the
  account, makes the same link key as the phone, and then only asks the
  phone. It shows texts and private chats, opens a conversation, sends
  text, starts a text to a new number, marks as read, and fetches a
  picture when asked. It keeps nothing: no message is stored in the
  browser, and closing the tab leaves nothing behind but the sign-in.
  A bar says whether the phone answers and what to do when it doesn't.
  Not there yet: sending pictures or files from the browser, playing
  videos, voice notes and files (they are named, to open on the phone),
  reactions, replies, new private chats and groups, and search.
  Try it locally: `flutter run -d chrome -t lib/main_web.dart`.
- **Group chats** (`lib/chat/chat_group.dart`, `chat_group_pages.dart`):
  "New group" under New chat makes a group from people one already
  chats with (up to 32). There is no group key and nothing about the
  group on the server: each message is sealed for each person on its
  own, carrying the group's id, so the relay can't tell it from a
  one-to-one message. Who is in the group and its name travel in small
  notes between its people; each phone keeps its own view. A change is
  taken only from someone in the group and only when newer than the
  last; anyone may rename the group or add people, only its maker takes
  people out, and anyone may leave. Someone not in the group can't
  write in it, and in a group a message from someone else is kept under
  their own name, so nobody can write over another's. Groups have no
  read receipts or "typing". Pictures and voice notes in a group can be
  read by everyone in it.
- **More than one phone**: each phone of an account has its own keys,
  and everything sent (one to one or in a group) is also sent to the
  account's other phones, which keep the same items.
- **Reactions by text** (`lib/util/sms_reactions.dart`): when an iPhone
  or Google Messages reacts to a text without RCS, it sends words like
  `Liked “See you at 8”` or `Reacted 😮 to “…”`. The conversation shows
  that as a reaction under the message it names (the newest earlier one
  with those words, or the start of them), and not as a text; one that
  names nothing there stays a text. Holding a text offers reactions,
  sent as the same words (the iPhone ones for 👍 ❤️ 😂 ‼️ ❓ 👎), which
  iPhones show as reactions. Only the English wording is understood. The
  texts themselves stay in Android's store as they came.
- **Quick replies** (`QuickReplies.kt`, `lib/pages/quick_replies_page.dart`):
  short answers the user keeps ready, offered one tap each under a
  text's notification (also while the app is locked) and from a button
  in the box to write, where they go into the box rather than straight
  out. Kept in the app's own preferences on the phone (not in the
  account), up to 10; until changed, five usual ones in the app's
  language. No suggestions are made from what people write.
- **Voice messages by MMS** (`VoiceNotes.kt`, `MmsOutgoing.kt`): the
  microphone next to the box records a voice message (AMR, the format
  phones play from a picture message), cut off at the size the network
  takes (about 3 minutes at the usual 300 KB), and sends it as a picture
  message at once; only the default Messages app can. A sound in a
  picture message plays in its bubble with a tap; one the phone can't
  play opens in another app.
- **Bubbles** (`Bubbles.kt`, `BubbleActivity.kt`; Android 11 and later,
  off until turned on in Settings): a text's notification also gets a
  bubble that floats over other apps, showing the conversation's newest
  40 messages and a box to answer, as the notification does (Reply).
  The bubble is plain Android views, not a second copy of the app, so
  private chat and the backup never run twice; "Open" goes to the full
  conversation behind the app's lock. Android needs a conversation
  shortcut for a bubble, which lists the person among the app's
  shortcuts: turning bubbles off removes them all, and a conversation
  made private or deleted loses its own. Private conversations never
  bubble (their notifications name nobody).
- **English and Hebrew**, with right-to-left layout.

## Not yet

- A group can't be
  renamed, and people can't be added to one that exists (a group message
  has no such thing: a different set of people is a different group).
- **RCS** ("chat features"). Android gives RCS only to Google Messages, so
  it is off while another app is the default.
- Picture and group messages aren't in the encrypted backup yet, and
  the backup doesn't run while the app is locked or closed.
- Picture and group messages can't be made private yet, and a private
  conversation can't schedule a text, pick the SIM or send a picture.
- The spam rules, the notification's Copy button and the deleting of
  one-time codes work on the Android side, which the tests on GitHub
  don't run: they were checked by hand on sample senders and texts, and
  the app's pages by the tests.
- A one-time code made of letters ("SAVE20") isn't found, and the kind
  of a conversation follows its newest text only.
- **Private chat**: a group can't
  hand its maker's role to someone else. A picture or voice note older than 30 days is gone from the
  server: a phone that didn't open it before then can't.
- A phone set up again under the same number that also drew the same
  registration number (about 1 in 16,000) isn't noticed by the relay:
  the first message to it after that can't be opened there, and the two
  phones start over (see above), so it has to be sent again.
- The chat keys' Android storage (`SqliteChatKeyBox`, the Keystore) and
  Signal's library inside the built app haven't run on a phone yet. The
  keys themselves are tested with the real library on the build machine.

## Install

Android: get the latest signed APK from this repository's
[Releases](https://github.com/EdoSag/Zero-Trust-Messages/releases/latest),
or from [zerotrust.bz/install](https://zerotrust.bz/install/#messages),
which also shows each file's SHA-256, the signing fingerprint and an
Obtainium link. GitHub Releases are the main way the apps are published.

Builds from GitHub check for a newer release themselves (Settings > About,
one anonymous request a day, can be turned off). Every Zero-Trust app is signed
with the same key, and Android only installs an update signed with it.

## How it is built

- `lib/sms/sms.dart` is the one door to Android (`zt_messages/sms` method
  channel, `MainActivity.kt`). Tests swap it for
  `test/support/fake_sms_platform.dart`.
- `android/app/src/main/kotlin/…`: `SmsStore` (reading and writing
  Android's message store), `SmsSender`, `SmsReceiver` (incoming texts,
  the MMS notice and the "reply to a call with a text" service),
  `MmsStore`, `MmsIncoming` and `MmsOutgoing` (showing, receiving and
  sending picture messages),
  `ScheduledMessages` (messages kept to go out later, sent when their
  alarm goes off),
  `MessageNotifications`, `Names` and `LocalSealer`. `Marks` keeps
  pins, archive, mute and stars in the app's own storage on the phone:
  only the ids Android gave the conversations and texts, no names, no
  numbers, no words.
- `lib/app/app_gate.dart`: sign-in, unlock and the recovery key screens
  from Zero-Trust-Core, then the conversation list.
- `lib/contacts/`: the read-only copy of ZT Contacts.
- Private chat is a module of its own, so it can move into
  Zero-Trust-Core when a second app needs it: `lib/chat/` (the keys'
  controller, the list on the server, the relay and the inbox, the
  messenger that seals and opens, the settings page),
  `android/…/chat/` (Signal's library, behind the `zt_messages/chat`
  channel) and `supabase/` (its tables and their tests). The tables are
  not in the core yet, so the shared release checks don't build them;
  `tool/chat_database_check.dart` does, on top of the pinned core's
  database.
- `libsignal` comes from Signal's own Maven repository
  (`android/build.gradle.kts`), at an exact version
  (`android/app/build.gradle.kts`): Signal publishes it for its own apps
  and may change it without notice. A newer version is taken on purpose;
  `android/app/src/test` runs the keys, and a first message built on
  them, through it.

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

The chat database and the chat keys have their own checks, which the
workflow runs too: `dart run tool/chat_database_check.dart` (needs a
throwaway Postgres in the `PG*` variables) and, with Java 21,
`cd android && ./gradlew :app:testReleaseUnitTest`.

The chat tables are added to the shared database by running
`supabase/migrations/*.sql` in order in the Supabase SQL editor. Until
then the app says private chat isn't open for accounts yet.

`.github/workflows/android-apk.yml` runs the same on every pull request,
and on a push to `main` publishes the signed APK as a GitHub release. It
needs the two shared signing secrets, `ANDROID_KEYSTORE_BASE64` and
`ANDROID_KEYSTORE_PASSWORD`.

Launcher icons are drawn from the suite's own artwork:
`flutter test tool/launcher_icon_test.dart`.

## Google Play

SMS permissions are restricted on Google Play. Being the default Messages
app is an allowed use, and it needs these steps in the Play Console before
the first upload (the same playbook as ZT Phone):

1. **Permissions Declaration Form** (App content > Sensitive permissions).
   Core functionality: **Default SMS handler**. Permissions declared:
   `READ_SMS`, `SEND_SMS`, `RECEIVE_SMS`, `RECEIVE_MMS`,
   `RECEIVE_WAP_PUSH`. Text for the form:

   > ZT Messages is a full replacement for the phone's Messages app. On
   > first launch it asks to become the default SMS app (RoleManager
   > ROLE_SMS). As the default app it receives and saves incoming texts,
   > shows them as conversations, sends texts and shows notifications with
   > reply. Text messages stay in Android's own message store on the
   > device and are not shared with anyone. Only if the user turns on the
   > optional backup, texts are encrypted on the device with a key only
   > the user holds and stored in the user's own account, to restore
   > them on a new phone; we can't read them. The same holds for a
   > conversation the user marks as private: its texts are moved out of
   > the device's message store into the user's account, encrypted the
   > same way.

2. **Demo video** for the review: open the app, tap "Set as default",
   accept Android's dialog, show the conversation list, open a
   conversation, send a text and receive one with its notification.
3. **The app must work as the default app from the first launch.** It
   does: the welcome screen asks for the role before anything else, and a
   banner asks again while it isn't the default app.
4. **Data safety**: messages and contacts are not collected (the optional
   backup and private conversations are end-to-end encrypted, which Play
   doesn't count as collected; say so in the form if it asks). Account data
   (email, encrypted items) is as in the other Zero-Trust apps. Contact
   names are read from the account end-to-end encrypted, and from the
   phone's contacts on the device only.
5. `READ_PHONE_STATE` is used only to list the SIMs so a text can go out
   from the chosen one. `READ_PHONE_NUMBERS` is used only to tell the
   phone from the other people in a group message; the number stays on
   the device. `READ_CONTACTS` is used only to show a sender's name on
   the device.

## Branches and releases

Work happens on `Dev`: pull requests target `Dev`, never `main`, and get a
test build. A release is one `Dev` → `main` pull request. What a push to
`main` builds and publishes is described under Building above.

## Support and security

- Help centre: [zerotrust.bz/help](https://zerotrust.bz/help/). Questions and
  account deletion: support@zerotrust.bz.
- Security problems: please report them privately to cyber@zerotrust.bz. What
  the encryption does and doesn't protect against is on
  [zerotrust.bz/security](https://zerotrust.bz/security/).
- [Privacy policy](https://zerotrust.bz/privacy/) and
  [terms](https://zerotrust.bz/terms/).

## Support the project

The Zero-Trust apps are free and open source, built by one developer. If they're
useful to you, you can sponsor the work on
[GitHub Sponsors](https://github.com/sponsors/EdoSag), once or every month.
Sponsoring is a thank-you, not a purchase: it doesn't unlock features or change
your account. More on [zerotrust.bz/support](https://zerotrust.bz/support/#sponsor).

## License

Copyright (C) 2026 Edo Sagron (https://zerotrust.bz)

Zero-Trust is open source under the [GNU Affero General Public License v3.0](LICENSE)
(AGPL-3.0-only), the same licence Signal uses.

- You may use, study, change and share the code, including in your own projects.
- If you share a changed version, or run it for other people over a network, you must
  publish your full source code under the same licence.
- This program comes with no warranty; see the licence for details.

Third-party libraries keep their own licences; the app lists them under
Settings > Open-source licences.

### Name and logo

The AGPL covers the code, not the brand. "Zero-Trust", "ZT", the app names and icons are
reserved. If you publish a fork, give it a different name and icon so nobody mistakes it
for an official Zero-Trust app.

### Servers

The official apps use the Zero-Trust servers. A fork must use its own backend (for
example its own Supabase project) and must not connect to the official servers.

### Contributing

Pull requests are welcome. By sending one you agree that your contribution is licensed
under the AGPL-3.0 and that the copyright holder may also license it under other terms,
including commercially. This keeps the project able to offer paid plans and other licences.
