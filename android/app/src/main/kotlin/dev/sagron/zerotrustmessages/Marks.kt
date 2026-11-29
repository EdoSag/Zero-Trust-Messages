package dev.sagron.zerotrustmessages

import android.content.Context

/**
 * What the user marked: conversations pinned to the top, archived,
 * muted or marked as spam, and starred texts. Android's message store has no place for
 * these, so they are kept in the app's own storage on this phone. Only
 * the numbers Android gave the conversations and texts are kept: no
 * names, no phone numbers and no words.
 *
 * Kept on the Android side because a text can arrive while the app is
 * locked or closed, and a muted conversation must stay quiet then too.
 */
object Marks {
    const val PINNED = "pinned"
    const val ARCHIVED = "archived"
    const val MUTED = "muted"

    /**
     * A conversation with unwanted texts: one of the user's rules caught
     * a text in it, or the user said so. It is shown apart from the
     * list, and new texts in it arrive read and without a notification.
     */
    const val SPAM = "spam"
    val THREAD_KINDS = setOf(PINNED, ARCHIVED, MUTED, SPAM)

    private const val STARRED = "starred"
    private const val FILE = "zt_messages_marks"
    private val lock = Any()

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    private fun strings(context: Context, key: String): Set<String> =
        prefs(context).getStringSet(key, null) ?: emptySet()

    /**
     * The conversations marked [kind] (one of [THREAD_KINDS]), each with
     * the time it was marked.
     */
    fun threads(context: Context, kind: String): Map<Long, Long> = synchronized(lock) {
        val out = HashMap<Long, Long>()
        for (entry in strings(context, kind)) {
            val id = entry.substringBefore(':').toLongOrNull() ?: continue
            out[id] = entry.substringAfter(':', "").toLongOrNull() ?: 0L
        }
        out
    }

    fun has(context: Context, kind: String, threadId: Long): Boolean =
        threads(context, kind).containsKey(threadId)

    fun set(context: Context, kind: String, threadId: Long, on: Boolean) {
        if (kind !in THREAD_KINDS) return
        synchronized(lock) {
            // A copy: the set Android hands out must not be changed.
            val now = HashSet(strings(context, kind))
            now.removeAll { it.substringBefore(':') == threadId.toString() }
            if (on) now.add("$threadId:${System.currentTimeMillis()}")
            prefs(context).edit().putStringSet(kind, now).apply()
        }
    }

    /** A deleted conversation keeps no marks. */
    fun forgetThread(context: Context, threadId: Long) {
        for (kind in THREAD_KINDS) set(context, kind, threadId, false)
    }

    /**
     * Starred texts: Android's id of each, with the text's time. Android
     * can give a deleted text's id to a new one; the time tells the two
     * apart, so a star never moves to another text.
     */
    fun stars(context: Context): Map<Long, Long> = synchronized(lock) {
        val out = HashMap<Long, Long>()
        for (entry in strings(context, STARRED)) {
            val id = entry.substringBefore(':').toLongOrNull() ?: continue
            val date = entry.substringAfter(':', "").toLongOrNull() ?: continue
            out[id] = date
        }
        out
    }

    fun setStarred(context: Context, id: Long, date: Long, on: Boolean) {
        synchronized(lock) {
            val now = HashSet(strings(context, STARRED))
            now.removeAll { it.substringBefore(':') == id.toString() }
            if (on) now.add("$id:$date")
            prefs(context).edit().putStringSet(STARRED, now).apply()
        }
    }

    /** Takes the star off texts that are gone. */
    fun dropStars(context: Context, ids: Collection<Long>) {
        if (ids.isEmpty()) return
        synchronized(lock) {
            val gone = ids.map { it.toString() }.toSet()
            val now = HashSet(strings(context, STARRED))
            if (now.removeAll { it.substringBefore(':') in gone }) {
                prefs(context).edit().putStringSet(STARRED, now).apply()
            }
        }
    }
}
