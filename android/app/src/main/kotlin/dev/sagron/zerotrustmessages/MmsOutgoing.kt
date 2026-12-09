package dev.sagron.zerotrustmessages

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Telephony
import android.telephony.SmsManager
import dev.sagron.zerotrustmessages.mms.pdu.CharacterSets
import dev.sagron.zerotrustmessages.mms.pdu.EncodedStringValue
import dev.sagron.zerotrustmessages.mms.pdu.PduBody
import dev.sagron.zerotrustmessages.mms.pdu.PduComposer
import dev.sagron.zerotrustmessages.mms.pdu.PduHeaders
import dev.sagron.zerotrustmessages.mms.pdu.PduParser
import dev.sagron.zerotrustmessages.mms.pdu.PduPart
import dev.sagron.zerotrustmessages.mms.pdu.SendConf
import dev.sagron.zerotrustmessages.mms.pdu.SendReq
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * Sending a picture message (MMS): a picture, a video or another file,
 * with or without words. A picture is first made small enough for the
 * mobile network, then the message is saved in Android's message store as "on
 * its way" and handed to Android's phone service, which sends it over the
 * mobile network. The answer comes to [MmsSentReceiver].
 */
object MmsOutgoing {
    const val ACTION_SENT = "dev.sagron.zerotrustmessages.MMS_SENT"
    const val EXTRA_FILE = "file"
    const val EXTRA_ADDRESS = "address"

    /** What networks take when they don't say: 300 KB. */
    private const val USUAL_MAX_BYTES = 300 * 1024

    /** Room left for the words and the message's own headers. */
    private const val ROOM_FOR_REST = 8 * 1024

    private const val LONGEST_SIDE = 1600
    private const val SMALLEST_SIDE = 320
    private const val PREVIEW_SIDE = 480

    /** A week, the usual time a network keeps trying to deliver. */
    private const val KEEP_TRYING_SECONDS = 7L * 24 * 60 * 60

    /**
     * Copies the picture the user picked, made small enough to send from
     * the SIM [sim]. Gives back the copy's name (to send or discard it
     * by), a small version to show, and its size. Null when it can't be
     * read as a picture.
     */
    fun prepare(context: Context, picked: Uri, sim: Int): Map<String, Any?>? {
        return try {
            val limit = maxBytes(context, sim) - ROOM_FOR_REST
            val whole = MmsStore.bitmap(context, picked, LONGEST_SIDE) ?: return null
            val (bitmap, bytes) = fit(whole, limit) ?: return null
            val preview = ByteArrayOutputStream()
            val longest = maxOf(bitmap.width, bitmap.height)
            if (longest > PREVIEW_SIDE) {
                val small = Bitmap.createScaledBitmap(
                    bitmap,
                    maxOf(1, bitmap.width * PREVIEW_SIDE / longest),
                    maxOf(1, bitmap.height * PREVIEW_SIDE / longest),
                    true
                )
                small.compress(Bitmap.CompressFormat.JPEG, 80, preview)
                if (small != bitmap) small.recycle()
            } else {
                bitmap.compress(Bitmap.CompressFormat.JPEG, 80, preview)
            }
            bitmap.recycle()
            MmsFiles.sweep(context)
            val file = MmsFiles.fresh(context, MmsFiles.PICKED)
            file.writeBytes(bytes)
            mapOf("token" to file.name, "preview" to preview.toByteArray(), "bytes" to bytes.size)
        } catch (_: Exception) {
            null
        } catch (_: OutOfMemoryError) {
            null
        }
    }

