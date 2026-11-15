package local.peel.android

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import local.peel.android.model.stringOrNull
import local.peel.android.ui.OnOff
import local.peel.android.ui.Prefs
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

sealed interface UpdateState {
    data object Idle : UpdateState
    data object Checking : UpdateState
    data object UpToDate : UpdateState
    data class Available(val version: String, val url: String, val size: Long, val notes: String) : UpdateState
    data class Downloading(val version: String, val progress: Float) : UpdateState
    data class Ready(val version: String, val file: File) : UpdateState
    data class Failed(val message: String) : UpdateState
}

/**
 * Looks at Peel's GitHub releases for a newer Peel.apk, downloads it, and hands it to Android's installer.
 * (Android always asks you to confirm; the first time it also asks to allow installs from Peel.)
 */
object Updater {
    const val REPO = "d1v4nchik/peel-notes"
    const val REPO_URL = "https://github.com/$REPO"
    private const val ASSET = "Peel.apk"
    private const val DAY = 24 * 60 * 60 * 1000L

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val _state = MutableStateFlow<UpdateState>(UpdateState.Idle)
    val state: StateFlow<UpdateState> = _state.asStateFlow()

    fun currentVersion(context: Context): String =
        runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull() ?: "1.0"

    /** Once a day, quietly, if you haven't turned it off. */
    fun checkIfDue(context: Context) {
        if (Prefs.autoUpdate.value != OnOff.ON) return
        val prefs = context.getSharedPreferences("peel-update", Context.MODE_PRIVATE)
        if (System.currentTimeMillis() - prefs.getLong("lastCheck", 0) < DAY) {
            // Still remember what we found last time.
            prefs.getString("available", null)?.let { v ->
                if (newer(v, currentVersion(context))) {
                    _state.value = UpdateState.Available(v, prefs.getString("url", "")!!, prefs.getLong("size", 0), prefs.getString("notes", "")!!)
                }
            }
            return
        }
        scope.launch { check(context, manual = false) }
    }

    suspend fun check(context: Context, manual: Boolean) {
        if (_state.value is UpdateState.Downloading) return
        _state.value = UpdateState.Checking
        val result = withContext(Dispatchers.IO) {
            runCatching {
                val connection = URL("https://api.github.com/repos/$REPO/releases?per_page=15").openConnection() as HttpURLConnection
                connection.setRequestProperty("Accept", "application/vnd.github+json")
                connection.setRequestProperty("User-Agent", "Peel-Android")
                connection.connectTimeout = 8_000
                connection.readTimeout = 10_000
                val body = connection.inputStream.use { it.readBytes().decodeToString() }
                val releases = Json.parseToJsonElement(body) as JsonArray
                // The newest real release that has an Android download.
                releases.mapNotNull { it as? JsonObject }
                    .filter { it["draft"]?.jsonPrimitive?.booleanOrNull != true && it["prerelease"]?.jsonPrimitive?.booleanOrNull != true }
                    .firstNotNullOfOrNull { release ->
                        val asset = (release["assets"] as? JsonArray)?.mapNotNull { it as? JsonObject }
                            ?.firstOrNull { it["name"]?.stringOrNull() == ASSET } ?: return@firstNotNullOfOrNull null
                        val version = versionOf(release["tag_name"]?.stringOrNull() ?: release["name"]?.stringOrNull() ?: "")
                            ?: return@firstNotNullOfOrNull null
                        UpdateState.Available(
                            version,
                            asset["browser_download_url"]?.stringOrNull() ?: return@firstNotNullOfOrNull null,
                            asset["size"]?.jsonPrimitive?.longOrNull ?: 0,
                            release["body"]?.stringOrNull().orEmpty(),
                        )
                    }
            }
        }
        val prefs = context.getSharedPreferences("peel-update", Context.MODE_PRIVATE)
        result.onSuccess { found ->
            prefs.edit().putLong("lastCheck", System.currentTimeMillis()).apply()
            _state.value = if (found != null && newer(found.version, currentVersion(context))) {
                prefs.edit().putString("available", found.version).putString("url", found.url)
                    .putLong("size", found.size).putString("notes", found.notes).apply()
                found
            } else {
                prefs.edit().remove("available").apply()
                if (manual) UpdateState.UpToDate else UpdateState.Idle
            }
        }.onFailure {
            _state.value = if (manual) UpdateState.Failed("Couldn't reach GitHub. Are you online?") else UpdateState.Idle
        }
    }

    fun download(context: Context) {
        val available = _state.value as? UpdateState.Available ?: return
        val app = context.applicationContext
        scope.launch {
            _state.value = UpdateState.Downloading(available.version, 0f)
            runCatching {
                val dir = File(app.cacheDir, "updates").apply { mkdirs(); listFiles()?.forEach { it.delete() } }
                val file = File(dir, "Peel-${available.version}.apk")
                var connection = URL(available.url).openConnection() as HttpURLConnection
                connection.instanceFollowRedirects = true
                connection.setRequestProperty("User-Agent", "Peel-Android")
                // GitHub sends downloads on to its file servers.
                var hops = 0
                while (connection.responseCode in 300..399 && hops++ < 5) {
                    val next = connection.getHeaderField("Location")
                    connection.disconnect()
                    connection = URL(next).openConnection() as HttpURLConnection
                }
                val total = connection.contentLengthLong.takeIf { it > 0 } ?: available.size
                connection.inputStream.use { input ->
                    file.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var done = 0L
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            output.write(buffer, 0, n)
                            done += n
                            if (total > 0) _state.value = UpdateState.Downloading(available.version, (done.toFloat() / total).coerceIn(0f, 1f))
                        }
                    }
                }
                file
            }.onSuccess { file ->
                _state.value = UpdateState.Ready(available.version, file)
                withContext(Dispatchers.Main) { install(app, file) }
            }.onFailure {
                _state.value = UpdateState.Failed("The download didn't finish. Try again?")
            }
        }
    }

    fun install(context: Context, file: File) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !context.packageManager.canRequestPackageInstalls()) {
            // Android wants a yes, once, before Peel may hand it an update.
            context.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            return
        }
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
        context.startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        )
    }

    /** "android-v1.2" → "1.2", "v1.10.3" → "1.10.3". */
    fun versionOf(tag: String): String? = Regex("""\d+(?:\.\d+)*""").find(tag)?.value

    fun newer(a: String, b: String): Boolean {
        val x = a.split('.').map { it.toIntOrNull() ?: 0 }
        val y = b.split('.').map { it.toIntOrNull() ?: 0 }
        for (i in 0 until maxOf(x.size, y.size)) {
            val d = x.getOrElse(i) { 0 } - y.getOrElse(i) { 0 }
            if (d != 0) return d > 0
        }
        return false
    }
}
