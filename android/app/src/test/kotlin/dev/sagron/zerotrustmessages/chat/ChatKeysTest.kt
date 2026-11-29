package dev.sagron.zerotrustmessages.chat

import java.util.Base64
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.signal.libsignal.protocol.IdentityKey
import org.signal.libsignal.protocol.IdentityKeyPair
import org.signal.libsignal.protocol.SessionBuilder
import org.signal.libsignal.protocol.SessionCipher
import org.signal.libsignal.protocol.SignalProtocolAddress
import org.signal.libsignal.protocol.ecc.ECPublicKey
import org.signal.libsignal.protocol.kem.KEMPublicKey
import org.signal.libsignal.protocol.message.CiphertextMessage
import org.signal.libsignal.protocol.message.PreKeySignalMessage
import org.signal.libsignal.protocol.message.SignalMessage
import org.signal.libsignal.protocol.state.KyberPreKeyRecord
import org.signal.libsignal.protocol.state.PreKeyBundle
import org.signal.libsignal.protocol.state.PreKeyRecord
import org.signal.libsignal.protocol.state.SignedPreKeyRecord
import org.signal.libsignal.protocol.state.impl.InMemorySignalProtocolStore
import org.signal.libsignal.protocol.util.KeyHelper

/**
 * The phone's chat keys, with Signal's real library (its computer build
 * comes along with the Android one, so these run without a phone).
 */
class ChatKeysTest {
    private var time = 1_800_000_000_000L
    private val box = MemoryChatKeyBox()
    private val keys = ChatKeys(box, now = { time })

    private fun bytes(text: Any?): ByteArray = Base64.getUrlDecoder().decode(text as String)

    @Suppress("UNCHECKED_CAST")
    private fun part(map: Map<String, Any?>, name: String) = map[name] as Map<String, Any?>

    @Suppress("UNCHECKED_CAST")
    private fun list(map: Map<String, Any?>, name: String) = map[name] as List<Map<String, Any?>>

    @Test
    fun aNewPhoneGetsEveryKeyInTheShapeTheServerAsksFor() {
        assertNull(keys.account())
        assertNull(keys.device())
        val d = keys.create("alice")

        assertEquals("alice", keys.account())
        assertEquals("alice", d["account"])
        assertTrue(d["deviceId"] as Int in 1..127)
        assertTrue(d["registrationId"] as Int in 1..16380)
        // The lengths the database checks (supabase/migrations): a public
        // key is 44 characters, a signature 86, a post-quantum key about 2092.
        val url = Regex("^[A-Za-z0-9_-]+$")
        val identityKey = d["identityKey"] as String
        assertEquals(44, identityKey.length)
        assertTrue(url.matches(identityKey))
        val signed = part(d, "signedPreKey")
        assertEquals(1, signed["id"])
        assertEquals(44, (signed["key"] as String).length)
        assertEquals(86, (signed["sig"] as String).length)
        assertEquals(time, signed["at"])
        val kyber = part(d, "kyberPreKey")
        assertEquals(1, kyber["id"])
        assertTrue((kyber["key"] as String).length in 2000..2200)
        assertTrue(url.matches(kyber["key"] as String))
        assertEquals(86, (kyber["sig"] as String).length)

        // Both are signed by the phone's identity key.
        val identity = IdentityKey(bytes(identityKey))
        assertTrue(identity.publicKey.verifySignature(bytes(signed["key"]), bytes(signed["sig"])))
        assertTrue(identity.publicKey.verifySignature(bytes(kyber["key"]), bytes(kyber["sig"])))
    }

    @Test
    fun theKeysStayForTheSameAccountAndGoForAnother() {
        val first = keys.create("alice")
        assertEquals(first, keys.create("alice"))
        assertEquals(first, keys.device())

        val other = keys.create("bob")
        assertEquals("bob", keys.account())
        assertNotEquals(first["identityKey"], other["identityKey"])
        assertEquals(1, part(other, "signedPreKey")["id"])

        keys.reset()
        assertNull(keys.account())
        assertNull(keys.device())
        assertTrue(box.list(ChatKeyBox.SIGNED).isEmpty())
    }

    @Test
    fun keysThatCanNoLongerBeOpenedAreMadeAgain() {
        val first = keys.create("alice")
        box.damaged = true
        assertNull(keys.device())
        assertNull(keys.account())
        val again = keys.create("alice")
        assertNotEquals(first["identityKey"], again["identityKey"])
        assertEquals(again, keys.device())
    }