    /**
     * The picture made small enough to be a JPEG of at most [limit] bytes:
     * the picture at the size that fits, and the JPEG. Null when it would
     * have to get too small to be worth sending; [whole] is let go of then.
     */
    internal fun fit(whole: Bitmap, limit: Int): Pair<Bitmap, ByteArray>? {
        var bitmap = whole
        var fitted = squeeze(bitmap, limit)
        while (fitted == null) {
            // Still too big: a smaller picture.
            val width = (bitmap.width * 3) / 4
            val height = (bitmap.height * 3) / 4
            if (maxOf(width, height) < SMALLEST_SIDE || width < 1 || height < 1) {
                bitmap.recycle()
                return null
            }
            val smaller = Bitmap.createScaledBitmap(bitmap, width, height, true)
            if (smaller != bitmap) bitmap.recycle()
            bitmap = smaller
            fitted = squeeze(bitmap, limit)
        }
        return Pair(bitmap, fitted)
    }

    /** The picture as JPEG of at most [limit] bytes, or null when it doesn't fit at this size. */
    private fun squeeze(bitmap: Bitmap, limit: Int): ByteArray? {
        for (quality in intArrayOf(85, 72, 60)) {
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)
            if (out.size() <= limit) return out.toByteArray()
        }
        return null
    }

    /**
     * The picture the user picked, for private chat: at most 2048 pixels
     * on its longest side and 2.5 MB, as JPEG bytes with its size. Null
     * when it can't be read as a picture.
     */
    fun prepareForChat(context: Context, picked: Uri): Map<String, Any?>? {
        return try {
            val whole = MmsStore.bitmap(context, picked, 2048) ?: return null
            val (bitmap, bytes) = fit(whole, 2_500_000) ?: return null
            val size = mapOf<String, Any?>(
                "bytes" to bytes, "width" to bitmap.width, "height" to bitmap.height
            )
            bitmap.recycle()
            size
        } catch (_: Exception) {
            null
        } catch (_: OutOfMemoryError) {
            null
        }
    }

    /** How big a voice message for MMS from [sim] may be. */
    fun voiceLimit(context: Context, sim: Int): Int = maxBytes(context, sim) - ROOM_FOR_REST

    /** Removes a picture made ready by [prepare] that won't be sent. */
    fun discard(context: Context, token: String) {
        if (!token.startsWith(MmsFiles.PICKED)) return
        val file = MmsFiles.named(context, token)
        MmsFiles.descriptionOf(context, file).delete()
        file.delete()
    }

    /**
     * Sends a picture message to [addresses]: one person, or a group, who
     * then all see each other and answer to everyone. It carries [body]
     * as its words and the picture [token] names (see [prepare]); a group
     * can be written to without a picture. False when it couldn't be
     * handed to the phone; the picture is kept then, to try again. Only
     * the default Messages app can save the message, so only it sends
     * these.
     */
    fun send(
        context: Context,
        addresses: List<String>,
        body: String,
        token: String?,
        sim: Int,
    ): Boolean {
        if (!Roles.isDefaultSmsApp(context)) return false
        val people = LinkedHashMap<String, String>()
        for (address in addresses) {
            val number = number(address)
            // A sender name ("MyBank") can't be written to.
            if (number.isEmpty()) return false
            people.putIfAbsent(PhoneNumbers.lookupKey(number), address.trim())
        }
        if (people.isEmpty()) return false
        val to = people.values.toList()
        val numbers = to.map { number(it) }
        val picked = if (token.isNullOrEmpty()) {
            null
        } else {
            if (!token.startsWith(MmsFiles.PICKED)) return false
            MmsFiles.named(context, token).takeIf { it.isFile } ?: return false
        }
        // A voice message, a file (a video too), or a picture.
        val voice = picked?.takeIf { it.name.startsWith(MmsFiles.PICKED_VOICE) }
        val other = picked?.takeIf { it.name.startsWith(MmsFiles.PICKED_FILE) }
        val picture = picked?.takeIf { voice == null && other == null }
        if (picked == null && body.isBlank()) return false
        val subscription =
            if (Sims.isActive(context, sim)) sim else SmsManager.getDefaultSmsSubscriptionId()
        return try {
            val threadId = SmsStore.threadIdFor(context, to) ?: return false
            val words = body.trim()
            val image = picture?.readBytes()
            val files = ArrayList<Attachment>()
            if (voice != null) files.add(Attachment("audio/amr", "voice.amr", voice.readBytes()))
            if (other != null) {
                val (type, name) = MmsFiles.described(context, other) ?: return false
                files.add(Attachment(type, name, other.readBytes()))
            }
            var request = request(numbers, words, files + listOfNotNull(image?.let(::jpeg)))
            var bytes = PduComposer(context, request).make() ?: return false
            // The picture was made to fit the SIM chosen when it was
            // picked. Another SIM since, or a long text with it, and the
            // whole message can be more than this network takes: the
            // picture is fitted again, into the room the rest leaves.
            val limit = maxBytes(context, subscription)
            if (bytes.size > limit) {
                // Words alone, a file or a voice message can't be made smaller.
                if (picture == null || image == null) return false
                val room = limit - (bytes.size - image.size)
                val whole = if (room > 0) {
                    MmsStore.bitmap(context, Uri.fromFile(picture), LONGEST_SIDE)
                } else {
                    null
                }
                val (bitmap, smaller) = whole?.let { fit(it, room) } ?: return false
                bitmap.recycle()
                request = request(numbers, words, files + jpeg(smaller))
                bytes = PduComposer(context, request).make() ?: return false
                if (bytes.size > limit) return false
            }
            if (!hand(context, request, bytes, to, threadId, subscription)) return false
            if (picked != null) {
                MmsFiles.descriptionOf(context, picked).delete()
                picked.delete()
            }
            true
        } catch (_: Exception) {
            false
        } catch (_: OutOfMemoryError) {
            false
        }
    }

    /**
     * Sends again a picture or group message that didn't go out: the same
     * words and files, to the same people, from the SIM it was first sent
     * from. The message that failed is removed once the new one is handed
     * to the phone. False when it can't be sent again (it isn't one of
     * the user's own failed messages, or the phone didn't take it); the
     * failed message stays then.
     */
    fun resend(context: Context, rowId: Long): Boolean {
        if (!Roles.isDefaultSmsApp(context)) return false
        return try {
            val failed = MmsStore.failed(context, rowId) ?: return false
            val to = failed.to.filter { number(it).isNotEmpty() }
            if (to.isEmpty() || to.size != failed.to.size) return false
            if (failed.words.isBlank() && failed.files.isEmpty()) return false
            val subscription = if (Sims.isActive(context, failed.subscription)) {
                failed.subscription
            } else {
                SmsManager.getDefaultSmsSubscriptionId()
            }
            val threadId = SmsStore.threadIdFor(context, to) ?: return false
            val files = failed.files.map { Attachment(it.type, safeName(it.name, it.type), it.bytes) }
            val request = request(to.map { number(it) }, failed.words.trim(), files)
            val bytes = PduComposer(context, request).make() ?: return false
            if (bytes.size > maxBytes(context, subscription)) return false
            if (!hand(context, request, bytes, to, threadId, subscription)) return false
            MmsStore.delete(context, rowId)
            true
        } catch (_: Exception) {
            false
        } catch (_: OutOfMemoryError) {
            false
        }
    }

    /**
     * Saves the message as "on its way" and hands it to Android's phone
     * service. False, with nothing left behind, when that didn't work.
     */
    private fun hand(
        context: Context,
        request: SendReq,
        bytes: ByteArray,
        to: List<String>,
        threadId: Long,
        subscription: Int,
    ): Boolean {
        var rowId: Long? = null
        var file: File? = null
        return try {
            val saved = MmsSaver.saveSending(
                context, request, to, threadId, subscription, bytes.size.toLong()
            ) ?: return false
            rowId = saved
            val pdu = MmsFiles.fresh(context, "out")
            file = pdu
            pdu.writeBytes(bytes)
            // Android adds the network's answer to the intent, which needs
            // a changeable one. It names this app's own receiver, so no
            // other app can redirect it.
            val mutable = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            val answer = PendingIntent.getBroadcast(
                context, (saved % Int.MAX_VALUE).toInt(),
                Intent(context, MmsSentReceiver::class.java)
                    .setAction(ACTION_SENT)
                    .setData(ContentUris.withAppendedId(Telephony.Mms.CONTENT_URI, saved))
                    .putExtra(EXTRA_FILE, pdu.name)
                    .putExtra(EXTRA_ADDRESS, to.first()),
                PendingIntent.FLAG_UPDATE_CURRENT or mutable
            )
            SmsSender.manager(context, subscription).sendMultimediaMessage(
                context, MmsFiles.link(context, pdu), null, null, answer
            )
            true
        } catch (_: Exception) {
            rowId?.let { MmsStore.delete(context, it) }
            file?.delete()
            false
        }
    }

    /**
     * Copies the file the user picked, to send from the SIM [sim]. A
     * picture is made small enough like any picked picture. Anything else
     * goes as it is, so it has to fit what the network takes: when it
     * doesn't, the answer says `tooBig` and the most that fits (`limit`),
     * and for a video also `video`, since a video can be made smaller
     * (see [VideoShrink]). Null when the file can't be read.
     */
    fun prepareFile(context: Context, picked: Uri, sim: Int): Map<String, Any?>? {
        return try {
            val type = typeOf(context, picked)
            if (type.startsWith("image/") && type != "image/gif") {
                return prepare(context, picked, sim)
            }
            val limit = maxBytes(context, sim) - ROOM_FOR_REST
            val name = safeName(nameOf(context, picked), type)
            val bytes = readUpTo(context, picked, limit)
                ?: return mapOf(
                    "tooBig" to true, "limit" to limit, "video" to type.startsWith("video/")
                )
            if (bytes.isEmpty()) return null
            keep(context, bytes, type, name, preview = previewOf(context, picked, type))
        } catch (_: Exception) {
            null
        } catch (_: OutOfMemoryError) {
            null
        }
    }

    /** Keeps a video made smaller by [VideoShrink] ready to send, when it fits [sim]'s network. */
    fun prepareShrunk(context: Context, picked: Uri, shrunk: File, sim: Int): Map<String, Any?>? {
        return try {
            val limit = maxBytes(context, sim) - ROOM_FOR_REST
            if (shrunk.length() <= 0L || shrunk.length() > limit) return null
            val name = safeName(nameOf(context, picked).substringBeforeLast('.') + ".mp4", "video/mp4")
            keep(
                context, shrunk.readBytes(), "video/mp4", name,
                preview = previewOf(context, picked, "video/mp4")
            )
        } catch (_: Exception) {
            null
        } catch (_: OutOfMemoryError) {
            null
        } finally {
            shrunk.delete()
        }
    }

    /**
     * The video or file the user picked, for private chat: its bytes,
     * name and kind, when it is at most [limit] bytes. Else `tooBig`
     * with `limit`, and `video` for a video (which can be made smaller,
     * see [VideoShrink]). Null when it can't be read.
     */
    fun prepareChatFile(context: Context, picked: Uri, limit: Int): Map<String, Any?>? {
        return try {
            val type = typeOf(context, picked)
            val bytes = readUpTo(context, picked, limit)
                ?: return mapOf(
                    "tooBig" to true, "limit" to limit, "video" to type.startsWith("video/")
                )
            if (bytes.isEmpty()) return null
            mapOf(
                "bytes" to bytes, "type" to type,
                "name" to chatName(nameOf(context, picked), type),
            )
        } catch (_: Exception) {
            null
        } catch (_: OutOfMemoryError) {
            null
        }
    }

    /** A video made smaller by [VideoShrink], for private chat. */
    fun prepareChatShrunk(context: Context, picked: Uri, shrunk: File, limit: Int): Map<String, Any?>? {
        return try {
            if (shrunk.length() <= 0L || shrunk.length() > limit) return null
            val name = nameOf(context, picked).substringBeforeLast('.') + ".mp4"
            mapOf(
                "bytes" to shrunk.readBytes(), "type" to "video/mp4",
                "name" to chatName(name, "video/mp4"),
            )
        } catch (_: Exception) {
            null
        } catch (_: OutOfMemoryError) {
            null
        } finally {
            shrunk.delete()
        }
    }

    /**
     * A file's name as private chat carries it: any letters, but nothing
     * that could be read as a folder, and not too long.
     */
    internal fun chatName(name: String, type: String): String {
        val clean = name.filter { it != '/' && it != '\\' && it >= ' ' }.trim().trim('.')
        return if (clean.isEmpty()) safeName("", type) else clean.takeLast(100)
    }

    /** The most a file sent from [sim] may weigh. */
    fun fileLimit(context: Context, sim: Int): Int = maxBytes(context, sim) - ROOM_FOR_REST

    private fun keep(
        context: Context,
        bytes: ByteArray,
        type: String,
        name: String,
        preview: ByteArray?,
    ): Map<String, Any?> {
        MmsFiles.sweep(context)
        val file = MmsFiles.fresh(context, MmsFiles.PICKED_FILE)
        file.writeBytes(bytes)
        MmsFiles.describe(context, file, type, name)
        return mapOf(
            "token" to file.name, "preview" to (preview ?: ByteArray(0)),
            "bytes" to bytes.size, "name" to name, "type" to type,
        )
    }

    /** The whole file, or null when it is more than [limit] bytes. */
    private fun readUpTo(context: Context, picked: Uri, limit: Int): ByteArray? {
        val input = context.contentResolver.openInputStream(picked) ?: return ByteArray(0)
        input.use {
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = it.read(buffer)
                if (read < 0) break
                out.write(buffer, 0, read)
                if (out.size() > limit) return null
            }
            return out.toByteArray()
        }
    }

    private fun typeOf(context: Context, picked: Uri): String = try {
        context.contentResolver.getType(picked)?.lowercase()?.substringBefore(';')?.trim()
    } catch (_: Exception) {
        null
    } ?: "application/octet-stream"

    private fun nameOf(context: Context, picked: Uri): String = try {
        context.contentResolver.query(
            picked, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null
        )?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
    } catch (_: Exception) {
        null
    } ?: ""

    /** The first picture of a video, small, as JPEG. Null for anything else. */
    private fun previewOf(context: Context, picked: Uri, type: String): ByteArray? {
        if (!type.startsWith("video/")) return null
        val reader = MediaMetadataRetriever()
        return try {
            reader.setDataSource(context, picked)
            val frame = reader.frameAtTime ?: return null
            val longest = maxOf(frame.width, frame.height)
            val small = if (longest > PREVIEW_SIDE) {
                Bitmap.createScaledBitmap(
                    frame,
                    maxOf(1, frame.width * PREVIEW_SIDE / longest),
                    maxOf(1, frame.height * PREVIEW_SIDE / longest),
                    true
                )
            } else {
                frame
            }
            val out = ByteArrayOutputStream()
            small.compress(Bitmap.CompressFormat.JPEG, 80, out)
            if (small != frame) small.recycle()
            frame.recycle()
            out.toByteArray()
        } catch (_: Exception) {
            null
        } catch (_: OutOfMemoryError) {
            null
        } finally {
            try { reader.release() } catch (_: Exception) {}
        }
    }

    /**
     * A file name every network and phone takes: plain letters, digits,
     * dots, dashes and underscores, at most 40 of them, with an ending
     * that fits [type] when the name has none.
     */
    internal fun safeName(name: String, type: String): String {
        fun plain(text: String): String = text.map { c ->
            if (c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c == '.' || c == '-' || c == '_') c else '_'
        }.joinToString("")
        val trimmed = name.trim()
        val dot = trimmed.lastIndexOf('.')
        var stem = plain(if (dot > 0) trimmed.substring(0, dot) else trimmed).trim('.', '_')
        var ending = plain(if (dot > 0) trimmed.substring(dot + 1) else "").replace("_", "").replace(".", "")
        if (ending.isEmpty() || ending.length > 5) {
            ending = when {
                type == "video/mp4" -> "mp4"
                type == "video/3gpp" -> "3gp"
                type == "image/gif" -> "gif"
                type == "image/jpeg" -> "jpg"
                type == "image/png" -> "png"
                type == "audio/amr" -> "amr"
                type == "application/pdf" -> "pdf"
                type == "text/x-vcard" || type == "text/vcard" -> "vcf"
                type == "text/plain" -> "txt"
                else -> "bin"
            }
        }
        if (stem.replace("_", "").isEmpty()) {
            stem = when {
                type.startsWith("video/") -> "video"
                type.startsWith("image/") -> "image"
                type.startsWith("audio/") -> "sound"
                else -> "file"
            }
        }
        return stem.take(40 - ending.length - 1) + "." + ending
    }

    /** Android's answer to [send]: the message went out, or it didn't. */
    fun sent(context: Context, rowId: Long, fileName: String, address: String, ok: Boolean, answer: ByteArray?) {
        MmsFiles.named(context, fileName).delete()
        // The network can take the message and still refuse it.
        val conf = try {
            if (answer == null) null else PduParser(answer, true).parse() as? SendConf
        } catch (_: Throwable) {
            null
        }
        val refused = conf != null && conf.responseStatus != PduHeaders.RESPONSE_STATUS_OK
        if (ok && !refused) {
            MmsSaver.setBox(context, rowId, Telephony.Mms.MESSAGE_BOX_SENT, conf?.messageId)
        } else {
            MmsSaver.setBox(context, rowId, Telephony.Mms.MESSAGE_BOX_FAILED)
            MessageNotifications.showNotSent(context, MmsSaver.threadOf(context, rowId), address)
        }
    }

    /** A phone number the way the mobile network takes it: digits, with a leading + kept. */
    fun number(address: String): String {
        val trimmed = address.trim()
        val digits = trimmed.filter { it in '0'..'9' }
        if (digits.isEmpty() || trimmed.any { it.isLetter() }) return ""
        return if (trimmed.startsWith("+")) "+$digits" else digits
    }

    /** The biggest message the SIM's network takes, in bytes. */
    private fun maxBytes(context: Context, sim: Int): Int {
        val subscription =
            if (Sims.isActive(context, sim)) sim else SmsManager.getDefaultSmsSubscriptionId()
        val told = try {
            SmsSender.manager(context, subscription).carrierConfigValues
                ?.getInt("maxMessageSize", USUAL_MAX_BYTES) ?: USUAL_MAX_BYTES
        } catch (_: Exception) {
            USUAL_MAX_BYTES
        }
        // Between 100 KB and 2 MB, whatever a network claims.
        return told.coerceIn(100 * 1024, 2 * 1024 * 1024)
    }

    /** A file that goes with a message. */
    class Attachment(val type: String, val name: String, val bytes: ByteArray)

    private fun jpeg(bytes: ByteArray) = Attachment("image/jpeg", "image.jpg", bytes)

    /**
     * The names the files carry inside one message. No two are the same,
     * and none is a name the message's own parts use: the layout sheet's,
     * or one a Messages app gives the words ("text.txt"), which would
     * make an attached text file read as the words when sent again.
     */
    internal fun partNames(files: List<String>): List<String> {
        val names = ArrayList<String>()
        for ((index, given) in files.withIndex()) {
            var name = given
            if (name.equals("smil.xml", ignoreCase = true) || MmsStore.isWords(name, null, null)) {
                name = "file-$name"
            }
            if (names.any { it.equals(name, ignoreCase = true) }) name = "$index-$name"
            names.add(name)
        }
        return names
    }

    /**
     * The message in the form the mobile network takes: a layout sheet,
     * the files when there are any, the words. Everyone in [numbers] is
     * named in it, which is what makes it a group message.
     */
    private fun request(
        numbers: List<String>,
        words: String,
        files: List<Attachment>,
    ): SendReq {
        val body = PduBody()
        val names = partNames(files.map { it.name })
        val layout = PduPart()
        layout.setContentType("application/smil".toByteArray())
        layout.setContentId("<smil>".toByteArray())
        layout.setContentLocation("smil.xml".toByteArray())
        layout.setData(
            smil(files.mapIndexed { i, f -> Pair(f.type, names[i]) }, words.isNotEmpty()).toByteArray()
        )
        body.addPart(layout)
        for ((index, file) in files.withIndex()) {
            val part = PduPart()
            part.setContentType(file.type.toByteArray())
            part.setContentId("<${names[index].substringBeforeLast('.')}>".toByteArray())
            part.setContentLocation(names[index].toByteArray())
            part.setName(names[index].toByteArray())
            part.setData(file.bytes)
            body.addPart(part)
        }
        if (words.isNotEmpty()) {
            val text = PduPart()
            text.setContentType("text/plain".toByteArray())
            text.setCharset(CharacterSets.UTF_8)
            text.setContentId("<text>".toByteArray())
            text.setContentLocation("text.txt".toByteArray())
            text.setData(words.toByteArray(Charsets.UTF_8))
            body.addPart(text)
        }
        val request = SendReq()
        request.setTo(numbers.map { EncodedStringValue(it) }.toTypedArray())
        request.setDate(System.currentTimeMillis() / 1000)
        request.setMessageClass(PduHeaders.MESSAGE_CLASS_PERSONAL_STR.toByteArray())
        request.setExpiry(KEEP_TRYING_SECONDS)
        request.setPriority(PduHeaders.PRIORITY_NORMAL)
        request.setDeliveryReport(PduHeaders.VALUE_NO)
        request.setReadReport(PduHeaders.VALUE_NO)
        request.setBody(body)
        return request
    }

    /** The layout sheet: each file ([files]: its kind and name) and the words. */
    internal fun smil(files: List<Pair<String, String>>, withWords: Boolean): String =
        "<smil><head><layout><root-layout/>" +
            "<region id=\"Image\" fit=\"meet\" top=\"0\" left=\"0\" height=\"80%\" width=\"100%\"/>" +
            "<region id=\"Text\" top=\"80%\" left=\"0\" height=\"20%\" width=\"100%\"/>" +
            "</layout></head><body><par dur=\"5000ms\">" +
            files.joinToString("") { (type, name) ->
                when {
                    type.startsWith("image/") -> "<img src=\"$name\" region=\"Image\"/>"
                    type.startsWith("video/") -> "<video src=\"$name\" region=\"Image\"/>"
                    type.startsWith("audio/") -> "<audio src=\"$name\"/>"
                    else -> "<ref src=\"$name\"/>"
                }
            } +
            (if (withWords) "<text src=\"text.txt\" region=\"Text\"/>" else "") +
            "</par></body></smil>"
}

/**
 * Android's answer to a picture message ZT Messages sent. Not exported:
 * only the send ZT Messages itself handed to Android reaches it.
 */
class MmsSentReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != MmsOutgoing.ACTION_SENT) return
        val row = intent.data ?: return
        val rowId = try {
            ContentUris.parseId(row)
        } catch (_: Exception) {
            return
        }
        val fileName = intent.getStringExtra(MmsOutgoing.EXTRA_FILE) ?: ""
        val address = intent.getStringExtra(MmsOutgoing.EXTRA_ADDRESS) ?: ""
        val answer = intent.getByteArrayExtra(SmsManager.EXTRA_MMS_DATA)
        val ok = resultCode == Activity.RESULT_OK
        val pending = goAsync()
        val app = context.applicationContext
        Thread {
            try {
                MmsOutgoing.sent(app, rowId, fileName, address, ok, answer)
            } finally {
                pending.finish()
            }
        }.start()
    }
}
