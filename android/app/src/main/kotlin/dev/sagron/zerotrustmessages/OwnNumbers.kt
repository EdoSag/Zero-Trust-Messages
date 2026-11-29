package dev.sagron.zerotrustmessages

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.telephony.SubscriptionInfo
import android.telephony.SubscriptionManager

/**
 * The phone's own numbers, one per SIM. A group message lists everyone
 * it went to, the phone itself among them; only by knowing its own number
 * can ZT Messages tell the group's other people from the phone, and put
 * the message in the right conversation.
 *
 * The number is read from the SIM. Many SIMs don't hold it, so the user
 * can type it instead. Either way it stays on this phone: it is never
 * uploaded, synced or shown to anyone.
 */
object OwnNumbers {
    private const val FILE = "zt_messages_own_numbers"
    private const val TYPED = "typed."

    private fun canRead(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.READ_PHONE_NUMBERS) ==
            PackageManager.PERMISSION_GRANTED

    /**
     * Each SIM in the phone with its number: the SIM's Android id, its
     * slot counted from 1, its name, the number ("" when not known), and
     * whether the number is what the SIM says (not typed by the user).
     */
    fun list(context: Context): List<Map<String, Any?>> {
        val typed = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        return sims(context).map {
            val told = fromSim(context, it)
            mapOf(
                "sim" to it.subscriptionId,
                "slot" to it.simSlotIndex + 1,
                "name" to (it.displayName?.toString() ?: ""),
                "number" to told.ifEmpty { typed.getString(TYPED + it.subscriptionId, "") ?: "" },
                "fromSim" to told.isNotEmpty(),
            )
        }
    }

    /** Keeps the number the user typed for a SIM that doesn't say its own. "" forgets it. */
    fun setTyped(context: Context, sim: Int, number: String) {
        val cleaned = number.trim()
        val edit = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
        if (cleaned.isEmpty()) edit.remove(TYPED + sim) else edit.putString(TYPED + sim, cleaned)
        edit.apply()
    }

    /**
     * The phone's own numbers as lookup keys (see [PhoneNumbers.lookupKey]). A
     * message that came in on [subscription] is matched against that
     * SIM's number alone when it is known, so the user's other SIM can
     * still be one of a group's people; otherwise against every SIM's.
     */
    fun keys(context: Context, subscription: Int): Set<String> {
        val all = list(context)
        val ofSim = all.filter { it["sim"] == subscription }.mapNotNull { key(it["number"]) }
        if (ofSim.isNotEmpty()) return ofSim.toSet()
        return all.mapNotNull { key(it["number"]) }.toSet()
    }

    private fun key(number: Any?): String? =
        (number as? String)?.let { PhoneNumbers.lookupKey(it) }?.takeIf { it.length >= 5 }

    private fun sims(context: Context): List<SubscriptionInfo> {
        if (context.checkSelfPermission(Manifest.permission.READ_PHONE_STATE) !=
            PackageManager.PERMISSION_GRANTED
        ) return emptyList()
        return try {
            val manager = context.getSystemService(SubscriptionManager::class.java)
            (manager?.activeSubscriptionInfoList ?: emptyList()).sortedBy { it.simSlotIndex }
        } catch (_: Exception) {
            emptyList()
        }
    }

    /** What the SIM, or the network through it, says its number is. "" when it doesn't say. */
    private fun fromSim(context: Context, sim: SubscriptionInfo): String {
        if (!canRead(context)) return ""
        val told = try {
            if (Build.VERSION.SDK_INT >= 33) {
                context.getSystemService(SubscriptionManager::class.java)
                    ?.getPhoneNumber(sim.subscriptionId)
            } else {
                @Suppress("DEPRECATION")
                sim.number
            }
        } catch (_: Exception) {
            null
        }
        val cleaned = told?.trim() ?: ""
        // A number has digits; some SIMs hold a row of question marks.
        return if (cleaned.count { it.isDigit() } >= 5) cleaned else ""
    }
}
