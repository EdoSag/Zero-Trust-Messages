package dev.sagron.zerotrustmessages

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.provider.Telephony

/**
 * Reads and writes Android's own message store (the Telephony provider).
 * It stays the one place texts live, so other apps, backups and Android
 * Auto keep working, and nothing is lost if the user picks another
 * Messages app later. Writing needs the default Messages app role.
 */
object SmsStore {
    private val THREADS: Uri = Uri.parse("content://mms-sms/conversations?simple=true")
    private val ADDRESSES: Uri = Uri.parse("content://mms-sms/canonical-addresses")

    /** Conversations, newest first. */
    fun conversations(context: Context): List<Map<String, Any?>> {
        val unread = unreadByThread(context)
        val rows = try {
            simpleThreads(context, unread)
        } catch (_: Exception) {
            // Some phones don't answer the thread list: build it from the texts.
            threadsFromMessages(context, unread)
        }
        val pinned = Marks.threads(context, Marks.PINNED)
        val archived = Marks.threads(context, Marks.ARCHIVED)
        val muted = Marks.threads(context, Marks.MUTED)
        val spam = Marks.threads(context, Marks.SPAM)
        val blocked = Blocking.keys(context)
        return rows.map { row ->
            val id = row["threadId"] as Long
            // A text that came in or went out after the conversation was
            // archived brings it back to the list. Checked here, so it
            // also holds for texts another app saved.
            val archivedAt = archived[id]
            val back = archivedAt != null && (row["date"] as Long) > archivedAt
            if (back) Marks.set(context, Marks.ARCHIVED, id, false)
            row + mapOf(
                "pinned" to pinned.containsKey(id),
                "archived" to (archivedAt != null && !back),
                "muted" to muted.containsKey(id),
                "spam" to spam.containsKey(id),
                // A group is never blocked as a whole.
                "blocked" to ((row["addresses"] as? List<*>)?.singleOrNull()
                    ?.let { Spam.senderKey(it as? String ?: "") in blocked } ?: false),
            )
        }
    }

