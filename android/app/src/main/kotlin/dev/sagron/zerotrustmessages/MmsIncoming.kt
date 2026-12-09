package dev.sagron.zerotrustmessages

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import androidx.core.content.FileProvider
import dev.sagron.zerotrustmessages.mms.pdu.AcknowledgeInd
import dev.sagron.zerotrustmessages.mms.pdu.EncodedStringValue
import dev.sagron.zerotrustmessages.mms.pdu.GenericPdu
import dev.sagron.zerotrustmessages.mms.pdu.NotificationInd
import dev.sagron.zerotrustmessages.mms.pdu.NotifyRespInd
import dev.sagron.zerotrustmessages.mms.pdu.PduComposer
import dev.sagron.zerotrustmessages.mms.pdu.PduHeaders
import dev.sagron.zerotrustmessages.mms.pdu.PduParser
import dev.sagron.zerotrustmessages.mms.pdu.PduPart
import dev.sagron.zerotrustmessages.mms.pdu.RetrieveConf
import dev.sagron.zerotrustmessages.mms.pdu.SendReq
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction

/**
 * The folder a picture message passes through on its way in or out.
 * Android's phone service writes the message it fetched into one file
 * there, or reads the one to send, through a link that gives it that file
 * only. Nothing stays: a file is removed as soon as it has been used.
 */
object MmsFiles {
    private const val FOLDER = "mms"
    private const val KEEP_MS = 60 * 60 * 1000L

    /** How the file of a picture picked to send starts. */
    const val PICKED = "picked"

    /** How the file of a voice message recorded to send starts (a kind of [PICKED]). */
    const val PICKED_VOICE = "pickedvoice"

    /** How the file of a video or another file picked to send starts (a kind of [PICKED]). */
    const val PICKED_FILE = "pickedfile"

    /** Where a picked file's kind and name are kept, beside it. */
    fun descriptionOf(context: Context, file: File): File = named(context, file.name + ".about")

    fun describe(context: Context, file: File, type: String, name: String) {
        descriptionOf(context, file).writeText(type + "\n" + name)
    }

    /** The kind and name of a picked file, or null when they were lost. */
    fun described(context: Context, file: File): Pair<String, String>? = try {
        val lines = descriptionOf(context, file).readText().split("\n")
        if (lines.size < 2 || lines[0].isBlank() || lines[1].isBlank()) null
        else Pair(lines[0], lines[1])
    } catch (_: Exception) {
        null
    }

    private fun folder(context: Context): File =
        File(context.cacheDir, FOLDER).apply { mkdirs() }

    fun fresh(context: Context, kind: String): File = File(
        folder(context),
        "$kind-${System.currentTimeMillis()}-${System.nanoTime() and 0xFFFF}.pdu"
    )

    /** A file of this folder by its name, and nothing outside it. */
    fun named(context: Context, name: String): File = File(folder(context), File(name).name)

    fun link(context: Context, file: File): Uri =
        FileProvider.getUriForFile(context, "${context.packageName}.files", file)

    /**
     * Removes what was left behind more than an hour ago. A picture picked
     * to send may wait longer for its words: those go after a day.
     */
    fun sweep(context: Context) {
        val now = System.currentTimeMillis()
        folder(context).listFiles()?.forEach {
            val keep = if (it.name.startsWith(PICKED)) 24 * KEEP_MS else KEEP_MS
            if (it.lastModified() < now - keep) it.delete()
        }
    }
}

/**
 * Receiving a picture or group message (MMS). The network first pushes a
 * short notice that a message waits. ZT Messages saves the notice in the
 * conversation, asks Android to fetch the message, saves what came and
 * removes the notice. All of it happens in Android code, so it works while
 * ZT Messages is locked or closed; nothing leaves the phone except the
 * request to the mobile network itself.
 *
 * A message that couldn't be fetched (roaming, no mobile data, a network
 * error) stays in the conversation as "waiting", with a Download button.
 */
