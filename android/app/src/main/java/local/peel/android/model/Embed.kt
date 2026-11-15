package local.peel.android.model

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.net.URI

/**
 * A video in a note: a YouTube / Instagram / TikTok link, or a video file in Peel's pictures folder.
 * Stored as the note's "embed" field; for links it can always be worked out again from `source`,
 * so a Mac that doesn't know the field yet loses nothing.
 */
data class Embed(val kind: Kind, val url: String?, val id: String?, val title: String? = null, val file: String? = null) {
    enum class Kind(val key: String, val label: String) {
        YOUTUBE("youtube", "YouTube"), INSTAGRAM("instagram", "Instagram"), TIKTOK("tiktok", "TikTok"), VIDEO("video", "Video");
        companion object { fun from(key: String?) = entries.firstOrNull { it.key == key } }
    }

    /** True for YouTube Shorts, reels and TikToks: tall videos. */
    val tall: Boolean get() = kind == Kind.TIKTOK || kind == Kind.INSTAGRAM || url?.contains("/shorts/") == true

    /** The page that plays it inside Peel. */
    val playerUrl: String?
        get() = when (kind) {
            Kind.YOUTUBE -> id?.let { "https://www.youtube.com/embed/$it?playsinline=1&autoplay=1&rel=0" }
            Kind.INSTAGRAM -> id?.let { "https://www.instagram.com/${if (url?.contains("/reel") == true) "reel" else "p"}/$it/embed/captioned/" }
            Kind.TIKTOK -> id?.let { "https://www.tiktok.com/embed/v2/$it" }
            Kind.VIDEO -> null
        }

    fun toJson(): JsonObject = JsonObject(
        buildMap {
            put("kind", JsonPrimitive(kind.key))
            url?.let { put("url", JsonPrimitive(it)) }
            title?.let { put("title", JsonPrimitive(it)) }
            file?.let { put("file", JsonPrimitive(it)) }
        }
    )

    companion object {
        private val youtube = listOf(
            Regex("""youtu\.be/([\w-]{6,})"""),
            Regex("""youtube\.com/(?:watch\?(?:.*&)?v=|shorts/|embed/|live/)([\w-]{6,})"""),
        )
        private val instagram = Regex("""instagram\.com/(?:[\w.]+/)?(?:p|reel|reels|tv)/([\w-]+)""")
        private val tiktok = Regex("""tiktok\.com/.*?/video/(\d+)""")

        /** Recognises a video link, or null for an ordinary page. */
        fun fromUrl(url: String, title: String? = null): Embed? {
            youtube.firstNotNullOfOrNull { it.find(url) }?.let { return Embed(Kind.YOUTUBE, url, it.groupValues[1], title) }
            instagram.find(url)?.let { return Embed(Kind.INSTAGRAM, url, it.groupValues[1], title) }
            tiktok.find(url)?.let { return Embed(Kind.TIKTOK, url, it.groupValues[1], title) }
            return null
        }

        fun isVideoHost(url: String): Boolean {
            val host = runCatching { URI(url).host?.removePrefix("www.")?.removePrefix("m.") }.getOrNull() ?: return false
            return host in setOf("youtube.com", "youtu.be", "instagram.com", "tiktok.com", "vm.tiktok.com")
        }

        fun of(note: Note): Embed? {
            (note.raw["embed"] as? JsonObject)?.let { o ->
                val kind = Kind.from(o["kind"]?.stringOrNull())
                val url = o["url"]?.stringOrNull()
                val title = o["title"]?.stringOrNull()
                if (kind == Kind.VIDEO) return Embed(Kind.VIDEO, url, null, title, o["file"]?.stringOrNull())
                url?.let { u -> fromUrl(u, title)?.let { return it } }
            }
            return note.source?.let { fromUrl(it) }
        }
    }
}

val Note.embed: Embed? get() = Embed.of(this)
