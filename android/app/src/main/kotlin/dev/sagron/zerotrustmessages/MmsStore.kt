package dev.sagron.zerotrustmessages

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.provider.Telephony
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/**
 * Reads picture and group messages (MMS) from Android's message store.
 * A message there is a row with its time and box, a list of parts (text,
 * pictures, other files) and a list of who it is from and to.
 *
 * To the app, a picture message is one more message of the conversation.
 * Android numbers texts and picture messages separately, so a picture
 * message's id is handed over as a negative number: no text can have the
 * same id, and [isMms] tells the two apart again.
 */
object MmsStore {
    // Made on first use, so the parts of this file that need no Android
    // (isWords) run in plain JVM tests.
    private val PARTS: Uri by lazy { Uri.parse("content://mms/part") }

    // What kind of message a row is (the `m_type` column).
    private const val TYPE_SENT_BY_ME = 128
    private const val TYPE_NOT_DOWNLOADED = 130
    private const val TYPE_RECEIVED = 132
    private const val SHOWN_TYPES = "$TYPE_SENT_BY_ME, $TYPE_NOT_DOWNLOADED, $TYPE_RECEIVED"

    // Whose address a row of the address list is.
    private const val ADDRESS_FROM = 137
    private const val ADDRESS_TO = 151

    /** What Android writes instead of the phone's own number. */
    private const val OWN_NUMBER = "insert-address-token"

    private val HEAD_COLUMNS = arrayOf(
        Telephony.Mms._ID, Telephony.Mms.THREAD_ID, Telephony.Mms.DATE,
        Telephony.Mms.MESSAGE_BOX, Telephony.Mms.READ, Telephony.Mms.MESSAGE_TYPE,
        Telephony.Mms.SUBJECT, Telephony.Mms.SUBJECT_CHARSET, Telephony.Mms.SUBSCRIPTION_ID,
        Telephony.Mms.STATUS,
    )

    fun isMms(id: Long): Boolean = id < 0

    /** Android's own id of a picture message, from the id the app uses. */
    fun rowId(id: Long): Long = -id

    /** Whether a conversation has any picture or group message. */
    fun any(context: Context, threadId: Long): Boolean = try {
        context.contentResolver.query(
            Telephony.Mms.CONTENT_URI, arrayOf(Telephony.Mms._ID),
            "${Telephony.Mms.THREAD_ID} = ? AND ${Telephony.Mms.MESSAGE_TYPE} IN ($SHOWN_TYPES)",
            arrayOf(threadId.toString()), "${Telephony.Mms._ID} LIMIT 1"
        )?.use { it.moveToFirst() } ?: false
    } catch (_: Exception) {
        false
    }

    /**
     * The newest [limit] picture messages of a conversation, without
     * their parts yet (see [fill]). With [before], only older ones.
     */
    fun heads(
        context: Context,
        threadId: Long,
        limit: Int,
        before: Long?,
        stars: Map<Long, Long>,
    ): List<HashMap<String, Any?>> {
        val where = StringBuilder(
            "${Telephony.Mms.THREAD_ID} = ? AND ${Telephony.Mms.MESSAGE_TYPE} IN ($SHOWN_TYPES)"
        )
        val args = arrayListOf(threadId.toString())
        if (before != null) {
            // Android keeps a picture message's time in seconds.
            where.append(" AND ${Telephony.Mms.DATE} < ?")
            args.add(((before + 999) / 1000).toString())
        }
        return heads(
            context, where.toString(), args.toTypedArray(),
            "${Telephony.Mms.DATE} DESC, ${Telephony.Mms._ID} DESC LIMIT ${limit.coerceAtLeast(1)}",
            stars,
        )
    }

    /** Picture messages by Android's ids of them. */
    fun headsByRowIds(
        context: Context,
        rowIds: Collection<Long>,
        stars: Map<Long, Long>,
    ): List<HashMap<String, Any?>> {
        val out = ArrayList<HashMap<String, Any?>>()
        // Android limits how many values one question can carry.
        for (part in rowIds.chunked(400)) {
            out.addAll(
                heads(
                    context,
                    "${Telephony.Mms._ID} IN (${part.joinToString(",")})" +
                        " AND ${Telephony.Mms.MESSAGE_TYPE} IN ($SHOWN_TYPES)",
                    null, null, stars,
                )
            )
        }
        return out
    }

