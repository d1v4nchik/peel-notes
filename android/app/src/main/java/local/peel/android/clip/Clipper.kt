package local.peel.android.clip

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import local.peel.android.data.Store
import local.peel.android.model.Embed
import local.peel.android.model.Note
import local.peel.android.model.NoteColor
import local.peel.android.model.RecipeImport
import local.peel.android.model.Recipes
import local.peel.android.model.stringOrNull
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.util.UUID

/** What a clip became, for the little "Saved ✓" card. */
data class ClipResult(val noteIds: List<String>, val kind: Kind, val title: String) {
    enum class Kind(val label: String) {
        RECIPE("🍳 Saved as a recipe"), VIDEO("▶ Video saved"), PAGE("🌐 Page saved"), TEXT("✏️ Note saved"),
        BOOK("📚 Added to your books"), SCREEN("🎬 Added to Movies & Shows"), POST("📌 Post saved"), ESSAY("📰 Essay saved"),
        CHORDS("🎸 Chord sheet saved"),
        PICTURE("🖼 Picture saved"), PICTURES("🖼 Pictures saved"), LINK("🔗 Link saved"),
    }
}

/**
 * Peel's clipper on the phone: whatever you share to Peel (a link, some text, pictures, a video)
 * becomes a note. Recipe pages and recipe captions become proper recipes; YouTube, Instagram and
 * TikTok links become notes with a playable video.
 */
class Clipper(private val context: Context) {
    internal val store = Store.get(context)

    suspend fun clipText(text: String, subject: String?): ClipResult = withContext(Dispatchers.IO) {
        val url = Regex("""https?://\S+""").find(text)?.value?.trimEnd('.', ',', ')', '"', '\'')
        if (url != null) return@withContext clipLink(url, subject, text.replace(url, "").trim())
        // Plain text: maybe it's a recipe someone sent you.
        val title = subject?.takeIf { it.isNotBlank() } ?: text.lineSequence().first().take(80)
        val recipe = RecipeImport.fromText(title, text)
        if (recipe != null) {
            val note = save(recipe, NoteColor.PEACH, recipe = true)
            ClipResult(listOf(note.id), ClipResult.Kind.RECIPE, note.title)
        } else {
            val body = if (subject != null && subject !in text) "$subject\n$text" else text
            val note = save(body, NoteColor.BUTTER)
            ClipResult(listOf(note.id), ClipResult.Kind.TEXT, note.title)
        }
    }

    suspend fun clipLink(url: String, subject: String?, extra: String = ""): ClipResult = withContext(Dispatchers.IO) {
        // Books, movies and shows from Goodreads, Fable, Letterboxd, IMDb, Trakt, Simkl.
        MediaLinks.siteOf(url)?.let { site -> clipMedia(url, site)?.let { return@withContext it } }
        // Chord sheets from Ultimate Guitar.
        if (url.contains("ultimate-guitar.com")) clipChords(url)?.let { return@withContext it }
        val post = Embed.fromUrl(url)
        when (post?.kind) {
            Embed.Kind.PINTEREST -> clipPinterest(url, post)?.let { return@withContext it }
            Embed.Kind.X -> clipX(url, post)?.let { return@withContext it }
            Embed.Kind.SUBSTACK -> clipSubstack(url)?.let { return@withContext it }
            null -> {}
            else -> return@withContext clipVideo(url, post, extra)
        }

        val page = fetchPreview(url)
        if (page == null) {
            // Offline or blocked: keep the link anyway, nothing is lost.
            val note = save(listOf(subject ?: hostOf(url), extra).filter { it.isNotBlank() }.joinToString("\n"), NoteColor.SKY, source = url)
            return@withContext ClipResult(listOf(note.id), ClipResult.Kind.LINK, note.title)
        }
        // Substack on its own domain.
        if (page.html.contains("substackcdn.com") && page.url.contains("/p/")) clipSubstack(page.url)?.let { return@withContext it }
        val image = page.meta("og:image")?.let { downloadImage(absolute(page.url, it)) }

        // A recipe page?
        val recipe = page.jsonLd().firstNotNullOfOrNull { RecipeImport.findRecipe(it) }
        if (recipe != null) {
            RecipeImport.fromSchema(recipe)?.let { text ->
                val recipeImage = image ?: recipe["image"]?.let(::firstImageUrl)?.let { downloadImage(absolute(page.url, it)) }
                val note = save(text, NoteColor.PEACH, source = page.url, image = recipeImage, recipe = true)
                return@withContext ClipResult(listOf(note.id), ClipResult.Kind.RECIPE, note.title)
            }
        }

        val title = page.meta("og:title") ?: page.title() ?: subject ?: hostOf(url)
        val description = page.meta("og:description") ?: page.meta("description")
        val text = listOfNotNull(title, description?.let { "> $it" }, extra.takeIf { it.isNotBlank() }).joinToString("\n")
        val note = save(text, NoteColor.SKY, source = page.url, image = image)
        ClipResult(listOf(note.id), ClipResult.Kind.PAGE, note.title)
    }

