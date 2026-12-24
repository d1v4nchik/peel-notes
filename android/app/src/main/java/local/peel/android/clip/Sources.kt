package local.peel.android.clip

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import local.peel.android.data.Store
import local.peel.android.model.ChordSheets
import local.peel.android.model.Chords
import local.peel.android.model.Embed
import local.peel.android.model.Media
import local.peel.android.model.NoteColor
import local.peel.android.model.RecipeImport
import local.peel.android.model.media
import local.peel.android.model.stringOrNull
import local.peel.android.model.withMedia
import java.io.File

/** Book / movie / show sites whose links become media notes. */
object MediaLinks {
    fun siteOf(url: String): String? {
        val u = url.lowercase()
        return when {
            "goodreads.com/book" in u -> "goodreads"
            "fable.co/" in u && ("/book" in u || "/b/" in u) -> "fable"
            "letterboxd.com/film/" in u || "boxd.it/" in u -> "letterboxd"
            "imdb.com/title/" in u -> "imdb"
            "trakt.tv/movies/" in u || "trakt.tv/shows/" in u -> "trakt"
            "simkl.com/movies/" in u || "simkl.com/tv/" in u || "simkl.com/anime/" in u -> "simkl"
            "openlibrary.org/works/" in u || "openlibrary.org/books/" in u -> "openlibrary"
            else -> null
        }
    }
}

// MARK: - Books, movies and shows from a shared link

internal fun Clipper.clipMedia(url: String, site: String): ClipResult? {
    val page = fetchPreview(url)
    // A bot check instead of the page: go by the title in the address.
    if (page?.meta("og:title") == null) mediaFromAddress(url, site)?.let { return it }
    if (page == null) return null
    var title = page.meta("og:title") ?: page.title() ?: return null
    val description = page.meta("og:description") ?: page.meta("description")
    val ogType = page.meta("og:type").orEmpty()
    val type = when {
        site in setOf("goodreads", "fable", "openlibrary") -> Media.Type.BOOK
        "/shows/" in url || "/tv/" in url || "tv_show" in ogType || "TV Series" in title || "video.episode" in ogType -> Media.Type.SHOW
        else -> Media.Type.MOVIE
    }
    // Tidy the site's title ("Dune (2021) ⭐ 8.0 | Action", "Dune by Frank Herbert | Goodreads", "‎Dune (2021) directed by…").
    title = title.replace(Regex("""\s*[|•–-]\s*(IMDb|Letterboxd|Goodreads|Trakt|Simkl|Fable|Open Library).*$""", RegexOption.IGNORE_CASE), "")
        .replace(Regex("""\s*⭐.*$"""), "").replace("‎", "").trim()
    var by: String? = page.meta("books:author")?.takeIf { !it.startsWith("http") }
    Regex("""^(.*?)\s+by\s+(.+)$""").find(title)?.takeIf { type == Media.Type.BOOK }?.let { by = by ?: it.groupValues[2]; title = it.groupValues[1] }
    Regex("""^(.*?)\s+directed by\s+(.+)$""", RegexOption.IGNORE_CASE).find(title)?.let { by = it.groupValues[2]; title = it.groupValues[1] }
    if (by == null) by = page.meta("twitter:data1")?.takeIf { page.meta("twitter:label1")?.contains("Directed", true) == true }
    var year: String? = null
    Regex("""^(.*?)\s*\((?:TV Series |TV Mini Series )?(\d{4})(?:[–-]\d{0,4}\s*)?\)\s*$""").find(title)?.let { year = it.groupValues[2]; title = it.groupValues[1] }
    val cover = bestCover(site, page)
    val media = Media(type, title.trim(), by, year, cover, link = page.url, site = site, summary = description?.take(1200))
    return saveMedia(media)
}

