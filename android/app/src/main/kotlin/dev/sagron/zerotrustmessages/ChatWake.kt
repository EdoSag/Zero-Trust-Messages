package dev.sagron.zerotrustmessages

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import org.json.JSONObject
import org.unifiedpush.android.connector.MessagingReceiver
import org.unifiedpush.android.connector.UnifiedPush
import java.net.HttpURLConnection
import java.net.URL

/**
 * Waking a closed app for private chat without Google's push service.
 *
 * - A check every 15 minutes or so (an inexact alarm, so Android groups
 *   it with others): it asks the server, with this phone's check secret
 *   and no account session, whether anything waits for this phone, and
 *   says so in a notification that names nobody. The answer is yes or
 *   no; the secret can't read or take anything.
 * - UnifiedPush, when the user has a distributor app (ntfy and others):
 *   the server sends an empty push when something is put on the relay
 *   for this phone, and the same notification shows at once.
 *
 * The notification is shown once until the app is opened again. A
 * receipt, "typing" and other notes are sent "quiet": they don't count
 * here. A new push address is handed to the server at once, with the
 * secret, even while the app is closed.
 */
object ChatWake {
    private const val PREFS = "zt_messages_chat_wake"
    private const val INSTANCE = "chat"
    private const val ALARM_ID = 7105

    /** The app is on the screen: it fetches and notifies by itself. */
    @Volatile
    var appOpen: Boolean = false

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Starts the checks: [url] and [key] are the server's public address and key. */
    fun start(context: Context, url: String, key: String, secret: String) {
        prefs(context).edit()
            .putString("url", url)
            .putString("key", key)
            .putString("secret", secret)
            .putBoolean("userOff", false)
            .apply()
        schedule(context)
    }

    /**
     * Stops the checks and UnifiedPush, and forgets the secret. [userOff]:
     * the user turned it off, so the app doesn't turn it on again.
     */
    fun stop(context: Context, userOff: Boolean) {
        alarms(context).cancel(alarmIntent(context))
        try {
            UnifiedPush.unregisterApp(context, INSTANCE)
        } catch (e: Exception) {
            // Not registered.
        }
        prefs(context).edit().clear().putBoolean("userOff", userOff).apply()
    }

    /** What the app needs to keep the server's row up to date. */
    fun state(context: Context): Map<String, Any?> {
        val p = prefs(context)
        return mapOf(
            "secret" to p.getString("secret", null),
            "userOff" to p.getBoolean("userOff", false),
            "endpoint" to p.getString("endpoint", null),
            "uploaded" to p.getString("uploaded", null),
        )
    }

    /** The server has [endpoint] (null: no push address) for this phone. */
    fun uploaded(context: Context, endpoint: String?) {
        prefs(context).edit().putString("uploaded", endpoint).apply()
    }

    fun on(context: Context): Boolean = prefs(context).getString("secret", null) != null

    /** The app was opened: the next waiting message notifies again. */
    fun seen(context: Context) {
        prefs(context).edit().putBoolean("told", false).apply()
    }

    /** Sets the alarm again (after a restart, or an update). */
    fun schedule(context: Context) {
        if (!on(context)) return
        alarms(context).setInexactRepeating(
            AlarmManager.ELAPSED_REALTIME,
            SystemClock.elapsedRealtime() + AlarmManager.INTERVAL_FIFTEEN_MINUTES,
            AlarmManager.INTERVAL_FIFTEEN_MINUTES,
            alarmIntent(context)
        )
    }

