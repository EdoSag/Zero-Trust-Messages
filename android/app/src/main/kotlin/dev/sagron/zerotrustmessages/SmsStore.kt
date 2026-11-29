package dev.sagron.zerotrustmessages

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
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
        return try {
            simpleThreads(context, unread)
        } catch (_: Exception) {
            // Some phones don't answer the thread list: build it from the texts.
            threadsFromMessages(context, unread)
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
     * Texts of a conversation, newest first: up to [limit] of them (at
     * most [MAX_MESSAGES]), after skipping the newest [offset]. With
     * [before], only texts older than that time.
     */
    fun messages(
        context: Context,
        threadId: Long,
        limit: Int,
        before: Long?,
        offset: Int = 0,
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
            "${Telephony.Sms.DATE} DESC, ${Telephony.Sms._ID} DESC" +
                " LIMIT ${limit.coerceIn(1, MAX_MESSAGES)} OFFSET ${offset.coerceAtLeast(0)}"
        )?.use { c ->
            while (c.moveToNext()) {
                out.add(
                    mapOf(
                        "id" to c.getLong(0),
                        "threadId" to c.getLong(1),
                        "address" to (c.getString(2) ?: ""),
                        "body" to (c.getString(3) ?: ""),
                        "date" to c.getLong(4),
                        "type" to c.getInt(5),
                        "read" to (c.getInt(6) != 0),
                        // The SIM it came in on or went out from; -1 when unknown.
                        "sim" to (if (c.isNull(7)) -1 else c.getInt(7)),
                        // Delivery report: -1 none asked, 0 delivered, 32 waiting, 64 failed.
                        "status" to (if (c.isNull(8)) -1 else c.getInt(8)),
                    )
                )
            }
        }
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
    fun lastSimOf(context: Context, threadId: Long): Int = try {
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms.SUBSCRIPTION_ID),
            "${Telephony.Sms.THREAD_ID} = ?", arrayOf(threadId.toString()),
            "${Telephony.Sms.DATE} DESC, ${Telephony.Sms._ID} DESC LIMIT 1"
        )?.use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getInt(0) else -1 } ?: -1
    } catch (_: Exception) {
        -1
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
        true
    } catch (_: Exception) {
        false
    }

    fun deleteThread(context: Context, threadId: Long): Boolean = try {
        context.contentResolver.delete(
            ContentUris.withAppendedId(Telephony.Threads.CONTENT_URI, threadId), null, null
        )
        true
    } catch (_: Exception) {
        false
    }

    fun deleteMessage(context: Context, id: Long): Boolean = try {
        context.contentResolver.delete(
            ContentUris.withAppendedId(Telephony.Sms.CONTENT_URI, id), null, null
        ) > 0
    } catch (_: Exception) {
        false
    }
}
