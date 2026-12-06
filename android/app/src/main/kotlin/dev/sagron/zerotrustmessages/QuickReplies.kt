package dev.sagron.zerotrustmessages

import android.content.Context
import org.json.JSONArray

/**
 * Short answers the user keeps ready ("On my way"): offered under a
 * text's notification and in the box to write. Kept in the app's own
 * preferences, as they are needed while the app is locked; until the
 * user changes them, the usual ones in the app's language.
 */
object QuickReplies {
    private const val FILE = "zt_messages_quick_replies"
    private const val KEY = "list"
    const val MAX = 10
    const val MAX_LENGTH = 160

    /** The answers the notification offers (Android shows a few). */
    const val IN_NOTIFICATION = 5

    fun get(context: Context): List<String> {
        val stored = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString(KEY, null)
        if (stored != null) {
            try {
                val json = JSONArray(stored)
                return (0 until json.length()).map { json.optString(it) }.filter { it.isNotBlank() }
            } catch (_: Exception) {
                // Unreadable: the usual ones below.
            }
        }
        return NativeStrings.get(context, "nativeQuickReplies", R.string.quick_replies)
            .split('\n').map { it.trim() }.filter { it.isNotEmpty() }
    }

    /** Whether the user changed them. */
    fun custom(context: Context): Boolean =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).contains(KEY)

    /** Keeps [list] (cut to [MAX] answers of [MAX_LENGTH]); null goes back to the usual ones. */
    fun set(context: Context, list: List<String>?) {
        val prefs = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
        if (list == null) {
            prefs.remove(KEY)
        } else {
            val json = JSONArray()
            list.map { it.trim().take(MAX_LENGTH) }.filter { it.isNotEmpty() }.distinct().take(MAX)
                .forEach { json.put(it) }
            prefs.putString(KEY, json.toString())
        }
        prefs.apply()
    }
}
