package dev.sagron.zerotrustmessages

import android.app.Activity
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * Messages written now, to go out later ("send tomorrow at 8").
 *
 * Android's message store has no place for a message that isn't sent
 * yet, so each one waits in the app's own storage on this phone,
 * encrypted with a key that never leaves Android's Keystore
 * ([LocalSealer]). It never leaves the phone before its time.
 *
 * An alarm sends it, in Android code, so it goes out while ZT Messages
 * is locked or closed, and alarms are set again after a restart.
 */
object ScheduledMessages {
    private const val FILE = "zt_messages_scheduled"
    private const val SENDING_FILE = "zt_messages_scheduled_sending"
    const val ACTION_DUE = "dev.sagron.zerotrustmessages.SCHEDULED_DUE"
    const val ACTION_ANSWER = "dev.sagron.zerotrustmessages.SCHEDULED_ANSWER"
    const val EXTRA_ID = "id"
    const val EXTRA_PARTS = "parts"

    /** Waiting for its time. */
    const val WAITING = "waiting"

    /** Its time passed while the phone was off: it waits for the user. */
    const val MISSED = "missed"

    /** It couldn't be handed to the phone at its time. */
    const val FAILED = "failed"

    /**
     * A message whose time passed longer ago than this (the phone was
     * off) isn't sent by itself any more: "on my way" hours late does
     * harm. It stays in its conversation, to send or delete.
     */
    const val LATEST_MS = 60 * 60 * 1000L

    private val lock = Any()

    /** Tells the open app that the list changed. */
    @Volatile var onChange: (() -> Unit)? = null

