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
class Note(val raw: JsonObject) {

    val id: String get() = str("id") ?: ""
    val text: String get() = str("text") ?: ""
    val color: NoteColor get() = NoteColor.from(str("color"))
    val saved: Boolean get() = bool("saved") ?: false
    val isOpen: Boolean get() = bool("isOpen") ?: false
    val pinned: Boolean get() = bool("pinned") ?: true
    val tags: List<String> get() = (raw["tags"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull } ?: emptyList()
    val source: String? get() = str("source")
    val image: String? get() = str("image")
    val isScreenshot: Boolean get() = bool("isScreenshot") ?: false
    val createdAt: Instant get() = date("createdAt") ?: Instant.EPOCH
    val updatedAt: Instant get() = date("updatedAt") ?: createdAt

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

    private val cleanLines: List<String> get() = text.lines().map { Markup.plain(it) }.filter { it.isNotEmpty() }

    val sourceHost: String?
        get() = source?.let { runCatching { java.net.URI(it).host }.getOrNull() }?.removePrefix("www.")

    val isBlank: Boolean get() = text.isBlank() && image == null && source == null

    val title: String
        get() = cleanLines.firstOrNull()
            ?: if (image != null) (if (isScreenshot) "Screenshot" else "Picture") else sourceHost ?: "Empty note"

    val snippet: String get() = cleanLines.drop(1).joinToString(" · ")

    val autoTags: List<String>
        get() = buildList {
            if (Embed.of(this@Note) != null) add(AutoTag.VIDEO) else {
                if (source != null) add(AutoTag.WEB)
                if (image != null) add(if (isScreenshot) AutoTag.SCREENSHOT else AutoTag.PICTURE)
            }
            if (text.contains('☐') && tags.none { it.contains("recipe", ignoreCase = true) }) add(AutoTag.TODO)
        }

    /** Tags you chose, then the ones Peel adds by itself. */
    val allTags: List<String> get() = (tags.filter { it !in AutoTag.ALL } + autoTags).distinct()

    val checkboxCount: Pair<Int, Int>
        get() {
            val lines = text.lines().map { it.trimStart('\t') }
            val done = lines.count { it.startsWith("☑ ") }
            val open = lines.count { it.startsWith("☐ ") }
            return done to (done + open)
        }

    override fun equals(other: Any?) = other is Note && other.raw == raw
    override fun hashCode() = raw.hashCode()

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
