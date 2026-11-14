package local.peel.android.ui

import android.content.Context
import android.graphics.Typeface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import kotlinx.coroutines.launch
import androidx.compose.foundation.border
import androidx.compose.ui.unit.dp
import local.peel.android.model.HighlightColor
import local.peel.android.model.NoteColor

// MARK: - The same choices as Peel's Settings on the Mac

enum class ThemeMode(val label: String, val emoji: String) {
    /** Glass by day, Midnight at night (follows the phone). */
    AUTO("Auto", "✨"),
    /** Coloured paper, like real stickies. */
    STICKY("Sticky", "🗒"),
    /** See-through frosted paper, tinted with the note's colour. */
    GLASS("Glass", "🫧"),
    /** Dark notes with pastel ink. */
    MIDNIGHT("Midnight", "🌙"),
}

enum class FontChoice(val label: String) {
    ROUNDED("Rounded"), HANDWRITTEN("Handwritten"), CHALKBOARD("Chalkboard"),
    MARKER("Marker"), TYPEWRITER("Typewriter"), BOOKISH("Bookish");

    /** The closest fonts every Android phone has built in. */
    val family: FontFamily
        get() = when (this) {
            ROUNDED -> FontFamily.SansSerif
            HANDWRITTEN -> FontFamily(Typeface.create("cursive", Typeface.NORMAL))
            CHALKBOARD -> FontFamily(Typeface.create("casual", Typeface.NORMAL))
            MARKER -> FontFamily(Typeface.create("sans-serif-condensed", Typeface.NORMAL))
            TYPEWRITER -> FontFamily(Typeface.create("serif-monospace", Typeface.NORMAL))
            BOOKISH -> FontFamily.Serif
        }

    /** Some faces look best a touch bigger. */
    val boost: Float get() = when (this) { HANDWRITTEN -> 1.12f; CHALKBOARD -> 0.98f; else -> 1f }
    val boldWeight: FontWeight get() = if (this == MARKER) FontWeight.ExtraBold else FontWeight.Bold
}

enum class TextSizeChoice(val label: String, val scale: Float) { SMALL("S", 0.88f), MEDIUM("M", 1f), LARGE("L", 1.18f), HUGE("XL", 1.42f) }
enum class PaperPattern(val label: String) { PLAIN("Plain"), DOTS("Dots"), GRID("Grid") }
enum class SortChoice(val label: String) { EDITED("Recently edited"), CREATED("Newest first"), TITLE("Title A–Z"), COLOR("Colour") }
enum class FormatBarMode(val label: String) { EDITING("While typing"), ALWAYS("Always"), NEVER("Never") }
enum class NoteSizeChoice(val label: String, val columns: Int) { SMALL("Small", 3), MEDIUM("Medium", 2), LARGE("Large", 1) }

/** Your look and feel, kept on the phone (each device can have its own, like the Mac). */
object Prefs {
    private const val FILE = "peel-look"
    private var context: Context? = null

    val theme = mutableStateOf(ThemeMode.GLASS)
    val font = mutableStateOf(FontChoice.ROUNDED)
    val textSize = mutableStateOf(TextSizeChoice.MEDIUM)
    val pattern = mutableStateOf(PaperPattern.PLAIN)
    val sort = mutableStateOf(SortChoice.EDITED)
    val formatBar = mutableStateOf(FormatBarMode.EDITING)
    val noteSize = mutableStateOf(NoteSizeChoice.MEDIUM)
    val newColor = mutableStateOf(NoteColor.BUTTER)
    val pen = mutableStateOf(HighlightColor.YELLOW)

    fun load(context: Context) {
        this.context = context.applicationContext
        val p = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        fun <T : Enum<T>> read(state: MutableState<T>, key: String, values: Array<T>) {
            p.getString(key, null)?.let { saved -> values.firstOrNull { it.name == saved }?.let { state.value = it } }
        }
        read(theme, "theme", ThemeMode.entries.toTypedArray())
        read(font, "font", FontChoice.entries.toTypedArray())
        read(textSize, "textSize", TextSizeChoice.entries.toTypedArray())
        read(pattern, "pattern", PaperPattern.entries.toTypedArray())
        read(sort, "sort", SortChoice.entries.toTypedArray())
        read(formatBar, "formatBar", FormatBarMode.entries.toTypedArray())
        read(noteSize, "noteSize", NoteSizeChoice.entries.toTypedArray())
        read(newColor, "newColor", NoteColor.entries.toTypedArray())
        read(pen, "pen", HighlightColor.entries.toTypedArray())
    }