    class Entry(
        val id: String,
        val addresses: List<String>,
        val body: String,
        val at: Long,
        val sim: Int,
        val state: String,
    ) {
        fun with(at: Long = this.at, state: String = this.state) =
            Entry(id, addresses, body, at, sim, state)

        fun toJson(): String = JSONObject()
            .put("addresses", JSONArray(addresses))
            .put("body", body)
            .put("at", at)
            .put("sim", sim)
            .put("state", state)
            .toString()

        fun toMap(): Map<String, Any?> = mapOf(
            "id" to id,
            "addresses" to addresses,
            "body" to body,
            "at" to at,
            "sim" to sim,
            "state" to state,
        )
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    private fun parse(id: String, sealed: Any?): Entry? {
        val json = (sealed as? String)?.let { LocalSealer.open(it) } ?: return null
        return try {
            val o = JSONObject(json)
            val list = o.optJSONArray("addresses") ?: JSONArray()
            val addresses = (0 until list.length()).map { list.optString(it) }.filter { it.isNotBlank() }
            if (addresses.isEmpty()) return null
            Entry(
                id, addresses, o.optString("body"), o.optLong("at"), o.optInt("sim", -1),
                o.optString("state", WAITING)
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun read(context: Context, id: String): Entry? =
        parse(id, prefs(context).getString(id, null))

    private fun write(context: Context, entry: Entry) {
        prefs(context).edit().putString(entry.id, LocalSealer.seal(entry.toJson())).apply()
    }

    /** Every message not sent yet, the one that goes out first at the top. */
    fun list(context: Context): List<Map<String, Any?>> = synchronized(lock) {
        prefs(context).all.mapNotNull { (id, value) -> parse(id, value) }
            .sortedBy { it.at }
            .map { it.toMap() }
    }

    /**
     * Keeps [body] to send to [addresses] (one person, or a group) at
     * [at], from [sim]. Its id, or null when there is nothing to send or
     * nobody to send it to.
     */
    fun add(context: Context, addresses: List<String>, body: String, at: Long, sim: Int): String? {
        val to = addresses.map { it.trim() }.filter { it.isNotEmpty() }
        if (to.isEmpty() || body.isBlank()) return null
        val entry = Entry(UUID.randomUUID().toString(), to, body, at, sim, WAITING)
        synchronized(lock) { write(context, entry) }
        setAlarm(context, entry.id, at)
        onChange?.invoke()
        return entry.id
    }

    /** Another time for a message. It waits again, also after it was missed or failed. */
    fun setTime(context: Context, id: String, at: Long): Boolean {
        synchronized(lock) {
            val entry = read(context, id) ?: return false
            write(context, entry.with(at = at, state = WAITING))
        }
        setAlarm(context, id, at)
        onChange?.invoke()
        return true
    }

    /** The message won't be sent. */
    fun remove(context: Context, id: String): Boolean {
        val had = synchronized(lock) { take(context, id) } != null
        onChange?.invoke()
        return had
    }

    /**
     * A deleted conversation takes its waiting messages with it, so none
     * goes out later and brings the conversation back.
     */
    fun removeFor(context: Context, addresses: List<String>) {
        val people = keys(addresses)
        if (people.isEmpty()) return
        synchronized(lock) {
            for ((id, value) in prefs(context).all) {
                val entry = parse(id, value) ?: continue
                if (keys(entry.addresses) == people) take(context, id)
            }
        }
        onChange?.invoke()
    }

    /** The people of a conversation, however their numbers are spelled. */
    private fun keys(addresses: List<String>): Set<String> =
        addresses.map { PhoneNumbers.lookupKey(it).ifEmpty { it.trim() } }
            .filter { it.isNotEmpty() }.toSet()

    /** Sends a message now instead of at its time. False when it couldn't be handed to the phone; it is kept then. */
    fun sendNow(context: Context, id: String): Boolean {
        val entry = synchronized(lock) { take(context, id) } ?: return false
        val ok = send(context, entry, tell = false)
        onChange?.invoke()
        return ok
    }

    /** The alarm of a message went off. */
    fun due(context: Context, id: String) {
        val entry = synchronized(lock) {
            val waiting = read(context, id) ?: return
            // Sent by hand, or given another time, a moment ago.
            if (waiting.state != WAITING || waiting.at > System.currentTimeMillis() + 60_000) return
            if (System.currentTimeMillis() - waiting.at > LATEST_MS) {
                write(context, waiting.with(state = MISSED))
                null
            } else {
                take(context, id)
            }
        }
        if (entry == null) {
            val missed = read(context, id)
            if (missed != null) notSent(context, missed, missed = true)
        } else {
            send(context, entry, tell = true)
        }
        onChange?.invoke()
    }

    /**
     * Takes the message out of the list, so it can only be sent once
     * however many things ask for it at the same moment. Call inside
     * [lock].
     */
    private fun take(context: Context, id: String): Entry? {
        val entry = read(context, id)
        prefs(context).edit().remove(id).commit()
        alarms(context).cancel(alarmIntent(context, id))
        return entry
    }

    /**
     * Hands [entry] to the phone. When that fails it goes back into the
     * list as not sent, and with [tell] a notification says so.
     */
    private fun send(context: Context, entry: Entry, tell: Boolean): Boolean {
        // A text the default Messages app couldn't send can already be in
        // its conversation as "not sent", with its own way to try again.
        var kept = false
        // Whether Android will say here what became of the text (see [answered]).
        var watched = false
        val ok = try {
            if (entry.addresses.size > 1) {
                MmsOutgoing.send(context, entry.addresses, entry.body, null, entry.sim)
            } else {
                // Before it is handed over: the answer can come at once.
                synchronized(lock) { sending(context).edit().putString(entry.id, LocalSealer.seal(entry.toJson())).commit() }
                val handed = SmsSender.hand(
                    context, entry.addresses.first(), entry.body, entry.sim
                ) { part, parts ->
                    watched = true
                    answerIntent(context, entry.id, part, parts)
                }
                kept = handed == SmsSender.Handed.NO_BUT_KEPT
                handed == SmsSender.Handed.YES
            }
        } catch (_: Exception) {
            false
        }
        if (!ok || !watched) {
            synchronized(lock) { sending(context).edit().remove(entry.id).remove(goneKey(entry.id)).apply() }
        }
        if (ok) return true
        if (!kept) synchronized(lock) { write(context, entry.with(state = FAILED)) }
        if (tell) notSent(context, entry, missed = false)
        return false
    }

    /**
     * Android's answer for a text ZT Messages handed over while it wasn't
     * the default Messages app. Nothing of it was saved in a conversation
     * then, so a text that didn't go out after all (no signal, flight
     * mode) comes back into the list as not sent, with a notification.
     */
    fun answered(context: Context, id: String, sent: Boolean, parts: Int) {
        val failed = synchronized(lock) {
            val file = sending(context)
            val entry = parse(id, file.getString(id, null)) ?: return
            // A long text goes out in parts, each with its own answer, and
            // the answers can be handled in any order. So the text is only
            // let go once every part is known to have gone out.
            val gone = file.getInt(goneKey(id), 0) + 1
            if (sent && gone < parts) {
                file.edit().putInt(goneKey(id), gone).commit()
                return
            }
            file.edit().remove(id).remove(goneKey(id)).commit()
            if (sent) return
            write(context, entry.with(state = FAILED))
            entry
        }
        notSent(context, failed, missed = false)
        onChange?.invoke()
    }

    /** Where the number of parts that went out is kept, beside the text itself. */
    private fun goneKey(id: String) = "$id#gone"

    /** After a restart no answer is coming any more for texts handed over before it. */
    fun forgetSending(context: Context) {
        synchronized(lock) { sending(context).edit().clear().apply() }
    }

    /** Texts handed to the phone whose answer hasn't come yet, each sealed like the waiting ones. */
    private fun sending(context: Context) =
        context.applicationContext.getSharedPreferences(SENDING_FILE, Context.MODE_PRIVATE)

    private fun answerIntent(context: Context, id: String, part: Int, parts: Int): PendingIntent =
        PendingIntent.getBroadcast(
            context, part,
            Intent(context, ScheduledSendReceiver::class.java)
                .setAction(ACTION_ANSWER)
                .setData(
                    Uri.Builder().scheme("ztmessages").authority("sent")
                        .appendPath(id).appendPath(part.toString()).build()
                )
                .putExtra(EXTRA_ID, id)
                .putExtra(EXTRA_PARTS, parts),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    private fun notSent(context: Context, entry: Entry, missed: Boolean) {
        val threadId = try {
            SmsStore.threadIdFor(context, entry.addresses)
        } catch (_: Exception) {
            null
        }
        MessageNotifications.showNotSent(context, threadId, entry.addresses.first(), missed)
    }

    /**
     * After a restart Android has forgotten every alarm; after "Alarms &
     * reminders" is allowed, the waiting ones can be made exact. When
     * that access is taken away, Android stops the app and drops its
     * exact alarms without a word, so the alarms are also set again each
     * time the app opens. A message whose time passed meanwhile is looked
     * at right away.
     */
    fun rearmAll(context: Context) {
        val waiting = synchronized(lock) {
            prefs(context).all.mapNotNull { (id, value) -> parse(id, value) }
                .filter { it.state == WAITING }
        }
        for (entry in waiting) setAlarm(context, entry.id, entry.at)
    }

    /**
     * Whether messages can go out on the minute. Android 12 and later
     * need the "Alarms & reminders" special access for that, off by
     * default on Android 14 and later; without it a message can be a few
     * minutes late.
     */
    fun canBeExact(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms(context).canScheduleExactAlarms()

    /** Android's "Alarms & reminders" page for ZT Messages. False if there is none. */
    fun openExactSettings(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
        return try {
            context.startActivity(
                Intent(
                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                    Uri.parse("package:${context.packageName}")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun setAlarm(context: Context, id: String, at: Long) {
        val whenMs = maxOf(at, System.currentTimeMillis() + 1000)
        val intent = alarmIntent(context, id)
        if (canBeExact(context)) {
            try {
                alarms(context).setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMs, intent)
                return
            } catch (_: SecurityException) {
                // The access was taken away just now: the alarm below.
            }
        }
        // Not exact, but allowed while the phone sleeps: on time to a few
        // minutes, without the special access.
        alarms(context).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMs, intent)
    }

    /**
     * Each message's alarm is its own: the request code is a short hash
     * that two ids can share, so the id is in the intent's data as well,
     * which Android compares.
     */
    private fun alarmIntent(context: Context, id: String): PendingIntent = PendingIntent.getBroadcast(
        context, id.hashCode() and 0xffff,
        Intent(context, ScheduledSendReceiver::class.java)
            .setAction(ACTION_DUE)
            .setData(Uri.Builder().scheme("ztmessages").authority("scheduled").appendPath(id).build())
            .putExtra(EXTRA_ID, id),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)
}

/**
 * A scheduled message is due, Android says what became of one, or the
 * phone restarted. Not exported: the alarm and the answer come from ZT
 * Messages' own intents only, the rest from Android itself.
 */
class ScheduledSendReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val action = intent.action
        val id = intent.getStringExtra(ScheduledMessages.EXTRA_ID)
        val sent = resultCode == Activity.RESULT_OK
        val parts = intent.getIntExtra(ScheduledMessages.EXTRA_PARTS, 1)
        val pending = goAsync()
        Thread {
            try {
                when (action) {
                    ScheduledMessages.ACTION_DUE -> if (id != null) ScheduledMessages.due(app, id)
                    ScheduledMessages.ACTION_ANSWER ->
                        if (id != null) ScheduledMessages.answered(app, id, sent, parts)
                    // After a restart, an update, or "Alarms & reminders"
                    // being allowed (waiting messages become exact).
                    Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
                    AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED -> {
                        if (action == Intent.ACTION_BOOT_COMPLETED) ScheduledMessages.forgetSending(app)
                        ScheduledMessages.rearmAll(app)
                    }
                }
            } finally {
                pending.finish()
            }
        }.start()
    }
}
