package dev.sagron.zerotrustmessages.chat

import java.security.SecureRandom
import java.util.Base64
import org.signal.libsignal.protocol.IdentityKeyPair
import org.signal.libsignal.protocol.ecc.ECKeyPair
import org.signal.libsignal.protocol.kem.KEMKeyPair
import org.signal.libsignal.protocol.kem.KEMKeyType
import org.signal.libsignal.protocol.state.KyberPreKeyRecord
import org.signal.libsignal.protocol.state.PreKeyRecord
import org.signal.libsignal.protocol.state.SignedPreKeyRecord
import org.signal.libsignal.protocol.util.KeyHelper

/**
 * This phone's keys for private chat (the Signal protocol, by Signal's
 * own library): made here, kept in [box], and never sent anywhere. Only
 * their public halves leave, as the maps these functions return; the app
 * has the account sign the identity key and publishes them.
 *
 * What a phone has:
 *  - an identity key, a registration number and a device number, for as
 *    long as private chat stays on;
 *  - a signed key and a post-quantum key that first messages are built
 *    on, replaced now and then ([rotate]);
 *  - one-time keys of both kinds, each used for one first message
 *    ([newPreKeys]).
 *
 * No Android in here, so the same code runs in the tests on a computer.
 */
class ChatKeys(
    private val box: ChatKeyBox,
    private val now: () -> Long = { System.currentTimeMillis() },
    private val random: SecureRandom = SecureRandom(),
) {
    /** The account these keys were made for, or null when there are none. */
    @Synchronized
    fun account(): String? = if (identity() != null) box.note(ACCOUNT) else null

    /**
     * Makes the keys for [account], and returns their public halves.
     * Keys already made for the same account are kept as they are; those
     * of another account, or ones that can't be opened any more (the app
     * was restored onto another phone), are forgotten first.
     */
    @Synchronized
    fun create(account: String): Map<String, Any?> {
        require(account.isNotEmpty()) { "no account" }
        if (box.note(ACCOUNT) == account) device()?.let { return it }
        return box.write {
            box.clear()
            val identity = IdentityKeyPair.generate()
            box.put(ChatKeyBox.IDENTITY, 0, identity.serialize(), now(), false)
            box.setNote(ACCOUNT, account)
            box.setNote(REGISTRATION, KeyHelper.generateRegistrationId(false).toString())
            box.setNote(DEVICE, (1 + random.nextInt(MAX_DEVICE)).toString())
            newLasting(identity)
            device() ?: error("the new keys can't be read back")
        }
    }

    /** The public halves of this phone's lasting keys, or null when it has none. */
    @Synchronized
    fun device(): Map<String, Any?>? {
        val identity = identity() ?: return null
        val account = box.note(ACCOUNT) ?: return null
        val deviceId = box.note(DEVICE)?.toIntOrNull() ?: return null
        val registrationId = box.note(REGISTRATION)?.toIntOrNull() ?: return null
        val signedId = box.note(SIGNED_NOW)?.toIntOrNull() ?: return null
        val lastId = box.note(LAST_NOW)?.toIntOrNull() ?: return null
        val signed = try {
            SignedPreKeyRecord(box.get(ChatKeyBox.SIGNED, signedId) ?: return null)
        } catch (_: Exception) {
            return null
        }
        val last = try {
            KyberPreKeyRecord(box.get(ChatKeyBox.LAST, lastId) ?: return null)
        } catch (_: Exception) {
            return null
        }
        return mapOf(
            "account" to account,
            "deviceId" to deviceId,
            "registrationId" to registrationId,
            "identityKey" to b64(identity.publicKey.serialize()),
            "signedPreKey" to mapOf(
                "id" to signed.id,
                "key" to b64(signed.keyPair.publicKey.serialize()),
                "sig" to b64(signed.signature),
                "at" to signed.timestamp,
            ),
            "kyberPreKey" to mapOf(
                "id" to last.id,
                "key" to b64(last.keyPair.publicKey.serialize()),
                "sig" to b64(last.signature),
                "at" to last.timestamp,
            ),
        )
    }

    /**
     * Another device number for this phone: the one it picked is taken
     * by another phone of the same account. Only before the keys are
     * published; the number is part of what the account signs.
     */
    @Synchronized
    fun newDeviceId(): Map<String, Any?> {
        val before = box.note(DEVICE)?.toIntOrNull()
        var next: Int
        do {
            next = 1 + random.nextInt(MAX_DEVICE)
        } while (next == before)
        box.setNote(DEVICE, next.toString())
        return device() ?: error("no chat keys")
    }

    /**
     * Replaces the signed key and the lasting post-quantum key. The ones
     * before stay for [KEEP_OLD_MS], for first messages already on their
     * way that were built on them.
     */
    @Synchronized
    fun rotate(): Map<String, Any?> {
        val identity = identity() ?: error("no chat keys")
        return box.write {
            newLasting(identity)
            val keepSigned = box.note(SIGNED_NOW)?.toIntOrNull()
            val keepLast = box.note(LAST_NOW)?.toIntOrNull()
            val old = now() - KEEP_OLD_MS
            for (e in box.list(ChatKeyBox.SIGNED)) {
                if (e.id != keepSigned && e.at < old) box.remove(ChatKeyBox.SIGNED, e.id)
            }
            for (e in box.list(ChatKeyBox.LAST)) {
                if (e.id != keepLast && e.at < old) box.remove(ChatKeyBox.LAST, e.id)
            }
            device() ?: error("the new keys can't be read back")
        }
    }

    /**
     * Makes [ec] and [kyber] new one-time keys and returns their public
     * halves, to publish. Ones made before that never reached the server
     * (the upload failed) are dropped first: nobody can have used them.
     */
    @Synchronized
    fun newPreKeys(ec: Int, kyber: Int): Map<String, Any?> {
        val identity = identity() ?: error("no chat keys")
        require(ec in 0..MAX_BATCH && kyber in 0..MAX_BATCH) { "too many keys at once" }
        return box.write {
            for (kind in listOf(ChatKeyBox.EC, ChatKeyBox.KYBER)) {
                for (e in box.list(kind)) if (!e.uploaded) box.remove(kind, e.id)
            }
            val time = now()
            val ecOut = ArrayList<Map<String, Any?>>(ec)
            repeat(ec) {
                val id = nextId(NEXT_EC)
                val record = PreKeyRecord(id, ECKeyPair.generate())
                box.put(ChatKeyBox.EC, id, record.serialize(), time, false)
                ecOut.add(mapOf("id" to id, "key" to b64(record.keyPair.publicKey.serialize())))
            }
            val kyberOut = ArrayList<Map<String, Any?>>(kyber)
            repeat(kyber) {
                val id = nextId(NEXT_KYBER)
                val record = kyberRecord(identity, id, time)
                box.put(ChatKeyBox.KYBER, id, record.serialize(), time, false)
                kyberOut.add(
                    mapOf(
                        "id" to id,
                        "key" to b64(record.keyPair.publicKey.serialize()),
                        "sig" to b64(record.signature),
                    )
                )
            }
            mapOf("ec" to ecOut, "kyber" to kyberOut)
        }
    }

    /** The server has these one-time keys now. */
    @Synchronized
    fun markUploaded(ec: Collection<Int>, kyber: Collection<Int>) {
        box.write {
            box.setUploaded(ChatKeyBox.EC, ec)
            box.setUploaded(ChatKeyBox.KYBER, kyber)
        }
    }

    /** Private chat was turned off on this phone: every key is forgotten. */
    @Synchronized
    fun reset() = box.clear()

    private fun identity(): IdentityKeyPair? = try {
        box.get(ChatKeyBox.IDENTITY, 0)?.let { IdentityKeyPair(it) }
    } catch (_: Exception) {
        null
    }

    /** A new signed key and a new lasting post-quantum key, made the current ones. */
    private fun newLasting(identity: IdentityKeyPair) {
        val time = now()
        val signedId = nextId(NEXT_SIGNED)
        val pair = ECKeyPair.generate()
        val signed = SignedPreKeyRecord(
            signedId, time, pair,
            identity.privateKey.calculateSignature(pair.publicKey.serialize()),
        )
        box.put(ChatKeyBox.SIGNED, signedId, signed.serialize(), time, false)
        box.setNote(SIGNED_NOW, signedId.toString())

        // One-time and lasting post-quantum keys are looked up by the same
        // number when a message arrives, so they share one count.
        val lastId = nextId(NEXT_KYBER)
        box.put(ChatKeyBox.LAST, lastId, kyberRecord(identity, lastId, time).serialize(), time, false)
        box.setNote(LAST_NOW, lastId.toString())
    }

    private fun kyberRecord(identity: IdentityKeyPair, id: Int, time: Long): KyberPreKeyRecord {
        val pair = KEMKeyPair.generate(KEMKeyType.KYBER_1024)
        return KyberPreKeyRecord(
            id, time, pair,
            identity.privateKey.calculateSignature(pair.publicKey.serialize()),
        )
    }

    /** The next id of a count kept in the note [name]: 1, 2, ... and round again after [MAX_ID]. */
    private fun nextId(name: String): Int {
        val last = box.note(name)?.toIntOrNull() ?: 0
        val next = if (last >= MAX_ID || last < 0) 1 else last + 1
        box.setNote(name, next.toString())
        return next
    }

    companion object {
        /** Signal's ids are 24 bits. */
        const val MAX_ID = 0xFFFFFF

        /** Signal's device numbers are 1 to 127. */
        const val MAX_DEVICE = 127
        const val MAX_BATCH = 100
        const val KEEP_OLD_MS = 60L * 24 * 60 * 60 * 1000

        private const val ACCOUNT = "account"
        private const val DEVICE = "device"
        private const val REGISTRATION = "registration"
        private const val SIGNED_NOW = "signed_now"
        private const val LAST_NOW = "last_now"
        private const val NEXT_SIGNED = "next_signed"
        private const val NEXT_KYBER = "next_kyber"
        private const val NEXT_EC = "next_ec"

        /** Keys travel as base64url without padding, like the rest of the account's keys. */
        fun b64(bytes: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
    }
}