    private fun simpleThreads(context: Context, unread: Map<Long, Int>): List<Map<String, Any?>> {
        val addresses = canonicalAddresses(context)
        val out = ArrayList<Map<String, Any?>>()
        val cursor = context.contentResolver.query(
            THREADS,
            arrayOf(
                Telephony.Threads._ID,
                Telephony.Threads.DATE,
                Telephony.Threads.MESSAGE_COUNT,
                Telephony.Threads.RECIPIENT_IDS,
                Telephony.Threads.SNIPPET,
                Telephony.Threads.SNIPPET_CHARSET,
            ),
            null, null, "${Telephony.Threads.DATE} DESC"
        ) ?: throw IllegalStateException("no thread list")
        cursor.use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val count = c.getInt(2)
                if (count <= 0) continue
                val recipients = (c.getString(3) ?: "").split(' ')
                    .mapNotNull { it.toLongOrNull() }
                    .mapNotNull { addresses[it] }
                    .filter { it.isNotBlank() }
                var snippet = c.getString(4) ?: ""
                // A picture message's subject is stored as bytes in a string.
                if (c.getInt(5) != 0 && snippet.isNotEmpty()) {
                    snippet = try {
                        String(snippet.toByteArray(Charsets.ISO_8859_1), Charsets.UTF_8)
                    } catch (_: Exception) {
                        ""
                    }
                }
                out.add(
                    mapOf(
                        "threadId" to id,
                        "date" to c.getLong(1),
                        "count" to count,
                        "addresses" to recipients,
                        "snippet" to snippet,
                        "unread" to (unread[id] ?: 0),
                    )
                )
            }
        }
        return out
    }

    private fun threadsFromMessages(context: Context, unread: Map<Long, Int>): List<Map<String, Any?>> {
        val out = LinkedHashMap<Long, HashMap<String, Any?>>()
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(
                Telephony.Sms.THREAD_ID, Telephony.Sms.ADDRESS,
                Telephony.Sms.BODY, Telephony.Sms.DATE,
            ),
            null, null, "${Telephony.Sms.DATE} DESC"
        )?.use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val row = out[id]
                if (row == null) {
                    out[id] = hashMapOf(
                        "threadId" to id,
                        "date" to c.getLong(3),
                        "count" to 1,
                        "addresses" to listOfNotNull(c.getString(1)?.takeIf { it.isNotBlank() }),
                        "snippet" to (c.getString(2) ?: ""),
                        "unread" to (unread[id] ?: 0),
                    )
                } else {
                    row["count"] = (row["count"] as Int) + 1
                }
            }
        }
        return out.values.toList()
    }

    private fun canonicalAddresses(context: Context): Map<Long, String> {
        val out = HashMap<Long, String>()
        context.contentResolver.query(ADDRESSES, null, null, null, null)?.use { c ->
            val id = c.getColumnIndex("_id")
            val address = c.getColumnIndex("address")
            if (id < 0 || address < 0) return out
            while (c.moveToNext()) out[c.getLong(id)] = c.getString(address) ?: ""
        }
        return out
    }

    private fun unreadByThread(context: Context): Map<Long, Int> {
        val out = HashMap<Long, Int>()
        try {
            context.contentResolver.query(
                Telephony.Sms.Inbox.CONTENT_URI,
                arrayOf(Telephony.Sms.THREAD_ID),
                "${Telephony.Sms.READ} = 0", null, null
            )?.use { c ->
                while (c.moveToNext()) {
                    val id = c.getLong(0)
                    out[id] = (out[id] ?: 0) + 1
                }
            }
        } catch (_: Exception) {
        }
        MmsStore.unreadByThread(context, out)
        return out
    }

    private val MESSAGE_COLUMNS = arrayOf(
        Telephony.Sms._ID, Telephony.Sms.THREAD_ID, Telephony.Sms.ADDRESS,
        Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.TYPE, Telephony.Sms.READ,
        Telephony.Sms.SUBSCRIPTION_ID, Telephony.Sms.STATUS,
    )

    /** The most texts one [messages] call hands over. Longer conversations are read in parts. */
    const val MAX_MESSAGES = 500

    /**
     * Messages of a conversation, newest first: up to [limit] of them (at
     * most [MAX_MESSAGES]), after skipping the newest [offset]. With
     * [before], only messages older than that time. Texts and picture
     * messages come in one list, by time. With [group], each received
     * picture message says who it is from.
     */
    fun messages(
        context: Context,
        threadId: Long,
        limit: Int,
        before: Long?,
        offset: Int = 0,
        group: Boolean = false,
    ): List<Map<String, Any?>> {
        val take = limit.coerceIn(1, MAX_MESSAGES)
        val skip = offset.coerceAtLeast(0)
        val stars = Marks.stars(context)
        // Most conversations have texts only: Android does the skipping.
        if (!MmsStore.any(context, threadId)) {
            return texts(context, threadId, take, before, skip, stars)
        }
        // Texts and picture messages live in two lists. The newest
        // (skip + take) of each are enough to know the newest
        // (skip + take) of both together.
        val pictures = MmsStore.heads(context, threadId, skip + take, before, stars)
        val all = ArrayList<Map<String, Any?>>()
        all.addAll(texts(context, threadId, skip + take, before, 0, stars))
        all.addAll(pictures)
        all.sortWith(NEWEST_FIRST)
        val page = all.drop(skip).take(take)
        // Only the picture messages that are handed over get their parts read.
        val shown = page.map { it["id"] }.toSet()
        MmsStore.fill(context, pictures.filter { it["id"] in shown }, withSender = group)
        return page
    }

    private val NEWEST_FIRST =
        compareByDescending<Map<String, Any?>> { it["date"] as Long }
            // Android's own order within the same moment; a picture
            // message's id is negative, so its size is compared.
            .thenByDescending { Math.abs(it["id"] as Long) }

    private fun texts(
        context: Context,
        threadId: Long,
        limit: Int,
        before: Long?,
        offset: Int,
        stars: Map<Long, Long>,
    ): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val where = StringBuilder("${Telephony.Sms.THREAD_ID} = ?")
        val args = arrayListOf(threadId.toString())
        if (before != null) {
            where.append(" AND ${Telephony.Sms.DATE} < ?")
            args.add(before.toString())
        }
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI, MESSAGE_COLUMNS, where.toString(), args.toTypedArray(),
            "${Telephony.Sms.DATE} DESC, ${Telephony.Sms._ID} DESC LIMIT $limit OFFSET $offset"
        )?.use { c ->
            while (c.moveToNext()) out.add(textRow(c, stars))
        }
        return out
    }

    /** One text, read from a row with [MESSAGE_COLUMNS]. */
    private fun textRow(c: Cursor, stars: Map<Long, Long>): Map<String, Any?> {
        val id = c.getLong(0)
        val date = c.getLong(4)
        return mapOf(
            "id" to id,
            "threadId" to c.getLong(1),
            "address" to (c.getString(2) ?: ""),
            "body" to (c.getString(3) ?: ""),
            "date" to date,
            "type" to c.getInt(5),
            "read" to (c.getInt(6) != 0),
            // The SIM it came in on or went out from; -1 when unknown.
            "sim" to (if (c.isNull(7)) -1 else c.getInt(7)),
            // Delivery report: -1 none asked, 0 delivered, 32 waiting, 64 failed.
            "status" to (if (c.isNull(8)) -1 else c.getInt(8)),
            "starred" to (stars[id] == date),
            "mms" to false,
        )
    }

    /** The most texts one [search] hands over. */
    const val MAX_SEARCH = 300

    /**
     * Texts with [query] somewhere in their words, in any conversation,
     * newest first. Android's message store does the looking; nothing is
     * copied out of it into an index of the app's own.
     */
    fun search(context: Context, query: String, limit: Int): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val words = query.trim()
        if (words.isEmpty()) return out
        // The signs that mean "anything" in a search are looked for as themselves.
        val like = "%" + words.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"
        val stars = Marks.stars(context)
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI, MESSAGE_COLUMNS,
            "${Telephony.Sms.BODY} LIKE ? ESCAPE '\\'", arrayOf(like),
            "${Telephony.Sms.DATE} DESC, ${Telephony.Sms._ID} DESC LIMIT ${limit.coerceIn(1, MAX_SEARCH)}"
        )?.use { c ->
            while (c.moveToNext()) out.add(textRow(c, stars))
        }
        val pictures = MmsStore.search(context, like, limit.coerceIn(1, MAX_SEARCH), stars)
        if (pictures.isEmpty()) return out
        out.addAll(pictures)
        out.sortWith(NEWEST_FIRST)
        return out.take(limit.coerceIn(1, MAX_SEARCH))
    }

    /** Starred messages, newest first. A star whose message is gone is dropped. */
    fun starred(context: Context): List<Map<String, Any?>> {
        val stars = Marks.stars(context)
        val out = ArrayList<Map<String, Any?>>()
        if (stars.isEmpty()) return out
        val found = HashSet<Long>()
        // Android limits how many values one question can carry.
        for (part in stars.keys.filterNot { MmsStore.isMms(it) }.chunked(400)) {
            context.contentResolver.query(
                Telephony.Sms.CONTENT_URI, MESSAGE_COLUMNS,
                "${Telephony.Sms._ID} IN (${part.joinToString(",")})", null, null
            )?.use { c ->
                while (c.moveToNext()) {
                    val row = textRow(c, stars)
                    if (row["starred"] == true) {
                        found.add(row["id"] as Long)
                        out.add(row)
                    }
                }
            } ?: return out
        }
        val pictures = MmsStore.headsByRowIds(
            context, stars.keys.filter { MmsStore.isMms(it) }.map { MmsStore.rowId(it) }, stars
        ).filter { it["starred"] == true }
        MmsStore.fill(context, pictures, withSender = false)
        for (row in pictures) {
            found.add(row["id"] as Long)
            out.add(row)
        }
        Marks.dropStars(context, stars.keys.filterNot { it in found })
        out.sortWith(NEWEST_FIRST)
        return out
    }

    /** One text's address, body and SIM (-1 when unknown), or null when it's gone. */
    fun message(context: Context, id: Long): Triple<String, String, Int>? =
        context.contentResolver.query(
            ContentUris.withAppendedId(Telephony.Sms.CONTENT_URI, id),
            arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.SUBSCRIPTION_ID),
            null, null, null
        )?.use { c ->
            if (c.moveToFirst()) {
                Triple(c.getString(0) ?: "", c.getString(1) ?: "", if (c.isNull(2)) -1 else c.getInt(2))
            } else {
                null
            }
        }

    /**
     * The SIM the newest text of a conversation used, or -1. A reply goes
     * out from the SIM the conversation is on.
     */
    fun lastSimOf(context: Context, threadId: Long): Int {
        // Texts and picture messages live in two lists: the newer of the
        // two newest decides. A picture message's time is in seconds.
        val text = newestSim(
            context, Telephony.Sms.CONTENT_URI, Telephony.Sms.SUBSCRIPTION_ID,
            Telephony.Sms.DATE, Telephony.Sms.THREAD_ID, Telephony.Sms._ID, threadId, 1
        )
        val picture = newestSim(
            context, Telephony.Mms.CONTENT_URI, Telephony.Mms.SUBSCRIPTION_ID,
            Telephony.Mms.DATE, Telephony.Mms.THREAD_ID, Telephony.Mms._ID, threadId, 1000
        )
        return when {
            text == null -> picture?.first ?: -1
            picture == null -> text.first
            picture.second > text.second -> picture.first
            else -> text.first
        }
    }

    /**
     * The SIM and the time (in milliseconds) of the newest message in one
     * of Android's two lists that says which SIM it used. Null when the
     * conversation has none there.
     */
    private fun newestSim(
        context: Context,
        list: Uri,
        simColumn: String,
        dateColumn: String,
        threadColumn: String,
        idColumn: String,
        threadId: Long,
        toMillis: Long,
    ): Pair<Int, Long>? = try {
        context.contentResolver.query(
            list, arrayOf(simColumn, dateColumn),
            "$threadColumn = ? AND $simColumn >= 0", arrayOf(threadId.toString()),
            "$dateColumn DESC, $idColumn DESC LIMIT 1"
        )?.use { c ->
            if (c.moveToFirst() && !c.isNull(0)) Pair(c.getInt(0), c.getLong(1) * toMillis) else null
        }
    } catch (_: Exception) {
        null
    }

    /** A received message not read yet, as a notification shows it. */
    class Unread(
        val text: String,
        val time: Long,
        /** Who wrote it; "" for a text, which comes from the conversation's one person. */
        val from: String,
        val mms: Boolean,
    )

    /**
     * The newest [limit] unread messages received in a conversation,
     * texts and picture messages together, oldest first. A picture
     * message without words shows as [pictureLabel].
     */
    fun unreadOf(context: Context, threadId: Long, limit: Int, pictureLabel: String): List<Unread> {
        val all = ArrayList<Unread>()
        for ((text, time) in unreadIn(context, threadId, limit)) {
            all.add(Unread(text, time, "", false))
        }
        all.addAll(MmsStore.unreadIn(context, threadId, limit, pictureLabel))
        all.sortBy { it.time }
        return all.takeLast(limit)
    }

    /** Unread texts received in a conversation, oldest first: (body, time). */
    fun unreadIn(context: Context, threadId: Long, limit: Int): List<Pair<String, Long>> {
        val out = ArrayList<Pair<String, Long>>()
        try {
            context.contentResolver.query(
                Telephony.Sms.Inbox.CONTENT_URI,
                arrayOf(Telephony.Sms.BODY, Telephony.Sms.DATE),
                "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms.READ} = 0",
                arrayOf(threadId.toString()),
                "${Telephony.Sms.DATE} DESC LIMIT $limit"
            )?.use { c ->
                while (c.moveToNext()) out.add(Pair(c.getString(0) ?: "", c.getLong(1)))
            }
        } catch (_: Exception) {
        }
        return out.reversed()
    }

    /** The conversation with [address], made when there isn't one yet. Null when Android refuses. */
    fun threadIdFor(context: Context, address: String): Long? = try {
        Telephony.Threads.getOrCreateThreadId(context, address)
    } catch (_: Exception) {
        null
    }

    /** The conversation with all of these people together: one person, or a group. */
    fun threadIdFor(context: Context, addresses: List<String>): Long? {
        val people = addresses.map { it.trim() }.filter { it.isNotEmpty() }.toSet()
        if (people.isEmpty()) return null
        if (people.size == 1) return threadIdFor(context, people.first())
        return try {
            Telephony.Threads.getOrCreateThreadId(context, people)
        } catch (_: Exception) {
            null
        }
    }

    /** Who a conversation is with: one number or sender name, several for a group. */
    fun addressesOf(context: Context, threadId: Long): List<String> = try {
        val ids = context.contentResolver.query(
            THREADS, arrayOf(Telephony.Threads.RECIPIENT_IDS),
            "${Telephony.Threads._ID} = ?", arrayOf(threadId.toString()), null
        )?.use { c -> if (c.moveToFirst()) c.getString(0) else null } ?: ""
        val addresses = canonicalAddresses(context)
        ids.split(' ').mapNotNull { it.toLongOrNull() }
            .mapNotNull { addresses[it] }
            .filter { it.isNotBlank() }
    } catch (_: Exception) {
        emptyList()
    }

    fun threadIdOf(context: Context, message: Uri): Long? = try {
        context.contentResolver.query(
            message, arrayOf(Telephony.Sms.THREAD_ID), null, null, null
        )?.use { c -> if (c.moveToFirst()) c.getLong(0) else null }
    } catch (_: Exception) {
        null
    }

    /** Saves a text that just arrived. Only the default Messages app may. */
    fun insertReceived(
        context: Context,
        address: String,
        body: String,
        sentAt: Long,
        subscription: Int,
        read: Boolean,
    ): Uri? {
        val values = ContentValues().apply {
            put(Telephony.Sms.ADDRESS, address)
            put(Telephony.Sms.BODY, body)
            put(Telephony.Sms.DATE, System.currentTimeMillis())
            put(Telephony.Sms.DATE_SENT, sentAt)
            put(Telephony.Sms.READ, if (read) 1 else 0)
            put(Telephony.Sms.SEEN, if (read) 1 else 0)
            if (subscription >= 0) put(Telephony.Sms.SUBSCRIPTION_ID, subscription)
        }
        return try {
            context.contentResolver.insert(Telephony.Sms.Inbox.CONTENT_URI, values)
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Saves a text that is about to be sent, as "sending". With
     * [report], it also waits for a delivery report.
     */
    fun insertSending(
        context: Context,
        address: String,
        body: String,
        subscription: Int,
        report: Boolean,
    ): Uri? {
        val values = ContentValues().apply {
            put(Telephony.Sms.ADDRESS, address)
            put(Telephony.Sms.BODY, body)
            put(Telephony.Sms.DATE, System.currentTimeMillis())
            put(Telephony.Sms.READ, 1)
            put(Telephony.Sms.SEEN, 1)
            put(Telephony.Sms.TYPE, Telephony.Sms.MESSAGE_TYPE_OUTBOX)
            if (report) put(Telephony.Sms.STATUS, Telephony.Sms.STATUS_PENDING)
            if (subscription >= 0) put(Telephony.Sms.SUBSCRIPTION_ID, subscription)
        }
        return try {
            context.contentResolver.insert(Telephony.Sms.CONTENT_URI, values)
        } catch (_: Exception) {
            null
        }
    }

    /** "Sending" becomes "sent"; a text already marked failed stays failed. */
    fun markSent(context: Context, message: Uri) {
        setType(
            context, message, Telephony.Sms.MESSAGE_TYPE_SENT,
            "${Telephony.Sms.TYPE} = ${Telephony.Sms.MESSAGE_TYPE_OUTBOX}"
        )
    }

    fun markFailed(context: Context, message: Uri) {
        setType(context, message, Telephony.Sms.MESSAGE_TYPE_FAILED, null)
    }

    /** The network's delivery report for a sent text: one of Telephony.Sms.STATUS_*. */
    fun setDeliveryStatus(context: Context, message: Uri, status: Int) {
        try {
            context.contentResolver.update(
                message, ContentValues().apply { put(Telephony.Sms.STATUS, status) }, null, null
            )
        } catch (_: Exception) {
        }
    }

    private fun setType(context: Context, message: Uri, type: Int, where: String?) {
        try {
            context.contentResolver.update(
                message, ContentValues().apply { put(Telephony.Sms.TYPE, type) }, where, null
            )
        } catch (_: Exception) {
        }
    }

    /** False when Android refused (not the default Messages app). */
    fun markThreadRead(context: Context, threadId: Long): Boolean = try {
        context.contentResolver.update(
            Telephony.Sms.Inbox.CONTENT_URI,
            ContentValues().apply {
                put(Telephony.Sms.READ, 1)
                put(Telephony.Sms.SEEN, 1)
            },
            "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms.READ} = 0",
            arrayOf(threadId.toString())
        )
        MmsStore.markThreadRead(context, threadId)
        true
    } catch (_: Exception) {
        false
    }

    fun deleteThread(context: Context, threadId: Long): Boolean = try {
        val people = addressesOf(context, threadId)
        context.contentResolver.delete(
            ContentUris.withAppendedId(Telephony.Threads.CONTENT_URI, threadId), null, null
        )
        Marks.forgetThread(context, threadId)
        // Messages still waiting to go out to them go with it.
        ScheduledMessages.removeFor(context, people)
        true
    } catch (_: Exception) {
        false
    }

    fun deleteMessage(context: Context, id: Long): Boolean = try {
        val deleted = if (MmsStore.isMms(id)) {
            MmsStore.delete(context, MmsStore.rowId(id))
        } else {
            context.contentResolver.delete(
                ContentUris.withAppendedId(Telephony.Sms.CONTENT_URI, id), null, null
            ) > 0
        }
        if (deleted) Marks.dropStars(context, listOf(id))
        deleted
    } catch (_: Exception) {
        false
    }
}