object MmsIncoming {
    const val ACTION_DOWNLOADED = "dev.sagron.zerotrustmessages.MMS_DOWNLOADED"
    const val EXTRA_FILE = "file"
    const val EXTRA_AUTO = "auto"

    /** No network sends anything near this size; a bigger file isn't a message. */
    private const val MAX_BYTES = 16L * 1024 * 1024

    /** A fetch Android never answered counts as over after this long. */
    private const val GIVE_UP_MS = 5 * 60 * 1000L

    /** The address of a message that names no sender. */
    private const val NO_SENDER = "Unknown"

    /** Fetches under way: Android's id of the waiting message, and when it began. */
    private val underWay = HashMap<Long, Long>()

    /** Ends a fetch Android never answered, so the Download button comes back. */
    private val clock by lazy { Handler(Looper.getMainLooper()) }

    /** One answer is saved at a time, so a message can't be saved twice. */
    private val saving = Any()

    fun isDownloading(rowId: Long): Boolean {
        val began = synchronized(underWay) { underWay[rowId] }
        return began != null && System.currentTimeMillis() - began < GIVE_UP_MS
    }

    /** What the network pushed to the phone: the notice that a message waits. */
    fun arrived(context: Context, data: ByteArray, subscription: Int) {
        val pdu: GenericPdu? = try {
            PduParser(data, true).parse()
        } catch (_: Throwable) {
            null
        }
        // Delivery and read reports of picture messages aren't recorded.
        if (pdu !is NotificationInd) return
        val location = pdu.contentLocation?.let { String(it, Charsets.ISO_8859_1) }?.trim()
        if (location.isNullOrEmpty()) return
        // The network repeats a notice until it is answered, and the
        // answer can get lost: a message that waits, or one already
        // fetched, isn't taken a second time.
        if (MmsSaver.known(context, location)) return
        val from = pdu.from?.string?.takeIf { it.isNotBlank() } ?: NO_SENDER
        // A blocked number: the notice is kept, marked read, and stays
        // quiet. Nothing is fetched until the user asks.
        val threadId = SmsStore.threadIdFor(context, from)
        // So is one a rule of the user's catches by its sender, or one
        // in a conversation marked as spam. Its words aren't known yet.
        val spam = Spam.unwanted(context, from, "", threadId)
        if (spam && threadId != null) Marks.set(context, Marks.SPAM, threadId, true)
        val blocked = spam || isBlockedNumber(context, from)
        val rowId = if (threadId == null) {
            null
        } else {
            MmsSaver.saveWaiting(context, pdu, location, from, threadId, subscription, blocked)
        }
        if (rowId == null) {
            tellWaiting(context, threadId, from)
            return
        }
        if (blocked) return
        // Abroad, fetching can cost money: the user decides.
        val started = !roaming(context, subscription) && download(context, rowId, auto = true)
        if (!started) tellWaiting(context, threadId, from)
    }

