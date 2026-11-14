package local.peel.android.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import local.peel.android.model.NoteColor

/** The same look-and-feel choices as Peel's Settings on the Mac, with a little live preview. */
@Composable
fun LookSettings() {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Preview()
        Choice("Theme", Prefs.theme, ThemeMode.entries) { it.label }
        Choice("Font", Prefs.font, FontChoice.entries, preview = true) { it.label }
        Choice("Text size", Prefs.textSize, TextSizeChoice.entries) { it.label }
        Choice("Paper", Prefs.pattern, PaperPattern.entries) { it.label }
        Choice("Note size", Prefs.noteSize, NoteSizeChoice.entries) { it.label }
        Choice("Sort notes by", Prefs.sort, SortChoice.entries) { it.label }
        Choice("Format bar", Prefs.formatBar, FormatBarMode.entries) { it.label }
        Column {
            Label("New notes start as")
            Row(
                Modifier.horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                NoteColor.entries.forEach { c -> ColorDot(c, Prefs.newColor.value == c, 32.dp) { Prefs.set(Prefs.newColor, c) } }
            }
        }
    }
}

@Composable
private fun Label(text: String) {
    Text(text, style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = Ink.copy(alpha = 0.6f)), modifier = Modifier.padding(start = 4.dp, bottom = 6.dp))
}

@Composable
private fun <T : Enum<T>> Choice(
    title: String,
    state: MutableState<T>,
    options: List<T>,
    preview: Boolean = false,
    label: (T) -> String,
) {
    Column {
        Label(title)
        Row(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(50))
                .background(CardColor)
                .horizontalScroll(rememberScrollState())
                .padding(4.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            options.forEach { option ->
                val on = state.value == option
                val textStyle = if (preview && option is FontChoice) {
                    PeelType.small.copy(fontFamily = option.family, fontSize = PeelType.small.fontSize * option.boost * 1.08f)
                } else PeelType.small
                Box(
                    Modifier
                        .clip(RoundedCornerShape(50))
                        .background(if (on) NoteColor.Heart else Color.Transparent)
                        .clickable { Prefs.set(state, option) }
                        .padding(horizontal = 14.dp, vertical = 8.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(label(option), style = textStyle.copy(fontWeight = FontWeight.Bold, color = if (on) Color.White else Ink), maxLines = 1)
                }
            }
        }
    }
}

/** A tiny note drawn with the current choices. */
@Composable
private fun Preview() {
    val color = Prefs.newColor.value
    val shape = RoundedCornerShape(18.dp)
    Column(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(color.paperC),
    ) {
        Box(Modifier.fillMaxWidth().height(8.dp).background(color.stripC))
        Box {
            PaperPatternBackground(Modifier.matchParentSize(), Ink)
            Column(Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) {
                NoteText("Saturday 🌷\n☑ farmers market\n☐ ==bake== banana bread\n• call Mia", color)
            }
        }
    }
}

/** Dots or a soft grid behind the words, like the Mac's paper patterns. */
@Composable
fun PaperPatternBackground(modifier: Modifier, ink: Color) {
    val pattern = Prefs.pattern.value
    if (pattern == PaperPattern.PLAIN) return
    Canvas(modifier) {
        val step = 22.dp.toPx()
        val tint = ink.copy(alpha = if (pattern == PaperPattern.DOTS) 0.16f else 0.07f)
        var y = step
        while (y < size.height) {
            if (pattern == PaperPattern.GRID) drawLine(tint, Offset(0f, y), Offset(size.width, y), 1.dp.toPx())
            var x = step
            while (x < size.width) {
                if (pattern == PaperPattern.DOTS) drawCircle(tint, 1.4.dp.toPx(), Offset(x, y))
                x += step
            }
            y += step
        }
        if (pattern == PaperPattern.GRID) {
            var x = step
            while (x < size.width) {
                drawLine(tint, Offset(x, 0f), Offset(x, size.height), 1.dp.toPx())
                x += step
            }
        }
    }
}

@Composable
fun VSpace(height: Int) = Spacer(Modifier.height(height.dp))
