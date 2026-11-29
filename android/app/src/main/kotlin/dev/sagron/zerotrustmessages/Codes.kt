package dev.sagron.zerotrustmessages

import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentUris
import android.content.Context
import android.os.Build
import android.os.PersistableBundle
import android.provider.Telephony
import org.json.JSONArray

/**
 * One-time codes ("Your code is 482913"): finding the code in a text so
 * it can be copied with one tap, and, when the user asks for it, deleting
 * such texts a day after they arrived.
 *
 * Found on this phone, by the words of the text alone. The same rules
 * are in the app (lib/util/codes.dart), which shows "Copy" under a text;
 * here they serve the notification, which works while the app is locked.
 */
object Codes {
    private const val FILE = "zt_messages_codes"
    private const val NOTED = "noted"

    /** How long a text with a code is kept when they are deleted. */
    const val KEEP_MS = 24L * 60 * 60 * 1000

    /** The most texts remembered for deleting; older ones just stay. */
    private const val MOST = 200

    private val lock = Any()

    // A word that says the text carries a code. Whole words only:
    // "barcode" and "opinion" say nothing.
    private val WORD = Regex(
        "(?<![a-z])(codes?|otp|passcodes?|passwords?|pin|verif[a-z]*|one[- ]time)(?![a-z])" +
            "|(?<![א-ת])[הבלשומכו]{0,2}קוד(?![א-ת])|סיסמ|אימות",
        RegexOption.IGNORE_CASE
    )

    // The code itself: four to eight digits, or three and three ("123-456").
    private val NUMBER = Regex("(?<!\\d)(\\d{3}[- ]\\d{3}|\\d{4,8})(?!\\d)")

    private const val JOINTS = ".,/:- "
    private val MONEY_BEFORE = setOf('₪', '$', '€', '£', '*', '#')
    private val MONEY_AFTER = listOf("₪", "ש\"ח", "ש״ח", "שח", "nis", "usd", "eur", "%", "$", "€", "£")

    /**
     * The one-time code in [body], digits only, or null. A text has one
     * when it says so ("code", "קוד", ...) and holds a number that isn't
     * part of a date, a time, a price or a longer number; of several, the
     * one nearest to that word.
     */
    fun find(body: String): String? {
        if (body.length > 1000) return null
        val words = WORD.findAll(body).map { it.range }.toList()
        if (words.isEmpty()) return null
        var best: String? = null
        var bestGap = Int.MAX_VALUE
        for (m in NUMBER.findAll(body)) {
            val start = m.range.first
            val end = m.range.last + 1
            if (!standsAlone(body, start, end)) continue
            val gap = words.minOf { w ->
                when {
                    w.last < start -> start - w.last - 1
                    w.first >= end -> w.first - end
                    else -> 0
                }
            }
            if (gap < bestGap) {
                bestGap = gap
                best = m.value.filter { it.isDigit() }
            }
        }
        return best
    }

    /** Not a piece of a date, a time, a price or a longer number. */
    private fun standsAlone(body: String, start: Int, end: Int): Boolean {
        val before = body.getOrNull(start - 1)
        val before2 = body.getOrNull(start - 2)
        val after = body.getOrNull(end)
        val after2 = body.getOrNull(end + 1)
        // A piece of a longer word ("AB123456CD"): a code made of letters
        // and digits isn't one this finds, and half of it is worse than none.
        if (before?.isLetter() == true || after?.isLetter() == true) return false
        // A group of a number written with spaces ("020 7946 0958").
        if (before != null && before in JOINTS && before2?.isDigit() == true) return false
        if (after != null && after in JOINTS && after2?.isDigit() == true) return false
        if (before == '+') return false
        if (before != null && before in MONEY_BEFORE) return false
        if (before == ' ' && before2 != null && before2 in MONEY_BEFORE) return false
        val rest = body.substring(end).trimStart().lowercase()
        if (MONEY_AFTER.any { rest.startsWith(it) }) return false
        return true
    }