    /**
     * Asks Android to fetch a waiting message. The phone's own service
     * does the fetching, over the mobile network; its answer comes to
     * [MmsDownloadedReceiver]. False when it couldn't be started.
     */
    fun download(context: Context, rowId: Long, auto: Boolean): Boolean {
        val waiting = MmsSaver.waiting(context, rowId) ?: return false
        val now = System.currentTimeMillis()
        val already = synchronized(underWay) {
            val began = underWay[rowId]
            if (began != null && now - began < GIVE_UP_MS) {
                true
            } else {
                underWay[rowId] = now
                false
            }
        }
        if (already) return true
        val app = context.applicationContext
        clock.postDelayed({ gaveUp(app, rowId, now) }, GIVE_UP_MS)
        val file = MmsFiles.fresh(context, "in")
        return try {
            file.createNewFile()
            val answer = PendingIntent.getBroadcast(
                context, (rowId % Int.MAX_VALUE).toInt(),
                Intent(context, MmsDownloadedReceiver::class.java)
                    .setAction(ACTION_DOWNLOADED)
                    .setData(ContentUris.withAppendedId(Telephony.Mms.CONTENT_URI, rowId))
                    .putExtra(EXTRA_FILE, file.name)
                    .putExtra(EXTRA_AUTO, auto),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            SmsSender.manager(context, waiting.subscription).downloadMultimediaMessage(
                context, waiting.location, MmsFiles.link(context, file), null, answer
            )
            MmsSaver.setState(context, rowId, MmsSaver.STATE_DOWNLOADING)
            true
        } catch (_: Exception) {
            synchronized(underWay) { underWay.remove(rowId) }
            file.delete()
            MmsSaver.setState(context, rowId, MmsSaver.STATE_FAILED)
            false
        }
    }

    /**
     * Android never answered the fetch that began at [began]. The message
     * goes back to "couldn't be downloaded", and saving that tells the
     * open conversation to draw itself again, with the Download button.
     */
    private fun gaveUp(context: Context, rowId: Long, began: Long) {
        val stale = synchronized(underWay) {
            if (underWay[rowId] == began) {
                underWay.remove(rowId)
                true
            } else {
                false
            }
        }
        if (!stale) return
        Thread { MmsSaver.setState(context, rowId, MmsSaver.STATE_FAILED) }.start()
    }

    /** Android's answer to [download]: the message is in the file, or it couldn't be fetched. */
    fun downloaded(context: Context, rowId: Long, fileName: String, ok: Boolean, auto: Boolean) {
        synchronized(saving) { save(context, rowId, fileName, ok, auto) }
    }

    private fun save(context: Context, rowId: Long, fileName: String, ok: Boolean, auto: Boolean) {
        val file = MmsFiles.named(context, fileName)
        try {
            synchronized(underWay) { underWay.remove(rowId) }
            // Deleted while it was being fetched.
            val waiting = MmsSaver.waiting(context, rowId) ?: return
            val message = if (ok) read(file) else null
            // Fetched because the user asked, from a blocked number or
            // in a conversation marked as spam: it stays read and quiet
            // like the notice that announced it.
            val quiet = Marks.has(context, Marks.SPAM, waiting.threadId) ||
                isBlockedNumber(context, waiting.from)
            val saved = message?.let {
                MmsSaver.saveReceived(context, it, waiting, file.length(), read = quiet)
            }
            if (message == null || saved == null) {
                MmsSaver.setState(context, rowId, MmsSaver.STATE_FAILED)
                tellWaiting(context, waiting.threadId, waiting.from)
                return
            }
            MmsStore.delete(context, rowId)
            answerNetwork(context, waiting, message, auto)
            if (!quiet && !Marks.has(context, Marks.MUTED, saved.threadId)) {
                MessageNotifications.showReceived(
                    context, saved.threadId, saved.from,
                    saved.words.ifBlank {
                        NativeStrings.get(context, "nativePictureMessage", R.string.picture_message)
                    },
                    extra = true,
                )
            }
        } finally {
            file.delete()
            MmsFiles.sweep(context)
        }
    }

    private fun read(file: File): RetrieveConf? = try {
        if (file.length() in 1..MAX_BYTES) {
            PduParser(file.readBytes(), true).parse() as? RetrieveConf
        } else {
            null
        }
    } catch (_: Throwable) {
        null
    }

    /**
     * Tells the network the message was fetched, so it stops repeating the
     * notice. Nothing here depends on the answer getting through.
     */
    private fun answerNetwork(
        context: Context,
        waiting: MmsSaver.Waiting,
        message: RetrieveConf,
        auto: Boolean,
    ) {
        try {
            val answer: GenericPdu = if (auto) {
                val id = waiting.transactionId ?: return
                NotifyRespInd(PduHeaders.CURRENT_MMS_VERSION, id, PduHeaders.STATUS_RETRIEVED)
            } else {
                val id = message.transactionId ?: return
                AcknowledgeInd(PduHeaders.CURRENT_MMS_VERSION, id)
            }
            val bytes = PduComposer(context, answer).make() ?: return
            val file = MmsFiles.fresh(context, "answer")
            file.writeBytes(bytes)
            val manager = SmsSender.manager(context, waiting.subscription)
            // Some networks want the answer at the message's own address.
            val toMessage = try {
                manager.carrierConfigValues?.getBoolean("enabledNotifyWapMMSC", false) == true
            } catch (_: Exception) {
                false
            }
            manager.sendMultimediaMessage(
                context, MmsFiles.link(context, file),
                if (toMessage) waiting.location else null, null, null
            )
        } catch (_: Exception) {
        }
    }

    private fun tellWaiting(context: Context, threadId: Long?, from: String) {
        if (threadId != null && Marks.has(context, Marks.MUTED, threadId)) return
        MessageNotifications.showMmsWaiting(context, threadId, from)
    }

    private fun roaming(context: Context, subscription: Int): Boolean = try {
        val base = context.getSystemService(TelephonyManager::class.java)
        val phone =
            if (subscription != SubscriptionManager.INVALID_SUBSCRIPTION_ID) {
                base.createForSubscriptionId(subscription)
            } else {
                base
            }
        phone.isNetworkRoaming
    } catch (_: Exception) {
        false
    }
}

/**
 * Writes picture messages into Android's message store, where every
 * Messages app on the phone keeps them, in the form Android's own apps
 * write.
 */
object MmsSaver {
    /** A message the network holds for this phone. */
    class Waiting(
        val threadId: Long,
        /** The address at the network to fetch it from. */
        val location: String,
        val transactionId: ByteArray?,
        val subscription: Int,
        val from: String,
    )

