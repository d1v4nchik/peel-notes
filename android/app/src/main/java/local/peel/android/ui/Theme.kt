package local.peel.android.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.Typography
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import local.peel.android.data.Store
import local.peel.android.model.NoteColor

/** Peel's type, in the font and size you picked in Settings (same choices as the Mac). */
object PeelType {
    private fun style(size: Float, line: Float, bold: Boolean): TextStyle {
        val font = Prefs.font.value
        val scale = Prefs.textSize.value.scale * font.boost
        return TextStyle(
            fontFamily = font.family,
            fontWeight = if (bold) font.boldWeight else FontWeight.Normal,
            fontSize = (size * scale).sp,
            lineHeight = (line * scale).sp,
        )
    }

    val title get() = style(21f, 27f, true)
    val heading get() = style(19f, 25f, true)
    val subheading get() = style(17f, 23f, true)
    val body get() = style(16f, 23f, false)
    /** Labels and buttons stay a steady size so the app around your notes doesn't jump about. */
    val small get() = TextStyle(fontFamily = FontFamily.SansSerif, fontSize = 13.sp, lineHeight = 18.sp)
}

@Composable
fun PeelTheme(content: @Composable () -> Unit) {
    val systemDark = androidx.compose.foundation.isSystemInDarkTheme()
    val look = Prefs.look(systemDark)
    MaterialTheme(
        colorScheme = if (look.dark) androidx.compose.material3.darkColorScheme(
            primary = NoteColor.Heart,
            onPrimary = Color.White,
            background = Night.chrome,
            surface = Night.card,
            surfaceContainerLow = Night.card,
            surfaceContainer = Night.card,
            surfaceContainerHigh = Night.card,
            onSurface = Night.ink,
            onBackground = Night.ink,
            secondaryContainer = Color(0xFF3A2A33),
            onSecondaryContainer = Night.ink,
        ) else lightColorScheme(
            primary = NoteColor.Heart,
            onPrimary = Color.White,
            background = NoteColor.Cream,
            surface = NoteColor.Cream,
            surfaceContainer = NoteColor.Cream,
            surfaceContainerLow = NoteColor.Cream,
            surfaceContainerHigh = Color.White,
            onSurface = NoteColor.Ink,
            onBackground = NoteColor.Ink,
            secondaryContainer = Color(0xFFFFE6EE),
            onSecondaryContainer = NoteColor.Ink,
        ),
        typography = Typography(
            bodyLarge = PeelType.body, bodyMedium = PeelType.body.copy(fontSize = 15.sp),
            titleLarge = PeelType.title, titleMedium = PeelType.heading, labelLarge = PeelType.small.copy(fontWeight = FontWeight.SemiBold),
        ),
    ) {
        androidx.compose.runtime.CompositionLocalProvider(
            LocalLook provides look,
            androidx.compose.material3.LocalContentColor provides inkFor(look),
            content = content,
        )
    }
}

/** Peel's round checkbox: a soft ring, or a filled circle with a white tick. */
@Composable
fun RoundCheckbox(checked: Boolean, color: Color, size: Dp = 20.dp, modifier: Modifier = Modifier) {
    val tickColor = if (LocalLook.current.dark) Night.base else Color.White
    // Ticking pops the circle in with a little bounce and draws the tick.
    val fill by androidx.compose.animation.core.animateFloatAsState(
        if (checked) 1f else 0f,
        androidx.compose.animation.core.spring(dampingRatio = 0.45f, stiffness = 420f), label = "tick",
    )
    Canvas(modifier.size(size)) {
        val d = this.size.minDimension
        drawCircle(color.copy(alpha = 0.55f * (1f - fill.coerceIn(0f, 1f))), radius = d / 2 - 1.6.dp.toPx() / 2 - 0.8.dp.toPx() / 2, style = Stroke(1.6.dp.toPx()))
        if (fill > 0.01f) {
            drawCircle(color, radius = d / 2 * fill.coerceAtMost(1.15f))
            val tick = Path().apply {
                moveTo(d * 0.28f, d * 0.52f)
                lineTo(d * 0.44f, d * 0.67f)
                lineTo(d * 0.73f, d * 0.36f)
            }
            drawPath(tick, tickColor.copy(alpha = fill.coerceIn(0f, 1f)), style = Stroke(width = d * 0.13f, cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}

/** Dot, ring or dash, by indent level. */
@Composable
fun Bullet(level: Int, color: Color, modifier: Modifier = Modifier) {
    Canvas(modifier.size(7.dp)) {
        val d = size.minDimension
        when (level % 3) {
            0 -> drawCircle(color)
            1 -> drawCircle(color, radius = d / 2 - 0.7.dp.toPx(), style = Stroke(1.4.dp.toPx()))
            else -> drawLine(color.copy(alpha = 0.8f), Offset(0f, d / 2), Offset(d, d / 2), strokeWidth = 2.dp.toPx(), cap = StrokeCap.Round)
        }
    }
}

/** A pastel tag chip with its emoji. */
@Composable
fun TagChip(store: Store, tag: String, selected: Boolean = false, small: Boolean = false, onClick: (() -> Unit)? = null) {
    val look = LocalLook.current
    val (background, text) = if (look.serious) Ink.copy(alpha = 0.06f) to Ink.copy(alpha = 0.72f) else chipColors(store.tagColors(tag), look.dark)
    val shape = RoundedCornerShape(50)
    Row(
        Modifier
            .clip(shape)
            .background(if (selected) text.copy(alpha = 0.85f) else background)
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .padding(horizontal = if (small) 8.dp else 11.dp, vertical = if (small) 2.dp else 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            store.tagLabel(tag),
            style = (if (small) PeelType.small.copy(fontSize = 11.5.sp) else PeelType.small).copy(fontWeight = FontWeight.SemiBold),
            color = if (selected) (if (LocalLook.current.dark) Night.base else Color.White) else text,
            maxLines = 1,
        )
    }
}

@Composable
fun ColorDot(color: NoteColor, selected: Boolean, size: Dp = 30.dp, onClick: () -> Unit) {
    Box(
        Modifier
            .size(size)
            .clip(RoundedCornerShape(50))
            .background(if (selected) color.popC else color.edge)
            .clickable(onClick = onClick)
            .padding(if (selected) 3.dp else 0.dp),
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.size(size - 6.dp).clip(RoundedCornerShape(50)).background(color.paperC))
    }
}

@Composable
fun Gap(width: Dp) = Spacer(Modifier.width(width))