    private fun heads(
        context: Context,
        where: String,
        args: Array<String>?,
        order: String?,
        stars: Map<Long, Long>,
    ): List<HashMap<String, Any?>> {
        val out = ArrayList<HashMap<String, Any?>>()
        try {
            context.contentResolver.query(
                Telephony.Mms.CONTENT_URI, HEAD_COLUMNS, where, args, order
            )?.use { c ->
                while (c.moveToNext()) {
                    val id = -c.getLong(0)
                    val date = c.getLong(2) * 1000
                    val waiting = c.getInt(5) == TYPE_NOT_DOWNLOADED
                    // A message still at the network: being fetched right
                    // now, or the last try failed.
                    val fetching = waiting && MmsIncoming.isDownloading(-id)
                    val failed = waiting && !fetching &&
                        !c.isNull(9) && c.getInt(9) == MmsSaver.STATE_FAILED
                    out.add(
                        hashMapOf(
                            "id" to id,
                            "threadId" to c.getLong(1),
                            "address" to "",
                            "body" to "",
                            "date" to date,
                            // The boxes have the same numbers as a text's
                            // kinds: 1 received, 2 sent, 4 on its way, 5 failed.
                            "type" to c.getInt(3),
                            "read" to (c.getInt(4) != 0),
                            "sim" to (if (c.isNull(8)) -1 else c.getInt(8)),
                            "status" to -1,
                            "starred" to (stars[id] == date),
                            "mms" to true,
                            "notDownloaded" to waiting,
                            "downloading" to fetching,
                            "downloadFailed" to failed,
                            "subject" to subject(c.getString(6), if (c.isNull(7)) 0 else c.getInt(7)),
                            "attachments" to emptyList<Map<String, Any?>>(),
                        )
                    )
                }
            }
        } catch (_: Exception) {
            // Some phones don't let an app that isn't the default one read these.
        }
        return out
    }

