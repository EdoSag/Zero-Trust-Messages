package dev.sagron.zerotrustmessages

import android.app.Activity
import android.app.PendingIntent
import android.app.role.RoleManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Telephony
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
    const val ACTION_DELIVERED = "dev.sagron.zerotrustmessages.SMS_DELIVERED"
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
     *
     * [sim] is the SIM to send from (its Android id). When it is -1 or no
     * longer in the phone, the text goes out from the SIM Android uses
     * for texts.
     */
    fun send(context: Context, address: String, body: String, sim: Int = -1): Boolean {
        val to = address.trim()
        if (to.isEmpty() || body.isEmpty()) return false
        val subscription =
            if (Sims.isActive(context, sim)) sim else SmsManager.getDefaultSmsSubscriptionId()
        val manager = manager(context, subscription)
        val isDefault = Roles.isDefaultSmsApp(context)
        // A delivery report is recorded on the saved text, so it is only
        // asked for when ZT Messages saves the text itself.
        val report = isDefault && LocalSettings.deliveryReports(context)
        val saved: Uri? =
            if (isDefault) SmsStore.insertSending(context, to, body, subscription, report)
            else null
        return try {
            val parts = manager.divideMessage(body)
            var sent: ArrayList<PendingIntent>? = null
            var delivered: ArrayList<PendingIntent?>? = null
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
                if (report) {
                    // The last part's report stands for the whole text.
                    // Android adds the report itself to the intent, which
                    // needs a changeable one; it names this app's own
                    // receiver, so no other app can redirect it.
                    val mutable = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
                    delivered = ArrayList(parts.size)
                    for (i in parts.indices) {
                        delivered.add(
                            if (i < parts.size - 1) null
                            else PendingIntent.getBroadcast(
                                context, 0,
                                Intent(context, SmsStatusReceiver::class.java)
                                    .setAction(ACTION_DELIVERED)
                                    .setData(saved),
                                PendingIntent.FLAG_UPDATE_CURRENT or mutable
                            )
                        )
                    }
                }
            }
            manager.sendMultipartTextMessage(to, null, parts, sent, delivered)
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
        if (intent.action == SmsSender.ACTION_DELIVERED) {
            delivered(context, intent)
            return
        }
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

    /** The network's delivery report: the text reached the other phone, is still on its way, or failed. */
    private fun delivered(context: Context, intent: Intent) {
        val message = intent.data ?: return
        val pdu = intent.getByteArrayExtra("pdu") ?: return
        val format = intent.getStringExtra("format")
        val status = try {
            val report = android.telephony.SmsMessage.createFromPdu(pdu, format) ?: return
            var raw = report.status
            // CDMA reports carry the status in the upper half of the number.
            if (format == android.telephony.SmsMessage.FORMAT_3GPP2) raw = raw shr 16
            when {
                raw < Telephony.Sms.STATUS_PENDING -> Telephony.Sms.STATUS_COMPLETE
                raw < Telephony.Sms.STATUS_FAILED -> Telephony.Sms.STATUS_PENDING
                else -> Telephony.Sms.STATUS_FAILED
            }
        } catch (_: Exception) {
            return
        }
        val pending = goAsync()
        Thread {
            try {
                SmsStore.setDeliveryStatus(context, message, status)
            } finally {
                pending.finish()
            }
        }.start()
    }
}