/** "…/tv/1649456/twenty-five-twenty-one" spells out the title; the catalogues know the rest. */
private fun Clipper.mediaFromAddress(url: String, site: String): ClipResult? {
    if (site !in setOf("simkl", "letterboxd", "trakt")) return null
    val slug = url.substringBefore('?').split('/').drop(3).lastOrNull { part -> part.any { it.isLetter() } }
        ?.takeIf { it !in setOf("tv", "movies", "shows", "anime", "film") && "-" in it || site == "letterboxd" && "/film/" in url } ?: return null
    val year = Regex("""-((?:19|20)\d{2})$""").find(slug)?.groupValues?.get(1)
    val name = (if (year != null) slug.dropLast(5) else slug).replace('-', ' ')
    val type = if (listOf("/tv/", "/shows/", "/anime/").any { it in url }) Media.Type.SHOW else Media.Type.MOVIE
    fun same(a: String) = a.lowercase().filter { it.isLetterOrDigit() }
    val hit = MediaSearch.find(this, type, name).firstOrNull { same(it.title) == same(name) && (year == null || it.year == year) }
    val title = hit?.title ?: name.split(' ').joinToString(" ") { w -> w.replaceFirstChar { it.uppercase() } }
    return saveMedia(Media(type, title, hit?.by, hit?.year ?: year, hit?.coverUrl?.let { downloadImage(it) }, link = url, site = site,
        genres = hit?.genres.orEmpty(), runtime = hit?.runtime, summary = hit?.summary?.take(1500)))
}

/** The poster at the right-hand edge of a Simkl banner. */
private fun posterOf(b: Bitmap): Bitmap {
    val width = (b.height * 0.68).toInt()
    return if (b.width > b.height * 1.15 && width > 0) Bitmap.createBitmap(b, b.width - width, 0, width, b.height) else b
}

/**
 * The real poster. Simkl's link preview is a wide banner (title, advert and a small poster), so its poster is taken
 * from the page instead, or cut out of the banner, where it fills the right-hand edge.
 */
private fun Clipper.bestCover(site: String, page: Clipper.Page): String? {
    val preview = page.meta("og:image")?.let { absolute(page.url, it) }
    if (site == "simkl") {
        Regex("""/posters/\d+/[0-9a-zA-Z]+""").find(page.html.replace("\\/", "/"))?.value
            ?.let { downloadImage("https://simkl.in${it}_m.webp") }?.let { return it }
        return preview?.let { downloadImage(it, ::posterOf) }
    }
    return preview?.let { downloadImage(it) }
}

/**
 * Films and shows whose saved cover is one of Simkl's wide banners get the proper poster (the Mac does the same).
 * Each is tried once each time Peel starts.
 */
object CoverRepair {
    private val tried = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()

    suspend fun run(context: Context) = withContext(Dispatchers.IO) {
        val store = Store.get(context)
        val clipper = Clipper(context)
        for (note in store.notes.value) {
            val media = note.media ?: continue
            val old = media.cover?.let(store::imageFile)?.takeIf { it.exists() } ?: continue
            if (media.site != "simkl" || !isBanner(old) || !tried.add(note.id)) continue
            // The banner already holds the poster, so there's no need to ask the site again.
            val cover = BitmapFactory.decodeFile(old.path)?.let { clipper.saveBitmap(posterOf(it)) } ?: continue
            store.update(note.id) { n -> n.media?.let { n.withMedia(it.copy(cover = cover)) } ?: n }
        }
    }

    private fun isBanner(file: File): Boolean {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, o)
        return o.outWidth > o.outHeight * 1.15
    }
}

/** A new library entry: the title line, room for your thoughts, and the media details. */
internal fun Clipper.saveMedia(media: Media): ClipResult {
    val color = when (media.type) { Media.Type.BOOK -> NoteColor.SKY; Media.Type.MOVIE -> NoteColor.LILAC; Media.Type.SHOW -> NoteColor.BLUSH }
    val note = save(media.title + "\n", color, image = null, extra = mapOf("media" to media.toJson()))
    return ClipResult(listOf(note.id), if (media.type == Media.Type.BOOK) ClipResult.Kind.BOOK else ClipResult.Kind.SCREEN, media.title)
}

// MARK: - Chord sheets

