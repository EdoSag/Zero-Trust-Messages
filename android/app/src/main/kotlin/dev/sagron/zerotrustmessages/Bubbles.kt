package dev.sagron.zerotrustmessages

import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.content.Context
import android.content.Intent
import android.content.LocusId
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.provider.Settings

/**
 * Conversation bubbles (Android 11 and later), off until the user turns
 * them on in the app's settings. Each conversation that gets a
 * notification then gets a conversation shortcut (which Android needs for
 * a bubble, and which lists the person among the app's shortcuts) and a
 * bubble that opens [BubbleActivity]. Private conversations never get
 * either: their notifications name nobody.
 */
object Bubbles {
    private const val FILE = "zt_messages_bubbles"
    private const val KEY_ON = "on"
    private const val PREFIX = "thread-"

    /** Android 11 is the first to show bubbles to everyone. */
    val supported: Boolean get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R

    fun isOn(context: Context): Boolean = supported &&
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getBoolean(KEY_ON, false)

    /** Turning them off also takes the conversation shortcuts away. */
    fun set(context: Context, on: Boolean) {
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit().putBoolean(KEY_ON, on).apply()
        if (!on) forgetAll(context)
    }

    /**
     * What Android lets the app bubble: "all", "selected" (conversations
     * the user picked), "none", or "unsupported" before Android 11.
     */
    fun allowed(context: Context): String {
        if (!supported) return "unsupported"
        val nm = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return when (nm.bubblePreference) {
                NotificationManager.BUBBLE_PREFERENCE_ALL -> "all"
                NotificationManager.BUBBLE_PREFERENCE_SELECTED -> "selected"
                else -> "none"
            }
        }
        @Suppress("DEPRECATION")
        return if (nm.areBubblesAllowed()) "all" else "none"
    }

    /** Opens Android's bubble settings for the app. */
    fun openSettings(activity: Activity): Boolean {
        if (!supported) return false
        return try {
            activity.startActivity(
                Intent(Settings.ACTION_APP_NOTIFICATION_BUBBLE_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    fun shortcutId(threadId: Long): String = "$PREFIX$threadId"

    /**
     * Publishes the conversation's shortcut and gives back the bubble to
     * put on its notification, or null when bubbles are off or [threadId]
     * is unknown. [who] is the name the notification shows.
     */
    fun prepare(context: Context, threadId: Long?, address: String, who: String): Notification.BubbleMetadata? {
        if (threadId == null || threadId < 0 || !isOn(context)) return null
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
        val id = shortcutId(threadId)
        val icon = Icon.createWithResource(context, R.mipmap.ic_launcher)
        return try {
            val shortcut = ShortcutInfo.Builder(context, id)
                .setShortLabel(who.take(40).ifBlank { "ZT Messages" })
                .setLongLived(true)
                .setIcon(icon)
                .setPerson(Person.Builder().setName(who).setKey(id).build())
                .setLocusId(LocusId(id))
                .setIntent(
                    Intent(context, MainActivity::class.java)
                        .setAction(MainActivity.ACTION_OPEN_THREAD)
                        .putExtra(MessageNotifications.EXTRA_THREAD, threadId)
                        .putExtra(MessageNotifications.EXTRA_ADDRESS, address)
                )
                .build()
            context.getSystemService(ShortcutManager::class.java).pushDynamicShortcut(shortcut)
            val open = PendingIntent.getActivity(
                context,
                (threadId % 1000000).toInt() + 3000000,
                Intent(context, BubbleActivity::class.java)
                    .setAction(BubbleActivity.ACTION_BUBBLE)
                    // One bubble per conversation.
                    .setData(Uri.parse("ztmessages-bubble://thread/$threadId"))
                    .putExtra(MessageNotifications.EXTRA_THREAD, threadId)
                    .putExtra(MessageNotifications.EXTRA_ADDRESS, address),
                // Android needs a bubble's intent to be changeable.
                PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
            )
            Notification.BubbleMetadata.Builder(open, icon)
                .setDesiredHeight(640)
                .setAutoExpandBubble(false)
                .setSuppressNotification(false)
                .build()
        } catch (_: Exception) {
            // Android refused the shortcut (too many, or rate limited):
            // the notification goes without a bubble.
            null
        }
    }

    /** Takes the conversation shortcuts away (bubbles off, or signed out). */
    fun forgetAll(context: Context) {
        if (!supported) return
        try {
            val sm = context.getSystemService(ShortcutManager::class.java)
            val ours = sm.dynamicShortcuts.map { it.id }.filter { it.startsWith(PREFIX) }
            if (ours.isNotEmpty()) {
                sm.removeLongLivedShortcuts(ours)
                sm.removeDynamicShortcuts(ours)
            }
        } catch (_: Exception) {
        }
    }

    /** Takes away the shortcuts of conversations made private. */
    fun forgetPrivate(context: Context) {
        if (!supported) return
        try {
            val sm = context.getSystemService(ShortcutManager::class.java)
            val gone = sm.dynamicShortcuts.filter {
                it.id.startsWith(PREFIX) &&
                    PrivateTexts.isPrivate(
                        context,
                        it.intent?.getStringExtra(MessageNotifications.EXTRA_ADDRESS) ?: ""
                    )
            }.map { it.id }
            if (gone.isNotEmpty()) {
                sm.removeLongLivedShortcuts(gone)
                sm.removeDynamicShortcuts(gone)
            }
        } catch (_: Exception) {
        }
    }

    /** Takes one conversation's shortcut away (it was deleted, or made private). */
    fun forget(context: Context, threadId: Long) {
        if (!supported) return
        try {
            val sm = context.getSystemService(ShortcutManager::class.java)
            val ids = listOf(shortcutId(threadId))
            sm.removeLongLivedShortcuts(ids)
            sm.removeDynamicShortcuts(ids)
        } catch (_: Exception) {
        }
    }
}
