package dev.sagron.zerotrustmessages

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.provider.BlockedNumberContract
import android.provider.BlockedNumberContract.BlockedNumbers
import android.provider.Telephony
import android.telecom.TelecomManager
import org.json.JSONArray

/**
 * The phone's own list of blocked numbers. Android keeps one list for
 * the whole phone, and only the default Phone and Messages apps may read
 * and change it: a number blocked here is blocked in ZT Phone too, and
 * the other way round.
 */
object Blocking {
    /** Whether this app may read and change the list now. */
    fun can(context: Context): Boolean = try {
        BlockedNumberContract.canCurrentUserBlockNumbers(context) &&
            Roles.isDefaultSmsApp(context)
    } catch (_: Exception) {
        false
    }

    /**
     * Every blocked sender as a key ([Spam.senderKey]), read in one go:
     * asking Android about each conversation by itself is far slower.
     * Empty when the list can't be read.
     */
    fun keys(context: Context): Set<String> {
        val out = HashSet<String>()
        try {
            context.contentResolver.query(
                BlockedNumbers.CONTENT_URI,
                arrayOf(BlockedNumbers.COLUMN_ORIGINAL_NUMBER, BlockedNumbers.COLUMN_E164_NUMBER),
                null, null, null
            )?.use { c ->
                while (c.moveToNext()) {
                    for (i in 0..1) {
                        val key = Spam.senderKey(c.getString(i) ?: "")
                        if (key.isNotEmpty()) out.add(key)
                    }
                }
            }
        } catch (_: Exception) {
            // Not the default app, or a phone without the list.
        }
        return out
    }

