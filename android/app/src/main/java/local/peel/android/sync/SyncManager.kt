package local.peel.android.sync

import android.content.Context
import android.os.Build
import android.provider.Settings
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.async
import kotlinx.serialization.encodeToString
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import local.peel.android.data.Store
import local.peel.android.model.TagInfo
import local.peel.android.model.stringOrNull

sealed class SyncStatus {
    data object NotPaired : SyncStatus()
    data object Syncing : SyncStatus()
    data class Synced(val at: Long) : SyncStatus()
    /** The Mac isn't on this Wi-Fi (or Peel isn't running there). */
    data class Away(val lastSync: Long) : SyncStatus()
    data class Problem(val message: String) : SyncStatus()
}

/** Talks to Peel on the Mac, as described in SYNC.md. */
object SyncManager {
    private const val TAG = "PeelSync"
    private lateinit var app: Context
    private lateinit var pairing: Pairing
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val mutex = Mutex()

    private val _status = MutableStateFlow<SyncStatus>(SyncStatus.NotPaired)
    val status: StateFlow<SyncStatus> = _status.asStateFlow()

    private var pending: Job? = null
    private var liveLoop: Job? = null

    fun init(context: Context) {
        app = context.applicationContext
        pairing = Pairing(app)
        _status.value = if (pairing.mac == null) SyncStatus.NotPaired else SyncStatus.Synced(pairing.lastSync)
    }

    val pairedMac: PairedMac? get() = pairing.mac
    val phoneId: String get() = pairing.phoneId

    // MARK: When to sync

    /** Sync soon (edits wait until you stop typing for a moment). */
    fun requestSync(delayMs: Long = 2_000) {
        if (pairing.mac == null) return
        pending?.cancel()
        pending = scope.launch {
            delay(delayMs)
            syncNow()
        }
    }

    /** While the app is open: sync, then wait for the Mac to say something changed. */
    fun startLive() {
        if (pairing.mac == null || liveLoop?.isActive == true) return
        liveLoop = scope.launch {
            var failures = 0
            while (isActive && pairing.mac != null) {
                val ok = syncNow()
                if (!ok) {
                    failures++
                    delay(minOf(60_000L, 5_000L * failures))
                    continue
                }
                failures = 0
                runCatching {
                    val mac = pairing.mac ?: return@runCatching
                    val since = Store.get(app).sync.since
                    val reply = call(mac, "/v1/wait", buildJsonObject { put("since", since) }, timeoutMs = 35_000)
                    val seq = reply["seq"]?.jsonPrimitive?.longOrNull ?: since
                    if (seq <= since && !Store.get(app).hasPending) delay(1_000)
                }.onFailure { delay(3_000) }
            }
        }
    }

    fun stopLive() {
        liveLoop?.cancel()
        liveLoop = null
    }

    // MARK: Syncing