    /** A fetched message as saved: who wrote it, its words, the conversation it went into. */
    class Saved(val from: String, val words: String, val threadId: Long)

    // How the fetch of a waiting message stands (the `st` column), with
    // the numbers Android's own Messages apps use.
    const val STATE_DOWNLOADING = 129
    const val STATE_FAILED = 130

    private const val TYPE_SENT_BY_ME = 128
    private const val TYPE_WAITING = 130
    private const val TYPE_RECEIVED = 132

    // Whose address a row of the address list is.
    private const val FROM = 137
    private const val TO = 151
    private const val CC = 130

    private const val UTF_8 = 106

    /** What Android writes instead of the phone's own number. */
    private const val OWN_NUMBER = "insert-address-token"

    /** Android keeps short codes like ids as their bytes, one per character. */
    private fun raw(bytes: ByteArray?): String? = bytes?.let { String(it, Charsets.ISO_8859_1) }

    /** A name as text: UTF-8 when the bytes are UTF-8, else one character per byte. */
    private fun name(bytes: ByteArray?): String? {
        if (bytes == null) return null
        return try {
            Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(bytes))
                .toString()
        } catch (_: CharacterCodingException) {
            String(bytes, Charsets.ISO_8859_1)
        }
    }

    /**
     * Whether the message at this address of the network is on the phone
     * already: as a notice that it waits, or fetched (a fetched message
     * keeps the address it came from, as Android's own Messages app does).
     */
    fun known(context: Context, location: String): Boolean = try {
        context.contentResolver.query(
            Telephony.Mms.CONTENT_URI, arrayOf(Telephony.Mms._ID),
            "${Telephony.Mms.CONTENT_LOCATION} = ?",
            arrayOf(location), null
        )?.use { it.moveToFirst() } ?: false
    } catch (_: Exception) {
        false
    }