    fun block(context: Context, address: String): Boolean {
        val number = address.trim()
        if (number.isEmpty()) return false
        return try {
            if (!BlockedNumberContract.isBlocked(context, number)) {
                val values = ContentValues().apply {
                    put(BlockedNumbers.COLUMN_ORIGINAL_NUMBER, number)
                }
                context.contentResolver.insert(BlockedNumbers.CONTENT_URI, values)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    fun unblock(context: Context, address: String): Boolean = try {
        BlockedNumberContract.unblock(context, address.trim())
        true
    } catch (_: Exception) {
        false
    }

    /** Android's own screen with the list. */
    fun settings(context: Context): Intent? = try {
        (context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager)
            ?.createManageBlockedNumbersIntent()
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    } catch (_: Exception) {
        null
    }
}

/**
 * Keeping unwanted texts quiet, decided on this phone alone: nothing
 * about a text or its sender is looked up or reported anywhere.
 *
 * The user's rules are kept here, on the Android side, because a text
 * mostly arrives while the app is locked or closed. A text a rule
 * catches is saved like any other, already read and without a
 * notification, and its conversation is marked ([Marks.SPAM]) so the app
 * shows it under "Spam and blocked" and not in the list. Nothing is ever
 * deleted by a rule.
 *
 * A rule never touches a sender the user knows: one with a name in the
 * contacts, one the user wrote to, or one the user said is fine.
 */
object Spam {
    private const val FILE = "zt_messages_spam"
    private const val KEYWORDS = "keywords"
    private const val NAMES = "names"
    private const val SHORT_CODES = "shortCodes"
    private const val ABROAD = "abroad"
    private const val UNKNOWN_APART = "unknownApart"

    // Two choices that aren't about spam and are kept with it: both are
    // about what the list of conversations shows.
    private const val CATEGORIES = "categories"
    private const val DELETE_CODES = "deleteCodes"
    private const val ALLOWED = "allowed"

    /** The most digits a short code has. */
    private const val SHORT_CODE_DIGITS = 6

    /** Country codes of two digits; 1 and 7 have one, every other has three. */
    private val TWO_DIGIT_CODES = setOf(
        20, 27, 30, 31, 32, 33, 34, 36, 39, 40, 41, 43, 44, 45, 46, 47, 48, 49,
        51, 52, 53, 54, 55, 56, 57, 58, 60, 61, 62, 63, 64, 65, 66,
        81, 82, 84, 86, 90, 91, 92, 93, 94, 95, 98,
    )

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    /**
     * What tells two senders apart: a number's lookup key (so every
     * spelling of it is the same sender), or for a sender that is a name
     * ("MyBank") the name itself.
     */
    fun senderKey(address: String): String {
        val trimmed = address.trim()
        if (trimmed.isEmpty()) return ""
        if (trimmed.any { it.isLetter() }) return "n:" + trimmed.lowercase()
        return PhoneNumbers.lookupKey(trimmed)
    }

    private fun strings(json: String?): List<String> {
        if (json.isNullOrEmpty()) return emptyList()
        return try {
            val array = JSONArray(json)
            (0 until array.length()).map { array.getString(it) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun keywords(context: Context): List<String> = strings(prefs(context).getString(KEYWORDS, null))

    /** The senders the user said are fine, as they are written. */
    fun allowed(context: Context): List<String> = strings(prefs(context).getString(ALLOWED, null))

    fun settings(context: Context): Map<String, Any?> {
        val p = prefs(context)
        return mapOf(
            "keywords" to keywords(context),
            "names" to p.getBoolean(NAMES, false),
            "shortCodes" to p.getBoolean(SHORT_CODES, false),
            "abroad" to p.getBoolean(ABROAD, false),
            "unknownApart" to p.getBoolean(UNKNOWN_APART, false),
            "categories" to p.getBoolean(CATEGORIES, false),
            "deleteCodes" to p.getBoolean(DELETE_CODES, false),
            "allowed" to allowed(context),
            // "" when the phone's own country isn't known: the rule for
            // numbers from abroad can't tell then, and the app says so.
            "homeCode" to (homeCode(context) ?: ""),
        )
    }

    /** Changes the settings named in [values]; the others stay. */
    fun set(context: Context, values: Map<String, Any?>) {
        val edit = prefs(context).edit()
        for ((key, value) in values) {
            when (key) {
                NAMES, SHORT_CODES, ABROAD, UNKNOWN_APART, CATEGORIES ->
                    edit.putBoolean(key, value == true)
                DELETE_CODES -> {
                    edit.putBoolean(key, value == true)
                    // Off: the texts that waited to be deleted stay.
                    if (value != true) Codes.forget(context)
                }
                KEYWORDS -> {
                    val words = (value as? List<*>).orEmpty()
                        .mapNotNull { (it as? String)?.trim()?.takeIf { w -> w.isNotEmpty() } }
                        .distinctBy { it.lowercase() }
                    edit.putString(KEYWORDS, JSONArray(words).toString())
                }
                ALLOWED -> {
                    val keys = (value as? List<*>).orEmpty()
                        .mapNotNull { (it as? String)?.trim()?.takeIf { k -> senderKey(k).isNotEmpty() } }
                        .distinctBy { senderKey(it) }
                    edit.putString(ALLOWED, JSONArray(keys).toString())
                }
            }
        }
        edit.apply()
    }

    /** Whether texts with a one-time code are deleted a day later. Off by default. */
    fun deleteCodes(context: Context): Boolean = prefs(context).getBoolean(DELETE_CODES, false)

    /** The user said [address] is fine ([on]) or took that back. */
    fun allow(context: Context, address: String, on: Boolean) {
        val key = senderKey(address)
        if (key.isEmpty()) return
        val now = allowed(context).filter { senderKey(it) != key }
        set(context, mapOf(ALLOWED to if (on) now + address.trim() else now))
    }

    /** The country code at the start of a number written with + or 00, or null. */
    fun countryCode(number: String): String? {
        val trimmed = number.trim()
        val digits = when {
            trimmed.startsWith("+") -> trimmed.substring(1)
            trimmed.startsWith("00") -> trimmed.substring(2)
            else -> return null
        }.filter { it.isDigit() }
        if (digits.length < 4) return null
        if (digits[0] == '1' || digits[0] == '7') return digits.substring(0, 1)
        if (digits.substring(0, 2).toInt() in TWO_DIGIT_CODES) return digits.substring(0, 2)
        return digits.substring(0, 3)
    }

    /** The country code of this phone's own number, when it is known in full. */
    fun homeCode(context: Context): String? = try {
        OwnNumbers.list(context).firstNotNullOfOrNull { countryCode(it["number"] as? String ?: "") }
    } catch (_: Exception) {
        null
    }

    fun isShortCode(address: String): Boolean {
        val trimmed = address.trim()
        if (trimmed.isEmpty() || trimmed.startsWith("+") || trimmed.any { it.isLetter() }) return false
        val digits = trimmed.count { it.isDigit() }
        return digits in 1..SHORT_CODE_DIGITS
    }

    /**
     * Which rule catches a text with these words from [address], or null.
     * Only the rules: whether the sender is known is the caller's part.
     */
    fun rule(
        address: String,
        body: String,
        keywords: List<String>,
        names: Boolean,
        shortCodes: Boolean,
        abroad: Boolean,
        homeCode: String?,
    ): String? {
        if (names && address.any { it.isLetter() }) return NAMES
        if (shortCodes && isShortCode(address)) return SHORT_CODES
        if (abroad && homeCode != null) {
            val code = countryCode(address)
            if (code != null && code != homeCode) return ABROAD
        }
        if (keywords.isNotEmpty() && body.isNotEmpty()) {
            val words = body.lowercase()
            if (keywords.any { words.contains(it.lowercase()) }) return KEYWORDS
        }
        return null
    }

    /**
     * Whether the user ever wrote in this conversation: a text, or a
     * picture message, which Android keeps in a store of its own.
     */
    private fun wroteIn(context: Context, threadId: Long): Boolean = try {
        val text = context.contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(Telephony.Sms._ID),
            "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms.TYPE} = ?",
            arrayOf(threadId.toString(), Telephony.Sms.MESSAGE_TYPE_SENT.toString()),
            "${Telephony.Sms._ID} DESC LIMIT 1"
        )?.use { it.moveToFirst() } ?: false
        text || context.contentResolver.query(
            Telephony.Mms.CONTENT_URI,
            arrayOf(Telephony.Mms._ID),
            "${Telephony.Mms.THREAD_ID} = ? AND ${Telephony.Mms.MESSAGE_BOX} = ?",
            arrayOf(threadId.toString(), Telephony.Mms.MESSAGE_BOX_SENT.toString()),
            "${Telephony.Mms._ID} DESC LIMIT 1"
        )?.use { it.moveToFirst() } ?: false
    } catch (_: Exception) {
        // Not known: the sender is taken for one the user wrote to, so a
        // rule never hides a text by mistake.
        true
    }

    /**
     * Whether a text from [address] with these words is unwanted: its
     * conversation is already marked as spam, or a rule catches it and
     * the sender isn't one the user knows. [body] is empty for a picture
     * message, whose words aren't known when it is announced.
     */
    fun unwanted(context: Context, address: String, body: String, threadId: Long?): Boolean {
        if (threadId != null && Marks.has(context, Marks.SPAM, threadId)) return true
        val p = prefs(context)
        val keywords = keywords(context)
        val names = p.getBoolean(NAMES, false)
        val shortCodes = p.getBoolean(SHORT_CODES, false)
        val abroad = p.getBoolean(ABROAD, false)
        // No rule is on: nothing more is looked at.
        if (keywords.isEmpty() && !names && !shortCodes && !abroad) return false
        val home = if (abroad) homeCode(context) else null
        rule(address, body, keywords, names, shortCodes, abroad, home) ?: return false
        val key = senderKey(address)
        if (key.isNotEmpty() && allowed(context).any { senderKey(it) == key }) return false
        if (Names.nameFor(context, address) != null) return false
        if (threadId != null && wroteIn(context, threadId)) return false
        return true
    }
}
