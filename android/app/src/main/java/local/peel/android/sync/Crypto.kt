package local.peel.android.sync

import com.google.crypto.tink.subtle.Hkdf
import com.google.crypto.tink.subtle.X25519
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** The little bit of cryptography SYNC.md needs: X25519, SHA-256, HKDF and AES-GCM. */
object Crypto {
    private val random = SecureRandom()

    class KeyPair(val private: ByteArray, val public: ByteArray)

    fun newKeyPair(): KeyPair {
        val priv = X25519.generatePrivateKey()
        return KeyPair(priv, X25519.publicFromPrivate(priv))
    }

    fun sha256(vararg parts: ByteArray): ByteArray {
        val digest = MessageDigest.getInstance("SHA-256")
        parts.forEach { digest.update(it) }
        return digest.digest()
    }

    fun utf8(s: String) = s.toByteArray(Charsets.UTF_8)

    fun commit(phonePub: ByteArray) = sha256(utf8("peel-commit-v1"), phonePub)

    /** The 6-digit code both screens show, e.g. "482 913". */
    fun sas(macPub: ByteArray, phonePub: ByteArray): String {
        val h = sha256(utf8("peel-sas-v1"), macPub, phonePub)
        val n = (ByteBuffer.wrap(h, 0, 4).int.toLong() and 0xFFFFFFFFL) % 1_000_000L
        val digits = n.toString().padStart(6, '0')
        return digits.substring(0, 3) + " " + digits.substring(3)
    }

    /** K from SYNC.md §4, worked out on the phone's side. */
    fun sessionKey(phone: KeyPair, macPub: ByteArray): ByteArray {
        val phonePub = phone.public
        val shared = X25519.computeSharedSecret(phone.private, macPub)
        return Hkdf.computeHkdf("HMACSHA256", shared, sha256(macPub, phonePub), utf8("peel-sync-v1"), 32)
    }

    /** nonce(12) || ciphertext || tag(16), the same as CryptoKit's `AES.GCM.SealedBox.combined`. */
    fun seal(key: ByteArray, plaintext: ByteArray, aad: ByteArray): ByteArray {
        val nonce = ByteArray(12).also(random::nextBytes)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, nonce))
        cipher.updateAAD(aad)
        return nonce + cipher.doFinal(plaintext)
    }

    fun open(key: ByteArray, box: ByteArray, aad: ByteArray): ByteArray {
        require(box.size >= 28) { "sealed box too short" }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, box, 0, 12))
        cipher.updateAAD(aad)
        return cipher.doFinal(box, 12, box.size - 12)
    }
}