    private fun clipVideo(url: String, video: Embed, extra: String): ClipResult {
        var title: String? = null
        var caption: String? = null
        var thumbnail: String? = null
        var carousel: List<String> = emptyList()
        when (video.kind) {
            Embed.Kind.YOUTUBE -> {
                runCatching { oembed("https://www.youtube.com/oembed?format=json&url=${enc(url)}") }.getOrNull()?.let {
                    title = it["title"]?.stringOrNull()
                }
                // The full description (where recipes live) is in the page's player data.
                runCatching { fetch(url) }.getOrNull()?.let { page ->
                    caption = Regex(""""shortDescription":"((?:[^"\\]|\\.)*)"""").find(page.html)?.groupValues?.get(1)?.let(::unescapeJson)
                    if (title == null) title = page.meta("og:title")
                }
                thumbnail = downloadImage("https://i.ytimg.com/vi/${video.id}/hqdefault.jpg")
            }
            Embed.Kind.TIKTOK -> {
                runCatching { oembed("https://www.tiktok.com/oembed?url=${enc(url)}") }.getOrNull()?.let {
                    caption = it["title"]?.stringOrNull()
                    title = it["author_name"]?.stringOrNull()?.let { a -> "TikTok by $a" }
                    thumbnail = it["thumbnail_url"]?.stringOrNull()?.let(::downloadImage)
                }
            }
            Embed.Kind.INSTAGRAM -> {
                runCatching { fetch(url, userAgent = "facebookexternalhit/1.1") }.getOrNull()?.let { page ->
                    val description = page.meta("og:description") ?: page.meta("description")
                    // "123 likes, 4 comments - someone on May 1, 2026: "the caption…""
                    caption = description?.let { d -> Regex(""":\s*["“](.*)["”]\s*\.?$""", RegexOption.DOT_MATCHES_ALL).find(d)?.groupValues?.get(1) ?: d }
                    title = page.meta("og:title")?.substringBefore(" on Instagram")?.let { "Instagram · $it" }
                    thumbnail = page.meta("og:image")?.let { downloadImage(it.replace("&amp;", "&")) }
                }
                // Every photo of a carousel, so it shows natively (no slow web player for pictures).
                carousel = instagramPhotos(video).drop(1)
            }
            else -> {}
        }
        val name = title ?: "${video.kind.label} video"
        val recipe = caption?.let { RecipeImport.fromText(cleanTitle(name, caption), it) }
        val embed = video.copy(title = title, images = carousel, caption = caption?.take(2000))
        val note = if (recipe != null) {
            save(recipe, NoteColor.PEACH, source = url, image = thumbnail, recipe = true, embed = embed)
        } else {
            val body = caption?.lines()?.map { it.trim() }?.filter { it.isNotBlank() }?.take(12)?.joinToString("\n")
            save(listOfNotNull(name, body, extra.takeIf { it.isNotBlank() }).joinToString("\n"), NoteColor.LILAC, source = url, image = thumbnail, embed = embed)
        }
        return ClipResult(listOf(note.id), if (recipe != null) ClipResult.Kind.RECIPE else ClipResult.Kind.VIDEO, note.title)
    }

    /** A caption's first line usually names the dish better than "Instagram · someone". */
    private fun cleanTitle(fallback: String, caption: String): String {
        val first = caption.lineSequence().map { it.trim() }.firstOrNull { it.isNotBlank() } ?: return fallback
        val clean = first.replace(Regex("""[#@]\S+"""), "").trim().trimEnd(':', '!', '.')
        return if (clean.length in 3..60) clean else fallback
    }

    suspend fun clipImages(uris: List<Uri>, caption: String?): ClipResult = withContext(Dispatchers.IO) {
        val ids = uris.mapNotNull { uri ->
            val name = displayName(uri).orEmpty()
            val file = store.importImage(uri) ?: return@mapNotNull null
            val shot = name.contains("screenshot", true) || name.contains("screen_shot", true) || name.contains("Screen Shot")
            val note = save(caption?.takeIf { it.isNotBlank() } ?: "", NoteColor.BUTTER, image = file)
            store.update(note.id) { it.with("isScreenshot" to JsonPrimitive(shot)) }
            note.id
        }
        ClipResult(ids, if (ids.size > 1) ClipResult.Kind.PICTURES else ClipResult.Kind.PICTURE,
            if (ids.size > 1) "${ids.size} pictures" else caption?.takeIf { it.isNotBlank() } ?: "Picture")
    }

    suspend fun clipVideoFile(uri: Uri, caption: String?): ClipResult = withContext(Dispatchers.IO) {
        val ext = displayName(uri)?.substringAfterLast('.', "mp4")?.lowercase()?.takeIf { it in setOf("mp4", "mov", "webm", "m4v") } ?: "mp4"
        val name = UUID.randomUUID().toString().uppercase() + "." + ext
        context.contentResolver.openInputStream(uri)?.use { input -> store.imageFile(name).outputStream().use { input.copyTo(it) } }
        // A still from the video, as its picture.
        val thumb = runCatching {
            val retriever = MediaMetadataRetriever()
            retriever.setDataSource(store.imageFile(name).path)
            val frame = retriever.getFrameAtTime(500_000)
            retriever.release()
            frame?.let(::saveBitmap)
        }.getOrNull()
        val title = caption?.takeIf { it.isNotBlank() } ?: "Video"
        val note = save(title, NoteColor.LILAC, image = thumb, embed = Embed(Embed.Kind.VIDEO, null, null, null, name))
        ClipResult(listOf(note.id), ClipResult.Kind.VIDEO, note.title)
    }

    // MARK: Saving

    internal fun save(
        text: String, color: NoteColor, source: String? = null, image: String? = null,
        recipe: Boolean = false, embed: Embed? = null,
        extra: Map<String, kotlinx.serialization.json.JsonElement?> = emptyMap(),
    ): Note {
        val note = store.create(color, text)
        if (recipe) store.addTag(Recipes.tagInfo)
        store.update(note.id) { n ->
            var u = n.with(
                "source" to source?.let { JsonPrimitive(it) },
                "image" to image?.let { JsonPrimitive(it) },
                "embed" to embed?.toJson(),
                // Clips are kept, like on the Mac, rather than left as loose stickies.
                "saved" to JsonPrimitive(true),
                "isOpen" to JsonPrimitive(false),
                *extra.toList().toTypedArray(),
            )
            if (recipe) u = u.withTags(listOf(Recipes.TAG))
            u
        }
        return store.note(note.id) ?: note
    }

    // MARK: The web

    class Page(val url: String, val html: String) {
        fun meta(name: String): String? {
            val patterns = listOf(
                Regex("""<meta[^>]+(?:property|name)=["']${Regex.escape(name)}["'][^>]*content=["']([^"']*)["']""", RegexOption.IGNORE_CASE),
                Regex("""<meta[^>]+content=["']([^"']*)["'][^>]*(?:property|name)=["']${Regex.escape(name)}["']""", RegexOption.IGNORE_CASE),
            )
            return patterns.firstNotNullOfOrNull { it.find(html)?.groupValues?.get(1) }?.let(RecipeImport::clean)?.takeIf { it.isNotBlank() }
        }

        fun title(): String? = Regex("""<title[^>]*>(.*?)</title>""", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))
            .find(html)?.groupValues?.get(1)?.let(RecipeImport::clean)?.takeIf { it.isNotBlank() }

        fun jsonLd(): List<kotlinx.serialization.json.JsonElement> =
            Regex("""<script[^>]*application/ld\+json[^>]*>(.*?)</script>""", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))
                .findAll(html).mapNotNull { runCatching { Json.parseToJsonElement(it.groupValues[1].trim()) }.getOrNull() }.toList()
    }

    internal fun open(url: String, userAgent: String): HttpURLConnection {
        var current = url
        repeat(6) {
            val c = URL(current).openConnection() as HttpURLConnection
            c.instanceFollowRedirects = false
            c.connectTimeout = 8_000
            c.readTimeout = 12_000
            c.setRequestProperty("User-Agent", userAgent)
            c.setRequestProperty("Accept-Language", "en")
            if (c.responseCode in 300..399) {
                current = absolute(current, c.getHeaderField("Location") ?: return c)
                c.disconnect()
            } else return c
        }
        error("too many redirects")
    }

    internal fun fetch(url: String, userAgent: String = BROWSER): Page {
        val c = open(url, userAgent)
        val bytes = c.inputStream.use { it.readUpTo(3_000_000) }
        return Page(c.url.toString(), bytes.decodeToString())
    }

    /** A page as a link preview would see it: some sites show browsers a bot check but serve previews normally. */
    internal fun fetchPreview(url: String): Page? {
        val first = runCatching { fetch(url) }.getOrNull()
        if (first != null && (first.meta("og:title") != null || first.title() != null)) return first
        return runCatching { fetch(url, userAgent = "facebookexternalhit/1.1") }.getOrNull()?.takeIf { it.html.isNotBlank() } ?: first
    }

    internal fun oembed(url: String): JsonObject = Json.parseToJsonElement(fetch(url).html) as JsonObject

    /** Saves a picture from the web into Peel's pictures folder (as JPEG). */
    internal fun downloadImage(url: String, change: (Bitmap) -> Bitmap = { it }): String? = runCatching {
        val c = open(url, BROWSER)
        val bytes = c.inputStream.use { it.readUpTo(15_000_000) }
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
        saveBitmap(change(bitmap))
    }.getOrNull()

    internal fun saveBitmap(bitmap: Bitmap): String {
        var b = bitmap
        val longest = maxOf(b.width, b.height)
        if (longest > 1800) b = Bitmap.createScaledBitmap(b, b.width * 1800 / longest, b.height * 1800 / longest, true)
        val name = UUID.randomUUID().toString().uppercase() + ".jpg"
        val out = ByteArrayOutputStream()
        b.compress(Bitmap.CompressFormat.JPEG, 86, out)
        store.imageFile(name).writeBytes(out.toByteArray())
        return name
    }

    private fun firstImageUrl(e: kotlinx.serialization.json.JsonElement): String? = when (e) {
        is JsonPrimitive -> e.content
        is JsonArray -> e.firstNotNullOfOrNull(::firstImageUrl)
        is JsonObject -> e["url"]?.stringOrNull()
        else -> null
    }

    private fun displayName(uri: Uri): String? = runCatching {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        }
    }.getOrNull() ?: uri.lastPathSegment

    internal fun absolute(base: String, href: String): String = runCatching { URI(base).resolve(href.trim()).toString() }.getOrDefault(href)
    internal fun hostOf(url: String) = runCatching { URI(url).host?.removePrefix("www.") }.getOrNull() ?: url
    internal fun enc(s: String) = java.net.URLEncoder.encode(s, "UTF-8")

    internal fun unescapeJson(s: String): String =
        runCatching { (Json.parseToJsonElement("\"$s\"") as JsonPrimitive).content }.getOrDefault(s.replace("\\n", "\n"))

    internal fun java.io.InputStream.readUpTo(limit: Int): ByteArray {
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(32 * 1024)
        while (out.size() < limit) {
            val n = read(buffer)
            if (n < 0) break
            out.write(buffer, 0, n)
        }
        return out.toByteArray()
    }

    companion object {
        const val BROWSER = "Mozilla/5.0 (Linux; Android 14; Pixel) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0 Mobile Safari/537.36"
    }
}
