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

/** How notes are drawn. Each one comes in light and dark. */
enum class StyleChoice(val label: String) {
    /** See-through frosted paper, tinted with the note's colour. */
    GLASS("Glass"),
    /** Real sticky notes: coloured paper, washi tape, a little tilt, a folded corner. */
    CUTE("Cute"),
    /** Calm and minimal: white cards with a thin line of colour. */
    SERIOUS("Serious"),
}

/** Light or dark, or whatever the phone is set to. */
enum class Appearance(val label: String) { AUTO("Auto"), LIGHT("Light"), DARK("Dark") }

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
enum class OnOff(val label: String) { ON("On"), OFF("Off") }
enum class NoteSizeChoice(val label: String, val columns: Int) { SMALL("Small", 3), MEDIUM("Medium", 2), LARGE("Large", 1) }

/** Your look and feel, kept on the phone (each device can have its own, like the Mac). */
object Prefs {
    private const val FILE = "peel-look"
    private var context: Context? = null

    val style = mutableStateOf(StyleChoice.GLASS)
    val appearance = mutableStateOf(Appearance.AUTO)
    /** Look for a new version on GitHub once a day. */
    val autoUpdate = mutableStateOf(OnOff.ON)
    val font = mutableStateOf(FontChoice.ROUNDED)
    val textSize = mutableStateOf(TextSizeChoice.MEDIUM)
    val pattern = mutableStateOf(PaperPattern.PLAIN)
    val sort = mutableStateOf(SortChoice.EDITED)
    val formatBar = mutableStateOf(FormatBarMode.EDITING)
    val noteSize = mutableStateOf(NoteSizeChoice.MEDIUM)
    val newColor = mutableStateOf(NoteColor.BUTTER)
    /** New notes get a surprise colour. */
    val randomColor = mutableStateOf(OnOff.ON)
    val pen = mutableStateOf(HighlightColor.YELLOW)

    /** Which of Want to read / Reading / Read are showing on the Books shelf (and the same for Movies & shows). */
    val bookStatuses = mutableStateOf(local.peel.android.model.Media.Status.entries.toSet())
    val screenStatuses = mutableStateOf(local.peel.android.model.Media.Status.entries.toSet())

    fun statusesFor(shelf: local.peel.android.model.Shelf) =
        if (shelf == local.peel.android.model.Shelf.SCREEN) screenStatuses else bookStatuses

    /** Turns one status on or off for a shelf, and remembers it. */
    fun toggleStatus(shelf: local.peel.android.model.Shelf, status: local.peel.android.model.Media.Status) {
        val state = statusesFor(shelf)
        state.value = if (status in state.value) state.value - status else state.value + status
        val key = if (shelf == local.peel.android.model.Shelf.SCREEN) "screenStatuses" else "bookStatuses"
        context?.getSharedPreferences(FILE, Context.MODE_PRIVATE)?.edit()?.putString(key, state.value.joinToString(",") { it.name })?.apply()
    }

    fun load(context: Context) {
        this.context = context.applicationContext
        val p = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        fun statuses(key: String) = p.getString(key, null)?.split(',')?.mapNotNull { n ->
            local.peel.android.model.Media.Status.entries.firstOrNull { it.name == n }
        }?.toSet()
        statuses("bookStatuses")?.let { bookStatuses.value = it }
        statuses("screenStatuses")?.let { screenStatuses.value = it }
        fun <T : Enum<T>> read(state: MutableState<T>, key: String, values: Array<T>) {
            p.getString(key, null)?.let { saved -> values.firstOrNull { it.name == saved }?.let { state.value = it } }
        }
        read(style, "style", StyleChoice.entries.toTypedArray())
        read(appearance, "appearance", Appearance.entries.toTypedArray())
        read(autoUpdate, "autoUpdate", OnOff.entries.toTypedArray())
        // Older versions had one "theme" setting.
        when (p.getString("theme", null)) {
            "MIDNIGHT" -> { if (!p.contains("style")) style.value = StyleChoice.CUTE; if (!p.contains("appearance")) appearance.value = Appearance.DARK }
            "STICKY" -> if (!p.contains("style")) style.value = StyleChoice.CUTE
        }
        read(font, "font", FontChoice.entries.toTypedArray())
        read(textSize, "textSize", TextSizeChoice.entries.toTypedArray())
        read(pattern, "pattern", PaperPattern.entries.toTypedArray())
        read(sort, "sort", SortChoice.entries.toTypedArray())
        read(formatBar, "formatBar", FormatBarMode.entries.toTypedArray())
        read(noteSize, "noteSize", NoteSizeChoice.entries.toTypedArray())
        read(newColor, "newColor", NoteColor.entries.toTypedArray())
        read(randomColor, "randomColor", OnOff.entries.toTypedArray())
        read(pen, "pen", HighlightColor.entries.toTypedArray())
    }

