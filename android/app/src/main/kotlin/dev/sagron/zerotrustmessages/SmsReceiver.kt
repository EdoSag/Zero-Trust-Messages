package dev.sagron.zerotrustmessages

import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.IBinder
import android.provider.BlockedNumberContract
import android.provider.Telephony
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager

/**
 * A text arrived. Android hands it to the default Messages app only, which
 * must save it and tell the user. All of it happens here, in Android code,
 * so it works while ZT Messages is locked or closed: no account, no vault
 * and no network are involved.
 */
class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_DELIVER_ACTION) return
        val parts = try {
            Telephony.Sms.Intents.getMessagesFromIntent(intent)
        } catch (_: Exception) {
            null
        }
        if (parts == null || parts.isEmpty()) return
        val address = parts[0].displayOriginatingAddress ?: ""
        // A long text arrives in parts.
        val body = parts.joinToString("") { it.displayMessageBody ?: "" }
        val sentAt = parts[0].timestampMillis
        val subscription = intent.getIntExtra(
            SubscriptionManager.EXTRA_SUBSCRIPTION_INDEX,
            intent.getIntExtra("subscription", -1)
        )
        val pending = goAsync()
        val app = context.applicationContext
        Thread {
            try {
                // A number blocked on this phone (in ZT Phone or Android's
                // settings): the text is kept, marked read, and stays quiet.
                val blocked = isBlockedNumber(app, address)
                // A private conversation's text stays out of Android's
                // message store. It waits here, sealed, until the app is
                // unlocked, and its notification says nothing of who or
                // what. Should it fail to be kept, it is saved the
                // ordinary way: never lost.
                val owner = PrivateTexts.ownerOf(app, address)
                if (owner != null &&
                    PrivateTexts.received(app, owner, address, body, sentAt, subscription, read = blocked)
                ) {
                    if (!blocked) MessageNotifications.showPrivate(app)
                    return@Thread
                }
                // One of the user's own rules catches it, or its
                // conversation is marked as spam: kept like a blocked
                // number's text, read and quiet, and shown apart.
                val spam = !blocked &&
                    Spam.unwanted(app, address, body, SmsStore.threadIdFor(app, address))
                val quiet = blocked || spam
                val saved = SmsStore.insertReceived(app, address, body, sentAt, subscription, read = quiet)
                val threadId = saved?.let { SmsStore.threadIdOf(app, it) }
                    ?: SmsStore.threadIdFor(app, address)
                if (spam && threadId != null) Marks.set(app, Marks.SPAM, threadId, true)
                // A one-time code: copied from the notification with a
                // tap, and deleted a day later if the user asked for it.
                val code = Codes.find(body)
                if (code != null) {
                    saved?.lastPathSegment?.toLongOrNull()?.let { Codes.note(app, it) }
                }
                // Codes whose day has passed go now: there is no timer.
                Codes.sweep(app)
                if (!quiet) {
                    // A muted conversation gets the text without a notification.
                    if (threadId == null || !Marks.has(app, Marks.MUTED, threadId)) {
                        MessageNotifications.showReceived(app, threadId, address, body, code = code)
                    }
                }
            } finally {
                pending.finish()
            }
        }.start()
    }
}

/** A number blocked on this phone, in ZT Phone or in Android's settings. */
internal fun isBlockedNumber(context: Context, address: String): Boolean = try {
    address.isNotBlank() &&
        BlockedNumberContract.canCurrentUserBlockNumbers(context) &&
        BlockedNumberContract.isBlocked(context, address)
} catch (_: Exception) {
    false
}

/**
 * The network's notice that a picture or group message (MMS) waits for
 * this phone. Android hands it to the default Messages app only, which
 * must fetch the message and save it ([MmsIncoming]).
 */
class MmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.WAP_PUSH_DELIVER_ACTION) return
        val data = intent.getByteArrayExtra("data") ?: return
        val subscription = intent.getIntExtra(
            SubscriptionManager.EXTRA_SUBSCRIPTION_INDEX,
            intent.getIntExtra("subscription", -1)
        )
        val pending = goAsync()
        val app = context.applicationContext
        Thread {
            try {
                MmsIncoming.arrived(app, data, subscription)
            } finally {
                pending.finish()
            }
        }.start()
    }
}

/**
 * "Reply with a message" when declining a call: the Phone app asks the
 * default Messages app to send the text, without opening it. Required for
 * the default Messages app role.
 */
class HeadlessSmsSendService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == TelephonyManager.ACTION_RESPOND_VIA_MESSAGE) {
            val to = intent.data?.let { recipient(it) } ?: ""
            val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: ""
            val app = applicationContext
            Thread {
                try {
                    if (to.isNotEmpty() && text.isNotEmpty()) SmsSender.send(app, to, text)
                } finally {
                    stopSelf(startId)
                }
            }.start()
        } else {
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    companion object {
        /** The number in an sms:, smsto:, mms: or mmsto: link. */
        fun recipient(uri: Uri): String =
            Uri.decode((uri.encodedSchemeSpecificPart ?: "").substringBefore('?')).trim()
    }
}
