package local.peel.android.sync

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.util.UUID
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

fun b64(bytes: ByteArray): String = Base64.encodeToString(bytes, Base64.NO_WRAP)
fun unb64(text: String): ByteArray = Base64.decode(text, Base64.DEFAULT)

sealed class SyncError(message: String) : IOException(message) {
    class Unpaired : SyncError("The Mac doesn't know this phone any more")
    class Clock : SyncError("The phone's clock and the Mac's clock disagree")
    class Missing : SyncError("Not on the Mac")
    class NotPairing : SyncError("The Mac isn't ready to pair")
    class Http(code: Int, val error: String?) : SyncError("HTTP $code ${error ?: ""}")
}

object Http {
    class Response(val code: Int, val body: ByteArray)

    private fun url(host: String, port: Int, path: String): URL {
        val h = if (host.contains(':') && !host.startsWith("[")) "[$host]" else host
        return URL("http://$h:$port$path")
    }

    suspend fun request(
        host: String, port: Int, path: String,
        body: ByteArray? = null,
        headers: Map<String, String> = emptyMap(),
        timeoutMs: Int = 10_000,
    ): Response = withContext(Dispatchers.IO) {
        val connection = url(host, port, path).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = minOf(timeoutMs, 4_000)
            connection.readTimeout = timeoutMs
            connection.useCaches = false
            headers.forEach { (k, v) -> connection.setRequestProperty(k, v) }
            if (body != null) {
                connection.requestMethod = "POST"
                connection.doOutput = true
                connection.setFixedLengthStreamingMode(body.size)
                connection.outputStream.use { it.write(body) }
            }
            val code = connection.responseCode
            val stream = if (code in 200..299) connection.inputStream else connection.errorStream
            Response(code, stream?.use { it.readBytes() } ?: ByteArray(0))
        } finally {
            connection.disconnect()
        }
    }

    suspend fun postJson(host: String, port: Int, path: String, json: JsonObject, timeoutMs: Int = 8_000): JsonObject {
        val response = request(host, port, path, json.toString().toByteArray(), mapOf("Content-Type" to "application/json"), timeoutMs)
        val parsed = runCatching { Json.parseToJsonElement(String(response.body)) as JsonObject }.getOrNull()
        if (response.code == 403) throw SyncError.NotPairing()
        if (response.code != 200 || parsed == null) throw SyncError.Http(response.code, parsed?.get("error")?.toString())
        return parsed
    }
}

/** The Mac this phone is paired with, kept in private preferences (the key is wrapped by the Android Keystore). */
data class PairedMac(val macId: String, val name: String, val host: String, val port: Int, val key: ByteArray)

class Pairing(context: Context) {
    private val prefs = context.getSharedPreferences("peel-sync", Context.MODE_PRIVATE)

    val phoneId: String
        get() = prefs.getString("phoneId", null) ?: UUID.randomUUID().toString().uppercase().also {
            prefs.edit().putString("phoneId", it).apply()
        }

    var mac: PairedMac?
        get() {
            val id = prefs.getString("macId", null) ?: return null
            val wrapped = prefs.getString("key", null) ?: return null
            val key = runCatching { unwrap(unb64(wrapped)) }.getOrNull() ?: return null
            return PairedMac(id, prefs.getString("macName", "Mac")!!, prefs.getString("host", "")!!, prefs.getInt("port", 0), key)
        }
        set(value) {
            val edit = prefs.edit()
            if (value == null) {
                edit.remove("macId").remove("macName").remove("host").remove("port").remove("key")
            } else {
                edit.putString("macId", value.macId).putString("macName", value.name)
                    .putString("host", value.host).putInt("port", value.port)
                    .putString("key", b64(wrap(value.key)))
            }
            edit.apply()
        }

    fun updateAddress(host: String, port: Int) {
        prefs.edit().putString("host", host).putInt("port", port).apply()
    }

    /** The last Mac seen on the Wi-Fi, paired or not. */
    val lastSeen: FoundMac?
        get() {
            val host = prefs.getString("seenHost", null) ?: return null
            return FoundMac(prefs.getString("seenId", null), prefs.getString("seenName", "Mac")!!, host, prefs.getInt("seenPort", 0))
        }

    fun rememberSeen(mac: FoundMac) {
        prefs.edit().putString("seenHost", mac.host).putInt("seenPort", mac.port)
            .putString("seenId", mac.id).putString("seenName", mac.name).apply()
    }

    var lastSync: Long
        get() = prefs.getLong("lastSync", 0)
        set(value) { prefs.edit().putLong("lastSync", value).apply() }

    private fun keystoreKey(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build()
        )
        return generator.generateKey()
    }

    private fun wrap(secret: ByteArray): ByteArray {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, keystoreKey())
        return cipher.iv + cipher.doFinal(secret)
    }

    private fun unwrap(box: ByteArray): ByteArray {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, keystoreKey(), GCMParameterSpec(128, box, 0, 12))
        return cipher.doFinal(box, 12, box.size - 12)
    }

    private companion object { const val ALIAS = "peel-sync-key" }
}

/** A Peel found on the Wi-Fi. */
data class FoundMac(val id: String?, val name: String, val host: String, val port: Int)

/** Finds Macs running Peel with Bonjour (NSD). */
class Discovery(private val context: Context) {
    fun macs(): Flow<FoundMac> = callbackFlow {
        val nsd = context.getSystemService(Context.NSD_SERVICE) as NsdManager
        val wifi = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val lock = wifi.createMulticastLock("peel").apply { setReferenceCounted(false); acquire() }
        val queue = ConcurrentLinkedQueue<NsdServiceInfo>()
        val resolving = AtomicBoolean(false)

        fun next() {
            if (!resolving.compareAndSet(false, true)) return
            val info = queue.poll() ?: run { resolving.set(false); return }
            @Suppress("DEPRECATION")
            nsd.resolveService(info, object : NsdManager.ResolveListener {
                override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
                    resolving.set(false); next()
                }

                override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                    val attrs = serviceInfo.attributes
                    val id = attrs["id"]?.let { String(it) }
                    val name = attrs["name"]?.let { String(it) } ?: serviceInfo.serviceName
                    @Suppress("DEPRECATION")
                    val host = serviceInfo.host?.hostAddress
                    if (host != null) trySend(FoundMac(id, name, host.substringBefore('%'), serviceInfo.port))
                    resolving.set(false); next()
                }
            })
        }

        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(serviceType: String) {}
            override fun onDiscoveryStopped(serviceType: String) {}
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) { close() }
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
            override fun onServiceLost(serviceInfo: NsdServiceInfo) {}
            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                queue.add(serviceInfo); next()
            }
        }
        nsd.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
        awaitClose {
            runCatching { nsd.stopServiceDiscovery(listener) }
            lock.release()
        }
    }

    companion object { const val SERVICE_TYPE = "_peel._tcp." }
}