    /** Saves the notice that a message waits. Gives back Android's id of it. */
    fun saveWaiting(
        context: Context,
        notice: NotificationInd,
        location: String,
        from: String,
        threadId: Long,
        subscription: Int,
        read: Boolean,
    ): Long? = try {
        val values = ContentValues()
        values.put(Telephony.Mms.MESSAGE_TYPE, TYPE_WAITING)
        values.put(Telephony.Mms.MESSAGE_BOX, Telephony.Mms.MESSAGE_BOX_INBOX)
        values.put(Telephony.Mms.THREAD_ID, threadId)
        values.put(Telephony.Mms.DATE, System.currentTimeMillis() / 1000)
        values.put(Telephony.Mms.CONTENT_LOCATION, location)
        values.put(Telephony.Mms.MMS_VERSION, notice.mmsVersion)
        raw(notice.transactionId)?.let { values.put(Telephony.Mms.TRANSACTION_ID, it) }
        raw(notice.messageClass)?.let { values.put(Telephony.Mms.MESSAGE_CLASS, it) }
        if (notice.expiry > 0) values.put(Telephony.Mms.EXPIRY, notice.expiry)
        if (notice.messageSize > 0) values.put(Telephony.Mms.MESSAGE_SIZE, notice.messageSize)
        subject(values, notice.subject)
        values.put(Telephony.Mms.READ, if (read) 1 else 0)
        values.put(Telephony.Mms.SEEN, if (read) 1 else 0)
        if (subscription != SubscriptionManager.INVALID_SUBSCRIPTION_ID) {
            values.put(Telephony.Mms.SUBSCRIPTION_ID, subscription)
        }
        val rowId = context.contentResolver.insert(Telephony.Mms.Inbox.CONTENT_URI, values)
            ?.let { ContentUris.parseId(it) }
        if (rowId != null) address(context, rowId, from, FROM)
        rowId
    } catch (_: Exception) {
        null
    }

    /** The waiting message with this id. Null when there is none (fetched or deleted). */
    fun waiting(context: Context, rowId: Long): Waiting? = try {
        context.contentResolver.query(
            ContentUris.withAppendedId(Telephony.Mms.CONTENT_URI, rowId),
            arrayOf(
                Telephony.Mms.THREAD_ID, Telephony.Mms.CONTENT_LOCATION,
                Telephony.Mms.TRANSACTION_ID, Telephony.Mms.SUBSCRIPTION_ID,
                Telephony.Mms.MESSAGE_TYPE,
            ),
            null, null, null
        )?.use { c ->
            val location = if (c.moveToFirst() && c.getInt(4) == TYPE_WAITING) c.getString(1) else null
            if (location.isNullOrBlank()) {
                null
            } else {
                Waiting(
                    threadId = c.getLong(0),
                    location = location,
                    transactionId = c.getString(2)?.toByteArray(Charsets.ISO_8859_1),
                    subscription = if (c.isNull(3)) SubscriptionManager.INVALID_SUBSCRIPTION_ID else c.getInt(3),
                    from = MmsStore.sender(context, rowId),
                )
            }
        }
    } catch (_: Exception) {
        null
    }

    fun setState(context: Context, rowId: Long, state: Int) {
        try {
            context.contentResolver.update(
                ContentUris.withAppendedId(Telephony.Mms.CONTENT_URI, rowId),
                ContentValues().apply { put(Telephony.Mms.STATUS, state) },
                null, null
            )
        } catch (_: Exception) {
        }
    }