    /** One full round: upload pictures, send changes, take in the Mac's. Returns false if the Mac couldn't be reached. */
    suspend fun syncNow(): Boolean = mutex.withLock {
        val mac0 = pairing.mac ?: return false.also { _status.value = SyncStatus.NotPaired }
        _status.value = SyncStatus.Syncing
        val store = Store.get(app)
        try {
            val mac = locate(mac0) ?: run {
                _status.value = SyncStatus.Away(pairing.lastSync)
                return false
            }
            val out = store.outgoing()

            // Pictures first, so the Mac has them when the note arrives.
            for ((note, _, _) in out.changes) {
                val known = store.sync.images[note.id].orEmpty()
                // (Video files ride along like pictures; very big ones stay on the phone.)
                for (name in store.filesOf(note) - known.toSet()) {
                    if (!store.hasImage(name) || store.imageFile(name).length() > 28_000_000) continue
                    call(mac, "/v1/image/put", buildJsonObject {
                        put("name", name)
                        put("data", b64(store.imageFile(name).readBytes()))
                    }, timeoutMs = 60_000)
                }
            }

            val body = buildJsonObject {
                put("since", out.since)
                put("changes", JsonArray(out.changes.map { (note, base, rev) ->
                    buildJsonObject {
                        put("baseRev", rev)
                        put("base", base?.note ?: JsonNull)
                        put("note", note.raw)
                    }
                }))
                put("deletes", JsonArray(out.deletes.map { (id, rev) ->
                    buildJsonObject { put("id", id); put("baseRev", rev) }
                }))
                out.tags?.let { (base, library) ->
                    put("tags", buildJsonObject {
                        put("base", base?.let { tagsJson(it) } ?: JsonNull)
                        put("library", tagsJson(library))
                    })
                }
            }
            val reply = call(mac, "/v1/sync", body, timeoutMs = 30_000)
            val incoming = Store.Incoming(
                seq = reply["seq"]?.jsonPrimitive?.longOrNull ?: out.since,
                full = (reply["full"] as? JsonPrimitive)?.contentOrNull == "true",
                notes = (reply["notes"] as? JsonArray).orEmpty().mapNotNull { item ->
                    val o = item as? JsonObject ?: return@mapNotNull null
                    val note = o["note"] as? JsonObject ?: return@mapNotNull null
                    Triple(
                        o["rev"]?.jsonPrimitive?.longOrNull ?: 0L,
                        (o["images"] as? JsonArray).orEmpty().mapNotNull { it.stringOrNull() },
                        note,
                    )
                },
                deleted = (reply["deleted"] as? JsonArray).orEmpty().mapNotNull { it.stringOrNull() },
                tags = (reply["tags"] as? JsonArray)?.let { arr ->
                    runCatching { Store.json.decodeFromString<List<TagInfo>>(arr.toString()) }.getOrNull()
                },
            )
            store.apply(out, incoming)

            // Fetch pictures we don't have yet.
            val wanted = incoming.notes.flatMap { (_, images, raw) ->
                images + listOfNotNull((raw["image"])?.stringOrNull())
            }.distinct().filterNot(store::hasImage)
            for (name in wanted) {
                runCatching {
                    val r = call(mac, "/v1/image/get", buildJsonObject { put("name", name) }, timeoutMs = 60_000)
                    val data = r["data"]?.stringOrNull() ?: return@runCatching
                    val file = store.imageFile(name)
                    val tmp = java.io.File(file.parentFile, "$name.part")
                    tmp.writeBytes(unb64(data))
                    tmp.renameTo(file)
                }
            }
            if (wanted.isNotEmpty()) store.onAnyChange?.invoke()

            pairing.lastSync = System.currentTimeMillis()
            _status.value = SyncStatus.Synced(pairing.lastSync)
            true
        } catch (e: SyncError.Unpaired) {
            Log.w(TAG, "unpaired", e)
            _status.value = SyncStatus.Problem("Your Mac forgot this phone. Pair again 💌")
            false
        } catch (e: SyncError.Clock) {
            _status.value = SyncStatus.Problem("The phone's clock is off. Check the date & time ⏰")
            false
        } catch (e: Exception) {
            Log.w(TAG, "sync failed", e)
            _status.value = SyncStatus.Away(pairing.lastSync)
            false
        }
    }

    private fun tagsJson(tags: List<TagInfo>) = Store.json.parseToJsonElement(Store.json.encodeToString(tags))

    /** Finds the Mac: first at its last address, then by asking the Wi-Fi. */
    private suspend fun locate(mac: PairedMac): PairedMac? = kotlinx.coroutines.coroutineScope {
        // Its last address and a Bonjour search run side by side; whichever answers first wins.
        val direct = async {
            if (mac.host.isNotEmpty() && hello(mac.host, mac.port)?.macId.equals(mac.macId, ignoreCase = true)) mac else null
        }
        val search = async {
            withTimeoutOrNull(6_000) {
                Discovery(app).macs().firstOrNull { it.id.equals(mac.macId, ignoreCase = true) }
            }?.let { found ->
                pairing.updateAddress(found.host, found.port)
                mac.copy(host = found.host, port = found.port)
            }
        }
        val winner = kotlinx.coroutines.selects.select<PairedMac?> {
            direct.onAwait { it ?: search.await() }
            search.onAwait { it ?: direct.await() }
        }
        direct.cancel(); search.cancel()
        winner
    }

    data class Hello(val macId: String, val name: String, val pairing: Boolean)

    /** Whatever Peel answers at this address, or null if nothing does within a couple of seconds. */
    suspend fun hello(host: String, port: Int): Hello? = runCatching {
        withTimeoutOrNull(3_500) {
            val r = Http.request(host, port, "/v1/hello", timeoutMs = 2_500)
            if (r.code != 200) return@withTimeoutOrNull null
            val o = Store.json.parseToJsonElement(String(r.body)) as JsonObject
            Hello(
                o["macId"]?.stringOrNull() ?: "",
                o["name"]?.stringOrNull() ?: "Mac",
                (o["pairing"] as? kotlinx.serialization.json.JsonPrimitive)?.content != "false",
            ).also { pairing.rememberSeen(FoundMac(it.macId, it.name, host, port)) }
        }
    }.getOrNull()

