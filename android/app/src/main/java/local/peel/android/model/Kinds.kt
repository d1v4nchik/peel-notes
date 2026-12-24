package local.peel.android.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale

/*
 * Special kinds of notes shared with Peel for Mac (docs/MAC-PARITY.md): a chosen icon, books / movies / shows,
 * diary entries, bucket lists and chord sheets. They're all ordinary notes with a few extra JSON fields.
 */

/** One emoji chosen for the note. */
val Note.icon: String? get() = memo("icon") { (raw["icon"] as? JsonPrimitive)?.takeIf { it.isString }?.content?.takeIf { it.isNotBlank() } }

fun Note.withIcon(emoji: String?) = with("icon" to emoji?.let { JsonPrimitive(it) }, "updatedAt" to JsonPrimitive(Note.now()))

/** "diary", "bucket", "chords" (or null for an ordinary note). */
val Note.kind: String? get() = memo("kind") { (raw["kind"] as? JsonPrimitive)?.takeIf { it.isString }?.content }

private fun JsonObject.str(key: String) = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content?.takeIf { it.isNotBlank() }

// MARK: - Books, movies, shows

data class Media(
    val type: Type,
    val title: String,
    val by: String? = null,
    val year: String? = null,
    val cover: String? = null,
    val status: Status = Status.WANT,
    val rating: Double? = null,
    val startedAt: String? = null,
    val finishedAt: String? = null,
    val link: String? = null,
    val site: String? = null,
    val genres: List<String> = emptyList(),
    val pages: Int? = null,
    val runtime: Int? = null,
    val summary: String? = null,
) {
    enum class Type(val key: String, val label: String, val emoji: String) {
        BOOK("book", "Book", "📚"), MOVIE("movie", "Movie", "🎬"), SHOW("show", "Show", "📺");
        companion object { fun from(k: String?) = entries.firstOrNull { it.key == k } }
    }

    enum class Status(val key: String) {
        WANT("want"), DOING("doing"), DONE("done");
        companion object { fun from(k: String?) = entries.firstOrNull { it.key == k } ?: WANT }
    }

    fun statusLabel(s: Status = status) = when (s) {
        Status.WANT -> if (type == Type.BOOK) "Want to read" else "Watchlist"
        Status.DOING -> if (type == Type.BOOK) "Reading" else "Watching"
        Status.DONE -> if (type == Type.BOOK) "Read" else "Watched"
    }

    val siteLabel: String?
        get() = when (site) {
            "goodreads" -> "Goodreads"; "fable" -> "Fable"; "letterboxd" -> "Letterboxd"; "imdb" -> "IMDb"
            "trakt" -> "Trakt"; "simkl" -> "Simkl"; "openlibrary" -> "Open Library"; "itunes" -> "Apple TV"; "tvmaze" -> "TVmaze"
            else -> null
        }

    fun toJson(original: JsonObject? = null): JsonObject {
        val map = original?.toMutableMap() ?: mutableMapOf()
        fun put(k: String, v: Any?) {
            when (v) {
                null -> map.remove(k)
                is String -> if (v.isBlank()) map.remove(k) else map[k] = JsonPrimitive(v)
                is Number -> map[k] = JsonPrimitive(v)
                is List<*> -> if (v.isEmpty()) map.remove(k) else map[k] = JsonArray(v.map { JsonPrimitive(it.toString()) })
            }
        }
        put("type", type.key); put("title", title); put("by", by); put("year", year); put("cover", cover)
        put("status", status.key); put("rating", rating); put("startedAt", startedAt); put("finishedAt", finishedAt)
        put("link", link); put("site", site); put("genres", genres); put("pages", pages); put("runtime", runtime); put("summary", summary)
        return JsonObject(map)
    }

    companion object {
        fun from(o: JsonObject): Media? {
            val type = Type.from(o.str("type")) ?: return null
            return Media(
                type, o.str("title") ?: return null, o.str("by"), o["year"]?.let { (it as? JsonPrimitive)?.content },
                o.str("cover"), Status.from(o.str("status")), (o["rating"] as? JsonPrimitive)?.doubleOrNull,
                o.str("startedAt"), o.str("finishedAt"), o.str("link"), o.str("site"),
                (o["genres"] as? JsonArray)?.mapNotNull { it.stringOrNull() }.orEmpty(),
                (o["pages"] as? JsonPrimitive)?.intOrNull, (o["runtime"] as? JsonPrimitive)?.intOrNull, o.str("summary"),
            )
        }
    }
}

val Note.media: Media? get() = memo("media") { (raw["media"] as? JsonObject)?.let(Media::from) }

fun Note.withMedia(m: Media) = with("media" to m.toJson(raw["media"] as? JsonObject), "updatedAt" to JsonPrimitive(Note.now()))

/** Changing the status stamps the start and finish dates, like a reading log. */
fun Media.moveTo(status: Media.Status): Media {
    val today = LocalDate.now().toString()
    return when (status) {
        Media.Status.DOING -> copy(status = status, startedAt = startedAt ?: today, finishedAt = null)
        Media.Status.DONE -> copy(status = status, startedAt = startedAt ?: today, finishedAt = today)
        Media.Status.WANT -> copy(status = status)
    }
}