    /**
     * Saves a fetched message: its row, who it is from and to, and its
     * parts (the words, the pictures, other files). Null when any of it
     * couldn't be written; nothing is left behind then, and the notice
     * that it waits stays.
     *
     * A message to this phone alone goes into the conversation with its
     * sender. A group message goes into the conversation with all of the
     * group's people, which takes knowing the phone's own number (see
     * [OwnNumbers]): without it the phone can't be told from the others,
     * and the message stays with its sender. Everyone it was sent to is
     * saved with it either way.
     */
    fun saveReceived(
        context: Context,
        message: RetrieveConf,
        waiting: Waiting,
        size: Long,
        read: Boolean = false,
    ): Saved? {
        var rowId: Long? = null
        try {
            val body = message.body
            val parts = ArrayList<PduPart>()
            if (body != null) {
                for (i in 0 until body.partsNum) body.getPart(i)?.let { parts.add(it) }
            }
            val kinds = parts.map { kind(it) }
            val from = message.from?.string?.takeIf { it.isNotBlank() && it != OWN_NUMBER }
                ?: waiting.from
            val to = (message.to ?: emptyArray()).mapNotNull { it?.string }.filter { it.isNotBlank() }
            val cc = (message.cc ?: emptyArray()).mapNotNull { it?.string }.filter { it.isNotBlank() }
            val threadId = groupThread(context, from, to + cc, waiting.subscription)
                ?: waiting.threadId
            val values = ContentValues()
            values.put(Telephony.Mms.MESSAGE_TYPE, TYPE_RECEIVED)
            values.put(Telephony.Mms.MESSAGE_BOX, Telephony.Mms.MESSAGE_BOX_INBOX)
            values.put(Telephony.Mms.THREAD_ID, threadId)
            // When it reached this phone, so it sits in the conversation
            // where it arrived. When it was sent is kept beside it.
            values.put(Telephony.Mms.DATE, System.currentTimeMillis() / 1000)
            if (message.date > 0) values.put(Telephony.Mms.DATE_SENT, message.date)
            values.put(Telephony.Mms.MMS_VERSION, message.mmsVersion)
            raw(message.messageId)?.let { values.put(Telephony.Mms.MESSAGE_ID, it) }
            raw(message.transactionId)?.let { values.put(Telephony.Mms.TRANSACTION_ID, it) }
            raw(message.contentType)?.let { values.put(Telephony.Mms.CONTENT_TYPE, it) }
            raw(message.messageClass)?.let { values.put(Telephony.Mms.MESSAGE_CLASS, it) }
            // Where it was fetched from: how a repeated notice of the
            // same message is told from a new one.
            values.put(Telephony.Mms.CONTENT_LOCATION, waiting.location)
            values.put(Telephony.Mms.MESSAGE_SIZE, size)
            subject(values, message.subject)
            values.put(
                Telephony.Mms.TEXT_ONLY,
                if (kinds.all { it == "text/plain" || it == "application/smil" }) 1 else 0
            )
            values.put(Telephony.Mms.READ, if (read) 1 else 0)
            values.put(Telephony.Mms.SEEN, if (read) 1 else 0)
            if (waiting.subscription != SubscriptionManager.INVALID_SUBSCRIPTION_ID) {
                values.put(Telephony.Mms.SUBSCRIPTION_ID, waiting.subscription)
            }
            val id = context.contentResolver.insert(Telephony.Mms.Inbox.CONTENT_URI, values)
                ?.let { ContentUris.parseId(it) } ?: return null
            rowId = id
            address(context, id, from, FROM)
            // Everyone it was sent to: in a group, the phone itself and the others.
            for (number in to) address(context, id, number, TO)
            for (number in cc) address(context, id, number, CC)
            val words = StringBuilder()
            for (i in parts.indices) {
                val text = savePart(context, id, parts[i], kinds[i])
                if (kinds[i] == "text/plain" && !text.isNullOrBlank()) {
                    if (words.isNotEmpty()) words.append(' ')
                    words.append(text.trim())
                }
            }
            return Saved(from, words.toString(), threadId)
        } catch (_: Exception) {
            // Half a message is worse than the notice that one waits.
            val half = rowId
            if (half != null) MmsStore.delete(context, half)
            return null
        }
    }