    /** The last Mac this phone saw on the Wi-Fi (shown straight away next time). */
    val lastSeen: FoundMac? get() = pairing.lastSeen

    private suspend fun call(mac: PairedMac, path: String, body: JsonObject, timeoutMs: Int = 15_000): JsonObject =
        sealedCall(mac.host, mac.port, mac.key, pairing.phoneId, path, body, timeoutMs)

    suspend fun sealedCall(host: String, port: Int, key: ByteArray, phoneId: String, path: String, body: JsonObject, timeoutMs: Int): JsonObject {
        val time = System.currentTimeMillis().toString()
        val box = Crypto.seal(key, body.toString().toByteArray(), Crypto.utf8("peel1|$path|$phoneId|$time"))
        val r = Http.request(
            host, port, path, box,
            mapOf("X-Peel-Device" to phoneId, "X-Peel-Time" to time, "Content-Type" to "application/x-peel-sealed"),
            timeoutMs,
        )
        if (r.code != 200) {
            val error = runCatching { (Store.json.parseToJsonElement(String(r.body)) as JsonObject)["error"]?.stringOrNull() }.getOrNull()
            when {
                r.code == 401 && error == "clock" -> throw SyncError.Clock()
                r.code == 401 && error == "unknown-device" -> throw SyncError.Unpaired()
                r.code == 404 -> throw SyncError.Missing()
                else -> throw SyncError.Http(r.code, error)
            }
        }
        val plain = Crypto.open(key, r.body, Crypto.utf8("peel1-resp|$path|$time"))
        return Store.json.parseToJsonElement(String(plain)) as JsonObject
    }

    // MARK: Pairing

    class PairingSession(
        val found: FoundMac,
        val session: String,
        val macId: String,
        val macName: String,
        val key: ByteArray,
        val code: String,
    )

    fun phoneName(): String =
        Settings.Global.getString(app.contentResolver, Settings.Global.DEVICE_NAME)?.takeIf { it.isNotBlank() }
            ?: "${Build.MANUFACTURER.replaceFirstChar { it.uppercase() }} ${Build.MODEL}"

    /** Steps 1–2 of SYNC.md §4. Afterwards both screens show `code`. */
    suspend fun beginPairing(found: FoundMac): PairingSession {
        val keys = Crypto.newKeyPair()
        val start = Http.postJson(found.host, found.port, "/v1/pair/start", buildJsonObject {
            put("phoneId", pairing.phoneId)
            put("phoneName", phoneName())
            put("commit", b64(Crypto.commit(keys.public)))
        })
        val session = start["session"]?.stringOrNull() ?: throw SyncError.Http(200, "no session")
        val macPub = unb64(start["macPub"]?.stringOrNull() ?: throw SyncError.Http(200, "no key"))
        Http.postJson(found.host, found.port, "/v1/pair/reveal", buildJsonObject {
            put("session", session)
            put("phonePub", b64(keys.public))
        })
        return PairingSession(
            found, session,
            macId = start["macId"]?.stringOrNull() ?: found.id ?: "",
            macName = start["macName"]?.stringOrNull() ?: found.name,
            key = Crypto.sessionKey(keys, macPub),
            code = Crypto.sas(macPub, keys.public),
        )
    }

    /** After you tap "Yes, pair": waits for the Mac's Pair button. Returns true once paired. */
    suspend fun finishPairing(s: PairingSession): Boolean {
        val deadline = System.currentTimeMillis() + 180_000
        while (System.currentTimeMillis() < deadline) {
            val reply = sealedCall(
                s.found.host, s.found.port, s.key, pairing.phoneId, "/v1/pair/finish",
                buildJsonObject { put("phoneName", phoneName()) }, 8_000,
            )
            when (reply["state"]?.stringOrNull()) {
                "paired" -> {
                    pairing.mac = PairedMac(
                        reply["macId"]?.stringOrNull() ?: s.macId,
                        reply["macName"]?.stringOrNull() ?: s.macName,
                        s.found.host, s.found.port, s.key,
                    )
                    // Everything on the phone goes up on the first sync.
                    Store.get(app).resetSync()
                    _status.value = SyncStatus.Synced(0)
                    requestSync(0)
                    return true
                }
                "declined" -> return false
            }
            delay(1_000)
        }
        return false
    }

    suspend fun unpair() {
        pairing.mac?.let { mac -> runCatching { call(mac, "/v1/unpair", JsonObject(emptyMap()), 4_000) } }
        stopLive()
        pairing.mac = null
        Store.get(app).resetSync()
        _status.value = SyncStatus.NotPaired
    }
}