// MARK: - Diary

data class Diary(val date: String, val mood: String?)

val Note.diary: Diary?
    get() = memo("diary") {
        if (kind != "diary") null else (raw["diary"] as? JsonObject).let { o ->
            Diary(o?.str("date") ?: LocalDate.now().toString(), o?.str("mood"))
        }
    }

fun Note.withDiary(d: Diary) = with(
    "kind" to JsonPrimitive("diary"),
    "diary" to JsonObject(buildMap { put("date", JsonPrimitive(d.date)); d.mood?.let { put("mood", JsonPrimitive(it)) } }),
    "updatedAt" to JsonPrimitive(Note.now()),
)

object Diaries {
    val moods = listOf("😊", "🥰", "😌", "😴", "🤔", "😢", "😤", "🤩")

    /** "Wednesday, 18 November" */
    fun heading(date: String): String = runCatching {
        val d = LocalDate.parse(date)
        "${d.dayOfWeek.getDisplayName(TextStyle.FULL, Locale.getDefault())}, ${d.dayOfMonth} ${d.month.getDisplayName(TextStyle.FULL, Locale.getDefault())}"
    }.getOrDefault(date)
}

// MARK: - Bucket list

object Bucket {
    private val stamp = Regex(""" · done \d{1,2} \w{3,9} \d{4}$""")

    fun doneStamp(date: LocalDate = LocalDate.now()): String =
        " · done " + date.format(DateTimeFormatter.ofPattern("d MMM yyyy", Locale.ENGLISH))

    /** Ticking adds " · done 18 Nov 2026"; unticking takes it off again. */
    fun toggled(line: String): String {
        val tabs = line.takeWhile { it == '\t' }
        val rest = line.drop(tabs.length)
        return when {
            rest.startsWith("☐ ") -> tabs + "☑ " + rest.drop(2).replace(stamp, "") + doneStamp()
            rest.startsWith("☑ ") -> tabs + "☐ " + rest.drop(2).replace(stamp, "")
            else -> line
        }
    }
}

// MARK: - Chord sheets

data class Chords(val artist: String?, val song: String?, val key: String?, val capo: String?, val link: String?) {
    fun toJson() = JsonObject(buildMap {
        artist?.let { put("artist", JsonPrimitive(it)) }; song?.let { put("song", JsonPrimitive(it)) }
        key?.let { put("key", JsonPrimitive(it)) }; capo?.let { put("capo", JsonPrimitive(it)) }; link?.let { put("link", JsonPrimitive(it)) }
    })
}

val Note.chords: Chords?
    get() = if (kind != "chords") null else (raw["chords"] as? JsonObject).let { o ->
        Chords(o?.str("artist"), o?.str("song"), o?.str("key"), o?.let { (it["capo"] as? JsonPrimitive)?.content }, o?.str("link"))
    }

object ChordSheets {
    /** A chord in brackets: [Am], [G/B], [F#m7], [Bbsus4]… */
    val chord = Regex("""\[([A-G][#b♯♭]?(?:maj|min|m|dim|aug|sus|add)?\d{0,2}(?:sus\d|add\d{1,2}|b\d|#\d)*(?:/[A-G][#b♯♭]?)?)\]""")

    /** Ultimate Guitar's "[ch]Am[/ch]" markup → Peel's "[Am]"; [tab] markers go. */
    fun fromUltimateGuitar(content: String): String =
        content.replace("\r", "")
            .replace(Regex("""\[ch\](.*?)\[/ch\]"""), "[$1]")
            .replace(Regex("""\[/?tab\]"""), "")
            .trimEnd()
}

/** Which shelf of the library a note belongs on. */
enum class Shelf(val label: String, val emoji: String) {
    ALL("Notes", "🗒"), RECIPES("Recipes", "🍳"), BOOKS("Books", "📚"), SCREEN("Movies & shows", "🎬"), BUCKET("Bucket lists", "🪣"),
    DIARY("Diary", "📔"), CHORDS("Chords", "🎸"), VIDEOS("Videos & posts", "🎞");

    /** Want / Reading / Read (or Watchlist / Watching / Watched) apply to this shelf. */
    val hasStatus: Boolean get() = this == BOOKS || this == SCREEN

    fun statusLabel(s: Media.Status) = when (s) {
        Media.Status.WANT -> if (this == BOOKS) "Want to read" else "Watchlist"
        Media.Status.DOING -> if (this == BOOKS) "Reading" else "Watching"
        Media.Status.DONE -> if (this == BOOKS) "Read" else "Watched"
    }

    fun holds(note: Note): Boolean = when (this) {
        ALL -> true
        RECIPES -> Recipes.isRecipe(note)
        BOOKS -> note.media?.type == Media.Type.BOOK
        SCREEN -> note.media?.type.let { it == Media.Type.MOVIE || it == Media.Type.SHOW }
        BUCKET -> note.kind == "bucket"
        DIARY -> note.kind == "diary"
        CHORDS -> note.kind == "chords"
        // Photo posts and pins count too; only real videos get a ▶.
        VIDEOS -> note.embed?.let { it.isPost || it.isVideoIn(note) } == true
    }
}

fun JsonElement?.asInt(): Int? = (this as? JsonPrimitive)?.intOrNull