    /**
     * Android keeps a subject as its bytes, one per character, with the
     * number of its character set beside it. Another app may have written
     * real text instead; that is given back as it is.
     */
    private fun subject(raw: String?, charset: Int): String {
        if (raw.isNullOrEmpty()) return ""
        if (raw.any { it.code > 0xFF }) return raw
        val bytes = raw.toByteArray(Charsets.ISO_8859_1)
        val named = charsetOf(charset)
        if (named != null) return String(bytes, named)
        // No character set, or one this phone doesn't know: UTF-8 when the
        // bytes are UTF-8, else as stored.
        return try {
            Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(bytes))
                .toString()
        } catch (_: CharacterCodingException) {
            raw
        }
    }

    /** The character set of an IANA "MIBenum" number, as MMS writes them. */
    private fun charsetOf(mib: Int): Charset? {
        val name = when (mib) {
            3 -> "US-ASCII"
            in 4..12 -> "ISO-8859-${mib - 3}"
            17 -> "Shift_JIS"
            18 -> "EUC-JP"
            38 -> "EUC-KR"
            39 -> "ISO-2022-JP"
            106 -> "UTF-8"
            113 -> "GBK"
            1000, 1015 -> "UTF-16"
            1013 -> "UTF-16BE"
            1014 -> "UTF-16LE"
            2025 -> "GB2312"
            2026 -> "Big5"
            2084 -> "KOI8-R"
            in 2250..2258 -> "windows-${mib - 1000}"
            else -> return null
        }
        return try {
            Charset.forName(name)
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Adds to [rows] what their parts hold: the words, and the list of
     * pictures and other files. With [withSender], also who each received
     * message is from (needed in a group).
     */
    fun fill(context: Context, rows: List<HashMap<String, Any?>>, withSender: Boolean) {
        if (rows.isEmpty()) return
        val byRowId = HashMap<Long, HashMap<String, Any?>>()
        for (row in rows) byRowId[-(row["id"] as Long)] = row
        val words = HashMap<Long, StringBuilder>()
        val files = HashMap<Long, ArrayList<Map<String, Any?>>>()
        for (part in byRowId.keys.chunked(400)) {
            try {
                context.contentResolver.query(
                    PARTS,
                    arrayOf(
                        Telephony.Mms.Part._ID, Telephony.Mms.Part.MSG_ID,
                        Telephony.Mms.Part.CONTENT_TYPE, Telephony.Mms.Part.TEXT,
                        Telephony.Mms.Part._DATA, Telephony.Mms.Part.NAME,
                        Telephony.Mms.Part.CONTENT_LOCATION, Telephony.Mms.Part.FILENAME,
                    ),
                    "${Telephony.Mms.Part.MSG_ID} IN (${part.joinToString(",")})", null,
                    "${Telephony.Mms.Part.SEQ}, ${Telephony.Mms.Part._ID}"
                )?.use { c ->
                    while (c.moveToNext()) {
                        val partId = c.getLong(0)
                        val owner = c.getLong(1)
                        val type = (c.getString(2) ?: "").lowercase()
                        when {
                            // The layout sheet of a slide show: not for showing.
                            type == "application/smil" -> {}
                            type == "text/plain" -> {
                                val text = if (c.isNull(4)) c.getString(3) else readText(context, partId)
                                if (!text.isNullOrBlank()) {
                                    val all = words.getOrPut(owner) { StringBuilder() }
                                    if (all.isNotEmpty()) all.append('\n')
                                    all.append(text.trim())
                                }
                            }
                            else -> files.getOrPut(owner) { ArrayList() }.add(
                                mapOf(
                                    "id" to partId,
                                    "type" to type,
                                    "name" to (
                                        c.getString(5)?.takeIf { it.isNotBlank() }
                                            ?: c.getString(7)?.takeIf { it.isNotBlank() }
                                            ?: c.getString(6)?.takeIf { it.isNotBlank() }
                                            ?: ""
                                        ),
                                )
                            )
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }
        for ((rowId, row) in byRowId) {
            row["body"] = words[rowId]?.toString() ?: ""
            row["attachments"] = files[rowId] ?: emptyList<Map<String, Any?>>()
            if (withSender && row["type"] == Telephony.Mms.MESSAGE_BOX_INBOX) {
                row["address"] = sender(context, rowId)
            }
        }
    }

    private fun readText(context: Context, partId: Long): String? = try {
        context.contentResolver.openInputStream(ContentUris.withAppendedId(PARTS, partId))
            ?.use { String(it.readBytes(), Charsets.UTF_8) }
    } catch (_: Exception) {
        null
    }

    /** Who a received picture message is from, or "". */
    fun sender(context: Context, rowId: Long): String = try {
        context.contentResolver.query(
            Uri.parse("content://mms/$rowId/addr"),
            arrayOf(Telephony.Mms.Addr.ADDRESS),
            "${Telephony.Mms.Addr.TYPE} = $ADDRESS_FROM", null, null
        )?.use { c ->
            if (c.moveToFirst()) c.getString(0)?.takeIf { it != OWN_NUMBER } else null
        } ?: ""
    } catch (_: Exception) {
        ""
    }

    /** Picture messages whose words have [like] in them (a search pattern), newest first. */
    fun search(
        context: Context,
        like: String,
        limit: Int,
        stars: Map<Long, Long>,
    ): List<HashMap<String, Any?>> {
        val rowIds = LinkedHashSet<Long>()
        try {
            context.contentResolver.query(
                PARTS, arrayOf(Telephony.Mms.Part.MSG_ID),
                "${Telephony.Mms.Part.CONTENT_TYPE} = 'text/plain'" +
                    " AND ${Telephony.Mms.Part.TEXT} LIKE ? ESCAPE '\\'",
                arrayOf(like),
                "${Telephony.Mms.Part.MSG_ID} DESC LIMIT ${limit.coerceAtLeast(1)}"
            )?.use { c ->
                while (c.moveToNext()) rowIds.add(c.getLong(0))
            }
        } catch (_: Exception) {
        }
        val rows = headsByRowIds(context, rowIds, stars)
        fill(context, rows, withSender = false)
        return rows
    }

    /** Unread picture messages received, counted by conversation. */
    /**
     * The newest [limit] unread picture messages received in a
     * conversation, each with its words (or [pictureLabel] when it has
     * none) and who wrote it. Messages still waiting at the network
     * aren't among them.
     */
    fun unreadIn(
        context: Context,
        threadId: Long,
        limit: Int,
        pictureLabel: String,
    ): List<SmsStore.Unread> {
        val rows = heads(
            context,
            "${Telephony.Mms.THREAD_ID} = ? AND ${Telephony.Mms.READ} = 0" +
                " AND ${Telephony.Mms.MESSAGE_BOX} = ${Telephony.Mms.MESSAGE_BOX_INBOX}" +
                " AND ${Telephony.Mms.MESSAGE_TYPE} = $TYPE_RECEIVED",
            arrayOf(threadId.toString()),
            "${Telephony.Mms.DATE} DESC, ${Telephony.Mms._ID} DESC LIMIT ${limit.coerceAtLeast(1)}",
            emptyMap(),
        )
        fill(context, rows, withSender = true)
        return rows.map { row ->
            val words = (row["body"] as? String).orEmpty()
                .ifBlank { (row["subject"] as? String).orEmpty() }
                .ifBlank { pictureLabel }
            SmsStore.Unread(
                words, row["date"] as Long, (row["address"] as? String).orEmpty(), true
            )
        }
    }

    fun unreadByThread(context: Context, into: HashMap<Long, Int>) {
        try {
            context.contentResolver.query(
                Telephony.Mms.Inbox.CONTENT_URI, arrayOf(Telephony.Mms.THREAD_ID),
                "${Telephony.Mms.READ} = 0 AND ${Telephony.Mms.MESSAGE_TYPE} IN ($SHOWN_TYPES)",
                null, null
            )?.use { c ->
                while (c.moveToNext()) {
                    val id = c.getLong(0)
                    into[id] = (into[id] ?: 0) + 1
                }
            }
        } catch (_: Exception) {
        }
    }

    fun markThreadRead(context: Context, threadId: Long) {
        try {
            context.contentResolver.update(
                Telephony.Mms.Inbox.CONTENT_URI,
                ContentValues().apply {
                    put(Telephony.Mms.READ, 1)
                    put(Telephony.Mms.SEEN, 1)
                },
                "${Telephony.Mms.THREAD_ID} = ? AND ${Telephony.Mms.READ} = 0",
                arrayOf(threadId.toString())
            )
        } catch (_: Exception) {
        }
    }

    fun delete(context: Context, rowId: Long): Boolean = try {
        context.contentResolver.delete(
            ContentUris.withAppendedId(Telephony.Mms.CONTENT_URI, rowId), null, null
        ) > 0
    } catch (_: Exception) {
        false
    }

    /** A file of a message, with what is in it. */
    class StoredFile(val type: String, val name: String, val bytes: ByteArray)

    /** One of the user's own messages that didn't go out. */
    class Failed(
        val to: List<String>,
        val words: String,
        val files: List<StoredFile>,
        val subscription: Int,
    )

    /**
     * The message with this id, when it is one the user wrote and that
     * didn't go out: who it was for, its words and its files. Null for
     * any other message, or when one of its files can't be read any more.
     */
    fun failed(context: Context, rowId: Long): Failed? {
        val subscription = context.contentResolver.query(
            ContentUris.withAppendedId(Telephony.Mms.CONTENT_URI, rowId),
            arrayOf(
                Telephony.Mms.MESSAGE_BOX, Telephony.Mms.MESSAGE_TYPE,
                Telephony.Mms.SUBSCRIPTION_ID,
            ),
            null, null, null
        )?.use { c ->
            if (!c.moveToFirst()) return null
            if (c.getInt(0) != Telephony.Mms.MESSAGE_BOX_FAILED) return null
            if (c.getInt(1) != TYPE_SENT_BY_ME) return null
            if (c.isNull(2)) -1 else c.getInt(2)
        } ?: return null
        val to = ArrayList<String>()
        context.contentResolver.query(
            Uri.parse("content://mms/$rowId/addr"),
            arrayOf(Telephony.Mms.Addr.ADDRESS),
            "${Telephony.Mms.Addr.TYPE} = $ADDRESS_TO", null, null
        )?.use { c ->
            while (c.moveToNext()) {
                val one = c.getString(0)
                if (!one.isNullOrBlank() && one != OWN_NUMBER) to.add(one)
            }
        }
        if (to.isEmpty()) return null
        val words = StringBuilder()
        val files = ArrayList<StoredFile>()
        var total = 0L
        context.contentResolver.query(
            PARTS,
            arrayOf(
                Telephony.Mms.Part._ID, Telephony.Mms.Part.CONTENT_TYPE,
                Telephony.Mms.Part.TEXT, Telephony.Mms.Part._DATA,
                Telephony.Mms.Part.NAME, Telephony.Mms.Part.FILENAME,
                Telephony.Mms.Part.CONTENT_LOCATION,
            ),
            "${Telephony.Mms.Part.MSG_ID} = $rowId", null,
            "${Telephony.Mms.Part.SEQ}, ${Telephony.Mms.Part._ID}"
        )?.use { c ->
            while (c.moveToNext()) {
                val partId = c.getLong(0)
                val type = (c.getString(1) ?: "").lowercase()
                when {
                    type == "application/smil" -> {}
                    // The message's own words: ZT Messages names them
                    // text.txt (see MmsOutgoing); a text file the user
                    // attached keeps its own name and stays a file.
                    type == "text/plain" && isWords(c.getString(4), c.getString(5), c.getString(6)) -> {
                        val text = if (c.isNull(3)) c.getString(2) else readText(context, partId)
                        if (!text.isNullOrBlank()) {
                            if (words.isNotEmpty()) words.append('\n')
                            words.append(text.trim())
                        }
                    }
                    else -> {
                        // Text (a web page, a text file) is kept as words
                        // in the store, not as a file of its own.
                        val bytes = if (c.isNull(3)) {
                            (c.getString(2) ?: "").toByteArray(Charsets.UTF_8)
                        } else {
                            context.contentResolver
                                .openInputStream(ContentUris.withAppendedId(PARTS, partId))
                                ?.use { it.readBytes() } ?: return null
                        }
                        total += bytes.size
                        // No network takes this much: not a message to send again.
                        if (total > 4L * 1024 * 1024) return null
                        val name = c.getString(4)?.takeIf { it.isNotBlank() }
                            ?: c.getString(5)?.takeIf { it.isNotBlank() }
                            ?: c.getString(6)?.takeIf { it.isNotBlank() }
                            ?: ""
                        files.add(StoredFile(type, name, bytes))
                    }
                }
            }
        }
        return Failed(to, words.toString(), files, subscription)
    }

    /**
     * Whether a text part is the message's own words, not an attached
     * text file: it has no name, or the one every Messages app gives the
     * words ("text.txt", "text_0.txt", "text000001.txt").
     */
    internal fun isWords(name: String?, fileName: String?, location: String?): Boolean {
        val named = (name?.takeIf { it.isNotBlank() }
            ?: fileName?.takeIf { it.isNotBlank() }
            ?: location?.takeIf { it.isNotBlank() }
            ?: return true).lowercase()
        return Regex("^text[_0-9]*(\\.txt)?$").matches(named)
    }

    /** The bytes of a sound in a message, when not too big to play from memory. */
    fun sound(context: Context, partId: Long): ByteArray? = try {
        context.contentResolver.openInputStream(ContentUris.withAppendedId(PARTS, partId))?.use {
            val bytes = it.readBytes()
            if (bytes.size > 20 * 1024 * 1024) null else bytes
        }
    } catch (_: Exception) {
        null
    } catch (_: OutOfMemoryError) {
        null
    }

    /**
     * A picture of a message, made small enough to show: no side longer
     * than [maxSide], turned the way it was taken, as JPEG (PNG when it
     * has see-through parts). Null when it can't be read as a picture.
     */
    fun picture(context: Context, partId: Long, maxSide: Int): ByteArray? {
        return try {
            val bitmap = bitmap(context, ContentUris.withAppendedId(PARTS, partId), maxSide)
                ?: return null
            val out = ByteArrayOutputStream()
            if (bitmap.hasAlpha()) {
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            } else {
                bitmap.compress(Bitmap.CompressFormat.JPEG, 88, out)
            }
            bitmap.recycle()
            out.toByteArray()
        } catch (_: Exception) {
            null
        } catch (_: OutOfMemoryError) {
            null
        }
    }

    /**
     * The picture at [uri], with no side longer than [maxSide] and turned
     * the way it was taken. Null when it isn't a picture. Throws when it
     * can't be read or is too big for the phone's memory.
     */
    fun bitmap(context: Context, uri: Uri, maxSide: Int): Bitmap? {
        val side = maxSide.coerceIn(64, 4096)
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, bounds)
        }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= side || bounds.outHeight / (sample * 2) >= side) {
            sample *= 2
        }
        var bitmap = context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: return null
        val longest = maxOf(bitmap.width, bitmap.height)
        val matrix = Matrix()
        if (longest > side) {
            val scale = side.toFloat() / longest
            matrix.postScale(scale, scale)
        }
        val turn = turnOf(context, uri)
        if (turn != 0) matrix.postRotate(turn.toFloat())
        if (!matrix.isIdentity) {
            val changed = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
            if (changed != bitmap) bitmap.recycle()
            bitmap = changed
        }
        return bitmap
    }

    /** How far a photo must be turned to stand upright, in degrees. */
    private fun turnOf(context: Context, uri: Uri): Int = try {
        context.contentResolver.openInputStream(uri)?.use {
            when (ExifInterface(it).getAttributeInt(
                ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL
            )) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90
                ExifInterface.ORIENTATION_ROTATE_180 -> 180
                ExifInterface.ORIENTATION_ROTATE_270 -> 270
                else -> 0
            }
        } ?: 0
    } catch (_: Exception) {
        0
    }

    /**
     * Copies a file of a message (a video, a sound, a contact card) into
     * the app's own shared folder, so another app can be asked to open
     * it. The copies made before are removed first. Null when it can't
     * be read.
     */
    fun copyForOpening(context: Context, partId: Long, name: String, type: String): File? = try {
        val folder = File(context.cacheDir, "shared")
        folder.listFiles()?.forEach { it.delete() }
        folder.mkdirs()
        val safe = name.replace(Regex("[^A-Za-z0-9._-]"), "_").takeLast(60).trim('.', '_')
        val ending = when {
            safe.contains('.') -> ""
            type == "text/x-vcard" || type == "text/vcard" -> ".vcf"
            type.startsWith("video/") -> ".mp4"
            type.startsWith("audio/") -> ".m4a"
            type == "image/png" -> ".png"
            type.startsWith("image/") -> ".jpg"
            type == "text/html" -> ".html"
            else -> ""
        }
        val file = File(folder, "$partId-${safe.ifEmpty { "file" }}$ending")
        val part = ContentUris.withAppendedId(PARTS, partId)
        val copied = try {
            context.contentResolver.openInputStream(part)
                ?.use { input -> file.outputStream().use { input.copyTo(it) } }
        } catch (_: Exception) {
            null
        }
        when {
            copied != null -> file
            // A web page or other text is kept as words in the store, not
            // as a file of its own (ZT Messages and Android's own Messages
            // app both save it so).
            else -> wordsOf(context, part)?.let {
                file.writeText(it, Charsets.UTF_8)
                file
            }
        }
    } catch (_: Exception) {
        null
    }

    private fun wordsOf(context: Context, part: Uri): String? = try {
        context.contentResolver.query(
            part, arrayOf(Telephony.Mms.Part.TEXT), null, null, null
        )?.use { if (it.moveToFirst()) it.getString(0) else null }
    } catch (_: Exception) {
        null
    }
}
