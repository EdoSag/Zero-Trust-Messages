package dev.sagron.zerotrustmessages

import android.Manifest
import android.app.Activity
import android.app.role.RoleManager
import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import dev.sagron.zerotrustmessages.chat.ChatChannel
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The conversations and their texts, behind the shared Zero-Trust sign-in
 * and lock. Talks to Android's message store over the `zt_messages/sms`
 * channel. Receiving texts and their notifications don't pass through
 * here (see SmsReceiver), so they work while the app is locked or closed.
 */
class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private var pendingRole: MethodChannel.Result? = null
    private var pendingPermissions: MethodChannel.Result? = null

    /** The answer owed for a picture being picked, and the SIM it will go out from. */
    private var pendingPicture: MethodChannel.Result? = null
    private var pendingPictureSim = -1
    private var pendingFile: MethodChannel.Result? = null
    private var pendingFileSim = -1
    private var pendingFileForChat = false
    private var pendingChatPicture: MethodChannel.Result? = null
    private var pendingMic: MethodChannel.Result? = null

    /** A number and text another app asked to write to, until the unlocked app takes them. */
    private var pendingCompose: Map<String, String>? = null

    /** A conversation opened from its notification, until the unlocked app takes it. */
    private var pendingThread: Map<String, Any>? = null

    private val main = Handler(Looper.getMainLooper())
    private var observing = false
    private val changed = Runnable { channel?.invokeMethod("smsChanged", null) }
    private val privateChanged = Runnable { channel?.invokeMethod("privateChanged", null) }
    private val observer = object : ContentObserver(main) {
        override fun onChange(selfChange: Boolean) {
            // A burst of changes (a long text, marking a conversation read)
            // reloads the lists once.
            main.removeCallbacks(changed)
            main.postDelayed(changed, 250)
        }
    }

    /** Runs [work] off the main thread and answers with its result, or its error. */
    private fun <T> offMain(result: MethodChannel.Result, work: () -> T) {
        Thread {
            try {
                val value = work()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("error", e.message, null) }
            }
        }.start()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        take(intent)
        // The alarms of scheduled messages are the core's (ZtAlarms): it
        // sets them again when the app opens, as Android drops them without
        // a word when "Alarms & reminders" is taken away from the app.
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (take(intent)) {
            channel?.invokeMethod(
                if (intent.action == ACTION_OPEN_THREAD || intent.action == ACTION_OPEN_PRIVATE) {
                    "threadPending"
                } else {
                    "composePending"
                },
                null
            )
        }
    }

    /** Keeps what [intent] asks for. False when it asks for nothing ZT Messages handles here. */
    private fun take(intent: Intent?): Boolean {
        if (intent == null) return false
        if (intent.action == ACTION_OPEN_THREAD) {
            pendingThread = mapOf(
                "threadId" to intent.getLongExtra(MessageNotifications.EXTRA_THREAD, -1L),
                "address" to (intent.getStringExtra(MessageNotifications.EXTRA_ADDRESS) ?: ""),
            )
            return true
        }
        if (intent.action == ACTION_OPEN_CHATS) {
            // A private chat message: its notification names nobody, so
            // the private chats open.
            pendingThread = mapOf("threadId" to -1L, "address" to "", "chat" to true)
            return true
        }
        if (intent.action == ACTION_CHAT_NUMBER) {
            // "Message securely" in ZT Contacts: private chat with this
            // number (looked up, or the chat found before).
            val number = intent.getStringExtra(EXTRA_NUMBER)?.trim()?.take(40)
            if (number.isNullOrEmpty()) return false
            pendingThread = mapOf("threadId" to -1L, "address" to number, "chatNumber" to true)
            return true
        }
        if (intent.action == ACTION_OPEN_PRIVATE) {
            // The notification of a private conversation says nothing of
            // who wrote: the app opens the private conversations.
            pendingThread = mapOf("threadId" to -1L, "address" to "", "private" to true)
            return true
        }
        val compose = composeRequest(intent) ?: return false
        pendingCompose = compose
        return true
    }

    private fun composeRequest(intent: Intent): Map<String, String>? {
        val data = intent.data
        val scheme = data?.scheme
        if (data != null && (scheme == "sms" || scheme == "smsto" || scheme == "mms" || scheme == "mmsto")) {
            val rest = data.encodedSchemeSpecificPart ?: ""
            val query = rest.substringAfter('?', "")
            var body = intent.getStringExtra("sms_body")
                ?: intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            if (body == null && query.isNotEmpty()) {
                body = query.split('&')
                    .firstOrNull { it.startsWith("body=") }
                    ?.let { Uri.decode(it.removePrefix("body=")) }
            }
            return mapOf(
                "address" to HeadlessSmsSendService.recipient(data),
                // A whole pasted page isn't kept or passed on.
                "body" to (body ?: "").take(4000),
            )
        }
        if (intent.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString() ?: return null
            return mapOf("address" to "", "body" to text.take(4000))
        }
        return null
    }

    override fun onResume() {
        super.onResume()
        ChatWake.appOpen = true
        observe()
        // One-time codes whose day has passed, if the user asked for
        // them to be deleted. The list hears of it by itself.
        val app = applicationContext
        Thread { Codes.sweep(app) }.start()
    }

    override fun onDestroy() {
        ScheduledMessages.onChange = null
        PrivateTexts.onChange = null
        MessageNotifications.privateVisible = false
        if (observing) contentResolver.unregisterContentObserver(observer)
        observing = false
        main.removeCallbacks(changed)
        MessageNotifications.visibleThread = null
        super.onDestroy()
    }

    override fun onStop() {
        ChatWake.appOpen = false
        // Off screen: a text for the conversation that was open notifies again.
        MessageNotifications.visibleThread = null
        MessageNotifications.privateVisible = false
        super.onStop()
    }

    /** Tells the app when Android's message store changes. */
    private fun observe() {
        if (observing) return
        try {
            contentResolver.registerContentObserver(Uri.parse("content://mms-sms/"), true, observer)
            observing = true
        } catch (_: Exception) {
            // Not allowed to read messages yet; tried again on the next resume.
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Private chat has its own channel and its own folder (chat/).
        ChatChannel.attach(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zt_messages/sms")
        channel = ch
        // A scheduled message went out, or couldn't: the lists read again.
        ScheduledMessages.onChange = {
            main.removeCallbacks(changed)
            main.postDelayed(changed, 250)
        }
        // A private text arrived, went out or failed: the unlocked app
        // moves it into the account's items.
        PrivateTexts.onChange = {
            main.removeCallbacks(privateChanged)
            main.postDelayed(privateChanged, 250)
        }
        ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "isDefaultSmsApp" -> result.success(Roles.isDefaultSmsApp(this))
                    "requestDefaultSmsApp" -> requestDefaultSmsApp(result)
                    "canReadMessages" -> result.success(has(Manifest.permission.READ_SMS))
                    "requestPermissions" -> requestSmsPermissions(result)
                    "notificationsReady" -> {
                        MessageNotifications.createChannels(this)
                        result.success(MessageNotifications.ready(this))
                    }
                    "openNotificationSettings" -> {
                        openNotificationSettings()
                        result.success(null)
                    }
                    "conversations" -> offMain(result) { SmsStore.conversations(this) }
                    "messages" -> {
                        val threadId = (call.argument<Number>("threadId") ?: 0).toLong()
                        val limit = (call.argument<Number>("limit") ?: 100).toInt()
                        val before = call.argument<Number>("before")?.toLong()
                        val offset = (call.argument<Number>("offset") ?: 0).toInt()
                        val group = call.argument<Boolean>("group") ?: false
                        offMain(result) {
                            SmsStore.messages(this, threadId, limit, before, offset, group)
                        }
                    }
                    "threadIdFor" -> {
                        val addresses = call.argument<List<String>>("addresses") ?: emptyList()
                        offMain(result) { SmsStore.threadIdFor(this, addresses) }
                    }
                    "addressesOf" -> {
                        val threadId = (call.argument<Number>("threadId") ?: -1).toLong()
                        offMain(result) { SmsStore.addressesOf(this, threadId) }
                    }
                    "ownNumbers" -> offMain(result) { OwnNumbers.list(this) }
                    "setOwnNumber" -> {
                        val sim = (call.argument<Number>("sim") ?: -1).toInt()
                        val number = call.argument<String>("number") ?: ""
                        OwnNumbers.setTyped(this, sim, number)
                        result.success(null)
                    }
                    "send" -> {
                        val address = call.argument<String>("address") ?: ""
                        val body = call.argument<String>("body") ?: ""
                        val sim = (call.argument<Number>("sim") ?: -1).toInt()
                        offMain(result) { SmsSender.send(applicationContext, address, body, sim) }
                    }
                    "resend" -> {
                        val id = (call.argument<Number>("id") ?: 0).toLong()
                        offMain(result) {
                            // A picture message has its own store; its id
                            // means nothing to the store of texts.
                            val failed = if (MmsStore.isMms(id)) null else SmsStore.message(this, id)
                            if (MmsStore.isMms(id)) {
                                MmsOutgoing.resend(applicationContext, MmsStore.rowId(id))
                            } else if (failed == null || !Roles.isDefaultSmsApp(this)) {
                                false
                            } else {
                                SmsStore.deleteMessage(this, id)
                                // Again from the SIM it was first sent from.
                                SmsSender.send(
                                    applicationContext, failed.first, failed.second, failed.third
                                )
                            }
                        }
                    }
                    "markThreadRead" -> {
                        val threadId = (call.argument<Number>("threadId") ?: 0).toLong()
                        offMain(result) {
                            MessageNotifications.cancel(this, threadId)
                            // Android ignores the change, without an error,
                            // from an app that isn't the default one.
                            Roles.isDefaultSmsApp(this) && SmsStore.markThreadRead(this, threadId)
                        }
                    }
                    "deleteThread" -> {
                        val threadId = (call.argument<Number>("threadId") ?: 0).toLong()
                        offMain(result) {
                            if (Roles.isDefaultSmsApp(this)) {
                                MessageNotifications.cancel(this, threadId)
                                Bubbles.forget(this, threadId)
                                SmsStore.deleteThread(this, threadId)
                            } else {
                                false
                            }
                        }
                    }
                    "deleteMessage" -> {
                        val id = (call.argument<Number>("id") ?: 0).toLong()
                        offMain(result) {
                            Roles.isDefaultSmsApp(this) && SmsStore.deleteMessage(this, id)
                        }
                    }
                    "setThreadMark" -> {
                        val threadId = (call.argument<Number>("threadId") ?: 0).toLong()
                        val kind = call.argument<String>("kind") ?: ""
                        val on = call.argument<Boolean>("on") ?: false
                        Marks.set(this, kind, threadId, on)
                        // A conversation muted just now shows no notification either.
                        if (on && kind == Marks.MUTED) MessageNotifications.cancel(this, threadId)
                        result.success(null)
                    }
                    "spamSettings" -> offMain(result) { Spam.settings(applicationContext) }
                    "setSpamSettings" -> {
                        val values = call.arguments as? Map<*, *> ?: emptyMap<Any?, Any?>()
                        Spam.set(
                            applicationContext,
                            values.entries.associate { (it.key as? String ?: "") to it.value },
                        )
                        result.success(null)
                    }
                    "setSpam" -> {
                        // Marked by the user, or "not spam": the sender is
                        // then one the rules leave alone from now on.
                        val threadId = (call.argument<Number>("threadId") ?: 0).toLong()
                        val address = call.argument<String>("address") ?: ""
                        val on = call.argument<Boolean>("on") ?: false
                        Marks.set(this, Marks.SPAM, threadId, on)
                        if (address.isNotEmpty()) Spam.allow(applicationContext, address, !on)
                        if (on) MessageNotifications.cancel(this, threadId)
                        result.success(null)
                    }
                    "canBlock" -> offMain(result) { Blocking.can(applicationContext) }
                    "copyCode" -> {
                        val code = call.argument<String>("code") ?: ""
                        result.success(
                            mapOf(
                                "copied" to (code.isNotEmpty() && Codes.copy(applicationContext, code)),
                                // Android 13 and later say so themselves.
                                "said" to Codes.saysCopied,
                            )
                        )
                    }
                    "setBlocked" -> {
                        val address = call.argument<String>("address") ?: ""
                        val on = call.argument<Boolean>("on") ?: false
                        offMain(result) {
                            val done = if (on) {
                                Blocking.block(applicationContext, address)
                            } else {
                                Blocking.unblock(applicationContext, address)
                            }
                            // The list of conversations reads again.
                            if (done) main.post(changed)
                            done
                        }
                    }
                    "openBlockedNumbers" -> {
                        val intent = Blocking.settings(this)
                        result.success(
                            intent != null && try {
                                startActivity(intent)
                                true
                            } catch (_: Exception) {
                                false
                            }
                        )
                    }
                    "setStarred" -> {
                        val id = (call.argument<Number>("id") ?: 0).toLong()
                        val date = (call.argument<Number>("date") ?: 0).toLong()
                        Marks.setStarred(this, id, date, call.argument<Boolean>("on") ?: false)
                        result.success(null)
                    }
                    "starred" -> offMain(result) { SmsStore.starred(this) }
                    "search" -> {
                        val query = call.argument<String>("query") ?: ""
                        val limit = (call.argument<Number>("limit") ?: 100).toInt()
                        offMain(result) { SmsStore.search(this, query, limit) }
                    }
                    "mmsPicture" -> {
                        val part = (call.argument<Number>("part") ?: 0).toLong()
                        val maxSide = (call.argument<Number>("maxSide") ?: 1024).toInt()
                        offMain(result) { MmsStore.picture(this, part, maxSide) }
                    }
                    "downloadMms" -> {
                        val id = (call.argument<Number>("id") ?: 0).toLong()
                        offMain(result) {
                            Roles.isDefaultSmsApp(this) && MmsStore.isMms(id) &&
                                MmsIncoming.download(applicationContext, MmsStore.rowId(id), auto = false)
                        }
                    }
                    "pickChatPicture" -> pickChatPicture(result)
                    "micAllowed" -> result.success(has(Manifest.permission.RECORD_AUDIO))
                    "askMic" -> {
                        if (has(Manifest.permission.RECORD_AUDIO)) {
                            result.success(true)
                        } else {
                            pendingMic?.success(false)
                            pendingMic = result
                            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST_MIC)
                        }
                    }
                    "voiceStart" -> result.success(
                        has(Manifest.permission.RECORD_AUDIO) && VoiceNotes.start(applicationContext)
                    )
                    "voiceStop" -> offMain(result) { VoiceNotes.stop() }
                    "voiceCancel" -> {
                        VoiceNotes.cancel()
                        result.success(null)
                    }
                    "voicePlay" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        result.success(if (bytes == null) -1 else VoiceNotes.play(applicationContext, bytes))
                    }
                    "bubbles" -> result.success(
                        mapOf("on" to Bubbles.isOn(this), "allowed" to Bubbles.allowed(this))
                    )
                    "setBubbles" -> {
                        Bubbles.set(applicationContext, call.argument<Boolean>("on") == true)
                        result.success(null)
                    }
                    "openBubbleSettings" -> result.success(Bubbles.openSettings(this))
                    "quickReplies" -> result.success(
                        mapOf(
                            "list" to QuickReplies.get(applicationContext),
                            "custom" to QuickReplies.custom(applicationContext),
                        )
                    )
                    "setQuickReplies" -> {
                        QuickReplies.set(applicationContext, call.argument<List<String>>("list"))
                        result.success(null)
                    }
                    "voiceStartMms" -> {
                        val sim = (call.argument<Number>("sim") ?: -1).toInt()
                        result.success(
                            has(Manifest.permission.RECORD_AUDIO) &&
                                Roles.isDefaultSmsApp(this) &&
                                VoiceNotes.start(applicationContext, MmsOutgoing.voiceLimit(this, sim))
                        )
                    }
                    "voiceStopMms" -> offMain(result) { VoiceNotes.stopForMms(applicationContext) }
                    "playMmsSound" -> {
                        val part = (call.argument<Number>("part") ?: 0).toLong()
                        offMain(result) {
                            val bytes = MmsStore.sound(applicationContext, part)
                            if (bytes == null) -1 else VoiceNotes.play(applicationContext, bytes)
                        }
                    }
                    "voiceStopPlaying" -> {
                        VoiceNotes.stopPlaying()
                        result.success(null)
                    }
                    "pickPicture" -> {
                        pickPicture(result, (call.argument<Number>("sim") ?: -1).toInt())
                    }
                    "pickFile" -> pickFile(
                        result,
                        (call.argument<Number>("sim") ?: -1).toInt(),
                        call.argument<Boolean>("video") == true,
                        forChat = false,
                    )
                    "pickChatFile" -> pickFile(
                        result, -1, call.argument<Boolean>("video") == true, forChat = true,
                    )
                    "openChatFile" -> {
                        val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                        val name = call.argument<String>("name") ?: ""
                        val type = call.argument<String>("type") ?: ""
                        offMain(result) { openChatFile(bytes, name, type) }
                    }
                    "discardPicture" -> {
                        MmsOutgoing.discard(this, call.argument<String>("token") ?: "")
                        result.success(null)
                    }
                    "sendPictureMessage" -> {
                        val addresses = call.argument<List<String>>("addresses") ?: emptyList()
                        val body = call.argument<String>("body") ?: ""
                        val token = call.argument<String>("token")
                        val sim = (call.argument<Number>("sim") ?: -1).toInt()
                        offMain(result) {
                            MmsOutgoing.send(applicationContext, addresses, body, token, sim)
                        }
                    }
                    "scheduled" -> offMain(result) { ScheduledMessages.list(applicationContext) }
                    "schedule" -> {
                        val addresses = call.argument<List<String>>("addresses") ?: emptyList()
                        val body = call.argument<String>("body") ?: ""
                        val at = (call.argument<Number>("at") ?: 0).toLong()
                        val sim = (call.argument<Number>("sim") ?: -1).toInt()
                        offMain(result) {
                            ScheduledMessages.add(applicationContext, addresses, body, at, sim)
                        }
                    }
                    "setScheduledTime" -> {
                        val id = call.argument<String>("id") ?: ""
                        val at = (call.argument<Number>("at") ?: 0).toLong()
                        offMain(result) { ScheduledMessages.setTime(applicationContext, id, at) }
                    }
                    "removeScheduled" -> {
                        val id = call.argument<String>("id") ?: ""
                        offMain(result) { ScheduledMessages.remove(applicationContext, id) }
                    }
                    "sendScheduledNow" -> {
                        val id = call.argument<String>("id") ?: ""
                        offMain(result) { ScheduledMessages.sendNow(applicationContext, id) }
                    }
                    // The core has the message's alarm now (see ScheduledMessages).
                    "dropOldAlarm" -> {
                        val id = call.argument<String>("id") ?: ""
                        offMain(result) {
                            ScheduledMessages.dropOldAlarm(applicationContext, id)
                            true
                        }
                    }
                    "backupThreads" -> offMain(result) { TextBackup.threads(applicationContext) }
                    "backupIds" -> {
                        val threadId = (call.argument<Number>("threadId") ?: -1).toLong()
                        offMain(result) { TextBackup.ids(applicationContext, threadId) }
                    }
                    "backupTexts" -> {
                        val threadId = (call.argument<Number>("threadId") ?: -1).toLong()
                        val first = (call.argument<Number>("first") ?: 0).toLong()
                        val last = (call.argument<Number>("last") ?: 0).toLong()
                        offMain(result) { TextBackup.texts(applicationContext, threadId, first, last) }
                    }
                    "restoreTexts" -> {
                        val addresses = call.argument<List<String>>("addresses") ?: emptyList()
                        val texts = call.argument<List<Map<*, *>>>("texts") ?: emptyList()
                        offMain(result) { TextBackup.restore(applicationContext, addresses, texts) }
                    }
                    "phoneName" -> result.success(TextBackup.phoneName())
                    "webLink" -> result.success(LocalSettings.webLink(this))
                    "setWebLink" -> {
                        LocalSettings.setWebLink(this, call.argument<Boolean>("on") == true)
                        result.success(null)
                    }
                    "webLinkBrowsers" -> {
                        WebLinkService.browsers(this, (call.argument<Number>("count") ?: 0).toInt())
                        result.success(null)
                    }
                    "backupSetting" -> result.success(LocalSettings.backup(this))
                    "setBackupSetting" -> {
                        LocalSettings.setBackup(this, call.argument<String>("value") ?: "")
                        result.success(null)
                    }
                    "privateNumbers" -> {
                        val owner = call.argument<String>("owner") ?: ""
                        offMain(result) { PrivateTexts.numbers(applicationContext, owner) }
                    }
                    "setPrivateNumbers" -> {
                        val owner = call.argument<String>("owner") ?: ""
                        val keys = call.argument<List<String>>("keys") ?: emptyList()
                        offMain(result) {
                            PrivateTexts.setNumbers(applicationContext, owner, keys)
                            // A conversation made private keeps no shortcut with its name.
                            Bubbles.forgetPrivate(applicationContext)
                            true
                        }
                    }
                    "adoptPrivate" -> {
                        val from = call.argument<String>("from") ?: ""
                        val to = call.argument<String>("to") ?: ""
                        offMain(result) {
                            PrivateTexts.adopt(applicationContext, from, to)
                            true
                        }
                    }
                    "privateJournal" -> {
                        val owner = call.argument<String>("owner") ?: ""
                        offMain(result) { PrivateTexts.journal(applicationContext, owner) }
                    }
                    "ackPrivate" -> {
                        val seqs = (call.argument<List<Number>>("seqs") ?: emptyList()).map { it.toLong() }
                        offMain(result) {
                            PrivateTexts.ack(applicationContext, seqs)
                            true
                        }
                    }
                    "privateStray" -> {
                        val owner = call.argument<String>("owner") ?: ""
                        offMain(result) { PrivateTexts.stray(applicationContext, owner) }
                    }
                    "deletePrivateTexts" -> {
                        val ids = (call.argument<List<Number>>("ids") ?: emptyList()).map { it.toLong() }
                        offMain(result) { PrivateTexts.delete(applicationContext, ids) }
                    }
                    "wakeStart" -> {
                        ChatWake.start(
                            applicationContext,
                            call.argument<String>("url") ?: "",
                            call.argument<String>("key") ?: "",
                            call.argument<String>("secret") ?: "",
                        )
                        result.success(null)
                    }
                    "wakeStop" -> {
                        ChatWake.stop(applicationContext, call.argument<Boolean>("userOff") ?: false)
                        result.success(null)
                    }
                    "wakeState" -> result.success(ChatWake.state(applicationContext))
                    "wakeUploaded" -> {
                        ChatWake.uploaded(applicationContext, call.argument<String>("endpoint"))
                        result.success(null)
                    }
                    "wakeSeen" -> {
                        ChatWake.seen(applicationContext)
                        result.success(null)
                    }
                    "pushDistributors" -> result.success(ChatWake.distributors(applicationContext))
                    "pushDistributor" -> result.success(ChatWake.distributor(applicationContext))
                    "pushRegister" -> {
                        ChatWake.register(applicationContext, call.argument<String>("distributor") ?: "")
                        result.success(null)
                    }
                    "pushUnregister" -> {
                        ChatWake.unregister(applicationContext)
                        result.success(null)
                    }
                    "notifyChat" -> {
                        MessageNotifications.showChat(this)
                        result.success(null)
                    }
                    "cancelChatNotification" -> {
                        MessageNotifications.cancelChat(this)
                        result.success(null)
                    }
                    "setPrivateVisible" -> {
                        val on = call.argument<Boolean>("on") ?: false
                        MessageNotifications.privateVisible = on
                        if (on) MessageNotifications.cancelPrivate(this)
                        result.success(null)
                    }
                    "openAttachment" -> {
                        val part = (call.argument<Number>("part") ?: 0).toLong()
                        val name = call.argument<String>("name") ?: ""
                        val type = call.argument<String>("type") ?: ""
                        offMain(result) { openAttachment(part, name, type) }
                    }
                    "systemNames" -> {
                        val numbers = call.argument<List<String>>("numbers") ?: emptyList()
                        offMain(result) {
                            val out = HashMap<String, String>()
                            for (n in numbers) {
                                SystemContacts.lookupName(this, n)?.let { out[n] = it }
                            }
                            out
                        }
                    }
                    "setVisibleThread" -> {
                        MessageNotifications.visibleThread =
                            call.argument<Number>("threadId")?.toLong()
                        result.success(null)
                    }
                    "setNames" -> {
                        val names = call.argument<Map<String, String>>("names") ?: emptyMap()
                        val keep = call.argument<Boolean>("keep") ?: false
                        offMain(result) {
                            Names.set(applicationContext, names, keep)
                            null
                        }
                    }
                    "sims" -> offMain(result) { Sims.list(this) }
                    "deliveryReports" -> result.success(LocalSettings.deliveryReports(this))
                    "setDeliveryReports" -> {
                        LocalSettings.setDeliveryReports(this, call.argument<Boolean>("on") ?: false)
                        result.success(null)
                    }
                    "lockNames" -> {
                        Names.lock()
                        result.success(null)
                    }
                    "clearNames" -> {
                        Names.clear(applicationContext)
                        result.success(null)
                    }
                    "setNativeStrings" -> {
                        NativeStrings.set(this, call.argument<Map<String, String>>("strings") ?: emptyMap())
                        // Channel names follow the app's language too.
                        MessageNotifications.createChannels(this)
                        result.success(null)
                    }
                    "consumeCompose" -> {
                        result.success(pendingCompose)
                        pendingCompose = null
                    }
                    "consumeThread" -> {
                        result.success(pendingThread)
                        pendingThread = null
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("error", e.message, null)
            }
        }
    }

    private fun has(permission: String): Boolean =
        checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun requestDefaultSmsApp(result: MethodChannel.Result) {
        val roles = getSystemService(RoleManager::class.java)
        if (!roles.isRoleAvailable(RoleManager.ROLE_SMS)) {
            result.success(false)
            return
        }
        if (roles.isRoleHeld(RoleManager.ROLE_SMS)) {
            result.success(true)
            return
        }
        pendingRole?.success(false)
        pendingRole = result
        @Suppress("DEPRECATION")
        startActivityForResult(roles.createRequestRoleIntent(RoleManager.ROLE_SMS), REQUEST_ROLE)
    }

    /**
     * Opens Android's own picture picker. It hands over the one picture
     * the user picks and nothing else, so no storage permission is
     * needed. The answer (see [onActivityResult]) is the picture made
     * ready to send, null when nothing was picked, or `failed` when the
     * picked file can't be read as a picture.
     */
    private fun pickPicture(result: MethodChannel.Result, sim: Int) {
        pendingPicture?.success(null)
        pendingPicture = result
        pendingPictureSim = sim
        val files = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("image/*")
        val picker =
            if (Build.VERSION.SDK_INT >= 33) Intent(MediaStore.ACTION_PICK_IMAGES).setType("image/*")
            else files
        @Suppress("DEPRECATION")
        try {
            startActivityForResult(picker, REQUEST_PICTURE)
        } catch (_: Exception) {
            // A phone without the picture picker: the file picker instead.
            try {
                startActivityForResult(files, REQUEST_PICTURE)
            } catch (_: Exception) {
                pendingPicture = null
                result.success(null)
            }
        }
    }

    /**
     * Android's picker for a video ([video]) or any file, to send as a
     * picture message from the SIM [sim]. Answers like [pickPicture],
     * with the file's `name` and `type` too; or `tooBig` with the most
     * that fits (`limit`, bytes) and, for a video too long to be made
     * small enough, how many `seconds` fit. With [forChat], the file is
     * for private chat instead: the answer carries its `bytes`, and it
     * may weigh up to [CHAT_FILE_BYTES].
     */
    private fun pickFile(result: MethodChannel.Result, sim: Int, video: Boolean, forChat: Boolean) {
        pendingFile?.success(null)
        pendingFile = result
        pendingFileSim = sim
        pendingFileForChat = forChat
        val files = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(if (video) "video/*" else "*/*")
        val picker =
            if (video && Build.VERSION.SDK_INT >= 33) {
                Intent(MediaStore.ACTION_PICK_IMAGES).setType("video/*")
            } else {
                files
            }
        @Suppress("DEPRECATION")
        try {
            startActivityForResult(picker, REQUEST_FILE)
        } catch (_: Exception) {
            try {
                startActivityForResult(files, REQUEST_FILE)
            } catch (_: Exception) {
                pendingFile = null
                result.success(null)
            }
        }
    }

    /** Makes the picked file ready to send; a video too big as it is gets made smaller first. */
    private fun prepareFile(waiting: MethodChannel.Result, picked: Uri, sim: Int, forChat: Boolean) {
        val app = applicationContext
        val failed = mapOf<String, Any?>("failed" to true)
        Thread {
            val ready = try {
                (
                    if (forChat) MmsOutgoing.prepareChatFile(app, picked, CHAT_FILE_BYTES)
                    else MmsOutgoing.prepareFile(app, picked, sim)
                    ) ?: failed
            } catch (_: Exception) {
                failed
            }
            if (ready["tooBig"] != true || ready["video"] != true) {
                runOnUiThread { waiting.success(ready) }
                return@Thread
            }
            val limit = (ready["limit"] as? Int) ?: 0
            runOnUiThread {
                VideoShrink.shrink(app, picked, limit) { outcome ->
                    val file = outcome.file
                    if (file == null) {
                        waiting.success(
                            if (outcome.tooLong) {
                                mapOf(
                                    "tooBig" to true, "limit" to limit,
                                    "seconds" to VideoShrink.longest(limit),
                                )
                            } else {
                                failed
                            }
                        )
                    } else {
                        offMain(waiting) {
                            (
                                if (forChat) MmsOutgoing.prepareChatShrunk(app, picked, file, limit)
                                else MmsOutgoing.prepareShrunk(app, picked, file, sim)
                                ) ?: failed
                        }
                    }
                }
            }
        }.start()
    }

    /** Android's picture picker, for a picture to send in private chat. */
    private fun pickChatPicture(result: MethodChannel.Result) {
        pendingChatPicture?.success(null)
        pendingChatPicture = result
        val files = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("image/*")
        val picker =
            if (Build.VERSION.SDK_INT >= 33) Intent(MediaStore.ACTION_PICK_IMAGES).setType("image/*")
            else files
        @Suppress("DEPRECATION")
        try {
            startActivityForResult(picker, REQUEST_CHAT_PICTURE)
        } catch (_: Exception) {
            try {
                startActivityForResult(files, REQUEST_CHAT_PICTURE)
            } catch (_: Exception) {
                pendingChatPicture = null
                result.success(null)
            }
        }
    }

    private val smsPermissions = arrayOf(
        Manifest.permission.READ_SMS,
        Manifest.permission.SEND_SMS,
        Manifest.permission.RECEIVE_SMS,
        Manifest.permission.READ_CONTACTS,
        // Which SIMs are in the phone, to choose the one a text goes out from.
        Manifest.permission.READ_PHONE_STATE,
        // The phone's own number, to tell it from the others in a group message.
        Manifest.permission.READ_PHONE_NUMBERS,
    ) + if (Build.VERSION.SDK_INT >= 33) {
        arrayOf(Manifest.permission.POST_NOTIFICATIONS)
    } else {
        emptyArray<String>()
    }

    /** Asks for what is still missing. True when messages can be read afterwards. */
    private fun requestSmsPermissions(result: MethodChannel.Result) {
        val missing = smsPermissions.filterNot { has(it) }
        if (missing.isEmpty()) {
            result.success(true)
            return
        }
        pendingPermissions?.success(false)
        pendingPermissions = result
        requestPermissions(missing.toTypedArray(), REQUEST_PERMISSIONS)
    }

    /**
     * Hands a file of a picture message (a video, a sound, a contact
     * card) to an app that can open it. False when no app can, or the
     * file can't be read.
     */
    private fun openAttachment(part: Long, name: String, type: String): Boolean {
        val file = MmsStore.copyForOpening(this, part, name, type) ?: return false
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, type.ifBlank { "*/*" })
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Hands a video or file of a private chat to another app to open. It
     * is written, opened, into the app's own shared folder for that; the
     * copies made before are removed first, and Android clears the folder
     * with the app's cache.
     */
    private fun openChatFile(bytes: ByteArray, name: String, type: String): Boolean {
        if (bytes.isEmpty()) return false
        return try {
            val folder = File(cacheDir, "shared")
            folder.listFiles()?.forEach { it.delete() }
            folder.mkdirs()
            val file = File(folder, "chat-" + MmsOutgoing.safeName(name, type))
            file.writeBytes(bytes)
            val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, type.ifBlank { "*/*" })
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openNotificationSettings() {
        startActivity(
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        )
    }

    @Deprecated("Deprecated in Java")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_ROLE) {
            pendingRole?.success(Roles.isDefaultSmsApp(this))
            pendingRole = null
            observe()
        }
        if (requestCode == REQUEST_CHAT_PICTURE) {
            val waiting = pendingChatPicture ?: return
            pendingChatPicture = null
            val picked = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (picked == null) {
                waiting.success(null)
            } else {
                offMain(waiting) {
                    MmsOutgoing.prepareForChat(applicationContext, picked)
                        ?: mapOf<String, Any?>("failed" to true)
                }
            }
        }
        if (requestCode == REQUEST_FILE) {
            val waiting = pendingFile ?: return
            pendingFile = null
            val picked = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (picked == null) {
                waiting.success(null)
            } else {
                prepareFile(waiting, picked, pendingFileSim, pendingFileForChat)
            }
        }
        if (requestCode == REQUEST_PICTURE) {
            val waiting = pendingPicture ?: return
            pendingPicture = null
            val picked = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (picked == null) {
                waiting.success(null)
            } else {
                val sim = pendingPictureSim
                offMain(waiting) {
                    MmsOutgoing.prepare(applicationContext, picked, sim)
                        ?: mapOf<String, Any?>("failed" to true)
                }
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_MIC) {
            pendingMic?.success(has(Manifest.permission.RECORD_AUDIO))
            pendingMic = null
        }
        if (requestCode == REQUEST_PERMISSIONS) {
            pendingPermissions?.success(has(Manifest.permission.READ_SMS))
            pendingPermissions = null
            observe()
        }
    }

    companion object {
        const val ACTION_OPEN_THREAD = "dev.sagron.zerotrustmessages.OPEN_THREAD"
        const val ACTION_OPEN_PRIVATE = "dev.sagron.zerotrustmessages.OPEN_PRIVATE"
        const val ACTION_OPEN_CHATS = "dev.sagron.zerotrustmessages.OPEN_CHATS"
        /** From ZT Contacts: private chat with [EXTRA_NUMBER]. */
        const val ACTION_CHAT_NUMBER = "dev.sagron.zerotrustmessages.CHAT_NUMBER"
        const val EXTRA_NUMBER = "number"
        private const val REQUEST_ROLE = 4201
        private const val REQUEST_PERMISSIONS = 4202
        private const val REQUEST_PICTURE = 4203
        private const val REQUEST_CHAT_PICTURE = 4204
        private const val REQUEST_MIC = 4205
        private const val REQUEST_FILE = 4206

        /** The most a video or file in private chat may weigh (ChatMedia.maxBytes). */
        private const val CHAT_FILE_BYTES = 8 * 1024 * 1024
    }
}
