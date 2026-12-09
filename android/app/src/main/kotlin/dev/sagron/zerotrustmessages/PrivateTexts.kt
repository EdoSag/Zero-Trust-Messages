package dev.sagron.zerotrustmessages

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Telephony
import org.json.JSONArray
import org.json.JSONObject
import java.security.SecureRandom

/**
 * Private conversations: the texts of the people marked private are kept
 * in the Zero-Trust account's encrypted items and not in Android's
 * message store, where every app with the SMS permission could read them.
 *
 * The account's key is only there while the app is unlocked, and a text
 * can arrive or go out at any moment. So the Android side keeps two small
 * things on this phone, both sealed with a key that never leaves
 * Android's Keystore ([LocalSealer]):
 *
 * - who is private, to know which texts to keep out of Android's store;
 * - the texts themselves, until the app is next unlocked and moves them
 *   into the account's items (the journal).
 *
 * Both are kept per account: on a phone two people sign in to, a text is
 * held for the account that marked its sender private.
 */
object PrivateTexts {
    private const val FILE = "zt_private"
    private const val JOURNAL = "zt_private_journal"
    private const val SENDING = "zt_private_sending"
    private const val NUMBERS = "numbers."
    private const val NEXT = "next"

    const val ACTION_SENT = "dev.sagron.zerotrustmessages.PRIVATE_SENT"
    const val EXTRA_ID = "id"
    const val EXTRA_OWNER = "owner"
    const val EXTRA_PARTS = "parts"

    /** The most entries or texts one call gives. */
    const val MAX = 500

    /** [delete]: ZT Messages isn't the default Messages app. */
    const val NOT_DEFAULT = -1

    private val lock = Any()
    private val random = SecureRandom()

    /** Account id to the number keys ([PhoneNumbers.lookupKey]) it marked private. */
    @Volatile
    private var lists: Map<String, Set<String>>? = null

    /** Tells the open app that the journal has something new. */
    @Volatile
    var onChange: (() -> Unit)? = null

    private fun prefs(context: Context, file: String) =
        context.applicationContext.getSharedPreferences(file, Context.MODE_PRIVATE)

    private fun allLists(context: Context): Map<String, Set<String>> {
        lists?.let { return it }
        return synchronized(lock) {
            lists ?: run {
                val read = HashMap<String, Set<String>>()
                for ((key, value) in prefs(context, FILE).all) {
                    if (!key.startsWith(NUMBERS) || value !is String) continue
                    val keys = HashSet<String>()
                    try {
                        val json = JSONArray(LocalSealer.open(value) ?: "[]")
                        for (i in 0 until json.length()) {
                            json.optString(i).takeIf { it.isNotEmpty() }?.let { keys.add(it) }
                        }
                    } catch (_: Exception) {
                        // Damaged: nobody is private until the app is unlocked and says so again.
                    }
                    read[key.removePrefix(NUMBERS)] = keys
                }
                lists = read
                read
            }
        }
    }

    /** The number keys [owner] marked private on this phone. */
    fun numbers(context: Context, owner: String): List<String> =
        allLists(context)[owner]?.sorted() ?: emptyList()

    /** Replaces [owner]'s list. The unlocked app calls it: the account's items are the truth. */
    fun setNumbers(context: Context, owner: String, keys: Collection<String>) {
        if (owner.isEmpty()) return
        val clean = keys.map { it.trim() }.filter { it.isNotEmpty() }.toSortedSet()
        synchronized(lock) {
            val edit = prefs(context, FILE).edit()
            if (clean.isEmpty()) {
                edit.remove(NUMBERS + owner)
            } else {
                edit.putString(NUMBERS + owner, LocalSealer.seal(JSONArray(clean.toList()).toString()))
            }
            edit.commit()
            lists = null
        }
    }

