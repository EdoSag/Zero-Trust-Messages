package dev.sagron.zerotrustmessages.chat

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/**
 * Two phones talking through Signal's real library, each with nothing
 * but its own sealed store and what the list on the server would hand
 * out for the other.
 */
class ChatSessionsTest {
    private var time = 1_800_000_000_000L

    /** One phone: its store, its keys, its conversations, and what it published. */
    private inner class Phone(account: String) {
        val box = MemoryChatKeyBox()
        val keys = ChatKeys(box, now = { time })
        var sessions = ChatSessions(keys, box, now = { time })
        val device: Map<String, Any?> = keys.create(account)
        val published: Map<String, Any?> = keys.newPreKeys(3, 2)

        val account get() = device["account"] as String
        val deviceId get() = device["deviceId"] as Int
        val identityKey get() = device["identityKey"] as String

        /** What the list hands out for this phone, taking one-time key [n] of each kind (or none). */
        fun bundle(n: Int?): Map<String, Any?> {
            @Suppress("UNCHECKED_CAST")
            val ec = published["ec"] as List<Map<String, Any?>>
            @Suppress("UNCHECKED_CAST")
            val kyber = published["kyber"] as List<Map<String, Any?>>
            return mapOf(
                "registrationId" to device["registrationId"],
                "signedPreKey" to device["signedPreKey"],
                "kyberPreKey" to (if (n == null) device["kyberPreKey"] else kyber[n]),
                "prekey" to (if (n == null) null else ec[n]),
            )
        }

        /** The app was closed and opened again: only what is in the store is left. */
        fun restart() {
            sessions = ChatSessions(keys, box, now = { time })
        }
    }

    private fun Phone.sealFor(other: Phone, text: String) =
        sessions.encrypt(other.account, other.deviceId, other.identityKey, text.toByteArray())

    private fun Phone.openFrom(other: Phone, body: String) =
        String(sessions.decrypt(other.account, other.deviceId, other.identityKey, body))

    private fun problem(code: String, work: () -> Unit) {
        try {
            work()
            fail("expected $code")
        } catch (e: ChatSessions.Problem) {
            assertEquals(code, e.code)
        }
    }

    @Test
    fun aConversationStartsFromTheListAndGoesBothWays() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        assertFalse(bob.sessions.hasSession("alice", alice.deviceId))

        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        assertTrue(bob.sessions.hasSession("alice", alice.deviceId))
        assertEquals(listOf(alice.deviceId), bob.sessions.devices("alice"))

        val first = bob.sealFor(alice, "hello Alice")
        // A first message: it carries what Alice needs to start her side.
        assertEquals(3, java.util.Base64.getUrlDecoder().decode(first)[0].toInt())
        assertEquals("hello Alice", alice.openFrom(bob, first))
        assertTrue(alice.sessions.hasSession("bob", bob.deviceId))

        // The one-time keys it was built on are gone from Alice's phone;
        // the others, and the lasting ones, stay.
        assertNull(alice.box.get(ChatKeyBox.EC, 1))
        assertNotNull(alice.box.get(ChatKeyBox.EC, 2))
        assertNull(alice.box.get(ChatKeyBox.KYBER, 2))
        assertNotNull(alice.box.get(ChatKeyBox.KYBER, 3))
        assertNotNull(alice.box.get(ChatKeyBox.LAST, 1))