    /**
     * Saves a message that is about to go out, as "on its way": its row,
     * who it goes to and its parts. Gives back Android's id of it, or null
     * when it couldn't be written (nothing is left behind then).
     */
    fun saveSending(
        context: Context,
        request: SendReq,
        to: List<String>,
        threadId: Long,
        subscription: Int,
        size: Long,
    ): Long? {
        var rowId: Long? = null
        try {
            val body = request.body
            val parts = ArrayList<PduPart>()
            if (body != null) {
                for (i in 0 until body.partsNum) body.getPart(i)?.let { parts.add(it) }
            }
            val values = ContentValues()
            values.put(Telephony.Mms.MESSAGE_TYPE, TYPE_SENT_BY_ME)
            values.put(Telephony.Mms.MESSAGE_BOX, Telephony.Mms.MESSAGE_BOX_OUTBOX)
            values.put(Telephony.Mms.THREAD_ID, threadId)
            values.put(Telephony.Mms.DATE, System.currentTimeMillis() / 1000)
            values.put(Telephony.Mms.MMS_VERSION, request.mmsVersion)
            raw(request.transactionId)?.let { values.put(Telephony.Mms.TRANSACTION_ID, it) }
            raw(request.contentType)?.let { values.put(Telephony.Mms.CONTENT_TYPE, it) }
            raw(request.messageClass)?.let { values.put(Telephony.Mms.MESSAGE_CLASS, it) }
            if (request.expiry > 0) values.put(Telephony.Mms.EXPIRY, request.expiry)
            values.put(Telephony.Mms.MESSAGE_SIZE, size)
            values.put(
                Telephony.Mms.TEXT_ONLY,
                if (parts.all { kind(it).let { k -> k == "text/plain" || k == "application/smil" } }) 1 else 0
            )
            values.put(Telephony.Mms.READ, 1)
            values.put(Telephony.Mms.SEEN, 1)
            if (subscription != SubscriptionManager.INVALID_SUBSCRIPTION_ID) {
                values.put(Telephony.Mms.SUBSCRIPTION_ID, subscription)
            }
            val id = context.contentResolver.insert(Telephony.Mms.Outbox.CONTENT_URI, values)
                ?.let { ContentUris.parseId(it) } ?: return null
            rowId = id
            address(context, id, OWN_NUMBER, FROM)
            for (one in to) address(context, id, one, TO)
            for (part in parts) savePart(context, id, part, kind(part))
            return id
        } catch (_: Exception) {
            val half = rowId
            if (half != null) MmsStore.delete(context, half)
            return null
        }
    }

    /**
     * Moves a message ZT Messages sent to another box: sent, or not sent.
     * [messageId] is the id the network gave it.
     */
    fun setBox(context: Context, rowId: Long, box: Int, messageId: ByteArray? = null) {
        try {
            val values = ContentValues()
            values.put(Telephony.Mms.MESSAGE_BOX, box)
            raw(messageId)?.let { values.put(Telephony.Mms.MESSAGE_ID, it) }
            context.contentResolver.update(
                ContentUris.withAppendedId(Telephony.Mms.CONTENT_URI, rowId), values, null, null
            )
        } catch (_: Exception) {
        }
    }

    /** The conversation of a message, by Android's id of the message. */
    fun threadOf(context: Context, rowId: Long): Long? = try {
        context.contentResolver.query(
            ContentUris.withAppendedId(Telephony.Mms.CONTENT_URI, rowId),
            arrayOf(Telephony.Mms.THREAD_ID), null, null, null
        )?.use { c -> if (c.moveToFirst()) c.getLong(0) else null }
    } catch (_: Exception) {
        null
    }

    /**
     * The conversation of a group message: the one with its sender and
     * everyone else it went to, the phone itself left out. Null when it
     * isn't a group message, or when the phone's own number isn't among
     * the people it went to (not known, or not as the sender wrote it),
     * so the group can't be told for sure.
     */
    private fun groupThread(
        context: Context,
        from: String,
        sentTo: List<String>,
        subscription: Int,
    ): Long? {
        if (sentTo.size < 2) return null
        val own = OwnNumbers.keys(context, subscription)
        if (own.isEmpty()) return null
        var me = false
        val people = LinkedHashMap<String, String>()
        people[PhoneNumbers.lookupKey(from).ifEmpty { from }] = from
        for (number in sentTo) {
            if (number == OWN_NUMBER) continue
            val key = PhoneNumbers.lookupKey(number).ifEmpty { number }
            if (key in own) {
                me = true
            } else if (key !in people) {
                people[key] = number
            }
        }
        if (!me || people.size < 2) return null
        return SmsStore.threadIdFor(context, people.values.toList())
    }