    /**
     * Data kept without an account ([from], "local") moved into account
     * [to]: the numbers [from] marked private and the texts held for it
     * become [to]'s, so the account takes them in and keeps them private.
     */
    fun adopt(context: Context, from: String, to: String) {
        if (from.isEmpty() || to.isEmpty() || from == to) return
        synchronized(lock) {
            val all = allLists(context)
            val moved = all[from]
            if (moved != null) {
                val keys = ((all[to] ?: emptySet()) + moved).sorted()
                prefs(context, FILE).edit()
                    .putString(NUMBERS + to, LocalSealer.seal(JSONArray(keys).toString()))
                    .remove(NUMBERS + from)
                    .commit()
                lists = null
            }
            val file = prefs(context, JOURNAL)
            val edit = file.edit()
            var changed = false
            for ((key, value) in file.all) {
                if (key.toLongOrNull() == null || value !is String) continue
                val json = try {
                    LocalSealer.open(value)?.let { JSONObject(it) }
                } catch (_: Exception) {
                    null
                } ?: continue
                if (json.optString("o") != from) continue
                edit.putString(key, LocalSealer.seal(json.put("o", to).toString()))
                changed = true
            }
            if (changed) edit.commit()
        }
    }

    /** The account that marked [address] private, or null: it isn't. */
    fun ownerOf(context: Context, address: String): String? {
        val key = PhoneNumbers.lookupKey(address)
        if (key.isEmpty()) return null
        for ((owner, keys) in allLists(context)) if (key in keys) return owner
        return null
    }

    fun isPrivate(context: Context, address: String): Boolean = ownerOf(context, address) != null

    private fun newId(): String {
        val bytes = ByteArray(8)
        random.nextBytes(bytes)
        return bytes.joinToString("") { "%02x".format(it) }
    }

    /** Adds one sealed line to the journal. False when it couldn't be kept. */
    private fun write(context: Context, entry: JSONObject): Boolean = try {
        val sealed = LocalSealer.seal(entry.toString())
        synchronized(lock) {
            val file = prefs(context, JOURNAL)
            val seq = file.getLong(NEXT, 1L)
            file.edit().putString(seq.toString(), sealed).putLong(NEXT, seq + 1).commit()
        }
    } catch (_: Exception) {
        false
    }

    /**
     * A text from a private number arrived. False when it couldn't be
     * kept here; the caller then saves it the ordinary way, so it is never
     * lost.
     */
    fun received(
        context: Context,
        owner: String,
        address: String,
        body: String,
        sentAt: Long,
        subscription: Int,
        read: Boolean,
    ): Boolean {
        val ok = write(
            context,
            JSONObject()
                .put("o", owner).put("i", newId()).put("a", address).put("b", body)
                .put("d", System.currentTimeMillis()).put("s", sentAt)
                .put("t", Telephony.Sms.MESSAGE_TYPE_INBOX)
                .put("sim", subscription).put("r", read)
        )
        if (ok) onChange?.invoke()
        return ok
    }

    /**
     * A text to a private number is about to be handed to the phone.
     * Returns the id its outcome is later told with ([outcome]), or null
     * when it couldn't be kept here.
     */
    fun sending(context: Context, owner: String, address: String, body: String, subscription: Int): String? {
        val id = newId()
        val ok = write(
            context,
            JSONObject()
                .put("o", owner).put("i", id).put("a", address).put("b", body)
                .put("d", System.currentTimeMillis())
                .put("t", Telephony.Sms.MESSAGE_TYPE_OUTBOX)
                .put("sim", subscription)
        )
        if (ok) onChange?.invoke()
        return if (ok) id else null
    }

    /** What became of the text [id]: it went out, or it didn't. */
    fun outcome(context: Context, owner: String, id: String, sent: Boolean) {
        write(
            context,
            JSONObject().put("o", owner).put("u", id).put(
                "t",
                if (sent) Telephony.Sms.MESSAGE_TYPE_SENT else Telephony.Sms.MESSAGE_TYPE_FAILED
            )
        )
        onChange?.invoke()
    }

