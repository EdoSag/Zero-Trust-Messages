package dev.sagron.zerotrustmessages

import android.app.Activity
import android.app.PendingIntent
import android.app.role.RoleManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.telephony.SmsManager
import android.telephony.SubscriptionManager

object Roles {
    /** ZT Messages is the phone's default Messages app. */
    fun isDefaultSmsApp(context: Context): Boolean = try {
        context.getSystemService(RoleManager::class.java).isRoleHeld(RoleManager.ROLE_SMS)
    } catch (_: Exception) {
        false
    }
}

/** Sends texts over the mobile network. */
object SmsSender {
    const val ACTION_SENT = "dev.sagron.zerotrustmessages.SMS_SENT"
    const val EXTRA_LAST_PART = "lastPart"
    const val EXTRA_ADDRESS = "address"

    /**
     * Sends [body] to [address]. A long text goes out in parts and arrives
     * as one. False when it couldn't even be handed to the phone (no
     * permission, no SIM service, empty text).
     *
     * As the default Messages app, ZT Messages saves the text itself:
     * "sending" at once, then "sent" or "not sent" when the phone reports
     * back ([SmsStatusReceiver]). When it isn't the default app, Android
     * saves it.
     */
    fun send(context: Context, address: String, body: String): Boolean {
        val to = address.trim()
        if (to.isEmpty() || body.isEmpty()) return false
        val subscription = SmsManager.getDefaultSmsSubscriptionId()
        val manager = manager(context, subscription)
        val saved: Uri? =
            if (Roles.isDefaultSmsApp(context)) SmsStore.insertSending(context, to, body, subscription)
            else null
        return try {
            val parts = manager.divideMessage(body)
            var sent: ArrayList<PendingIntent>? = null
            if (saved != null) {
                sent = ArrayList(parts.size)
                for (i in parts.indices) {
                    sent.add(
                        PendingIntent.getBroadcast(
                            context, i,
                            Intent(context, SmsStatusReceiver::class.java)
                                .setAction(ACTION_SENT)
                                .setData(saved)
                                .putExtra(EXTRA_LAST_PART, i == parts.size - 1)
                                .putExtra(EXTRA_ADDRESS, to),
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                    )
                }
            }
            manager.sendMultipartTextMessage(to, null, parts, sent, null)
            true
        } catch (_: Exception) {
            if (saved != null) SmsStore.markFailed(context, saved)
            false
        }
    }

    private fun manager(context: Context, subscription: Int): SmsManager {
        val valid = subscription != SubscriptionManager.INVALID_SUBSCRIPTION_ID
        if (Build.VERSION.SDK_INT >= 31) {
            val base = context.getSystemService(SmsManager::class.java)
            return if (valid) base.createForSubscriptionId(subscription) else base
        }
        @Suppress("DEPRECATION")
        return if (valid) SmsManager.getSmsManagerForSubscriptionId(subscription)
        else SmsManager.getDefault()
    }
}

/**
 * The phone's answer to each part of a text ZT Messages sent: it went out,
 * or it didn't. The text's row in Android's message store is the intent's
 * data.
 */
class SmsStatusReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != SmsSender.ACTION_SENT) return
        val message = intent.data ?: return
        val ok = resultCode == Activity.RESULT_OK
        val last = intent.getBooleanExtra(SmsSender.EXTRA_LAST_PART, true)
        val address = intent.getStringExtra(SmsSender.EXTRA_ADDRESS) ?: ""
        val pending = goAsync()
        Thread {
            try {
                if (!ok) {
                    SmsStore.markFailed(context, message)
                    MessageNotifications.showNotSent(
                        context, SmsStore.threadIdOf(context, message), address
                    )
                } else if (last) {
                    SmsStore.markSent(context, message)
                }
            } finally {
                pending.finish()
            }
        }.start()
    }
}
