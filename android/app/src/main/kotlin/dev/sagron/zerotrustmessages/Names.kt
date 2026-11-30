package dev.sagron.zerotrustmessages

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract
import org.json.JSONObject

object PhoneNumbers {
    /**
     * The key two spellings of one number share: its last 9 digits, so
     * "+44 7700 900123" and "07700 900123" match. Must stay the same as
     * `lookupKey` in lib/util/phone_numbers.dart. Senders that are a name
     * ("MyBank") have no digits and so no key.
     */
    fun lookupKey(number: String): String {
        if (number.any { it.isLetter() }) return ""
        val digits = number.filter { it.isDigit() }
        return if (digits.length > 9) digits.takeLast(9) else digits
    }
}

object SystemContacts {
    /** The name the phone's own contacts give [number], when allowed to read them. */
    fun lookupName(context: Context, number: String): String? {
        if (number.isBlank()) return null
        if (context.checkSelfPermission(Manifest.permission.READ_CONTACTS) !=
            PackageManager.PERMISSION_GRANTED
        ) return null
        val uri = Uri.withAppendedPath(
            ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number)
        )
        return try {
            context.contentResolver.query(
                uri, arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME), null, null, null
            )?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
        } catch (_: Exception) {
            null
        }
    }
}

/**
 * Who a message is from, for notifications.
 *
 * While the app is unlocked it hands over the names from ZT Contacts, kept
 * in memory. A text mostly arrives while the app is closed or locked, so
 * the same names are also kept on this phone, encrypted with a key in
 * Android's Keystore ([LocalSealer]), unless the user turned that off in
 * settings. Signing out removes them. The last resort is the phone's own
 * contacts.
 */
object Names {
    private const val FILE = "zt_names"
    private const val KEY = "sealed"

    @Volatile private var unlocked: Map<String, String> = emptyMap()
    @Volatile private var kept: Map<String, String>? = null

    /** Names by lookup key, from the unlocked app. [keep] also stores them for when it's locked. */
    fun set(context: Context, names: Map<String, String>, keep: Boolean) {
        unlocked = names
        val prefs = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        if (!keep) {
            kept = emptyMap()
            prefs.edit().remove(KEY).apply()
            return
        }
        kept = names
        val sealed = try {
            LocalSealer.seal(JSONObject(names as Map<*, *>).toString())
        } catch (_: Exception) {
            null
        }
        if (sealed == null) prefs.edit().remove(KEY).apply()
        else prefs.edit().putString(KEY, sealed).apply()
    }

    /** The vault locked: the in-memory copy goes, the kept one stays. */
    fun lock() {
        unlocked = emptyMap()
    }

    /** Signed out: nothing of the address book stays on this phone. */
    fun clear(context: Context) {
        unlocked = emptyMap()
        kept = emptyMap()
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit().remove(KEY).apply()
    }

    fun nameFor(context: Context, number: String): String? {
        val key = PhoneNumbers.lookupKey(number)
        if (key.isNotEmpty()) {
            unlocked[key]?.let { return it }
            keptNames(context)[key]?.let { return it }
        }
        return SystemContacts.lookupName(context, number)
    }

    private fun keptNames(context: Context): Map<String, String> {
        kept?.let { return it }
        val sealed = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString(KEY, null)
        val out = HashMap<String, String>()
        val json = sealed?.let { LocalSealer.open(it) }
        if (json != null) {
            try {
                val o = JSONObject(json)
                for (k in o.keys()) out[k] = o.getString(k)
            } catch (_: Exception) {
                out.clear()
            }
        }
        kept = out
        return out
    }
}