    fun <T : Enum<T>> set(state: MutableState<T>, value: T) {
        state.value = value
        val key = when (state) {
            theme -> "theme"; font -> "font"; textSize -> "textSize"; pattern -> "pattern"; sort -> "sort"
            formatBar -> "formatBar"; noteSize -> "noteSize"; newColor -> "newColor"; pen -> "pen"; else -> return
        }
        context?.getSharedPreferences(FILE, Context.MODE_PRIVATE)?.edit()?.putString(key, value.name)?.apply()
        // Widgets wear the theme too.
        if (key == "theme") context?.let { ctx ->
            kotlinx.coroutines.MainScope().launch { local.peel.android.widget.Widgets.refreshAll(ctx) }
        }
    }

    /** Midnight right now? (Auto follows the phone's dark mode.) */
    fun isDark(systemDark: Boolean) = when (theme.value) {
        ThemeMode.MIDNIGHT -> true
        ThemeMode.AUTO -> systemDark
        else -> false
    }
}

// MARK: - Colours for the current theme

/** What the colours are drawn for. */
data class Look(val dark: Boolean = false, val glass: Boolean = false)

val LocalLook = staticCompositionLocalOf { Look() }

/** The Mac's "midnight" theme: deep plum paper tinted with the note's colour, glowing pastel edges. */
object Night {
    val base = Color(0xFF1F1C23)
    val ink = Color(0xFFF4EEE8)
    val chrome = Color(0xFF151317)
    val card = Color(0xFF26222B)
}

fun NoteColor.paperFor(look: Look) = when {
    look.dark -> lerp(Night.base, edge, 0.10f)
    look.glass -> lerp(Color.White, paper, if (this == NoteColor.PAPER) 0.3f else 0.78f).copy(alpha = 0.7f)
    else -> paper
}

fun NoteColor.stripFor(look: Look) = when {
    look.dark -> lerp(paperFor(look), edge, 0.16f)
    look.glass -> edge.copy(alpha = if (this == NoteColor.PAPER) 0.22f else 0.38f)
    else -> strip
}

fun NoteColor.popFor(look: Look) = if (look.dark) edge else pop
fun NoteColor.accentFor(look: Look) = if (look.dark) edge else accent
fun inkFor(look: Look) = if (look.dark) Night.ink else NoteColor.Ink

val NoteColor.paperC: Color @Composable @ReadOnlyComposable get() = paperFor(LocalLook.current)
val NoteColor.stripC: Color @Composable @ReadOnlyComposable get() = stripFor(LocalLook.current)
val NoteColor.popC: Color @Composable @ReadOnlyComposable get() = popFor(LocalLook.current)
val NoteColor.accentC: Color @Composable @ReadOnlyComposable get() = accentFor(LocalLook.current)

val LocalDarkValue: Boolean @Composable @ReadOnlyComposable get() = LocalLook.current.dark

/** Text. */
val Ink: Color @Composable @ReadOnlyComposable get() = inkFor(LocalLook.current)

/** The app's background behind the notes (see-through for glass, which paints its own backdrop). */
val Cream: Color
    @Composable @ReadOnlyComposable get() = LocalLook.current.let {
        when {
            it.dark -> Night.chrome
            it.glass -> Color.Transparent
            else -> NoteColor.Cream
        }
    }

/** A solid version of the background, for sheets and the system bars. */
val CreamSolid: Color @Composable @ReadOnlyComposable get() = if (LocalLook.current.dark) Night.chrome else NoteColor.Cream

/** Little cards, pills and fields on the background. */
val CardColor: Color
    @Composable @ReadOnlyComposable get() = LocalLook.current.let {
        when {
            it.dark -> Night.card
            it.glass -> Color.White.copy(alpha = 0.62f)
            else -> Color.White
        }
    }

/** A tag chip's (background, text) on the current background. */
fun chipColors(pair: Pair<Color, Color>, dark: Boolean): Pair<Color, Color> =
    if (dark) lerp(Night.card, pair.first, 0.18f) to pair.first else pair

/** The soft pastel wash behind everything in the glass theme. */
val GlassWash = listOf(Color(0xFFF8F1EE), Color(0xFFF2EEF8), Color(0xFFECF2F6), Color(0xFFF1F5EE))

/** The thin bright rim that makes glass read as glass (and a faint one in Midnight). */
@Composable
fun androidx.compose.ui.Modifier.glassEdge(shape: androidx.compose.ui.graphics.Shape): androidx.compose.ui.Modifier {
    val look = LocalLook.current
    return when {
        look.glass -> this.then(androidx.compose.ui.Modifier.border(1.dp, Color.White.copy(alpha = 0.75f), shape))
        look.dark -> this.then(androidx.compose.ui.Modifier.border(1.dp, Color.White.copy(alpha = 0.06f), shape))
        else -> this
    }
}
