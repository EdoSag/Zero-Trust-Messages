package dev.sagron.zerotrustmessages.chat

/** A [ChatKeyBox] in memory, for the tests. */
class MemoryChatKeyBox : ChatKeyBox {
    private class Row(val record: ByteArray, val at: Long, var uploaded: Boolean)

    private val notes = HashMap<String, String>()
    private val rows = HashMap<String, Row>()

    /** Makes every record unreadable, like a store restored onto another phone. */
    var damaged = false

    /** Writing named records of this kind fails, like a full disk. */
    var failing: String? = null

    /** All of [work] is kept, or none (like the real store's transaction). */
    override fun <T> write(work: () -> T): T {
        val oldNotes = HashMap(notes)
        val oldRows = HashMap<String, Row>()
        for ((key, row) in rows) oldRows[key] = Row(row.record, row.at, row.uploaded)
        val oldNamed = java.util.TreeMap(named)
        try {
            return work()
        } catch (e: Throwable) {
            notes.clear()
            notes.putAll(oldNotes)
            rows.clear()
            rows.putAll(oldRows)
            named.clear()
            named.putAll(oldNamed)
            throw e
        }
    }

    override fun note(name: String): String? = notes[name]

    override fun setNote(name: String, value: String?) {
        if (value == null) notes.remove(name) else notes[name] = value
    }

    override fun put(kind: String, id: Int, record: ByteArray, at: Long, uploaded: Boolean) {
        rows["$kind:$id"] = Row(record, at, uploaded)
    }

    override fun get(kind: String, id: Int): ByteArray? = if (damaged) null else rows["$kind:$id"]?.record

    override fun list(kind: String): List<ChatKeyBox.Entry> = rows
        .filterKeys { it.startsWith("$kind:") }
        .map { (key, row) -> ChatKeyBox.Entry(key.substringAfter(':').toInt(), row.at, row.uploaded) }
        .sortedBy { it.id }

    override fun remove(kind: String, id: Int) {
        rows.remove("$kind:$id")
    }

    override fun setUploaded(kind: String, ids: Collection<Int>) {
        for (id in ids) rows["$kind:$id"]?.uploaded = true
    }

    private val named = java.util.TreeMap<String, ByteArray>()

    override fun putNamed(kind: String, name: String, record: ByteArray) {
        if (kind == failing) throw IllegalStateException("disk full")
        named["$kind/$name"] = record
    }

    override fun getNamed(kind: String, name: String): ByteArray? =
        if (damaged) null else named["$kind/$name"]

    override fun removeNamed(kind: String, name: String) {
        named.remove("$kind/$name")
    }

    override fun names(kind: String, prefix: String): List<String> =
        named.keys.filter { it.startsWith("$kind/$prefix") }.map { it.substringAfter('/') }

    override fun clear() {
        notes.clear()
        rows.clear()
        named.clear()
        damaged = false
    }
}