    private fun kind(part: PduPart): String =
        (raw(part.contentType) ?: "application/octet-stream").trim().lowercase()

    /** Saves one part of a message. Gives back its words when it is text. */
    private fun savePart(context: Context, rowId: Long, part: PduPart, kind: String): String? {
        val isText = kind == "text/plain" || kind == "application/smil" || kind == "text/html"
        val data = part.data ?: ByteArray(0)
        val values = ContentValues()
        // The layout sheet of a slide show goes first.
        values.put(Telephony.Mms.Part.SEQ, if (kind == "application/smil") -1 else 0)
        values.put(Telephony.Mms.Part.CONTENT_TYPE, kind)
        name(part.name)?.let { values.put(Telephony.Mms.Part.NAME, it) }
        name(part.filename)?.let { values.put(Telephony.Mms.Part.FILENAME, it) }
        raw(part.contentDisposition)?.let { values.put(Telephony.Mms.Part.CONTENT_DISPOSITION, it) }
        raw(part.contentId)?.let { values.put(Telephony.Mms.Part.CONTENT_ID, it) }
        name(part.contentLocation)?.let { values.put(Telephony.Mms.Part.CONTENT_LOCATION, it) }
        var text: String? = null
        if (isText) {
            // Words are saved as text, whatever character set they came in.
            text = EncodedStringValue(part.charset, data).string ?: ""
            values.put(Telephony.Mms.Part.CHARSET, UTF_8)
            values.put(Telephony.Mms.Part.TEXT, text)
        } else if (part.charset != 0) {
            values.put(Telephony.Mms.Part.CHARSET, part.charset)
        }
        val saved = context.contentResolver.insert(Uri.parse("content://mms/$rowId/part"), values)
            ?: throw IllegalStateException("part not saved")
        if (!isText) {
            val out = context.contentResolver.openOutputStream(saved)
                ?: throw IllegalStateException("part not writable")
            out.use { it.write(data) }
        }
        return text
    }

    private fun subject(values: ContentValues, subject: EncodedStringValue?) {
        if (subject == null) return
        val bytes = subject.textString ?: return
        values.put(Telephony.Mms.SUBJECT, String(bytes, Charsets.ISO_8859_1))
        values.put(Telephony.Mms.SUBJECT_CHARSET, subject.characterSet)
    }

    private fun address(context: Context, rowId: Long, address: String, type: Int) {
        val values = ContentValues()
        values.put(Telephony.Mms.Addr.ADDRESS, address)
        values.put(Telephony.Mms.Addr.CHARSET, UTF_8)
        values.put(Telephony.Mms.Addr.TYPE, type)
        context.contentResolver.insert(Uri.parse("content://mms/$rowId/addr"), values)
    }
}

/**
 * Android's answer to a fetch ZT Messages asked for. Not exported: only
 * the request ZT Messages itself handed to Android reaches it.
 */
class MmsDownloadedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != MmsIncoming.ACTION_DOWNLOADED) return
        val row = intent.data ?: return
        val fileName = intent.getStringExtra(MmsIncoming.EXTRA_FILE) ?: return
        val auto = intent.getBooleanExtra(MmsIncoming.EXTRA_AUTO, true)
        val ok = resultCode == Activity.RESULT_OK
        val rowId = try {
            ContentUris.parseId(row)
        } catch (_: Exception) {
            return
        }
        val pending = goAsync()
        val app = context.applicationContext
        Thread {
            try {
                MmsIncoming.downloaded(app, rowId, fileName, ok, auto)
            } finally {
                pending.finish()
            }
        }.start()
    }
}
