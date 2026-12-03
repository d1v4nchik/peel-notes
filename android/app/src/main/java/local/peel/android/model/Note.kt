package local.peel.android.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.UUID

/**
 * A note exactly as Peel on the Mac writes it in notes.json.
 * It's backed by the raw JSON so fields this app doesn't know about (new ones the Mac adds later)
 * are kept and sent back untouched.
 */
@androidx.compose.runtime.Immutable
class Note(val raw: JsonObject) {
    // A note never changes once made (edits make a new Note), so everything worked out from it is
    // worked out once. This keeps the home grid smooth: cards don't re-read the JSON on every frame.

    val id: String by lazy(LazyThreadSafetyMode.PUBLICATION) { str("id") ?: "" }
    val text: String by lazy(LazyThreadSafetyMode.PUBLICATION) { str("text") ?: "" }
    val color: NoteColor by lazy(LazyThreadSafetyMode.PUBLICATION) { NoteColor.from(str("color")) }
    val saved: Boolean get() = bool("saved") ?: false
    val isOpen: Boolean get() = bool("isOpen") ?: false
    val pinned: Boolean get() = bool("pinned") ?: true
    val tags: List<String> by lazy(LazyThreadSafetyMode.PUBLICATION) {
        (raw["tags"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull } ?: emptyList()
    }
    val source: String? get() = str("source")
    val image: String? get() = str("image")
    val isScreenshot: Boolean get() = bool("isScreenshot") ?: false
    val createdAt: Instant by lazy(LazyThreadSafetyMode.PUBLICATION) { date("createdAt") ?: Instant.EPOCH }
    val updatedAt: Instant by lazy(LazyThreadSafetyMode.PUBLICATION) { date("updatedAt") ?: createdAt }

    private fun str(key: String): String? = (raw[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
    private fun bool(key: String): Boolean? = (raw[key] as? JsonPrimitive)?.booleanOrNull
    private fun date(key: String): Instant? = str(key)?.let { runCatching { Instant.parse(it) }.getOrNull() }

    /** A copy with some fields changed (null removes the key). */
    fun with(vararg changes: Pair<String, JsonElement?>): Note {
        val map = raw.toMutableMap()
        for ((key, value) in changes) {
            if (value == null || value is JsonNull) map.remove(key) else map[key] = value
        }
        return Note(JsonObject(map))
    }

    fun withText(text: String) = with("text" to JsonPrimitive(text), "updatedAt" to JsonPrimitive(now()))
    fun withColor(color: NoteColor) = with("color" to JsonPrimitive(color.key), "updatedAt" to JsonPrimitive(now()))
    fun withSaved(saved: Boolean) = with("saved" to JsonPrimitive(saved), "updatedAt" to JsonPrimitive(now()))
    fun withOpen(open: Boolean) = with("isOpen" to JsonPrimitive(open))
    fun withTags(tags: List<String>) =
        with("tags" to JsonArray(tags.distinct().map { JsonPrimitive(it) }), "updatedAt" to JsonPrimitive(now()))
    fun withImage(name: String?) = with("image" to name?.let { JsonPrimitive(it) }, "updatedAt" to JsonPrimitive(now()))

    // MARK: Things worked out from the text (same rules as the Mac)

    private val cleanLines: List<String> by lazy(LazyThreadSafetyMode.PUBLICATION) { text.lines().map { Markup.plain(it) }.filter { it.isNotEmpty() } }

    val sourceHost: String? by lazy(LazyThreadSafetyMode.PUBLICATION) {
        source?.let { runCatching { java.net.URI(it).host }.getOrNull() }?.removePrefix("www.")
    }

    val isBlank: Boolean get() = text.isBlank() && image == null && source == null

    val title: String by lazy(LazyThreadSafetyMode.PUBLICATION) {
        cleanLines.firstOrNull()
            ?: if (image != null) (if (isScreenshot) "Screenshot" else "Picture") else sourceHost ?: "Empty note"
    }

    val snippet: String get() = cleanLines.drop(1).joinToString(" · ")

    val autoTags: List<String> by lazy(LazyThreadSafetyMode.PUBLICATION) {
        buildList {
            if (Embed.of(this@Note)?.isVideoIn(this@Note) == true) add(AutoTag.VIDEO) else {
                if (source != null) add(AutoTag.WEB)
                if (image != null) add(if (isScreenshot) AutoTag.SCREENSHOT else AutoTag.PICTURE)
            }
            if (text.contains('☐') && tags.none { it.contains("recipe", ignoreCase = true) }) add(AutoTag.TODO)
        }
    }

    /** Tags you chose, then the ones Peel adds by itself. */
    val allTags: List<String> by lazy(LazyThreadSafetyMode.PUBLICATION) { (tags.filter { it !in AutoTag.ALL } + autoTags).distinct() }

    val checkboxCount: Pair<Int, Int> by lazy(LazyThreadSafetyMode.PUBLICATION) {
        val lines = text.lines().map { it.trimStart('\t') }
        val done = lines.count { it.startsWith("☑ ") }
        val open = lines.count { it.startsWith("☐ ") }
        done to (done + open)
    }

    private val memos = java.util.concurrent.ConcurrentHashMap<String, Any>()
    private object None

    /** Works something out from this note once and keeps the answer (used by the special kinds, recipes and videos). */
    @Suppress("UNCHECKED_CAST")
    fun <T> memo(key: String, compute: () -> T): T {
        val v = memos.getOrPut(key) { compute() ?: None }
        return (if (v === None) null else v) as T
    }

    private val hash: Int by lazy(LazyThreadSafetyMode.PUBLICATION) { raw.hashCode() }

    override fun equals(other: Any?) = other === this || (other is Note && other.hash == hash && other.raw == raw)
    override fun hashCode() = hash

    companion object {
        fun now(): String = DateTimeFormatter.ISO_INSTANT.format(Instant.now().truncatedTo(ChronoUnit.SECONDS))

        /** A brand-new note. It shows up on the Mac's desktop as a fresh sticky. */
        fun create(color: NoteColor, text: String = ""): Note {
            val stamp = now()
            return Note(
                JsonObject(
                    mapOf(
                        "id" to JsonPrimitive(UUID.randomUUID().toString().uppercase()),
                        "text" to JsonPrimitive(text),
                        "color" to JsonPrimitive(color.key),
                        "pinned" to JsonPrimitive(true),
                        "saved" to JsonPrimitive(false),
                        "isOpen" to JsonPrimitive(true),
                        "tags" to JsonArray(emptyList()),
                        "isScreenshot" to JsonPrimitive(false),
                        "createdAt" to JsonPrimitive(stamp),
                        "updatedAt" to JsonPrimitive(stamp),
                    )
                )
            )
        }
    }
}

fun JsonObject.idOrNull(): String? = (this["id"] as? JsonPrimitive)?.contentOrNull

fun JsonElement.stringOrNull(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

fun JsonElement.intOrNull(): Int? = runCatching { jsonPrimitive.content.toInt() }.getOrNull()
