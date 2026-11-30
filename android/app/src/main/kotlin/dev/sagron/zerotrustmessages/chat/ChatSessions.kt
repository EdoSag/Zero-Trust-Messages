package dev.sagron.zerotrustmessages.chat

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.util.Base64
import org.signal.libsignal.protocol.DuplicateMessageException
import org.signal.libsignal.protocol.IdentityKey
import org.signal.libsignal.protocol.InvalidKeyException
import org.signal.libsignal.protocol.InvalidKeyIdException
import org.signal.libsignal.protocol.InvalidMacException
import org.signal.libsignal.protocol.InvalidMessageException
import org.signal.libsignal.protocol.InvalidSessionException
import org.signal.libsignal.protocol.InvalidVersionException
import org.signal.libsignal.protocol.LegacyMessageException
import org.signal.libsignal.protocol.NoSessionException
import org.signal.libsignal.protocol.ReusedBaseKeyException
import org.signal.libsignal.protocol.SessionBuilder
import org.signal.libsignal.protocol.SessionCipher
import org.signal.libsignal.protocol.SignalProtocolAddress
import org.signal.libsignal.protocol.UntrustedIdentityException
import org.signal.libsignal.protocol.ecc.ECPublicKey
import org.signal.libsignal.protocol.kem.KEMPublicKey
import org.signal.libsignal.protocol.message.CiphertextMessage
import org.signal.libsignal.protocol.message.PreKeySignalMessage
import org.signal.libsignal.protocol.message.SignalMessage
import org.signal.libsignal.protocol.state.KyberPreKeyRecord
import org.signal.libsignal.protocol.state.PreKeyBundle
import org.signal.libsignal.protocol.state.PreKeyRecord
import org.signal.libsignal.protocol.state.SessionRecord
import org.signal.libsignal.protocol.state.SignedPreKeyRecord
import org.signal.libsignal.protocol.state.impl.InMemorySignalProtocolStore

/**
 * Sealing and opening messages, phone to phone, with Signal's library:
 * one running conversation (a "session") with each phone of a person,
 * kept in the same sealed store as the keys.
 *
 * Who a phone belongs to is not decided here. The app checks that the
 * person's account signed a phone's identity key, and passes that key in
 * with every call; a message whose sender doesn't hold it is refused
 * ([Problem] "untrusted"). A conversation is never built on a key the
 * app didn't hand in.
 *
 * A sealed message travels as base64url: one byte for its kind (a first
 * message, which carries what is needed to start the conversation, or a
 * following one), then Signal's own bytes.
 *
 * No Android in here, so the same code runs in the tests on a computer.
 */