    @Test
    fun oneTimeKeysCountOnAndNeverShareANumber() {
        val d = keys.create("alice")
        val identity = IdentityKey(bytes(d["identityKey"]))
        val first = keys.newPreKeys(3, 2)
        assertEquals(listOf(1, 2, 3), list(first, "ec").map { it["id"] })
        // Number 1 is the lasting post-quantum key.
        assertEquals(listOf(2, 3), list(first, "kyber").map { it["id"] })
        for (k in list(first, "ec")) {
            assertEquals(44, (k["key"] as String).length)
            assertNull(k["sig"])
        }
        for (k in list(first, "kyber")) {
            assertTrue(identity.publicKey.verifySignature(bytes(k["key"]), bytes(k["sig"])))
        }
        assertEquals(3, list(first, "ec").map { it["key"] }.toSet().size)

        // The server confirmed only the first two of each. The rest are
        // kept all the same: the answer may have been lost on the way
        // back, and then someone may already be writing with them.
        keys.markUploaded(listOf(1, 2), listOf(2))
        val second = keys.newPreKeys(2, 1)
        assertEquals(listOf(4, 5), list(second, "ec").map { it["id"] })
        assertEquals(listOf(4), list(second, "kyber").map { it["id"] })
        assertEquals(listOf(1, 2, 3, 4, 5), box.list(ChatKeyBox.EC).map { it.id })
        assertEquals(listOf(2, 3, 4), box.list(ChatKeyBox.KYBER).map { it.id })
        assertEquals(
            listOf(true, true, false, false, false), box.list(ChatKeyBox.EC).map { it.uploaded }
        )

        // At the next check-in the server lists number 3 after all (and a
        // number this phone never made, which is passed over).
        keys.markUploaded(listOf(3, 99), listOf(3))
        assertEquals(
            listOf(true, true, true, false, false), box.list(ChatKeyBox.EC).map { it.uploaded }
        )
        assertEquals(listOf(true, true, false), box.list(ChatKeyBox.KYBER).map { it.uploaded })

        // What is kept opens as the same key that was published.
        val kept = PreKeyRecord(box.get(ChatKeyBox.EC, 1)!!)
        assertEquals(list(first, "ec")[0]["key"], ChatKeys.b64(kept.keyPair.publicKey.serialize()))
    }

    @Test
    fun oneTimeKeysTheServerNeverConfirmedGoAfterSixtyDays() {
        keys.create("alice")
        keys.newPreKeys(2, 1)
        keys.markUploaded(listOf(1), emptyList())
        val day = 24L * 60 * 60 * 1000

        // A first message built on a key whose upload answer was lost can
        // still be read weeks later: the private half is there.
        time += 59 * day
        keys.newPreKeys(1, 0)
        assertEquals(listOf(1, 2, 3), box.list(ChatKeyBox.EC).map { it.id })
        assertNotNull(box.get(ChatKeyBox.KYBER, 2))

        // After 60 days the unconfirmed ones go; a confirmed one stays
        // until it is used.
        time += 2 * day
        keys.newPreKeys(0, 0)
        assertEquals(listOf(1, 3), box.list(ChatKeyBox.EC).map { it.id })
        assertTrue(box.list(ChatKeyBox.KYBER).isEmpty())
    }

    @Test
    fun unconfirmedOneTimeKeysDoNotPileUpWithoutEnd() {
        keys.create("alice")
        repeat(3) {
            time += 1000
            keys.newPreKeys(ChatKeys.MAX_BATCH, 0)
        }
        // 300 were made and none confirmed: the oldest 100 went when the
        // third hundred was made.
        assertEquals((101..300).toList(), box.list(ChatKeyBox.EC).map { it.id })
        keys.markUploaded((101..300).toList(), emptyList())
        time += 1000
        keys.newPreKeys(1, 0)
        assertEquals(201, box.list(ChatKeyBox.EC).size)
    }

    @Test
    fun theLastingKeysAreReplacedAndTheOldOnesKeptForAWhile() {
        val d = keys.create("alice")
        time += 7L * 24 * 60 * 60 * 1000
        val r = keys.rotate()
        assertEquals(d["identityKey"], r["identityKey"])
        assertEquals(d["deviceId"], r["deviceId"])
        assertEquals(2, part(r, "signedPreKey")["id"])
        assertEquals(time, part(r, "signedPreKey")["at"])
        assertEquals(2, part(r, "kyberPreKey")["id"])
        assertNotEquals(part(d, "signedPreKey")["key"], part(r, "signedPreKey")["key"])
        assertNotEquals(part(d, "kyberPreKey")["key"], part(r, "kyberPreKey")["key"])
        // A first message built on the old ones may still be on its way.
        assertEquals(listOf(1, 2), box.list(ChatKeyBox.SIGNED).map { it.id })
        assertEquals(listOf(1, 2), box.list(ChatKeyBox.LAST).map { it.id })

        // The phone is off for two months. Number 1 was replaced more than
        // 60 days ago and goes; number 2 was the listed one until this
        // moment, however long ago it was made, so it stays.
        time += 61L * 24 * 60 * 60 * 1000
        val later = keys.rotate()
        assertEquals(3, part(later, "signedPreKey")["id"])
        assertEquals(listOf(2, 3), box.list(ChatKeyBox.SIGNED).map { it.id })
        assertEquals(listOf(2, 3), box.list(ChatKeyBox.LAST).map { it.id })
        // What is published still carries the day number 3 was made.
        assertEquals(time, part(later, "signedPreKey")["at"])
        assertNotNull(SignedPreKeyRecord(box.get(ChatKeyBox.SIGNED, 2)!!))

        // 60 days after it was replaced, number 2 goes too.
        time += 61L * 24 * 60 * 60 * 1000
        keys.rotate()
        assertEquals(listOf(3, 4), box.list(ChatKeyBox.SIGNED).map { it.id })
        assertEquals(listOf(3, 4), box.list(ChatKeyBox.LAST).map { it.id })
    }