internal fun Clipper.clipChords(url: String): ClipResult? {
    val page = runCatching { fetch(url) }.getOrNull() ?: return null
    val raw = Regex("""data-content="([^"]*)"""").find(page.html)?.groupValues?.get(1) ?: return null
    val json = runCatching { Json.parseToJsonElement(decodeEntities(raw)) as JsonObject }.getOrNull() ?: return null
    val data = json.path("store", "page", "data") ?: return null
    val content = data.path("tab_view", "wiki_tab")?.get("content")?.stringOrNull() ?: return null
    val tab = data["tab"] as? JsonObject
    val song = tab?.get("song_name")?.stringOrNull()
    val artist = tab?.get("artist_name")?.stringOrNull()
    val key = tab?.get("tonality_name")?.stringOrNull()
    val capo = (data.path("tab_view", "meta")?.get("capo") as? JsonPrimitive)?.content?.takeIf { it != "0" && it != "null" }
    val sheet = ChordSheets.fromUltimateGuitar(content)
    val titleLine = listOfNotNull(song, artist).joinToString(" · ").ifBlank { "Chords" }
    val chords = Chords(artist, song, key, capo, page.url)
    val note = save(titleLine + "\n" + sheet, NoteColor.MINT, source = page.url,
        extra = mapOf("kind" to JsonPrimitive("chords"), "chords" to chords.toJson()))
    return ClipResult(listOf(note.id), ClipResult.Kind.CHORDS, titleLine)
}

private fun JsonObject.path(vararg keys: String): JsonObject? {
    var o: JsonObject? = this
    for (k in keys) o = o?.get(k) as? JsonObject
    return o
}

/** HTML attribute entities (&quot; &amp; &#039;…) back to characters, without touching anything else. */
private fun decodeEntities(s: String): String = s
    .replace("&quot;", "\"").replace("&#039;", "'").replace("&#39;", "'").replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&")

// MARK: - Pinterest

internal fun Clipper.clipPinterest(url: String, post: Embed): ClipResult? {
    val page = fetchPreview(url) ?: return null
    val title = page.meta("og:title")?.takeIf { !it.equals("Pinterest", true) }
    val description = page.meta("og:description") ?: page.meta("description")
    val image = page.meta("og:image")?.let { downloadImage(it) }
    val recipe = description?.let { RecipeImport.fromText(title ?: "Recipe", it) }
    val embed = post.copy(url = page.url, title = title, caption = description?.take(2000))
    val text = recipe ?: listOfNotNull(title ?: "Pin", description?.takeIf { it != title }).joinToString("\n")
    val note = save(text, NoteColor.BLUSH, source = page.url, image = image, recipe = recipe != null, embed = embed)
    return ClipResult(listOf(note.id), if (recipe != null) ClipResult.Kind.RECIPE else ClipResult.Kind.POST, note.title)
}

// MARK: - X (Twitter)

internal fun Clipper.clipX(url: String, post: Embed): ClipResult? {
    val id = post.id ?: return null
    // The same public data X's own embeds use.
    val data = runCatching {
        Json.parseToJsonElement(fetch("https://cdn.syndication.twimg.com/tweet-result?id=$id&token=a&lang=en").html) as JsonObject
    }.getOrNull()
    val text = data?.get("text")?.stringOrNull()?.let(RecipeImport::clean)
        ?: runCatching { oembed("https://publish.twitter.com/oembed?omit_script=true&url=${enc(url)}") }.getOrNull()
            ?.get("html")?.stringOrNull()?.let { Regex("""<p[^>]*>(.*?)</p>""", RegexOption.DOT_MATCHES_ALL).find(it)?.groupValues?.get(1) }
            ?.replace(Regex("""<br\s*/?>"""), "\n")?.let(RecipeImport::clean)
    val user = data?.get("user") as? JsonObject
    val author = user?.let { "${it["name"]?.stringOrNull()} (@${it["screen_name"]?.stringOrNull()})" }
    val photos = (data?.get("mediaDetails") as? JsonArray).orEmpty().mapNotNull { (it as? JsonObject)?.get("media_url_https")?.stringOrNull() }
    val saved = photos.take(10).mapNotNull { downloadImage(it) }
    val hasVideo = (data?.get("mediaDetails") as? JsonArray).orEmpty().any { (it as? JsonObject)?.get("type")?.stringOrNull() == "video" }
    val title = author?.let { "Post by $it" } ?: "Post on X"
    val embed = post.copy(title = title, author = author, caption = text, images = if (hasVideo) emptyList() else saved.drop(1))
    val recipe = text?.let { RecipeImport.fromText(title, it) }
    val note = save(recipe ?: listOfNotNull(title, text).joinToString("\n"), NoteColor.SKY, source = url, image = saved.firstOrNull(),
        recipe = recipe != null, embed = embed)
    return ClipResult(listOf(note.id), if (recipe != null) ClipResult.Kind.RECIPE else ClipResult.Kind.POST, note.title)
}

// MARK: - Substack

internal fun Clipper.clipSubstack(url: String): ClipResult? {
    val base = Regex("""^(https?://[^/]+)""").find(url)?.value ?: return null
    val slug = Regex("""/p/([\w-]+)""").find(url)?.groupValues?.get(1) ?: return null
    val post = runCatching { Json.parseToJsonElement(fetch("$base/api/v1/posts/$slug").html) as JsonObject }.getOrNull() ?: return null
    val title = post["title"]?.stringOrNull() ?: return null
    val subtitle = post["subtitle"]?.stringOrNull()
    val body = post["body_html"]?.stringOrNull().orEmpty()
    val author = (post["publishedBylines"] as? JsonArray)?.mapNotNull { (it as? JsonObject)?.get("name")?.stringOrNull() }?.joinToString(", ")
    val audio = post["podcast_url"]?.stringOrNull()
        ?: (post["audio_items"] as? JsonArray)?.firstNotNullOfOrNull { (it as? JsonObject)?.get("audio_url")?.stringOrNull() }
    val cover = post["cover_image"]?.stringOrNull()?.let { downloadImage(it) }
    val essay = HtmlToPeel.convert(body)
    val text = listOfNotNull(title, subtitle?.let { "> $it" }, essay).joinToString("\n")
    val embed = Embed(Embed.Kind.SUBSTACK, url, slug, title, author = author, audio = audio)
    val note = save(text, NoteColor.PAPER, source = url, image = cover, embed = embed)
    return ClipResult(listOf(note.id), ClipResult.Kind.ESSAY, title)
}

// MARK: - Instagram carousels

/** All the photos of an Instagram post (its embed page lists them), saved in Peel's pictures folder. */
internal fun Clipper.instagramPhotos(post: Embed): List<String> {
    val code = post.id ?: return emptyList()
    val html = runCatching { fetch("https://www.instagram.com/p/$code/embed/captioned/").html }.getOrNull() ?: return emptyList()
    val urls = Regex(""""display_url\\?"\s*:\s*\\?"(https:[^"\\]+(?:\\\\/[^"\\]+)*)""").findAll(html).map { it.groupValues[1].replace("\\\\/", "/").replace("\\/", "/").replace("\\u0026", "&") }
        .plus(Regex("""class="EmbeddedMediaImage"[^>]*src="([^"]+)"""").findAll(html).map { it.groupValues[1].replace("&amp;", "&") })
        .distinct().take(10).toList()
    return urls.mapNotNull { downloadImage(it) }
}

// MARK: - Essays into Peel markup

/** Turns an article's HTML into Peel's markup, so it reads well and can be highlighted. */
object HtmlToPeel {
    fun convert(html: String): String {
        var s = html.replace("\r", "")
        // Drop things that aren't the essay.
        s = s.replace(Regex("""<(script|style|figure|figcaption|svg|button|form)[^>]*>.*?</\1>""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE)), "")
        s = s.replace(Regex("""<h1[^>]*>(.*?)</h1>""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))) { "\n# ${inline(it.groupValues[1])}\n" }
        s = s.replace(Regex("""<h[2-6][^>]*>(.*?)</h[2-6]>""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))) { "\n## ${inline(it.groupValues[1])}\n" }
        s = s.replace(Regex("""<blockquote[^>]*>(.*?)</blockquote>""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))) { m ->
            "\n" + inline(m.groupValues[1].replace(Regex("""</p>\s*<p[^>]*>"""), "\n")).lines().filter { it.isNotBlank() }.joinToString("\n") { "> $it" } + "\n"
        }
        s = s.replace(Regex("""<li[^>]*>(.*?)</li>""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))) { "\n• ${inline(it.groupValues[1]).replace("\n", " ")}" }
        s = s.replace(Regex("""<hr[^>]*>""", RegexOption.IGNORE_CASE), "\n---\n")
        s = s.replace(Regex("""<p[^>]*>(.*?)</p>""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))) { "\n${inline(it.groupValues[1])}\n" }
        s = inline(s)
        return s.lines().map { it.trimEnd() }
            .fold(mutableListOf<String>()) { out, line -> if (!(line.isBlank() && out.lastOrNull().isNullOrBlank())) out += line; out }
            .joinToString("\n").trim()
    }

    private fun inline(html: String): String {
        var s = html.replace(Regex("""<br\s*/?>""", RegexOption.IGNORE_CASE), "\n")
        s = s.replace(Regex("""<(strong|b)\b[^>]*>(.*?)</\1>""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))) { m ->
            m.groupValues[2].trim().takeIf { it.isNotEmpty() }?.let { "**$it**" } ?: ""
        }
        s = s.replace(Regex("""<(em|i)\b[^>]*>(.*?)</\1>""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))) { m ->
            m.groupValues[2].trim().takeIf { it.isNotEmpty() }?.let { "*$it*" } ?: ""
        }
        s = s.replace(Regex("""<a\b[^>]*href="(https?://[^"]+)"[^>]*>(.*?)</a>""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))) { m ->
            val text = m.groupValues[2].replace(Regex("<[^>]+>"), "").trim()
            if (text.isEmpty() || text.startsWith("http")) m.groupValues[1] else text
        }
        s = s.replace(Regex("<[^>]+>"), "")
        return RecipeImport.clean(s.replace("\n", "\u0000")).replace("\u0000", "\n").replace(Regex(""" *\n *"""), "\n")
    }
}

// MARK: - Searching for books, movies and shows (no accounts or keys)

data class MediaHit(
    val type: Media.Type, val title: String, val by: String?, val year: String?, val coverUrl: String?,
    val link: String?, val site: String, val genres: List<String> = emptyList(), val pages: Int? = null,
    val runtime: Int? = null, val summary: String? = null, val workKey: String? = null,
)

object MediaSearch {
    suspend fun search(clipper: Clipper, type: Media.Type, query: String): List<MediaHit> = withContext(Dispatchers.IO) {
        if (query.isBlank()) return@withContext emptyList()
        find(clipper, type, query)
    }

    /** The same, for code that's already off the main thread. */
    internal fun find(clipper: Clipper, type: Media.Type, query: String): List<MediaHit> {
        if (type == Media.Type.SHOW) runCatching { shows(clipper, query) }.getOrNull()?.takeIf { it.isNotEmpty() }?.let { return it }
        return runCatching { if (type == Media.Type.BOOK) books(clipper, query) else screen(clipper, type, query) }.getOrDefault(emptyList())
    }

    /** Shows from TVmaze: proper portrait posters, and far more than Apple sells. */
    private fun shows(clipper: Clipper, query: String): List<MediaHit> {
        val found = Json.parseToJsonElement(clipper.fetch("https://api.tvmaze.com/search/shows?q=${clipper.enc(query)}", "Peel-Notes/1.0").html) as JsonArray
        return found.mapNotNull { r ->
            val show = (r as? JsonObject)?.get("show") as? JsonObject ?: return@mapNotNull null
            MediaHit(
                Media.Type.SHOW, show["name"]?.stringOrNull() ?: return@mapNotNull null, null, show["premiered"]?.stringOrNull()?.take(4),
                (show["image"] as? JsonObject)?.get("original")?.stringOrNull(), show["url"]?.stringOrNull(), "tvmaze",
                genres = (show["genres"] as? JsonArray)?.mapNotNull { it.stringOrNull() }.orEmpty(),
                runtime = (show["averageRuntime"] as? JsonPrimitive)?.intOrNull,
                summary = show["summary"]?.stringOrNull()?.replace(Regex("<[^>]+>"), "")?.let(RecipeImport::clean),
            )
        }
    }

    private fun books(clipper: Clipper, query: String): List<MediaHit> {
        val url = "https://openlibrary.org/search.json?limit=20&fields=key,title,author_name,first_publish_year,cover_i,number_of_pages_median,subject&q=${clipper.enc(query)}"
        val docs = (Json.parseToJsonElement(clipper.fetch(url, "Peel-Notes/1.0").html) as JsonObject)["docs"] as? JsonArray ?: return emptyList()
        return docs.mapNotNull { d ->
            val o = d as? JsonObject ?: return@mapNotNull null
            val key = o["key"]?.stringOrNull()
            MediaHit(
                Media.Type.BOOK, o["title"]?.stringOrNull() ?: return@mapNotNull null,
                (o["author_name"] as? JsonArray)?.firstOrNull()?.stringOrNull(),
                (o["first_publish_year"] as? JsonPrimitive)?.content,
                (o["cover_i"] as? JsonPrimitive)?.longOrNull?.let { "https://covers.openlibrary.org/b/id/$it-L.jpg" },
                key?.let { "https://openlibrary.org$it" }, "openlibrary",
                pages = (o["number_of_pages_median"] as? JsonPrimitive)?.intOrNull,
                workKey = key,
            )
        }
    }

    private fun screen(clipper: Clipper, type: Media.Type, query: String): List<MediaHit> {
        val (media, entity) = if (type == Media.Type.MOVIE) "movie" to "movie" else "tvShow" to "tvSeason"
        val url = "https://itunes.apple.com/search?limit=25&media=$media&entity=$entity&term=${clipper.enc(query)}"
        val results = (Json.parseToJsonElement(clipper.fetch(url, "Peel-Notes/1.0").html) as JsonObject)["results"] as? JsonArray ?: return emptyList()
        val hits = results.mapNotNull { r ->
            val o = r as? JsonObject ?: return@mapNotNull null
            val title = if (type == Media.Type.MOVIE) o["trackName"]?.stringOrNull()
            else o["artistName"]?.stringOrNull() ?: o["collectionName"]?.stringOrNull()?.substringBefore(", Season")
            MediaHit(
                type, title ?: return@mapNotNull null,
                if (type == Media.Type.MOVIE) o["artistName"]?.stringOrNull() else null,
                o["releaseDate"]?.stringOrNull()?.take(4),
                o["artworkUrl100"]?.stringOrNull()?.replace("100x100", "600x600"),
                (o["trackViewUrl"] ?: o["collectionViewUrl"])?.stringOrNull(), "itunes",
                genres = listOfNotNull(o["primaryGenreName"]?.stringOrNull()),
                runtime = (o["trackTimeMillis"] as? JsonPrimitive)?.longOrNull?.let { (it / 60_000).toInt() },
                summary = o["longDescription"]?.stringOrNull(),
            )
        }
        // A show comes back once per season; keep the earliest.
        return if (type == Media.Type.SHOW) hits.groupBy { it.title.lowercase() }.map { (_, v) -> v.minBy { it.year ?: "9999" } } else hits
    }

    /** Saves a search result into the library, cover and all. */
    suspend fun add(clipper: Clipper, hit: MediaHit): ClipResult = withContext(Dispatchers.IO) {
        val summary = hit.summary ?: hit.workKey?.let { key ->
            runCatching {
                val work = Json.parseToJsonElement(clipper.fetch("https://openlibrary.org$key.json", "Peel-Notes/1.0").html) as JsonObject
                when (val d = work["description"]) {
                    is JsonPrimitive -> d.content
                    is JsonObject -> d["value"]?.stringOrNull()
                    else -> null
                }
            }.getOrNull()
        }
        val cover = hit.coverUrl?.let { clipper.downloadImage(it) }
        clipper.saveMedia(
            Media(hit.type, hit.title, hit.by, hit.year, cover, link = hit.link, site = hit.site,
                genres = hit.genres, pages = hit.pages, runtime = hit.runtime, summary = summary?.take(1500))
        )
    }
}

