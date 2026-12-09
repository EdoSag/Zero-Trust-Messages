package dev.sagron.zerotrustmessages

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.Toast
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput
import androidx.core.content.LocusIdCompat

/**
 * The notifications for texts: one per conversation, with Reply and Mark
 * as read. Built in Android code from Android's own message store, so they
 * work while ZT Messages is locked or closed.
 */
object MessageNotifications {
    private const val CHANNEL = "messages"
    private const val FAILED_CHANNEL = "not_sent"
    private const val MMS_ID = 7001
    private const val PRIVATE_ID = 7002
    private const val PRIVATE_NOT_SENT_ID = 7003
    private const val CHAT_ID = 7004
    const val ACTION_REPLY = "dev.sagron.zerotrustmessages.REPLY"
    const val ACTION_MARK_READ = "dev.sagron.zerotrustmessages.MARK_READ"
    const val ACTION_COPY_CODE = "dev.sagron.zerotrustmessages.COPY_CODE"
    const val EXTRA_CODE = "code"
    const val EXTRA_THREAD = "threadId"
    const val EXTRA_ADDRESS = "address"
    const val KEY_REPLY = "reply"

    /** The conversation on screen right now, which needs no notification. */
    @Volatile var visibleThread: Long? = null

    fun createChannels(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(
                CHANNEL,
                NativeStrings.get(context, "nativeMessagesChannel", R.string.messages_channel),
                NotificationManager.IMPORTANCE_HIGH
            ).apply { lockscreenVisibility = Notification.VISIBILITY_PRIVATE }
        )
        nm.createNotificationChannel(
            NotificationChannel(
                FAILED_CHANNEL,
                NativeStrings.get(context, "nativeNotSentChannel", R.string.not_sent_channel),
                NotificationManager.IMPORTANCE_HIGH
            )
        )
    }

    /** Whether the user would see a message notification at all. */
    fun ready(context: Context): Boolean {
        val nm = context.getSystemService(NotificationManager::class.java)
        if (!nm.areNotificationsEnabled()) return false
        return nm.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
    }

    /** One id per conversation, away from the fixed ids. */
    private fun idFor(threadId: Long): Int = 100000 + (threadId % 1000000).toInt()

    /**
     * Shows every unread message of the conversation, texts and picture
     * messages, each under who wrote it. [extra] is for a picture message
     * that just came in: should the store not list it, [body] is added
     * after the others. [code] is the one-time code in a text that just
     * came in: the notification then offers to copy it.
     */
    fun showReceived(
        context: Context,
        threadId: Long?,
        address: String,
        body: String,
        extra: Boolean = false,
        code: String? = null,
    ) {
        if (threadId != null && threadId == visibleThread) return
        // A picture message from a private conversation: no name either.
        if (PrivateTexts.isPrivate(context, address)) return showPrivate(context)
        createChannels(context)
        val name = Names.nameFor(context, address)
        val who = name ?: address.takeIf { it.isNotBlank() }
            ?: NativeStrings.get(context, "nativeUnknownSender", R.string.unknown_sender)
        val me = Person.Builder()
            .setName(NativeStrings.get(context, "nativeYou", R.string.you))
            .build()
        val sender = Person.Builder().setName(who).build()
        val style = NotificationCompat.MessagingStyle(me)
        // Every unread text of the conversation, so a second one doesn't
        // replace the first.
        val unread = if (threadId != null) {
            SmsStore.unreadOf(
                context, threadId, 8,
                NativeStrings.get(context, "nativePictureMessage", R.string.picture_message)
            )
        } else {
            emptyList()
        }
        for (one in unread) {
            // In a group, each message under its own writer.
            val by = if (one.from.isBlank() || one.from == address) {
                sender
            } else {
                Person.Builder().setName(Names.nameFor(context, one.from) ?: one.from).build()
            }
            style.addMessage(one.text, one.time, by)
        }
        if (unread.isEmpty() || (extra && unread.none { it.mms })) {
            style.addMessage(body, System.currentTimeMillis(), sender)
        }
        val id = if (threadId != null) idFor(threadId) else address.hashCode()
        val builder = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_message)
            .setStyle(style)
            .setContentTitle(who)
            .setContentText(body)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(openIntent(context, id, threadId, address))
            // On a locked phone set to hide sensitive content: no name, no text.
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(
                NotificationCompat.Builder(context, CHANNEL)
                    .setSmallIcon(R.drawable.ic_stat_message)
                    .setContentTitle(
                        NativeStrings.get(context, "nativeNewMessage", R.string.new_message)
                    )
                    .build()
            )
        if (threadId != null) {
            if (code != null) {
                // First, where a tap finds it. The code is in the text
                // above anyway; the button says which number is taken.
                builder.addAction(
                    NotificationCompat.Action.Builder(
                        0,
                        NativeStrings.format(context, "nativeCopyCode", R.string.copy_code, code),
                        action(context, ACTION_COPY_CODE, id, threadId, address, mutable = false, code = code)
                    )
                        .setShowsUserInterface(false)
                        .build()
                )
            }
            // A name like "MyBank" can't be texted back.
            if (address.any { it.isDigit() } && address.none { it.isLetter() }) {
                val input = RemoteInput.Builder(KEY_REPLY)
                    .setLabel(NativeStrings.get(context, "nativeReply", R.string.reply))
                    // The user's own short answers, one tap each.
                    .setChoices(
                        QuickReplies.get(context).take(QuickReplies.IN_NOTIFICATION)
                            .toTypedArray<CharSequence>()
                    )
                    .build()
                builder.addAction(
                    NotificationCompat.Action.Builder(
                        0, NativeStrings.get(context, "nativeReply", R.string.reply),
                        action(context, ACTION_REPLY, id, threadId, address, mutable = true)
                    )
                        .addRemoteInput(input)
                        .setAllowGeneratedReplies(false)
                        .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_REPLY)
                        .build()
                )
            }
            builder.addAction(
                NotificationCompat.Action.Builder(
                    0, NativeStrings.get(context, "nativeMarkAsRead", R.string.mark_as_read),
                    action(context, ACTION_MARK_READ, id, threadId, address, mutable = false)
                )
                    .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_MARK_AS_READ)
                    .setShowsUserInterface(false)
                    .build()
            )
            // Bubbles, when turned on: a conversation shortcut and a bubble.
            val bubble = Bubbles.prepare(context, threadId, address, who)
            if (bubble != null) {
                val shortcut = Bubbles.shortcutId(threadId)
                builder.setShortcutId(shortcut)
                    .setLocusId(LocusIdCompat(shortcut))
                    .setBubbleMetadata(NotificationCompat.BubbleMetadata.fromPlatform(bubble))
            }
        }
        notify(context, id, builder.build())
    }

    /**
     * A message didn't go out. [missed] is for a scheduled message whose
     * time passed while the phone was off: it wasn't tried at all.
     */
    fun showNotSent(context: Context, threadId: Long?, address: String, missed: Boolean = false) {
        if (PrivateTexts.isPrivate(context, address)) return showPrivateNotSent(context)
        createChannels(context)
        val who = Names.nameFor(context, address) ?: address
        val id = (if (threadId != null) idFor(threadId) else address.hashCode()) + 1000000
        val title =
            if (missed) NativeStrings.get(context, "nativeScheduledMissed", R.string.scheduled_missed)
            else NativeStrings.get(context, "nativeNotSent", R.string.not_sent)
        val text =
            if (missed) NativeStrings.format(context, "nativeScheduledMissedTo", R.string.scheduled_missed_to, who)
            else NativeStrings.format(context, "nativeNotSentTo", R.string.not_sent_to, who)
        notify(
            context, id,
            NotificationCompat.Builder(context, FAILED_CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_message)
                .setContentTitle(title)
                .setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                .setCategory(NotificationCompat.CATEGORY_ERROR)
                .setAutoCancel(true)
                .setContentIntent(openIntent(context, id, threadId, address))
                .build()
        )
    }

    /**
     * A picture message waits at the network and wasn't fetched (abroad,
     * no mobile data, a network error). Opening the conversation shows it
     * with a Download button.
     */
    fun showMmsWaiting(context: Context, threadId: Long?, address: String) {
        if (threadId != null && threadId == visibleThread) return
        if (PrivateTexts.isPrivate(context, address)) return showPrivate(context)
        createChannels(context)
        val who = Names.nameFor(context, address) ?: address.takeIf { it.isNotBlank() }
            ?: NativeStrings.get(context, "nativeUnknownSender", R.string.unknown_sender)
        val id = if (threadId != null) idFor(threadId) else MMS_ID
        notify(
            context, id,
            NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_message)
                .setContentTitle(who)
                .setContentText(
                    NativeStrings.get(context, "nativeMmsWaiting", R.string.mms_waiting)
                )
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(openIntent(context, id, threadId, address))
                // On a locked phone set to hide sensitive content: no name.
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setPublicVersion(
                    NotificationCompat.Builder(context, CHANNEL)
                        .setSmallIcon(R.drawable.ic_stat_message)
                        .setContentTitle(
                            NativeStrings.get(context, "nativeNewMessage", R.string.new_message)
                        )
                        .build()
                )
                .build()
        )
    }

    /** Set while the app shows the private conversations: a new text needs no notification. */
    @Volatile
    var privateVisible: Boolean = false

    /**
     * A message of a private conversation arrived. The notification
     * doesn't say who wrote or what: it only asks to open the app, which
     * shows the message once unlocked. No reply from here either.
     */
    fun showPrivate(context: Context) {
        if (privateVisible) return
        createChannels(context)
        notify(
            context, PRIVATE_ID,
            NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_message)
                .setContentTitle(
                    NativeStrings.get(context, "nativePrivateMessage", R.string.private_message)
                )
                .setContentText(
                    NativeStrings.get(context, "nativePrivateOpen", R.string.private_open)
                )
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(openPrivateIntent(context, PRIVATE_ID))
                .build()
        )
    }

    /** A message of a private conversation didn't go out. Nothing of it is shown. */
    fun showPrivateNotSent(context: Context) {
        createChannels(context)
        notify(
            context, PRIVATE_NOT_SENT_ID,
            NotificationCompat.Builder(context, FAILED_CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_message)
                .setContentTitle(
                    NativeStrings.get(context, "nativePrivateNotSent", R.string.private_not_sent)
                )
                .setContentText(
                    NativeStrings.get(context, "nativePrivateOpen", R.string.private_open)
                )
                .setCategory(NotificationCompat.CATEGORY_ERROR)
                .setAutoCancel(true)
                .setContentIntent(openPrivateIntent(context, PRIVATE_NOT_SENT_ID))
                .build()
        )
    }

    /**
     * A private chat message arrived (from another ZT user). Like a
     * private conversation's, the notification names nobody and shows
     * nothing of the message: it opens the private chats.
     */
    fun showChat(context: Context) {
        createChannels(context)
        notify(
            context, CHAT_ID,
            NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_message)
                .setContentTitle(
                    NativeStrings.get(context, "nativePrivateMessage", R.string.private_message)
                )
                .setContentText(
                    NativeStrings.get(context, "nativePrivateOpen", R.string.private_open)
                )
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setOnlyAlertOnce(false)
                .setContentIntent(
                    PendingIntent.getActivity(
                        context, CHAT_ID,
                        Intent(context, MainActivity::class.java)
                            .setAction(MainActivity.ACTION_OPEN_CHATS)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                )
                .build()
        )
    }

    /** The private chats were opened: their notification comes down. */
    fun cancelChat(context: Context) {
        context.getSystemService(NotificationManager::class.java).cancel(CHAT_ID)
    }

    /** The private conversations were opened: their notifications come down. */
    fun cancelPrivate(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.cancel(PRIVATE_ID)
        nm.cancel(PRIVATE_NOT_SENT_ID)
    }

    private fun openPrivateIntent(context: Context, id: Int): PendingIntent =
        PendingIntent.getActivity(
            context, id,
            Intent(context, MainActivity::class.java)
                .setAction(MainActivity.ACTION_OPEN_PRIVATE)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    /** Takes down a conversation's notifications: it was opened, read or answered. */
    fun cancel(context: Context, threadId: Long) {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.cancel(idFor(threadId))
        nm.cancel(idFor(threadId) + 1000000)
    }

    private fun notify(context: Context, id: Int, n: Notification) {
        try {
            context.getSystemService(NotificationManager::class.java).notify(id, n)
        } catch (_: SecurityException) {
            // Notifications turned off for ZT Messages.
        }
    }

    private fun openIntent(context: Context, id: Int, threadId: Long?, address: String): PendingIntent =
        PendingIntent.getActivity(
            context, id,
            Intent(context, MainActivity::class.java)
                .setAction(MainActivity.ACTION_OPEN_THREAD)
                .putExtra(EXTRA_THREAD, threadId ?: -1L)
                .putExtra(EXTRA_ADDRESS, address)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    private fun action(
        context: Context,
        action: String,
        id: Int,
        threadId: Long,
        address: String,
        mutable: Boolean,
        code: String? = null,
    ): PendingIntent {
        // The typed reply is added to the intent by Android, which needs a
        // changeable intent. It names this app's own receiver, so no other
        // app can redirect it.
        val flag = if (mutable && Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE
        else if (mutable) 0
        else PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getBroadcast(
            context, id,
            Intent(context, NotificationActionReceiver::class.java)
                .setAction(action)
                .putExtra(EXTRA_THREAD, threadId)
                .putExtra(EXTRA_ADDRESS, address)
                .apply { if (code != null) putExtra(EXTRA_CODE, code) },
            PendingIntent.FLAG_UPDATE_CURRENT or flag
        )
    }
}

/**
 * Reply, Mark as read and Copy code on a message notification. Not exported, so only
 * ZT Messages' own notifications reach it. Runs without opening the app,
 * so both work while it is locked.
 */
class NotificationActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val threadId = intent.getLongExtra(MessageNotifications.EXTRA_THREAD, -1L)
        if (threadId < 0) return
        val address = intent.getStringExtra(MessageNotifications.EXTRA_ADDRESS) ?: ""
        if (intent.action == MessageNotifications.ACTION_COPY_CODE) {
            val code = intent.getStringExtra(MessageNotifications.EXTRA_CODE) ?: return
            // Here, not on the other thread: the clipboard and the toast
            // belong to the main one.
            if (Codes.copy(context, code) && !Codes.saysCopied) {
                Toast.makeText(
                    context.applicationContext,
                    NativeStrings.get(context, "nativeCodeCopied", R.string.code_copied),
                    Toast.LENGTH_SHORT
                ).show()
            }
        }
        val reply = if (intent.action == MessageNotifications.ACTION_REPLY) {
            RemoteInput.getResultsFromIntent(intent)
                ?.getCharSequence(MessageNotifications.KEY_REPLY)?.toString()?.trim()
        } else {
            null
        }
        val pending = goAsync()
        val app = context.applicationContext
        Thread {
            try {
                if (!reply.isNullOrEmpty() && address.isNotBlank()) {
                    // From the SIM the conversation is on.
                    val sim = SmsStore.lastSimOf(app, threadId)
                    val people = SmsStore.addressesOf(app, threadId)
                    if (people.size > 1) {
                        // In a group the answer goes to everyone, not to its writer alone.
                        MmsOutgoing.send(app, people, reply, null, sim)
                    } else {
                        SmsSender.send(app, address, reply, sim)
                    }
                }
                SmsStore.markThreadRead(app, threadId)
                MessageNotifications.cancel(app, threadId)
            } finally {
                pending.finish()
            }
        }.start()
    }
}