    @Test
    fun aTakenDeviceNumberIsSwappedForAnother() {
        val d = keys.create("alice")
        val next = keys.newDeviceId()
        assertNotEquals(d["deviceId"], next["deviceId"])
        assertTrue(next["deviceId"] as Int in 1..127)
        assertEquals(d["identityKey"], next["identityKey"])
    }

    /**
     * What the keys are for: someone who has only the published halves
     * writes a first message, and the phone that holds the private
     * halves reads it.
     */
    @Test
    fun aFirstMessageBuiltOnThePublishedKeysIsRead() {
        val d = keys.create("alice")
        val oneTime = keys.newPreKeys(1, 1)
        firstMessage(d, list(oneTime, "ec")[0], list(oneTime, "kyber")[0], "with one-time keys")
        // No one-time key left on the server: the lasting ones carry it.
        firstMessage(d, null, part(d, "kyberPreKey"), "with the lasting keys only")
    }

    private fun firstMessage(
        device: Map<String, Any?>,
        ec: Map<String, Any?>?,
        kyber: Map<String, Any?>,
        text: String,
    ) {
        val alice = SignalProtocolAddress("alice", device["deviceId"] as Int)
        val bob = SignalProtocolAddress("bob", 1)
        val signed = part(device, "signedPreKey")
        val bundle = PreKeyBundle(
            device["registrationId"] as Int,
            device["deviceId"] as Int,
            ec?.let { it["id"] as Int } ?: PreKeyBundle.NULL_PRE_KEY_ID,
            ec?.let { ECPublicKey(bytes(it["key"])) },
            signed["id"] as Int,
            ECPublicKey(bytes(signed["key"])),
            bytes(signed["sig"]),
            IdentityKey(bytes(device["identityKey"])),
            kyber["id"] as Int,
            KEMPublicKey(bytes(kyber["key"])),
            bytes(kyber["sig"]),
        )
        val bobStore = InMemorySignalProtocolStore(
            IdentityKeyPair.generate(), KeyHelper.generateRegistrationId(false)
        )
        SessionBuilder(bobStore, alice, bob).process(bundle)
        val sent = SessionCipher(bobStore, bob, alice).encrypt(text.toByteArray())
        assertEquals(CiphertextMessage.PREKEY_TYPE, sent.type)

        // Alice's side: Signal's store, filled from what the phone keeps.
        val aliceStore = InMemorySignalProtocolStore(
            IdentityKeyPair(box.get(ChatKeyBox.IDENTITY, 0)!!), device["registrationId"] as Int
        )
        for (e in box.list(ChatKeyBox.SIGNED)) {
            aliceStore.storeSignedPreKey(e.id, SignedPreKeyRecord(box.get(ChatKeyBox.SIGNED, e.id)!!))
        }
        for (kind in listOf(ChatKeyBox.LAST, ChatKeyBox.KYBER)) {
            for (e in box.list(kind)) {
                aliceStore.storeKyberPreKey(e.id, KyberPreKeyRecord(box.get(kind, e.id)!!))
            }
        }
        for (e in box.list(ChatKeyBox.EC)) {
            aliceStore.storePreKey(e.id, PreKeyRecord(box.get(ChatKeyBox.EC, e.id)!!))
        }
        val aliceCipher = SessionCipher(aliceStore, alice, bob)
        val read = aliceCipher.decrypt(PreKeySignalMessage(sent.serialize()))
        assertArrayEquals(text.toByteArray(), read)
        assertNotNull(aliceStore.loadSession(bob))
        if (ec != null) assertFalse(aliceStore.containsPreKey(ec["id"] as Int))

        // And back again, now without the first-message keys.
        val answer = aliceCipher.encrypt("got it".toByteArray())
        assertEquals(CiphertextMessage.WHISPER_TYPE, answer.type)
        assertArrayEquals(
            "got it".toByteArray(),
            SessionCipher(bobStore, bob, alice).decrypt(SignalMessage(answer.serialize())),
        )
    }
}