    /**
     * [owner]'s journal, oldest first, at most [MAX] lines. Each line has
     * its `seq` (for [ack]) and either a text (`id`, `address`, `body`,
     * `date`, `dateSent`, `type`, `sim`, `read`) or the outcome of one
     * (`of`, `type`).
     */
    fun journal(context: Context, owner: String): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val unreadable = ArrayList<String>()
        synchronized(lock) {
            val file = prefs(context, JOURNAL)
            val lines = file.all.mapNotNull { (key, value) ->
                val seq = key.toLongOrNull() ?: return@mapNotNull null
                if (value is String) seq to value else null
            }.sortedBy { it.first }
            for ((seq, sealed) in lines) {
                if (out.size >= MAX) break
                val json = try {
                    LocalSealer.open(sealed)?.let { JSONObject(it) }
                } catch (_: Exception) {
                    null
                }
                if (json == null) {
                    // Sealed with a key that is gone: nobody can ever read it.
                    unreadable.add(seq.toString())
                    continue
                }
                if (json.optString("o") != owner) continue
                out.add(
                    if (json.has("u")) {
                        mapOf("seq" to seq, "of" to json.optString("u"), "type" to json.optInt("t"))
                    } else {
                        mapOf(
                            "seq" to seq,
                            "id" to json.optString("i"),
                            "address" to json.optString("a"),
                            "body" to json.optString("b"),
                            "date" to json.optLong("d"),
                            "dateSent" to json.optLong("s"),
                            "type" to json.optInt("t"),
                            "sim" to json.optInt("sim", -1),
                            "read" to json.optBoolean("r", true),
                        )
                    }
                )
            }
            if (unreadable.isNotEmpty()) {
                val edit = file.edit()
                for (key in unreadable) edit.remove(key)
                edit.apply()
            }
        }
        return out
    }

    /** The app moved these journal lines into the account's items: they leave the phone's journal. */
    fun ack(context: Context, seqs: Collection<Long>) {
        if (seqs.isEmpty()) return
        synchronized(lock) {
            val edit = prefs(context, JOURNAL).edit()
            for (seq in seqs) edit.remove(seq.toString())
            edit.commit()
        }
    }

    /**
     * Texts of [owner]'s private numbers that sit in Android's message
     * store, oldest first, at most [MAX]: the ones that were there before
     * the number became private, and any that got in while ZT Messages
     * wasn't the default Messages app. Each has its `key` (the number
     * key) besides what [TextBackup.texts] gives.
     */
    fun stray(context: Context, owner: String): List<Map<String, Any?>> {
        val keys = allLists(context)[owner] ?: return emptyList()
        if (keys.isEmpty()) return emptyList()
        val kept = "${Telephony.Sms.TYPE} IN (" +
            "${Telephony.Sms.MESSAGE_TYPE_INBOX}, ${Telephony.Sms.MESSAGE_TYPE_SENT}, " +
            "${Telephony.Sms.MESSAGE_TYPE_FAILED})"
        // First only the two small columns of every text; the words are
        // read for the few that match.
        val found = LinkedHashMap<Long, String>()
        val cursor = context.contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS),
            kept, null, "${Telephony.Sms._ID} ASC"
        ) ?: throw IllegalStateException("The message store didn't answer")
        cursor.use { c ->
            while (c.moveToNext() && found.size < MAX) {
                val key = PhoneNumbers.lookupKey(c.getString(1) ?: "")
                if (key.isNotEmpty() && key in keys) found[c.getLong(0)] = key
            }
        }
        if (found.isEmpty()) return emptyList()
        val out = ArrayList<Map<String, Any?>>()
        for (batch in found.keys.chunked(100)) {
            val texts = context.contentResolver.query(
                Telephony.Sms.CONTENT_URI,
                arrayOf(
                    Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY,
                    Telephony.Sms.DATE, Telephony.Sms.DATE_SENT, Telephony.Sms.TYPE,
                ),
                "${Telephony.Sms._ID} IN (${batch.joinToString(",")}) AND $kept",
                null, "${Telephony.Sms._ID} ASC"
            ) ?: throw IllegalStateException("The message store didn't answer")
            texts.use { c ->
                while (c.moveToNext()) {
                    val id = c.getLong(0)
                    val address = c.getString(1) ?: ""
                    // The row may have changed between the two reads.
                    val key = PhoneNumbers.lookupKey(address)
                    if (key != found[id]) continue
                    out.add(
                        mapOf(
                            "id" to id,
                            "key" to key,
                            "address" to address,
                            "body" to (c.getString(2) ?: ""),
                            "date" to c.getLong(3),
                            "dateSent" to c.getLong(4),
                            "type" to c.getInt(5),
                        )
                    )
                }
            }
        }
        return out
    }

    /**
     * Takes texts out of Android's message store by their ids, after the
     * app has them in the account's items. Returns how many went, or
     * [NOT_DEFAULT]: only the default Messages app may delete.
     */
    fun delete(context: Context, ids: List<Long>): Int {
        if (!Roles.isDefaultSmsApp(context)) return NOT_DEFAULT
        var gone = 0
        for (batch in ids.chunked(100)) {
            gone += context.contentResolver.delete(
                Telephony.Sms.CONTENT_URI,
                "${Telephony.Sms._ID} IN (${batch.joinToString(",")})", null
            )
        }
        Marks.dropStars(context, ids)
        return gone
    }

    /**
     * The intent Android answers one part of a private text with. A long
     * text goes out in parts, each with its own answer.
     */
    fun answerIntent(context: Context, owner: String, id: String, part: Int, parts: Int): PendingIntent =
        PendingIntent.getBroadcast(
            context, part,
            Intent(context, PrivateSentReceiver::class.java)
                .setAction(ACTION_SENT)
                .setData(
                    Uri.Builder().scheme("ztmessages").authority("private")
                        .appendPath(id).appendPath(part.toString()).build()
                )
                .putExtra(EXTRA_ID, id)
                .putExtra(EXTRA_OWNER, owner)
                .putExtra(EXTRA_PARTS, parts),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    /** Before a private text is handed over: its answers are expected. */
    fun expect(context: Context, id: String) {
        synchronized(lock) { prefs(context, SENDING).edit().putInt(id, 0).commit() }
    }

    /**
     * Android's answer for one part of a private text. The answers can be
     * handled in any order, so the text only counts as sent once every
     * part is known to have gone out, and as not sent with the first
     * part that didn't.
     */
    fun answered(
        context: Context,
        owner: String,
        id: String,
        sent: Boolean,
        parts: Int,
        tell: Boolean = true,
    ) {
        synchronized(lock) {
            val file = prefs(context, SENDING)
            // Already answered as not sent.
            if (!file.contains(id)) return
            val gone = file.getInt(id, 0) + 1
            if (sent && gone < parts) {
                file.edit().putInt(id, gone).commit()
                return
            }
            file.edit().remove(id).commit()
        }
        outcome(context, owner, id, sent)
        if (!sent && tell) MessageNotifications.showPrivateNotSent(context)
    }
}

/**
 * Whether a private text went out. Not exported: only ZT Messages' own
 * sends report here.
 */
class PrivateSentReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != PrivateTexts.ACTION_SENT) return
        val id = intent.getStringExtra(PrivateTexts.EXTRA_ID) ?: return
        val owner = intent.getStringExtra(PrivateTexts.EXTRA_OWNER) ?: return
        val parts = intent.getIntExtra(PrivateTexts.EXTRA_PARTS, 1)
        val sent = resultCode == Activity.RESULT_OK
        val pending = goAsync()
        val app = context.applicationContext
        Thread {
            try {
                PrivateTexts.answered(app, owner, id, sent, parts)
            } finally {
                pending.finish()
            }
        }.start()
    }
}
