package dev.sagron.zerotrustmessages

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.os.Build
import android.provider.Telephony

/**
 * What the encrypted backup needs from Android's message store: a cheap
 * way to see which conversations changed, the texts themselves in small
 * parts, and a way to put texts back without making doubles.
 *
 * Nothing here leaves the phone. The app seals what it reads with the
 * account's key before any of it goes to the account.
 */
object TextBackup {
    /**
     * Texts that came in, went out, or failed. Drafts and texts still on
     * their way are left out: they change within moments.
     */
    private const val KEPT = "${Telephony.Sms.TYPE} IN (" +
        "${Telephony.Sms.MESSAGE_TYPE_INBOX}, ${Telephony.Sms.MESSAGE_TYPE_SENT}, " +
        "${Telephony.Sms.MESSAGE_TYPE_FAILED})"

    /** The most texts one [texts] or [restore] call takes. */
    const val MAX_TEXTS = 500

    /**
     * Every conversation that has texts, each with a short mark that
     * changes whenever a text is added to it, removed from it, or changes
     * its kind. One pass over three small columns: no words are read.
     */
    fun threads(context: Context): List<Map<String, Any?>> {
        class Seen(var count: Int = 0, var last: Long = 0, var mix: Long = 0)

        val seen = LinkedHashMap<Long, Seen>()
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(Telephony.Sms.THREAD_ID, Telephony.Sms._ID, Telephony.Sms.TYPE),
            KEPT, null, "${Telephony.Sms._ID} ASC"
        ).orFail().use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(1)
                val s = seen.getOrPut(c.getLong(0)) { Seen() }
                s.count++
                s.last = id
                s.mix = mixed(s.mix, id, c.getInt(2))
            }
        }
        return seen.map { (thread, s) ->
            mapOf(
                "threadId" to thread,
                "count" to s.count,
                "mark" to "${s.count}.${s.last}.${s.mix}",
            )
        }
    }

    /**
     * Android can answer a question to its message store with nothing at
     * all, when the store is busy or broken. That is not "no texts": the
     * backup would take every conversation for deleted and delete its
     * copy. So no answer is an error, and the run stops there.
     */
    private fun Cursor?.orFail(): Cursor =
        this ?: throw IllegalStateException("The message store didn't answer")

    private fun mixed(mix: Long, id: Long, type: Int): Long =
        (mix * 31 + id * 7 + type) and 0x7fffffffL

    /** The ids and kinds of a conversation's texts, oldest first. No words are read. */
    fun ids(context: Context, threadId: Long): Map<String, Any?> {
        val ids = ArrayList<Long>()
        val types = ArrayList<Int>()
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.TYPE),
            "${Telephony.Sms.THREAD_ID} = ? AND $KEPT", arrayOf(threadId.toString()),
            "${Telephony.Sms._ID} ASC"
        ).orFail().use { c ->
            while (c.moveToNext()) {
                ids.add(c.getLong(0))
                types.add(c.getInt(1))
            }
        }
        return mapOf("ids" to ids.toLongArray(), "types" to types.toIntArray())
    }

    /** A conversation's texts with ids from [first] to [last], oldest first. */
    fun texts(context: Context, threadId: Long, first: Long, last: Long): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(
                Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY,
                Telephony.Sms.DATE, Telephony.Sms.DATE_SENT, Telephony.Sms.TYPE,
            ),
            "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms._ID} >= ? AND " +
                "${Telephony.Sms._ID} <= ? AND $KEPT",
            arrayOf(threadId.toString(), first.toString(), last.toString()),
            "${Telephony.Sms._ID} ASC LIMIT $MAX_TEXTS"
        ).orFail().use { c ->
            while (c.moveToNext()) {
                out.add(
                    mapOf(
                        "id" to c.getLong(0),
                        "address" to (c.getString(1) ?: ""),
                        "body" to (c.getString(2) ?: ""),
                        "date" to c.getLong(3),
                        "dateSent" to c.getLong(4),
                        "type" to c.getInt(5),
                    )
                )
            }
        }
        return out
    }

    /**
     * Puts [texts] back into the conversation with [addresses], leaving
     * out every text that is already there (same moment, same kind, same
     * words), so restoring twice changes nothing. Returns how many were
     * added, [NOT_DEFAULT] when ZT Messages isn't the default Messages
     * app (only that app may write), or [STORE_FAILED].
     */
    fun restore(context: Context, addresses: List<String>, texts: List<Map<*, *>>): Int {
        if (!Roles.isDefaultSmsApp(context)) return NOT_DEFAULT
        if (texts.isEmpty()) return 0
        val people = addresses.map { it.trim() }.filter { it.isNotEmpty() }
        val threadId = SmsStore.threadIdFor(context, people) ?: return STORE_FAILED

        class Text(val address: String, val body: String, val date: Long, val sent: Long, val type: Int) {
            val key get() = "$date|$type|${body.length}|${body.hashCode()}"
        }

        val wanted = texts.take(MAX_TEXTS).mapNotNull { t ->
            val date = (t["date"] as? Number)?.toLong() ?: return@mapNotNull null
            val type = (t["type"] as? Number)?.toInt() ?: return@mapNotNull null
            // Only kinds a backup holds: nothing here can become a draft
            // or a text waiting to go out.
            if (type != Telephony.Sms.MESSAGE_TYPE_INBOX &&
                type != Telephony.Sms.MESSAGE_TYPE_SENT &&
                type != Telephony.Sms.MESSAGE_TYPE_FAILED
            ) {
                return@mapNotNull null
            }
            Text(
                (t["address"] as? String)?.takeIf { it.isNotBlank() } ?: people.first(),
                t["body"] as? String ?: "",
                date,
                (t["dateSent"] as? Number)?.toLong() ?: 0L,
                type,
            )
        }
        if (wanted.isEmpty()) return 0
        return try {
            val there = HashSet<String>()
            context.contentResolver.query(
                Telephony.Sms.CONTENT_URI,
                arrayOf(Telephony.Sms.DATE, Telephony.Sms.TYPE, Telephony.Sms.BODY),
                "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms.DATE} >= ? AND " +
                    "${Telephony.Sms.DATE} <= ?",
                arrayOf(
                    threadId.toString(),
                    wanted.minOf { it.date }.toString(),
                    wanted.maxOf { it.date }.toString(),
                ),
                null
            ).orFail().use { c ->
                while (c.moveToNext()) {
                    val body = c.getString(2) ?: ""
                    there.add("${c.getLong(0)}|${c.getInt(1)}|${body.length}|${body.hashCode()}")
                }
            }
            val rows = wanted.filter { there.add(it.key) }.map { t ->
                ContentValues().apply {
                    put(Telephony.Sms.THREAD_ID, threadId)
                    put(Telephony.Sms.ADDRESS, t.address)
                    put(Telephony.Sms.BODY, t.body)
                    put(Telephony.Sms.DATE, t.date)
                    put(Telephony.Sms.DATE_SENT, t.sent)
                    put(Telephony.Sms.TYPE, t.type)
                    // An old text that comes back isn't news.
                    put(Telephony.Sms.READ, 1)
                    put(Telephony.Sms.SEEN, 1)
                }
            }
            if (rows.isEmpty()) 0
            else context.contentResolver.bulkInsert(Telephony.Sms.CONTENT_URI, rows.toTypedArray())
        } catch (_: Exception) {
            STORE_FAILED
        }
    }

    /** [restore]: ZT Messages isn't the default Messages app. */
    const val NOT_DEFAULT = -1

    /** [restore]: Android's message store didn't answer or refused. */
    const val STORE_FAILED = -2

    /** This phone's name for the list of backups, such as "Google Pixel 10 Pro". */
    fun phoneName(): String {
        val maker = (Build.MANUFACTURER ?: "").trim()
        val model = (Build.MODEL ?: "").trim()
        val name = when {
            model.isEmpty() -> maker
            maker.isEmpty() || model.startsWith(maker, ignoreCase = true) -> model
            else -> "${maker.replaceFirstChar { it.uppercase() }} $model"
        }
        return name.take(60)
    }
}