class ChatSessions(
    private val keys: ChatKeys,
    private val box: ChatKeyBox,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /** Why a message couldn't be sealed or opened. [code] is what the app sees. */
    class Problem(val code: String, message: String, cause: Throwable? = null) :
        Exception(message, cause)

    /** Whether a conversation with that phone is running here. */
    fun hasSession(user: String, device: Int): Boolean = synchronized(keys) {
        box.getNamed(ChatKeyBox.SESSION, name(user, device)) != null
    }

    /** The phones of [user] this phone has a conversation with. */
    fun devices(user: String): List<Int> = synchronized(keys) {
        box.names(ChatKeyBox.SESSION, "$user.").mapNotNull { it.substringAfterLast('.').toIntOrNull() }
    }

    /**
     * Starts the conversation with a phone of [user] from the keys the
     * list handed out for it ([bundle]: registrationId, signedPreKey and
     * kyberPreKey {id, key, sig}, prekey {id, key} or null). Its identity
     * key is [identityKey], which the app has checked. A conversation that
     * was there is replaced.
     */
    fun start(user: String, device: Int, identityKey: String, bundle: Map<String, Any?>) =
        synchronized(keys) {
            val own = own()
            val remote = SignalProtocolAddress(user, device)
            val store = Store(own)
            val identity = identity(identityKey)
            store.saveIdentity(remote, identity)
            val signed = part(bundle, "signedPreKey")
            val kyber = part(bundle, "kyberPreKey")
            val pre = bundle["prekey"] as? Map<*, *>
            val preKey = try {
                PreKeyBundle(
                    (bundle["registrationId"] as Number).toInt(),
                    device,
                    pre?.let { (it["id"] as Number).toInt() } ?: PreKeyBundle.NULL_PRE_KEY_ID,
                    pre?.let { ECPublicKey(bytes(it["key"])) },
                    (signed["id"] as Number).toInt(),
                    ECPublicKey(bytes(signed["key"])),
                    bytes(signed["sig"]),
                    identity,
                    (kyber["id"] as Number).toInt(),
                    KEMPublicKey(bytes(kyber["key"])),
                    bytes(kyber["sig"]),
                )
            } catch (e: Exception) {
                throw Problem(INVALID, "the keys handed out can't be read", e)
            }
            box.write {
                box.removeNamed(ChatKeyBox.SESSION, name(user, device))
                try {
                    SessionBuilder(store, remote, own.local).process(preKey)
                } catch (e: UntrustedIdentityException) {
                    throw Problem(UNTRUSTED, "not the phone's key", e)
                } catch (e: Exception) {
                    // A signature that doesn't hold, or keys of the wrong shape.
                    throw Problem(INVALID, "the keys handed out don't hold", e)
                }
            }
        }

    /** Seals [plain] for that phone. Needs a running conversation ([start]). */
    fun encrypt(user: String, device: Int, identityKey: String, plain: ByteArray): String =
        synchronized(keys) {
            val own = own()
            val remote = SignalProtocolAddress(user, device)
            if (box.getNamed(ChatKeyBox.SESSION, name(user, device)) == null) {
                throw Problem(NO_SESSION, "no conversation with that phone")
            }
            val store = Store(own)
            store.saveIdentity(remote, identity(identityKey))
            box.write {
                val sealed = try {
                    SessionCipher(store, own.local, remote).encrypt(plain)
                } catch (e: UntrustedIdentityException) {
                    // The conversation was built with another key than the
                    // one the account signs now: it is no use any more.
                    throw Problem(UNTRUSTED, "the phone's key changed", e)
                } catch (e: NoSessionException) {
                    throw Problem(NO_SESSION, "no conversation with that phone", e)
                }
                b64(byteArrayOf(sealed.type.toByte()) + sealed.serialize())
            }
        }

    /**
     * Opens a message from a phone of [user], whose identity key the app
     * checked ([identityKey]). A first message starts the conversation
     * here and uses up the one-time keys it was built on.
     *
     * Opening moves the conversation on, so the same message can't be
     * opened twice. When the relay's number for it is given ([messageId]),
     * what was opened is kept (sealed, with the conversation's change)
     * until the app says it stored it ([forgetOpened]): if storing failed,
     * the message comes again and the kept text is handed back.
     */
    fun decrypt(user: String, device: Int, identityKey: String, body: String, messageId: Long? = null): ByteArray =
        synchronized(keys) {
            val own = own()
            val kept = messageId?.let { box.getNamed(ChatKeyBox.OPENED, it.toString()) }?.let(::readOpened)
            if (kept != null) {
                if (kept.from != name(user, device)) throw Problem(INVALID, "not from that phone")
                return@synchronized kept.plain
            }
            val remote = SignalProtocolAddress(user, device)
            val raw = try {
                Base64.getUrlDecoder().decode(body)
            } catch (e: IllegalArgumentException) {
                throw Problem(INVALID, "not a sealed message", e)
            }
            if (raw.size < 2) throw Problem(INVALID, "not a sealed message")
            val store = Store(own)
            store.saveIdentity(remote, identity(identityKey))
            val cipher = SessionCipher(store, own.local, remote)
            val rest = raw.copyOfRange(1, raw.size)
            box.write {
                val plain = try {
                    when (raw[0].toInt()) {
                        CiphertextMessage.PREKEY_TYPE -> cipher.decrypt(PreKeySignalMessage(rest))
                        CiphertextMessage.WHISPER_TYPE -> cipher.decrypt(SignalMessage(rest))
                        else -> throw Problem(INVALID, "not a sealed message")
                    }
                } catch (e: Problem) {
                    throw e
                } catch (e: UntrustedIdentityException) {
                    throw Problem(UNTRUSTED, "not from that phone's key", e)
                } catch (e: DuplicateMessageException) {
                    throw Problem(DUPLICATE, "opened before", e)
                } catch (e: ReusedBaseKeyException) {
                    // The same first message again, on the lasting key.
                    throw Problem(DUPLICATE, "opened before", e)
                } catch (e: NoSessionException) {
                    throw Problem(NO_SESSION, "no conversation with that phone", e)
                } catch (e: InvalidKeyIdException) {
                    // Built on a key this phone doesn't have (any more).
                    throw Problem(UNKNOWN_KEY, "built on a key that is gone", e)
                } catch (e: InvalidMessageException) {
                    throw Problem(INVALID, "can't be opened", e)
                } catch (e: InvalidKeyException) {
                    throw Problem(INVALID, "can't be opened", e)
                } catch (e: InvalidMacException) {
                    throw Problem(INVALID, "can't be opened", e)
                } catch (e: InvalidVersionException) {
                    throw Problem(INVALID, "can't be opened", e)
                } catch (e: LegacyMessageException) {
                    throw Problem(INVALID, "can't be opened", e)
                } catch (e: InvalidSessionException) {
                    throw Problem(INVALID, "can't be opened", e)
                }
                // Anything else (the store failing to read or seal) is not
                // the message's fault: nothing is kept, and it comes again.
                if (messageId != null) {
                    keep(messageId, name(user, device), plain)
                }
                plain
            }
        }

    /** The app stored these messages: what was kept for them goes. */
    fun forgetOpened(messageIds: Collection<Long>) = synchronized(keys) {
        box.write {
            for (id in messageIds) box.removeNamed(ChatKeyBox.OPENED, id.toString())
        }
    }

    private class Opened(val at: Long, val from: String, val plain: ByteArray)

    private fun keep(messageId: Long, from: String, plain: ByteArray) {
        val time = now()
        // What the app never confirmed (the relay deleted the message
        // another way) doesn't stay for ever.
        for (other in box.names(ChatKeyBox.OPENED, "")) {
            val old = box.getNamed(ChatKeyBox.OPENED, other)?.let(::readOpened)
            if (old == null || old.at < time - KEEP_OPENED_MS) box.removeNamed(ChatKeyBox.OPENED, other)
        }
        val bytes = ByteArrayOutputStream()
        DataOutputStream(bytes).use {
            it.writeLong(time)
            it.writeUTF(from)
            it.write(plain)
        }
        box.putNamed(ChatKeyBox.OPENED, messageId.toString(), bytes.toByteArray())
    }

    private fun readOpened(record: ByteArray): Opened? = try {
        DataInputStream(ByteArrayInputStream(record)).use {
            val at = it.readLong()
            val from = it.readUTF()
            Opened(at, from, it.readBytes())
        }
    } catch (e: Exception) {
        null
    }

    /** Forgets the conversation with that phone (it is gone, or was set up again). */
    fun drop(user: String, device: Int) = synchronized(keys) {
        box.removeNamed(ChatKeyBox.SESSION, name(user, device))
    }

    private fun own(): Own {
        val own = keys.own() ?: throw Problem(NO_KEYS, "private chat is off on this phone")
        return Own(own, SignalProtocolAddress(own.account, own.deviceId))
    }

    private class Own(val keys: ChatKeys.Own, val local: SignalProtocolAddress)

    /**
     * Signal's store, reading and writing this phone's sealed records.
     * Identities are kept only for the one call: the app hands in the
     * checked key each time.
     */
    private inner class Store(own: Own) :
        InMemorySignalProtocolStore(own.keys.identity, own.keys.registrationId) {
        override fun loadPreKey(preKeyId: Int): PreKeyRecord =
            box.get(ChatKeyBox.EC, preKeyId)?.let { PreKeyRecord(it) }
                ?: throw InvalidKeyIdException("no one-time key $preKeyId")

        override fun containsPreKey(preKeyId: Int): Boolean = box.get(ChatKeyBox.EC, preKeyId) != null

        override fun storePreKey(preKeyId: Int, record: PreKeyRecord) {
            throw UnsupportedOperationException("one-time keys are made by ChatKeys")
        }

        /** Used by a first message: gone for good. */
        override fun removePreKey(preKeyId: Int) = box.remove(ChatKeyBox.EC, preKeyId)

        override fun loadSignedPreKey(signedPreKeyId: Int): SignedPreKeyRecord =
            box.get(ChatKeyBox.SIGNED, signedPreKeyId)?.let { SignedPreKeyRecord(it) }
                ?: throw InvalidKeyIdException("no signed key $signedPreKeyId")

        override fun containsSignedPreKey(signedPreKeyId: Int): Boolean =
            box.get(ChatKeyBox.SIGNED, signedPreKeyId) != null

        override fun loadKyberPreKey(kyberPreKeyId: Int): KyberPreKeyRecord =
            (box.get(ChatKeyBox.KYBER, kyberPreKeyId) ?: box.get(ChatKeyBox.LAST, kyberPreKeyId))
                ?.let { KyberPreKeyRecord(it) }
                ?: throw InvalidKeyIdException("no post-quantum key $kyberPreKeyId")

        override fun containsKyberPreKey(kyberPreKeyId: Int): Boolean =
            box.get(ChatKeyBox.KYBER, kyberPreKeyId) != null || box.get(ChatKeyBox.LAST, kyberPreKeyId) != null

        /** A one-time post-quantum key is gone once used; the lasting one stays. */
        override fun markKyberPreKeyUsed(kyberPreKeyId: Int, signedPreKeyId: Int, baseKey: ECPublicKey) {
            box.remove(ChatKeyBox.KYBER, kyberPreKeyId)
        }

        override fun loadSession(address: SignalProtocolAddress): SessionRecord? =
            box.getNamed(ChatKeyBox.SESSION, name(address.name, address.deviceId))?.let { SessionRecord(it) }

        override fun storeSession(address: SignalProtocolAddress, record: SessionRecord) =
            box.putNamed(ChatKeyBox.SESSION, name(address.name, address.deviceId), record.serialize())

        override fun containsSession(address: SignalProtocolAddress): Boolean =
            box.getNamed(ChatKeyBox.SESSION, name(address.name, address.deviceId)) != null

        override fun deleteSession(address: SignalProtocolAddress) =
            box.removeNamed(ChatKeyBox.SESSION, name(address.name, address.deviceId))
    }

    companion object {
        const val NO_KEYS = "no_keys"
        const val NO_SESSION = "no_session"
        const val UNTRUSTED = "untrusted"
        const val DUPLICATE = "duplicate"
        const val UNKNOWN_KEY = "unknown_key"
        const val INVALID = "invalid"

        /** How long an opened message waits for the app to store it. */
        const val KEEP_OPENED_MS = 30L * 24 * 60 * 60 * 1000

        private fun name(user: String, device: Int) = "$user.$device"

        private fun identity(text: String): IdentityKey = try {
            IdentityKey(bytes(text))
        } catch (e: Exception) {
            throw Problem(INVALID, "not an identity key", e)
        }

        private fun bytes(text: Any?): ByteArray = Base64.getUrlDecoder().decode(text as String)

        private fun part(map: Map<String, Any?>, name: String): Map<*, *> =
            map[name] as? Map<*, *> ?: throw Problem(INVALID, "no $name")

        private fun b64(bytes: ByteArray) = ChatKeys.b64(bytes)
    }
}