    fun <T : Enum<T>> set(state: MutableState<T>, value: T) {
        state.value = value
        val key = when (state) {
            style -> "style"; appearance -> "appearance"; autoUpdate -> "autoUpdate"; font -> "font"; textSize -> "textSize"; pattern -> "pattern"; sort -> "sort"
            formatBar -> "formatBar"; noteSize -> "noteSize"; newColor -> "newColor"; randomColor -> "randomColor"; pen -> "pen"; else -> return
        }
        context?.getSharedPreferences(FILE, Context.MODE_PRIVATE)?.edit()?.putString(key, value.name)?.apply()
        // Widgets wear the theme too.
        if (key == "style" || key == "appearance") context?.let { ctx ->
            kotlinx.coroutines.MainScope().launch { local.peel.android.widget.Widgets.refreshAll(ctx) }
        }
    }

    /** Dark right now? (Auto follows the phone's dark mode.) */
    fun isDark(systemDark: Boolean) = when (appearance.value) {
        Appearance.DARK -> true
        Appearance.LIGHT -> false
        Appearance.AUTO -> systemDark
    }

    fun look(systemDark: Boolean) = lookFor(isDark(systemDark), style.value)

    fun lookFor(dark: Boolean, s: StyleChoice) = Look(dark = dark, glass = s == StyleChoice.GLASS, cute = s == StyleChoice.CUTE, serious = s == StyleChoice.SERIOUS)

    /** The colour a new note starts with: a random one (not the same twice in a row), or your favourite. */
    fun newNoteColor(): NoteColor {
        if (randomColor.value == OnOff.OFF) return newColor.value
        var pick: NoteColor
        do { pick = NoteColor.entries.random() } while (pick == lastRandom && NoteColor.entries.size > 1)
        lastRandom = pick
        return pick
    }
    private var lastRandom: NoteColor? = null
}

// MARK: - Colours for the current theme

/** What the colours are drawn for. */
data class Look(val dark: Boolean = false, val glass: Boolean = false, val cute: Boolean = false, val serious: Boolean = false)

val LocalLook = staticCompositionLocalOf { Look() }

/** The Mac's "midnight" theme: deep plum paper tinted with the note's colour, glowing pastel edges. */
object Night {
    val base = Color(0xFF1F1C23)
    val ink = Color(0xFFF4EEE8)
    val chrome = Color(0xFF151317)
    val card = Color(0xFF26222B)
}

private val SeriousLight = Color(0xFFFFFFFF)
private val SeriousDark = Color(0xFF1C1C1F)

/*
 * The whole note is its colour, top to bottom, in every style and in the dark.
 * The top strip is just a slightly deeper shade of the same paper, never a band of colour over grey.
 */
fun NoteColor.paperFor(look: Look) = when {
    look.dark && look.glass -> night.copy(alpha = 0.86f)
    look.dark && look.serious -> lerp(SeriousDark, night, 0.75f)
    look.dark -> night
    look.serious -> lerp(SeriousLight, paper, if (this == NoteColor.PAPER) 0.6f else 0.55f)
    look.glass -> lerp(Color.White, paper, if (this == NoteColor.PAPER) 0.4f else 0.85f).copy(alpha = 0.78f)
    else -> paper
}

