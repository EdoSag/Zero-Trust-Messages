package dev.sagron.zerotrustmessages.chat

/**
 * Where this phone's chat keys are kept. Records hold private keys, so an
 * implementation keeps them sealed (see [SqliteChatKeyBox]); notes are
 * small plain values (which account, which device number, the next ids).
 *
 * Kinds of record: [IDENTITY] (one, id 0), [SIGNED] and [LAST] (the two
 * keys every first message is built on; the older ones stay a while for
 * messages on their way), [EC] and [KYBER] (one-time keys). Named
 * records: [SESSION] (the running conversation with one phone of a
 * person, by "account.device") and [OPENED] (a message opened but not
 * yet stored by the app, by the relay's number for it).
 */
interface ChatKeyBox {
    /** One record's id, when it was made (ms) and whether the server has its public half. */
    class Entry(val id: Int, val at: Long, val uploaded: Boolean)

    /** Runs [work] as one change: all of it is kept, or none. */
    fun <T> write(work: () -> T): T

    fun note(name: String): String?
    fun setNote(name: String, value: String?)

    fun put(kind: String, id: Int, record: ByteArray, at: Long, uploaded: Boolean)

    /** Null when there is none, or it can't be opened any more. */
    fun get(kind: String, id: Int): ByteArray?
    fun list(kind: String): List<Entry>
    fun remove(kind: String, id: Int)
    fun setUploaded(kind: String, ids: Collection<Int>)

    /** A record found by name rather than number, sealed like the others. */
    fun putNamed(kind: String, name: String, record: ByteArray)

    /** Null when there is none, or it can't be opened any more. */
    fun getNamed(kind: String, name: String): ByteArray?
    fun removeNamed(kind: String, name: String)

    /** The names of a kind that start with [prefix], in order. */
    fun names(kind: String, prefix: String): List<String>

    /** Forgets every key, record and note. */
    fun clear()

    companion object {
        const val IDENTITY = "identity"
        const val SIGNED = "signed"
        const val LAST = "last"
        const val EC = "ec"
        const val KYBER = "kyber"
        const val SESSION = "session"
        const val OPENED = "opened"
    }
}