    private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)

    private fun alarmIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context, ALARM_ID,
            Intent(context, ChatWakeReceiver::class.java).setAction(ACTION_CHECK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    /**
     * Calls the server function [name] with this phone's secret and [args],
     * signed out (the server's public key only). Its answer, or null when
     * the call failed. Off the main thread.
     */
    private fun call(context: Context, name: String, args: JSONObject): String? {
        val p = prefs(context)
        val url = p.getString("url", null) ?: return null
        val key = p.getString("key", null) ?: return null
        val secret = p.getString("secret", null) ?: return null
        return try {
            val conn = URL("${url.trimEnd('/')}/rest/v1/rpc/$name")
                .openConnection() as HttpURLConnection
            conn.requestMethod = "POST"
            conn.connectTimeout = 15000
            conn.readTimeout = 15000
            conn.doOutput = true
            conn.setRequestProperty("apikey", key)
            conn.setRequestProperty("Authorization", "Bearer $key")
            conn.setRequestProperty("Content-Type", "application/json")
            conn.outputStream.use {
                it.write(args.put("p_check", secret).toString().toByteArray())
            }
            val ok = conn.responseCode == 200
            val text = if (ok) conn.inputStream.bufferedReader().use { it.readText() } else null
            conn.disconnect()
            text?.trim()
        } catch (e: Exception) {
            null
        }
    }

    /** Asks the server whether anything waits; notifies when it does. Off the main thread. */
    fun check(context: Context) {
        val p = prefs(context)
        if (appOpen || p.getBoolean("told", false)) return
        if (call(context, "zt_chat_waiting", JSONObject()) == "true") tell(context)
    }

    /**
     * Hands the server the push address the distributor gave last (or
     * none), when it doesn't have it yet: the app may be closed for days.
     */
    fun uploadEndpoint(context: Context) {
        val app = context.applicationContext
        Thread {
            synchronized(this) {
                val p = prefs(app)
                if (p.getString("secret", null) == null) return@Thread
                val endpoint = p.getString("endpoint", null)
                if (endpoint == p.getString("uploaded", null)) return@Thread
                val args = JSONObject().put("p_push_url", endpoint ?: JSONObject.NULL)
                if (call(app, "zt_chat_set_push", args) == "true") uploaded(app, endpoint)
            }
        }.start()
    }

    /** Something waits for this phone. */
    fun tell(context: Context) {
        if (appOpen) return
        val p = prefs(context)
        if (p.getBoolean("told", false)) return
        p.edit().putBoolean("told", true).apply()
        MessageNotifications.showChat(context)
    }

    // UnifiedPush ------------------------------------------------------------

    /** The distributor apps on the phone (package names). */
    fun distributors(context: Context): List<String> =
        try {
            UnifiedPush.getDistributors(context)
        } catch (e: Exception) {
            emptyList()
        }

    /** The distributor in use, if any. */
    fun distributor(context: Context): String? =
        try {
            UnifiedPush.getSavedDistributor(context)
        } catch (e: Exception) {
            null
        }

    /** Registers with [distributor]; its address arrives later (see [endpoint]). */
    fun register(context: Context, distributor: String) {
        UnifiedPush.saveDistributor(context, distributor)
        UnifiedPush.registerApp(context, INSTANCE)
    }

    fun unregister(context: Context) {
        try {
            UnifiedPush.unregisterApp(context, INSTANCE)
        } catch (e: Exception) {
            // Not registered.
        }
        prefs(context).edit().remove("endpoint").apply()
    }

    /** The push address the distributor gave, for the app to hand to the server. */
    fun endpoint(context: Context): String? = prefs(context).getString("endpoint", null)

    fun saveEndpoint(context: Context, endpoint: String?) {
        prefs(context).edit().putString("endpoint", endpoint).apply()
    }

    const val ACTION_CHECK = "dev.sagron.zerotrustmessages.CHAT_WAKE_CHECK"
}

/** The alarm, and restarts: checks once, or sets the alarm again. */
class ChatWakeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        if (intent.action != ChatWake.ACTION_CHECK) {
            ChatWake.schedule(app)
            return
        }
        val pending = goAsync()
        Thread {
            try {
                ChatWake.check(app)
            } finally {
                pending.finish()
            }
        }.start()
    }
}

/** UnifiedPush: a push means something waits; its content is never read. */
class ChatPushReceiver : MessagingReceiver() {
    override fun onMessage(context: Context, message: ByteArray, instance: String) {
        ChatWake.tell(context.applicationContext)
    }

    override fun onNewEndpoint(context: Context, endpoint: String, instance: String) {
        ChatWake.saveEndpoint(context.applicationContext, endpoint)
        ChatWake.uploadEndpoint(context)
    }

    override fun onRegistrationFailed(context: Context, instance: String) {
        ChatWake.saveEndpoint(context.applicationContext, null)
        ChatWake.uploadEndpoint(context)
    }

    override fun onUnregistered(context: Context, instance: String) {
        ChatWake.saveEndpoint(context.applicationContext, null)
        ChatWake.uploadEndpoint(context)
    }
}
