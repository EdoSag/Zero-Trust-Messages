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
    fun send(context: Context, address: String, body: String, sim: Int = -1): Boolean =
        hand(context, address, body, sim) == Handed.YES

    /** What became of a text given to [hand]. */
    enum class Handed {
        /** The phone took it. */
        YES,

        /** The phone didn't take it; it is in its conversation as "not sent", to try again from there. */
        NO_BUT_KEPT,

        /** The phone didn't take it, and it was saved nowhere. */
        NO,
    }

    /**
     * [send], also telling whether a text that didn't go out was kept in
     * its conversation.
     *
     * The phone can take a text and still fail to send it a moment later
     * (no signal, flight mode). As the default Messages app ZT Messages
     * hears of that through the text it saved. When it isn't, nothing is
     * saved here, and [unsaved] gives the intent Android answers each
     * part of the text with (the part's number, and how many parts
     * there are), for a caller that has to know.
     */
    fun hand(
        context: Context,
        address: String,
        body: String,
        sim: Int = -1,
        unsaved: ((Int, Int) -> PendingIntent)? = null,
    ): Handed {
        val to = address.trim()
        if (to.isEmpty() || body.isEmpty()) return Handed.NO
        val subscription =
            if (Sims.isActive(context, sim)) sim else SmsManager.getDefaultSmsSubscriptionId()
        val manager = manager(context, subscription)
        val isDefault = Roles.isDefaultSmsApp(context)
        // A text to a private conversation is never saved in Android's
        // message store, whichever way it was written: in the app, from
        // a scheduled message, or as an answer to a declined call. Only
        // as the default Messages app, though: otherwise Android saves
        // every sent text itself, and the app moves it out when it is
        // next unlocked.
        val owner = if (isDefault) PrivateTexts.ownerOf(context, to) else null
        if (owner != null) {
            val id = PrivateTexts.sending(context, owner, to, body, subscription)
            if (id != null) return handPrivate(context, manager, owner, id, to, body)
        }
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
            } else if (unsaved != null) {
                sent = ArrayList(parts.size)
                for (i in parts.indices) sent.add(unsaved(i, parts.size))
            }
            manager.sendMultipartTextMessage(to, null, parts, sent, delivered)
            Handed.YES
        } catch (_: Exception) {
            if (saved != null) {
                SmsStore.markFailed(context, saved)
                Handed.NO_BUT_KEPT
            } else {
                Handed.NO
            }
        }
    }

    /**
     * Hands over a text that [PrivateTexts] keeps. Android's answer for
     * each part goes to [PrivateSentReceiver].
     */
    private fun handPrivate(
        context: Context,
        manager: SmsManager,
        owner: String,
        id: String,
        to: String,
        body: String,
    ): Handed {
        // Before it is handed over: the answer can come at once.
        PrivateTexts.expect(context, id)
        return try {
            val parts = manager.divideMessage(body)
            val sent = ArrayList<PendingIntent>(parts.size)
            for (i in parts.indices) {
                sent.add(PrivateTexts.answerIntent(context, owner, id, i, parts.size))
            }
            manager.sendMultipartTextMessage(to, null, parts, sent, null)
            Handed.YES
        } catch (_: Exception) {
            // Kept in its conversation as "not sent". Whoever asked for it
            // says so; no notification on top.
            PrivateTexts.answered(context, owner, id, sent = false, parts = 1, tell = false)
            Handed.NO_BUT_KEPT
        }
    }

    /** Android's sender for one SIM, or for the SIM it uses for texts. */
    fun manager(context: Context, subscription: Int): SmsManager {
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

/** Turns the number in a network's delivery report into Android's saved status. */
object DeliveryStatus {
    /**
     * [raw] is what Android reads from the report. The two kinds of mobile
     * network write it differently:
     *
     * GSM (and LTE, 5G): below 32 the text arrived, below 64 the network
     * is still trying, anything above is a failure.
     *
     * CDMA ([cdma]): the upper half of the number holds an error class
     * (0 none, 2 temporary, 3 permanent) and a code. Without an error,
     * code 2 means delivered, 0 and 1 mean the network took the text and
     * is passing it on, and 3 means it was cancelled.
     */
    fun fromReport(raw: Int, cdma: Boolean): Int {
        if (!cdma) {
            return when {
                raw < Telephony.Sms.STATUS_PENDING -> Telephony.Sms.STATUS_COMPLETE
                raw < Telephony.Sms.STATUS_FAILED -> Telephony.Sms.STATUS_PENDING
                else -> Telephony.Sms.STATUS_FAILED
            }
        }
        val value = raw ushr 16
        val errorClass = (value shr 8) and 0xFF
        val code = value and 0xFF
        return when (errorClass) {
            0 -> when (code) {
                2 -> Telephony.Sms.STATUS_COMPLETE
                0, 1 -> Telephony.Sms.STATUS_PENDING
                else -> Telephony.Sms.STATUS_FAILED
            }
            // The network says it will try again.
            2 -> Telephony.Sms.STATUS_PENDING
            else -> Telephony.Sms.STATUS_FAILED
        }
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
            DeliveryStatus.fromReport(
                report.status, format == android.telephony.SmsMessage.FORMAT_3GPP2
            )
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
