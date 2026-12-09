package dev.sagron.zerotrustmessages

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.telephony.SmsManager
import android.telephony.SubscriptionManager

/** The SIMs in the phone (physical and eSIM) that can send texts right now. */
object Sims {
    /**
     * Each SIM: its Android id, its slot counted from 1, the name the user
     * gave it in Android's settings, its carrier, and whether Android uses
     * it for texts by default. Empty without the phone permission.
     */
    fun list(context: Context): List<Map<String, Any?>> {
        if (context.checkSelfPermission(Manifest.permission.READ_PHONE_STATE) !=
            PackageManager.PERMISSION_GRANTED
        ) return emptyList()
        val default = SmsManager.getDefaultSmsSubscriptionId()
        return try {
            val manager = context.getSystemService(SubscriptionManager::class.java)
            (manager?.activeSubscriptionInfoList ?: emptyList())
                .sortedBy { it.simSlotIndex }
                .map {
                    mapOf(
                        "id" to it.subscriptionId,
                        "slot" to it.simSlotIndex + 1,
                        "name" to (it.displayName?.toString() ?: ""),
                        "carrier" to (it.carrierName?.toString() ?: ""),
                        "isDefault" to (it.subscriptionId == default),
                    )
                }
        } catch (_: Exception) {
            emptyList()
        }
    }

    /** Whether [subscription] is a SIM that is in the phone and on. */
    fun isActive(context: Context, subscription: Int): Boolean =
        subscription >= 0 && list(context).any { it["id"] == subscription }
}

/** Settings the Android side needs while the app is locked or closed. On this phone only. */
object LocalSettings {
    private const val FILE = "zt_messages_settings"
    private const val DELIVERY_REPORTS = "deliveryReports"
    private const val BACKUP = "backup"
    private const val WEB_LINK = "webLink"

    /**
     * The web companion: a browser signed in to the same account may show
     * and send messages through this phone. Off by default, and a choice
     * made on each phone.
     */
    fun webLink(context: Context): Boolean =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getBoolean(WEB_LINK, false)

    fun setWebLink(context: Context, on: Boolean) {
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
            .putBoolean(WEB_LINK, on).apply()
    }

    /** Ask the network to confirm that each text reached the other phone. Off by default. */
    fun deliveryReports(context: Context): Boolean =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getBoolean(DELIVERY_REPORTS, false)

    fun setDeliveryReports(context: Context, on: Boolean) {
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
            .putBoolean(DELIVERY_REPORTS, on).apply()
    }

    /**
     * The account this phone backs its texts up to, with the backup's own
     * id once it has one; empty while the backup is off (the default).
     * Kept per phone: turning the backup on is a choice made on each one.
     */
    fun backup(context: Context): String =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString(BACKUP, "") ?: ""

    fun setBackup(context: Context, value: String) {
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
            .putString(BACKUP, value).apply()
    }
}
