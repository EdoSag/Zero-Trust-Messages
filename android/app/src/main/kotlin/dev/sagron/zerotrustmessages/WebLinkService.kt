package dev.sagron.zerotrustmessages

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * The web companion (messages.zerotrust.bz) shows and sends messages
 * through this phone. While a browser is using it, this service keeps the
 * app running, with a notification that says so, so the browser keeps
 * working when the phone is put down. It does no work itself: the app's
 * own code answers the browser, and stops this service when the last
 * browser tab is gone.
 *
 * Android lets an app start such a service only while it is on screen.
 * When a browser connects while the app is in the background, the start
 * is refused and nothing is shown; the browser still works for as long
 * as Android keeps the app running.
 */
class WebLinkService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val notification = notification(this)
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(
                    NOTIFICATION_ID, notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
            stopSelf()
        }
        // Not started again by Android after the app was closed: without
        // the unlocked app there is nothing to answer a browser with.
        return START_NOT_STICKY
    }

    companion object {
        private const val CHANNEL = "web_link"
        private const val NOTIFICATION_ID = 7301

        /** Starts or stops the service as browsers come and go. */
        fun browsers(context: Context, count: Int) {
            val app = context.applicationContext
            val intent = Intent(app, WebLinkService::class.java)
            try {
                if (count > 0) app.startForegroundService(intent) else app.stopService(intent)
            } catch (_: Exception) {
                // In the background: Android refuses the start.
            }
        }

        private fun notification(context: Context): Notification {
            val nm = context.getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    NativeStrings.get(context, "nativeWebLinkChannel", R.string.web_link_channel),
                    NotificationManager.IMPORTANCE_LOW
                )
            )
            val open = PendingIntent.getActivity(
                context, NOTIFICATION_ID,
                Intent(context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            return Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_message)
                .setContentTitle(
                    NativeStrings.get(context, "nativeWebLinkTitle", R.string.web_link_title)
                )
                .setContentText(
                    NativeStrings.get(context, "nativeWebLinkText", R.string.web_link_text)
                )
                .setContentIntent(open)
                .setOngoing(true)
                .build()
        }
    }
}