        val answer = alice.sealFor(bob, "hi Bob")
        assertEquals(2, java.util.Base64.getUrlDecoder().decode(answer)[0].toInt())
        assertEquals("hi Bob", bob.openFrom(alice, answer))
        // From now on Bob's messages are following ones too.
        val next = bob.sealFor(alice, "how are you?")
        assertEquals(2, java.util.Base64.getUrlDecoder().decode(next)[0].toInt())
        assertEquals("how are you?", alice.openFrom(bob, next))
    }

    @Test
    fun withoutOneTimeKeysTheLastingOnesCarryIt() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(null))
        assertEquals("all used up", alice.openFrom(bob, bob.sealFor(alice, "all used up")))
        // Nothing one-time was used, and the lasting key stays.
        assertEquals(3, alice.box.list(ChatKeyBox.EC).size)
        assertEquals(2, alice.box.list(ChatKeyBox.KYBER).size)
        assertNotNull(alice.box.get(ChatKeyBox.LAST, 1))
    }

    @Test
    fun conversationsOutliveTheApp() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        val first = bob.sealFor(alice, "one")
        bob.restart()
        val second = bob.sealFor(alice, "two")

        assertEquals("one", alice.openFrom(bob, first))
        alice.restart()
        assertEquals("two", alice.openFrom(bob, second))
        alice.restart()
        assertEquals("three", bob.openFrom(alice, alice.sealFor(bob, "three")))
    }

    @Test
    fun messagesOutOfOrderAreReadAndNoneTwice() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        val one = bob.sealFor(alice, "one")
        val two = bob.sealFor(alice, "two")
        val three = bob.sealFor(alice, "three")

        assertEquals("three", alice.openFrom(bob, three))
        assertEquals("one", alice.openFrom(bob, one))
        assertEquals("two", alice.openFrom(bob, two))
        problem(ChatSessions.DUPLICATE) { alice.openFrom(bob, two) }
        problem(ChatSessions.DUPLICATE) { alice.openFrom(bob, one) }
    }

    @Test
    fun aMessageFromAnotherKeyThanTheCheckedOneIsRefused() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        val mallory = Phone("mallory")
        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        val first = bob.sealFor(alice, "hello")

        // Alice was told Bob's phone holds another key: she doesn't read it,
        // and starts nothing.
        problem(ChatSessions.UNTRUSTED) {
            alice.sessions.decrypt("bob", bob.deviceId, mallory.identityKey, first)
        }
        assertFalse(alice.sessions.hasSession("bob", bob.deviceId))
        assertNotNull(alice.box.get(ChatKeyBox.EC, 1))
        // With the right key it opens.
        assertEquals("hello", alice.openFrom(bob, first))

        // Sealing for a phone whose key changed since is refused too.
        problem(ChatSessions.UNTRUSTED) {
            bob.sessions.encrypt("alice", alice.deviceId, mallory.identityKey, "x".toByteArray())
        }
    }

    @Test
    fun keysThatDontHoldStartNothing() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        val mallory = Phone("mallory")
        // Alice's keys, presented as signed by another identity.
        problem(ChatSessions.INVALID) {
            bob.sessions.start("alice", alice.deviceId, mallory.identityKey, alice.bundle(0))
        }
        assertFalse(bob.sessions.hasSession("alice", alice.deviceId))
        problem(ChatSessions.INVALID) {
            bob.sessions.start("alice", alice.deviceId, alice.identityKey, mapOf("registrationId" to 1))
        }
    }

    @Test
    fun withoutAConversationNothingIsSealedOrOpened() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        problem(ChatSessions.NO_SESSION) { bob.sealFor(alice, "x") }

        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        alice.openFrom(bob, bob.sealFor(alice, "first"))
        val following = alice.sealFor(bob, "answer")
        bob.sessions.drop("alice", alice.deviceId)
        assertFalse(bob.sessions.hasSession("alice", alice.deviceId))
        // A following message can't start a conversation.
        problem(ChatSessions.NO_SESSION) { bob.openFrom(alice, following) }
        problem(ChatSessions.INVALID) { alice.openFrom(bob, "not-a-message") }
        problem(ChatSessions.INVALID) { alice.openFrom(bob, "%%%") }
    }

    @Test
    fun aFirstMessageBuiltOnAKeyThatIsGoneSaysSo() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        val carol = Phone("carol")
        // Bob and Carol were both handed one-time key 1 (it can't happen
        // with the list, which hands each out once, but a restored phone
        // can lose keys it published).
        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        carol.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        alice.openFrom(bob, bob.sealFor(alice, "first"))
        problem(ChatSessions.UNKNOWN_KEY) { alice.openFrom(carol, carol.sealFor(alice, "too late")) }
    }

    @Test
    fun aPhoneWithoutKeysSaysSoAndTurningOffForgetsTheConversations() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        bob.keys.reset()
        assertFalse(bob.sessions.hasSession("alice", alice.deviceId))
        problem(ChatSessions.NO_KEYS) { bob.sealFor(alice, "x") }

        // Turned on again: a new identity, and conversations start over.
        val again = bob.keys.create("bob")
        assertNotEquals(bob.identityKey, again["identityKey"])
        assertTrue(bob.sessions.devices("alice").isEmpty())
    }

    @Test
    fun conversationsWithSeveralPhonesOfOnePerson() {
        val alice = Phone("alice")
        val tablet = Phone("alice")
        val bob = Phone("bob")
        if (tablet.deviceId == alice.deviceId) tablet.keys.newDeviceId()
        val tabletDevice = tablet.keys.device()!!["deviceId"] as Int
        val tabletKey = tablet.keys.device()!!["identityKey"] as String

        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        bob.sessions.start("alice", tabletDevice, tabletKey, tablet.bundle(0))
        assertEquals(listOf(alice.deviceId, tabletDevice).sorted(), bob.sessions.devices("alice").sorted())
        // Each phone opens only what was sealed for it.
        val forTablet = bob.sessions.encrypt("alice", tabletDevice, tabletKey, "tablet".toByteArray())
        val forPhone = bob.sealFor(alice, "phone")
        assertArrayEquals(
            "tablet".toByteArray(),
            tablet.sessions.decrypt("bob", bob.deviceId, bob.identityKey, forTablet),
        )
        assertEquals("phone", alice.openFrom(bob, forPhone))
        try {
            tablet.sessions.decrypt("bob", bob.deviceId, bob.identityKey, forPhone)
            fail("the tablet opened what was sealed for the phone")
        } catch (e: ChatSessions.Problem) {
            assertTrue(e.code in setOf(ChatSessions.INVALID, ChatSessions.UNKNOWN_KEY))
        }
    }

    @Test
    fun aMessageOpenedButNotYetStoredComesBackTheSame() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        val first = bob.sealFor(alice, "hello")
        fun open(id: Long?) = String(alice.sessions.decrypt("bob", bob.deviceId, bob.identityKey, first, id))

        assertEquals("hello", open(41))
        // Storing it failed; the relay hands it over again, under its number.
        assertEquals("hello", open(41))
        alice.restart()
        assertEquals("hello", open(41))
        // The same message under another number, or none, is a replay.
        problem(ChatSessions.DUPLICATE) { open(42) }
        problem(ChatSessions.DUPLICATE) { open(null) }
        // Only from the phone it came from.
        problem(ChatSessions.INVALID) {
            alice.sessions.decrypt("mallory", 1, bob.identityKey, first, 41)
        }

        // Stored: what was kept goes.
        alice.sessions.forgetOpened(listOf(41L))
        assertTrue(alice.box.names(ChatKeyBox.OPENED, "").isEmpty())
        problem(ChatSessions.DUPLICATE) { open(41) }
    }

    @Test
    fun keptMessagesNobodyConfirmedGoAfterThirtyDays() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        val one = bob.sealFor(alice, "one")
        val two = bob.sealFor(alice, "two")
        alice.sessions.decrypt("bob", bob.deviceId, bob.identityKey, one, 1)
        time += ChatSessions.KEEP_OPENED_MS + 1
        alice.sessions.decrypt("bob", bob.deviceId, bob.identityKey, two, 2)
        assertEquals(listOf("2"), alice.box.names(ChatKeyBox.OPENED, ""))
    }

    @Test
    fun aStoreThatFailsIsNotTheMessagesFault() {
        val alice = Phone("alice")
        val bob = Phone("bob")
        bob.sessions.start("alice", alice.deviceId, alice.identityKey, alice.bundle(0))
        val first = bob.sealFor(alice, "hello")

        // The conversation can't be saved: the message isn't called
        // unopenable, and nothing it used up is gone.
        alice.box.failing = ChatKeyBox.SESSION
        try {
            alice.sessions.decrypt("bob", bob.deviceId, bob.identityKey, first, 7)
            fail("opened without saving the conversation")
        } catch (e: ChatSessions.Problem) {
            fail("called ${e.code}, but the store failed")
        } catch (e: Exception) {
            // Comes again later.
        }
        assertFalse(alice.sessions.hasSession("bob", bob.deviceId))
        assertNotNull(alice.box.get(ChatKeyBox.EC, 1))
        assertTrue(alice.box.names(ChatKeyBox.OPENED, "").isEmpty())

        alice.box.failing = null
        assertEquals("hello", String(alice.sessions.decrypt("bob", bob.deviceId, bob.identityKey, first, 7)))
    }
}
