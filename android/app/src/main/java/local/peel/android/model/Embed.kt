package local.peel.android.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.net.URI

/**
 * A post or video in a note: YouTube / Instagram / TikTok / Pinterest / X / Substack, or a video file.
 * Stored as the note's "embed" field (see docs/MAC-PARITY.md). For links it can be worked out again from
 * `source`, so an app that drops the field loses nothing important.
 */
data class Embed(
    val kind: Kind,
    val url: String?,
    val id: String?,
    val title: String? = null,
    val file: String? = null,
    /** Extra pictures (carousels, multi-photo posts), saved in Peel's pictures folder. */
    val images: List<String> = emptyList(),
    val author: String? = null,
    val caption: String? = null,
    /** A Substack post's audio (an mp3 address). */
    val audio: String? = null,
) {
    enum class Kind(val key: String, val label: String) {
        YOUTUBE("youtube", "YouTube"), INSTAGRAM("instagram", "Instagram"), TIKTOK("tiktok", "TikTok"),
        VIDEO("video", "Video"), PINTEREST("pinterest", "Pinterest"), X("x", "X"), SUBSTACK("substack", "Substack"),
        /** A picture note with several pictures of your own (not a post from anywhere). */
        PHOTOS("photos", "Photos");
        companion object { fun from(key: String?) = entries.firstOrNull { it.key == key } }
    }

    /** Videos that play (Pinterest pins and Substack posts are read, not played). */
    val playable: Boolean get() = kind in setOf(Kind.YOUTUBE, Kind.INSTAGRAM, Kind.TIKTOK, Kind.VIDEO, Kind.X)

    /**
     * Whether this note's post is really a video (so it gets ▶). Photo posts on Instagram or X,
     * carousels and Pinterest pins are pictures, not videos.
     */
    fun isVideoIn(note: Note): Boolean = when (kind) {
        Kind.YOUTUBE, Kind.TIKTOK -> true
        Kind.VIDEO -> file != null
        Kind.INSTAGRAM -> url?.let { it.contains("/reel") || it.contains("/tv/") } == true
        Kind.X -> false
        else -> false
    }

    /** A post or video from Instagram, Pinterest, X, TikTok or YouTube (not an essay). */
    val isPost: Boolean get() = kind != Kind.SUBSTACK && kind != Kind.VIDEO && kind != Kind.PHOTOS

    /** True for YouTube Shorts, reels and TikToks: tall videos. */
    val tall: Boolean get() = kind == Kind.TIKTOK || kind == Kind.INSTAGRAM || kind == Kind.X || url?.contains("/shorts/") == true

    /** The page that plays it inside Peel. */
    val playerUrl: String?
        get() = when (kind) {
            Kind.YOUTUBE -> id?.let { "https://www.youtube.com/embed/$it?playsinline=1&autoplay=1&rel=0" }
            Kind.INSTAGRAM -> id?.let { "https://www.instagram.com/${if (url?.contains("/reel") == true) "reel" else "p"}/$it/embed/" }
            Kind.TIKTOK -> id?.let { "https://www.tiktok.com/embed/v2/$it" }
            Kind.X -> id?.let { "https://platform.twitter.com/embed/Tweet.html?id=$it&dnt=true" }
            else -> null
        }

    fun toJson(): JsonObject = JsonObject(
        buildMap {
            put("kind", JsonPrimitive(kind.key))
            url?.let { put("url", JsonPrimitive(it)) }
            title?.let { put("title", JsonPrimitive(it)) }
            file?.let { put("file", JsonPrimitive(it)) }
            if (images.isNotEmpty()) put("images", JsonArray(images.map { JsonPrimitive(it) }))
            author?.let { put("author", JsonPrimitive(it)) }
            caption?.let { put("caption", JsonPrimitive(it)) }
            audio?.let { put("audio", JsonPrimitive(it)) }
        }
    )

    companion object {
        private val youtube = listOf(
            Regex("""youtu\.be/([\w-]{6,})"""),
            Regex("""youtube\.com/(?:watch\?(?:.*&)?v=|shorts/|embed/|live/)([\w-]{6,})"""),
        )
        private val instagram = Regex("""instagram\.com/(?:[\w.]+/)?(?:p|reel|reels|tv)/([\w-]+)""")
        private val tiktok = Regex("""tiktok\.com/.*?/video/(\d+)""")
        private val pinterest = Regex("""(?:pinterest\.[a-z.]+/pin/([\w-]+)|pin\.it/([\w-]+))""")
        private val x = Regex("""(?:x|twitter)\.com/\w+/status(?:es)?/(\d+)""")
        private val substack = Regex("""https?://([\w-]+)\.substack\.com/p/([\w-]+)""")

        /** Recognises a post or video link, or null for an ordinary page. */
        fun fromUrl(url: String, title: String? = null): Embed? {
            youtube.firstNotNullOfOrNull { it.find(url) }?.let { return Embed(Kind.YOUTUBE, url, it.groupValues[1], title) }
            instagram.find(url)?.let { return Embed(Kind.INSTAGRAM, url, it.groupValues[1], title) }
            tiktok.find(url)?.let { return Embed(Kind.TIKTOK, url, it.groupValues[1], title) }
            pinterest.find(url)?.let { m -> return Embed(Kind.PINTEREST, url, m.groupValues[1].ifEmpty { m.groupValues[2] }, title) }
            x.find(url)?.let { return Embed(Kind.X, url, it.groupValues[1], title) }
            substack.find(url)?.let { return Embed(Kind.SUBSTACK, url, it.groupValues[2], title) }
            return null
        }

        fun isVideoHost(url: String): Boolean {
            val host = runCatching { URI(url).host?.removePrefix("www.")?.removePrefix("m.") }.getOrNull() ?: return false
            return host in setOf("youtube.com", "youtu.be", "instagram.com", "tiktok.com", "vm.tiktok.com")
        }

        fun of(note: Note): Embed? {
            (note.raw["embed"] as? JsonObject)?.let { o ->
                val kind = Kind.from(o["kind"]?.stringOrNull()) ?: return@let
                val url = o["url"]?.stringOrNull()
                val parsed = url?.let { fromUrl(it) }
                // Pictures added to something saved from a post: still that post, with all its pictures.
                if (kind == Kind.PHOTOS) note.source?.let { fromUrl(it) }?.let { post ->
                    return post.copy(images = (o["images"] as? JsonArray)?.mapNotNull { it.stringOrNull() }.orEmpty())
                }
                return Embed(
                    kind, url, parsed?.id,
                    title = o["title"]?.stringOrNull(),
                    file = o["file"]?.stringOrNull(),
                    images = (o["images"] as? JsonArray)?.mapNotNull { it.stringOrNull() }.orEmpty(),
                    author = o["author"]?.stringOrNull(),
                    caption = o["caption"]?.stringOrNull(),
                    audio = o["audio"]?.stringOrNull(),
                )
            }
            return note.source?.let { fromUrl(it) }
        }
    }
}

val Note.embed: Embed? get() = memo("embed") { Embed.of(this) }
