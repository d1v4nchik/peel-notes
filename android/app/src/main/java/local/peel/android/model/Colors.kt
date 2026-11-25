package local.peel.android.model

import androidx.compose.ui.graphics.Color
import kotlinx.serialization.Serializable

private fun hex(value: Long, alpha: Float = 1f) = Color(
    red = ((value shr 16) and 0xFF) / 255f,
    green = ((value shr 8) and 0xFF) / 255f,
    blue = (value and 0xFF) / 255f,
    alpha = alpha,
)

/** The same papers as Peel on the Mac. */
enum class NoteColor(
    val key: String,
    val label: String,
    val emoji: String,
    val paper: Color,
    val edge: Color,
    val highlight: Color,
    val deep: Color,
    /** The same paper at night: still clearly its colour, just dimmed, so a green note stays green in the dark. */
    val night: Color,
) {
    BUTTER("butter", "Butter", "🧈", hex(0xFFF4B8), hex(0xFBE58F), hex(0xFFC93C, 0.8f), hex(0xD99A00), hex(0x4A4128)),
    PEACH("peach", "Peach", "🍑", hex(0xFFDCC2), hex(0xFFC79E), hex(0xFF9F68, 0.7f), hex(0xE8722E), hex(0x4F372B)),
    BLUSH("blush", "Blush", "🌸", hex(0xFFD6E4), hex(0xFFBAD0), hex(0xFF8FB3, 0.7f), hex(0xE5487F), hex(0x4D2E3C)),
    MINT("mint", "Mint", "🌿", hex(0xD3F3DF), hex(0xB2E6C6), hex(0x7FD9A2, 0.75f), hex(0x2FA266), hex(0x2B4636)),
    SKY("sky", "Sky", "☁️", hex(0xD2E9FF), hex(0xB0D6FA), hex(0x7DBDF5, 0.75f), hex(0x2F80D8), hex(0x283D52)),
    LILAC("lilac", "Lilac", "🪻", hex(0xE6DBFF), hex(0xCFBDF9), hex(0xAE92F0, 0.65f), hex(0x8159DB), hex(0x3A3152)),
    /** Clean white paper with golden accents, like the Notes app. */
    PAPER("paper", "Notes", "📝", hex(0xFFFEFA), hex(0xF3EEE1), hex(0xFFE27A, 0.9f), hex(0xE2A100), hex(0x2C2A26));

    /** Ticked checkboxes, bullets and numbers. */
    val pop: Color get() = if (this == PAPER) Gold else deep

    /** Little buttons. */
    val accent: Color get() = if (this == PAPER) Gold else Ink

    /** The paper's top strip. */
    val strip: Color get() = if (this == PAPER) hex(0xF6F3EB) else edge

    companion object {
        val Ink = hex(0x4A3B32)
        val Gold = hex(0xE0A100)
        val Heart = hex(0xFF6F9C)
        val Link = hex(0x2F66D0)
        val Cream = hex(0xFFF9F2)
        fun from(key: String?) = entries.firstOrNull { it.key == key } ?: BUTTER
    }
}

/** Highlighter pens, written as ==yellow== or =p=pink=p= and so on. */
enum class HighlightColor(val marker: String, val label: String, val ink: Color) {
    YELLOW("==", "Yellow", hex(0xFFE14D)),
    PINK("=p=", "Pink", hex(0xFFA3C8)),
    GREEN("=g=", "Green", hex(0xA8E6A1)),
    BLUE("=b=", "Blue", hex(0x9FD2FF)),
    ORANGE("=o=", "Orange", hex(0xFFC078)),
    PURPLE("=l=", "Purple", hex(0xD3B8FF));

    val fill: Color get() = ink.copy(alpha = 0.85f)

    companion object {
        fun from(marker: String) = entries.firstOrNull { it.marker == marker } ?: YELLOW
    }
}

