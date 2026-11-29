package dev.sagron.zerotrustmessages.chat

/** A [ChatKeyBox] in memory, for the tests. */
class MemoryChatKeyBox : ChatKeyBox {
    private class Row(val record: ByteArray, val at: Long, var uploaded: Boolean)

    private val notes = HashMap<String, String>()
    private val rows = HashMap<String, Row>()

    /** Makes every record unreadable, like a store restored onto another phone. */
    var damaged = false

    override fun <T> write(work: () -> T): T = work()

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

    override fun clear() {
        notes.clear()
        rows.clear()
        damaged = false
    }
}