    /**
     * Puts [code] on the clipboard, marked as sensitive so Android
     * doesn't show it in its "copied" preview. Writing to the clipboard
     * needs no permission and works while the app is in the background.
     */
    fun copy(context: Context, code: String): Boolean = try {
        val clip = ClipData.newPlainText("", code)
        clip.description.extras = PersistableBundle().apply {
            // ClipDescription.EXTRA_IS_SENSITIVE, by its value: the name
            // came with Android 13, the key is read by older ones too.
            putBoolean("android.content.extra.IS_SENSITIVE", true)
        }
        (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(clip)
        true
    } catch (_: Exception) {
        false
    }

    /** Android 13 and later say "copied" themselves. */
    val saysCopied: Boolean get() = Build.VERSION.SDK_INT >= 33

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    private fun noted(context: Context): MutableList<Pair<Long, Long>> {
        val out = ArrayList<Pair<Long, Long>>()
        try {
            val array = JSONArray(prefs(context).getString(NOTED, null) ?: return out)
            for (i in 0 until array.length()) {
                val one = array.getString(i)
                val id = one.substringBefore(':').toLongOrNull() ?: continue
                val time = one.substringAfter(':', "").toLongOrNull() ?: continue
                out.add(id to time)
            }
        } catch (_: Exception) {
            // An unreadable list: start again.
        }
        return out
    }

    private fun save(context: Context, list: List<Pair<Long, Long>>) {
        prefs(context).edit()
            .putString(NOTED, JSONArray(list.map { "${it.first}:${it.second}" }).toString())
            .apply()
    }

    /**
     * Remembers that the text Android saved as [id] carries a code, so
     * [sweep] deletes it a day later. Only while the user has that
     * turned on.
     */
    fun note(context: Context, id: Long) {
        if (!Spam.deleteCodes(context)) return
        val time = try {
            context.contentResolver.query(
                ContentUris.withAppendedId(Telephony.Sms.CONTENT_URI, id),
                arrayOf(Telephony.Sms.DATE), null, null, null
            )?.use { c -> if (c.moveToFirst()) c.getLong(0) else null }
        } catch (_: Exception) {
            null
        } ?: return
        synchronized(lock) {
            val list = noted(context)
            list.removeAll { it.first == id }
            list.add(id to time)
            save(context, list.takeLast(MOST))
        }
    }

    /** The user turned deleting off: nothing waits to be deleted. */
    fun forget(context: Context) = synchronized(lock) {
        prefs(context).edit().remove(NOTED).apply()
    }

    /**
     * Deletes the remembered texts that arrived more than a day before
     * [now]; true when one was deleted. A starred text is kept. Only the
     * default Messages app may delete, so otherwise they wait. A text is
     * deleted only if it still is the one remembered: same id, same
     * time, still a received text with a code.
     */
    fun sweep(context: Context, now: Long = System.currentTimeMillis()): Boolean {
        if (!Spam.deleteCodes(context) || !Roles.isDefaultSmsApp(context)) return false
        var deleted = false
        synchronized(lock) {
            val list = noted(context)
            val due = list.filter { now - it.second >= KEEP_MS }
            if (due.isEmpty()) return false
            val stars = Marks.stars(context)
            for ((id, time) in due) {
                if (stars[id] == time) continue
                if (!isCodeText(context, id, time)) continue
                try {
                    val uri = ContentUris.withAppendedId(Telephony.Sms.CONTENT_URI, id)
                    if (context.contentResolver.delete(uri, null, null) > 0) deleted = true
                } catch (_: Exception) {
                    // Stays; it isn't tried again.
                }
            }
            save(context, list - due.toSet())
        }
        return deleted
    }

    private fun isCodeText(context: Context, id: Long, time: Long): Boolean = try {
        context.contentResolver.query(
            ContentUris.withAppendedId(Telephony.Sms.CONTENT_URI, id),
            arrayOf(Telephony.Sms.DATE, Telephony.Sms.TYPE, Telephony.Sms.BODY),
            null, null, null
        )?.use { c ->
            c.moveToFirst() &&
                c.getLong(0) == time &&
                c.getInt(1) == Telephony.Sms.MESSAGE_TYPE_INBOX &&
                find(c.getString(2) ?: "") != null
        } ?: false
    } catch (_: Exception) {
        false
    }
}