/** Tags Peel works out by itself from what a note is. */
object AutoTag {
    const val WEB = "🌐 web"
    const val SCREENSHOT = "📸 screenshot"
    const val PICTURE = "🖼 picture"
    const val TODO = "✅ to-do"
    const val VIDEO = "🎬 video"
    val ALL = listOf(WEB, SCREENSHOT, PICTURE, TODO, VIDEO)
}

/** A tag in the library: same JSON as the Mac's UserDefaults "tagLibrary". */
@Serializable
data class TagInfo(val name: String, val hue: Int, val emoji: String? = null) {
    val label: String get() = emoji?.let { "$it $name" } ?: name
}

object Tags {
    /** Pastel chip colours: (background, text). */
    val hues: List<Pair<Color, Color>> = listOf(
        hex(0xFFE7A3) to hex(0x8A5A00), hex(0xFFD3BD) to hex(0x9A3F12),
        hex(0xFFD0E0) to hex(0xA3194D), hex(0xC9F0D8) to hex(0x16683F),
        hex(0xCFE5FF) to hex(0x1D5A9E), hex(0xE3D6FF) to hex(0x5532A8),
        hex(0xD8F1F0) to hex(0x1F6B68), hex(0xF0E3D3) to hex(0x6B4A2B),
    )

    private val fixed = mapOf(
        AutoTag.WEB to 4, AutoTag.SCREENSHOT to 5, AutoTag.PICTURE to 6, AutoTag.TODO to 3, AutoTag.VIDEO to 5,
        "important" to 0, "idea" to 1, "work" to 7, "home" to 3, "shopping" to 6, "personal" to 2,
    )

    val suggested = listOf("⭐️" to "important", "💡" to "idea", "💼" to "work", "🏠" to "home", "🛒" to "shopping", "💌" to "personal")

    val emojiChoices = listOf(
        "⭐️", "✨", "💡", "📌", "✅", "❗️", "🔔", "🎯", "🔥", "📍", "⏰",
        "❤️", "🩷", "💕", "💌", "🥰", "😊", "🫶", "🙏", "💭",
        "🌸", "🌷", "🌻", "🌿", "🍀", "🌙", "☁️", "🌈", "🫧", "🐱", "🐶", "🐰", "🦋",
        "🍓", "🍋", "🍑", "🍰", "🧁", "☕️", "🧋", "🍵",
        "📚", "📖", "✏️", "📝", "📅", "💼", "🎓", "💻", "🎧", "🎨", "📷", "🎀",
        "🏠", "🛒", "✈️", "💪", "🧘", "💰", "🎁", "🛍", "🧹", "💊", "✝️", "🧸",
    )

    /** The colour a brand-new tag starts with (always the same for the same name, same as the Mac). */
    fun defaultHue(tag: String): Int {
        fixed[tag]?.let { return it }
        var acc = 7u
        tag.codePoints().forEach { acc = acc * 31u + it.toUInt() }
        return (acc % hues.size.toUInt()).toInt()
    }

    fun colors(hue: Int): Pair<Color, Color> = hues[((hue % hues.size) + hues.size) % hues.size]

    /** Splits "⭐️ important" into ("⭐️", "important"). */
    fun split(raw: String): Pair<String?, String> {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return null to trimmed
        val first = trimmed.codePointAt(0)
        if (Character.isLetterOrDigit(first) || first == '#'.code) return null to trimmed
        val firstLength = Character.charCount(first)
        // Take the whole emoji (variation selectors and joiners included).
        var end = firstLength
        while (end < trimmed.length) {
            val cp = trimmed.codePointAt(end)
            if (cp == 0xFE0F || cp == 0x200D || (cp in 0x1F3FB..0x1F3FF)) {
                end += Character.charCount(cp)
                if (cp == 0x200D && end < trimmed.length) end += Character.charCount(trimmed.codePointAt(end))
            } else break
        }
        val rest = trimmed.substring(end).trim()
        return if (rest.isEmpty()) null to trimmed else trimmed.substring(0, end) to rest
    }
}