fun NoteColor.stripFor(look: Look) = when {
    look.dark && look.glass -> lerp(night, edge, 0.14f).copy(alpha = 0.9f)
    look.dark -> lerp(night, edge, 0.12f)
    look.serious -> lerp(paperFor(look), edge, 0.35f)
    look.glass -> lerp(Color.White, edge, if (this == NoteColor.PAPER) 0.5f else 0.95f).copy(alpha = 0.8f)
    else -> strip
}

/** A soft panel inside a note (recipe, bucket list, diary, book headers): the note's own colour, a step deeper. */
fun NoteColor.panelFor(look: Look) = when {
    look.dark -> edge.copy(alpha = 0.10f)
    else -> deep.copy(alpha = if (this == NoteColor.PAPER) 0.07f else 0.08f)
}

fun NoteColor.popFor(look: Look) = when {
    this == NoteColor.PAPER -> NoteColor.Gold
    look.dark -> edge
    else -> pop
}
fun NoteColor.accentFor(look: Look) = when {
    this == NoteColor.PAPER -> NoteColor.Gold
    look.serious -> if (look.dark) Night.ink.copy(alpha = 0.8f) else NoteColor.Ink.copy(alpha = 0.75f)
    look.dark -> edge
    else -> accent
}
fun inkFor(look: Look) = if (look.dark) Night.ink else NoteColor.Ink

val NoteColor.paperC: Color @Composable @ReadOnlyComposable get() = paperFor(LocalLook.current)
val NoteColor.stripC: Color @Composable @ReadOnlyComposable get() = stripFor(LocalLook.current)
val NoteColor.popC: Color @Composable @ReadOnlyComposable get() = popFor(LocalLook.current)
val NoteColor.accentC: Color @Composable @ReadOnlyComposable get() = accentFor(LocalLook.current)
val NoteColor.panelC: Color @Composable @ReadOnlyComposable get() = panelFor(LocalLook.current)

val LocalDarkValue: Boolean @Composable @ReadOnlyComposable get() = LocalLook.current.dark

/** Text. */
val Ink: Color @Composable @ReadOnlyComposable get() = inkFor(LocalLook.current)

/** The app's background behind the notes (see-through for glass, which paints its own backdrop). */
val Cream: Color
    @Composable @ReadOnlyComposable get() = LocalLook.current.let {
        when {
            it.glass -> Color.Transparent
            it.serious -> if (it.dark) Color(0xFF111113) else Color(0xFFF3F3F1)
            it.dark -> Night.chrome
            else -> NoteColor.Cream
        }
    }

/** A solid version of the background, for sheets and the system bars. */
val CreamSolid: Color @Composable @ReadOnlyComposable get() = LocalLook.current.let { if (it.serious) (if (it.dark) Color(0xFF111113) else Color(0xFFF3F3F1)) else if (it.dark) Night.chrome else NoteColor.Cream }

/** Little cards, pills and fields on the background. */
val CardColor: Color
    @Composable @ReadOnlyComposable get() = LocalLook.current.let {
        when {
            it.dark && it.glass -> Color.White.copy(alpha = 0.08f)
            it.serious -> if (it.dark) SeriousDark else SeriousLight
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

/** The same wash at night: deep plum into ink-blue. */
val GlassWashDark = listOf(Color(0xFF1B1720), Color(0xFF1C1A26), Color(0xFF151A22), Color(0xFF191A1D))

/** The thin bright rim that makes glass read as glass (and a faint one in Midnight). */
@Composable
fun androidx.compose.ui.Modifier.glassEdge(shape: androidx.compose.ui.graphics.Shape): androidx.compose.ui.Modifier {
    val look = LocalLook.current
    return when {
        look.glass && look.dark -> this.then(androidx.compose.ui.Modifier.border(1.dp, Color.White.copy(alpha = 0.12f), shape))
        look.glass -> this.then(androidx.compose.ui.Modifier.border(1.dp, Color.White.copy(alpha = 0.75f), shape))
        look.serious -> this.then(androidx.compose.ui.Modifier.border(1.dp, (if (look.dark) Color.White else Color.Black).copy(alpha = if (look.dark) 0.08f else 0.07f), shape))
        look.dark -> this.then(androidx.compose.ui.Modifier.border(1.dp, Color.White.copy(alpha = 0.06f), shape))
        else -> this
    }
}
