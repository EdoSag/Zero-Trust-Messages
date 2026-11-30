package dev.sagron.zerotrustmessages.chat

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.util.Base64
import dev.sagron.zerotrustmessages.LocalSealer
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * This phone's chat keys, in a small database of the app's own.
 *
 * Every record is sealed (AES-256-GCM) with a key made for this store,
 * and that key is itself sealed by one that never leaves Android's
 * Keystore ([LocalSealer]). So the file is of no use anywhere else: a
 * copy restored onto another phone can't be opened, and the keys are
 * simply made again there.
 *
 * Not the account's vault: a private message must be readable when it
 * arrives, also while the app is locked, the way texts are.
 */
class SqliteChatKeyBox(context: Context) : ChatKeyBox {
    private val helper = object : SQLiteOpenHelper(context.applicationContext, FILE, null, 2) {
        override fun onCreate(db: SQLiteDatabase) {
            db.execSQL("create table notes (name text primary key, value text not null)")
            db.execSQL(
                "create table records (kind text not null, id integer not null, " +
                    "record blob not null, at integer not null, uploaded integer not null, " +
                    "primary key (kind, id))"
            )
            createNamed(db)
        }

        override fun onUpgrade(db: SQLiteDatabase, from: Int, to: Int) {
            // 2: conversations with people's phones (Signal sessions).
            if (from < 2) createNamed(db)
        }

        private fun createNamed(db: SQLiteDatabase) {
            db.execSQL(
                "create table if not exists named (kind text not null, name text not null, " +
                    "record blob not null, primary key (kind, name))"
            )
        }
    }

    private val db: SQLiteDatabase get() = helper.writableDatabase

    /** The store's own key, once opened. */
    private var dataKey: ByteArray? = null

    override fun <T> write(work: () -> T): T {
        val d = db
        d.beginTransaction()
        try {
            val out = work()
            d.setTransactionSuccessful()
            return out
        } finally {
            d.endTransaction()
        }
    }

    override fun note(name: String): String? =
        db.rawQuery("select value from notes where name = ?", arrayOf(name)).use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        }

    override fun setNote(name: String, value: String?) {
        if (value == null) {
            db.delete("notes", "name = ?", arrayOf(name))
            return
        }
        val row = ContentValues().apply {
            put("name", name)
            put("value", value)
        }
        db.insertWithOnConflict("notes", null, row, SQLiteDatabase.CONFLICT_REPLACE)
    }

    override fun put(kind: String, id: Int, record: ByteArray, at: Long, uploaded: Boolean) {
        val row = ContentValues().apply {
            put("kind", kind)
            put("id", id)
            put("record", seal(record, label(kind, id)))
            put("at", at)
            put("uploaded", if (uploaded) 1 else 0)
        }
        db.insertWithOnConflict("records", null, row, SQLiteDatabase.CONFLICT_REPLACE)
    }

    override fun get(kind: String, id: Int): ByteArray? {
        val sealed = db.rawQuery(
            "select record from records where kind = ? and id = ?", arrayOf(kind, id.toString())
        ).use { c -> if (c.moveToFirst()) c.getBlob(0) else null } ?: return null
        return open(sealed, label(kind, id))
    }

    override fun putNamed(kind: String, name: String, record: ByteArray) {
        val row = ContentValues().apply {
            put("kind", kind)
            put("name", name)
            put("record", seal(record, namedLabel(kind, name)))
        }
        db.insertWithOnConflict("named", null, row, SQLiteDatabase.CONFLICT_REPLACE)
    }

    override fun getNamed(kind: String, name: String): ByteArray? {
        val sealed = db.rawQuery(
            "select record from named where kind = ? and name = ?", arrayOf(kind, name)
        ).use { c -> if (c.moveToFirst()) c.getBlob(0) else null } ?: return null
        return open(sealed, namedLabel(kind, name))
    }

    override fun removeNamed(kind: String, name: String) {
        db.delete("named", "kind = ? and name = ?", arrayOf(kind, name))
    }

    override fun names(kind: String, prefix: String): List<String> {
        val out = ArrayList<String>()
        db.rawQuery("select name from named where kind = ? order by name", arrayOf(kind)).use { c ->
            while (c.moveToNext()) c.getString(0).let { if (it.startsWith(prefix)) out.add(it) }
        }
        return out
    }

    private fun seal(record: ByteArray, label: ByteArray): ByteArray {
        val key = key(make = true) ?: error("the chat key store can't be opened")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"))
        cipher.updateAAD(label)
        return cipher.iv + cipher.doFinal(record)
    }

    private fun open(sealed: ByteArray, label: ByteArray): ByteArray? {
        val key = key(make = false) ?: return null
        return try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, sealed, 0, IV))
            cipher.updateAAD(label)
            cipher.doFinal(sealed, IV, sealed.size - IV)
        } catch (_: Exception) {
            null
        }
    }

    override fun list(kind: String): List<ChatKeyBox.Entry> {
        val out = ArrayList<ChatKeyBox.Entry>()
        db.rawQuery(
            "select id, at, uploaded from records where kind = ? order by id", arrayOf(kind)
        ).use { c ->
            while (c.moveToNext()) out.add(ChatKeyBox.Entry(c.getInt(0), c.getLong(1), c.getInt(2) != 0))
        }
        return out
    }

    override fun remove(kind: String, id: Int) {
        db.delete("records", "kind = ? and id = ?", arrayOf(kind, id.toString()))
    }

    override fun setUploaded(kind: String, ids: Collection<Int>) {
        val row = ContentValues().apply { put("uploaded", 1) }
        for (id in ids) db.update("records", row, "kind = ? and id = ?", arrayOf(kind, id.toString()))
    }

    override fun clear() {
        write {
            db.delete("records", null, null)
            db.delete("named", null, null)
            db.delete("notes", null, null)
        }
        dataKey = null
    }

    /** A record is sealed for its own place, so one can't be swapped for another. */
    private fun label(kind: String, id: Int) = "$kind:$id".toByteArray(Charsets.UTF_8)
    private fun namedLabel(kind: String, name: String) = "$kind/$name".toByteArray(Charsets.UTF_8)

    /**
     * The store's key: opened with the Keystore, or made when there is
     * none and [make] says so. Null when it can't be opened (the file
     * came from another phone).
     */
    private fun key(make: Boolean): ByteArray? {
        dataKey?.let { return it }
        val sealed = note(BOX_KEY)
        if (sealed != null) {
            val opened = LocalSealer.open(sealed)?.let {
                try {
                    Base64.decode(it, Base64.NO_WRAP)
                } catch (_: Exception) {
                    null
                }
            }
            if (opened != null && opened.size == 32) {
                dataKey = opened
                return opened
            }
            return null
        }
        if (!make) return null
        val fresh = ByteArray(32).also { SecureRandom().nextBytes(it) }
        setNote(BOX_KEY, LocalSealer.seal(Base64.encodeToString(fresh, Base64.NO_WRAP)))
        dataKey = fresh
        return fresh
    }

    companion object {
        private const val FILE = "zt_chat_keys.db"
        private const val BOX_KEY = "box_key"
        private const val IV = 12
    }
}
