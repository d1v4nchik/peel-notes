package local.peel.android.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import local.peel.android.model.LineInfo
import local.peel.android.model.LineKind
import local.peel.android.model.Markup
import local.peel.android.model.NoteColor
import local.peel.android.model.Tables

/** A note's text cut into what gets drawn: lines, tables and dividers. */
sealed interface Piece {
    data class Line(val index: Int, val info: LineInfo, val isTitle: Boolean) : Piece
    data class Table(val start: Int, val end: Int, val rows: List<List<String>>) : Piece
    data class Divider(val index: Int) : Piece
}

fun pieces(text: String): List<Piece> {
    val lines = text.split("\n")
    val tables = Tables.groups(lines)
    val result = mutableListOf<Piece>()
    var i = 0
    while (i < lines.size) {
        val table = tables.firstOrNull { it.first == i }
        if (table != null) {
            val rows = table.filter { it != table.first + 1 }.map { Tables.cells(lines[it]) }
            result += Piece.Table(table.first, table.last, rows)
            i = table.last + 1
            continue
        }
        if (i > 0 && Markup.isDivider(lines[i])) result += Piece.Divider(i)
        else result += Piece.Line(i, Markup.line(lines[i]), i == 0)
        i++
    }
    return result
}

/** The text style for one line (title, heading, quote, ticked…). */
fun lineStyle(info: LineInfo, isTitle: Boolean, ink: Color): TextStyle {
    var style = when {
        isTitle -> PeelType.title
        info.kind == LineKind.HEADING -> PeelType.heading
        info.kind == LineKind.SUBHEADING -> PeelType.subheading
        else -> PeelType.body
    }.copy(color = ink)
    if (info.kind == LineKind.QUOTE) style = style.copy(fontStyle = FontStyle.Italic, color = ink.copy(alpha = 0.7f))
    if (info.checked) style = style.copy(color = ink.copy(alpha = 0.4f), textDecoration = TextDecoration.LineThrough)
    return style
}

const val LIST_COLUMN = 28
const val INDENT_STEP = 22

/** The round checkbox, bullet or number in front of a list line. */
@Composable
fun LineMarker(info: LineInfo, color: NoteColor, style: TextStyle, onToggle: (() -> Unit)?) {
    val density = androidx.compose.ui.platform.LocalDensity.current
    val lineHeight = with(density) {
        val lh = style.lineHeight
        when {
            lh.isSp -> lh.toDp()
            lh.isEm -> (style.fontSize.value * lh.value).sp.toDp()
            else -> (style.fontSize.value * 1.4f).sp.toDp()
        }
    }
    Box(Modifier.width(LIST_COLUMN.dp).height(lineHeight), contentAlignment = Alignment.CenterStart) {
        when (info.kind) {
            LineKind.CHECK -> RoundCheckbox(
                info.checked, color.popC, 20.dp,
                Modifier
                    .let {
                        if (onToggle == null) it else it.clickable(
                            interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = onToggle,
                        )
                    },
            )
            LineKind.BULLET -> Bullet(info.level, color.popC, Modifier.padding(start = 6.dp))
            LineKind.NUMBER -> Text(
                info.number + ".", style = style.copy(color = color.popC, fontWeight = FontWeight.Bold, fontSize = style.fontSize * 0.92f,
                    textDecoration = null, fontStyle = FontStyle.Normal),
            )
            else -> {}
        }
    }
}

/** Puts a soft bar down the left of quoted lines. */
fun Modifier.quoteBar(on: Boolean, color: Color) = if (!on) this else drawBehind {
    drawRoundRect(color.copy(alpha = 0.55f), Offset(2.dp.toPx(), 3.dp.toPx()), Size(3.dp.toPx(), size.height - 6.dp.toPx()), CornerRadius(1.5.dp.toPx()))
}.padding(start = 14.dp)

@Composable
fun DividerLine(ink: Color, modifier: Modifier = Modifier) {
    Canvas(modifier.fillMaxWidth().height(18.dp)) {
        drawLine(
            ink.copy(alpha = 0.25f), Offset(4.dp.toPx(), size.height / 2), Offset(size.width - 4.dp.toPx(), size.height / 2),
            strokeWidth = 1.5.dp.toPx(), cap = StrokeCap.Round,
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 5.dp.toPx())),
        )
    }
}

/** A table drawn as a soft rounded grid with a tinted header. */
@Composable
fun TableView(
    rows: List<List<String>>,
    color: NoteColor,
    ink: Color,
    compact: Boolean = false,
    cell: @Composable (row: Int, column: Int, text: String, style: TextStyle) -> Unit = { _, _, text, style ->
        Text(Markup.styled(text, ink).text, style = style, maxLines = if (compact) 1 else 3, overflow = TextOverflow.Ellipsis, softWrap = !compact)
    },
) {
    val columns = rows.maxOfOrNull { it.size } ?: 0
    if (columns == 0) return
    val shape = RoundedCornerShape(9.dp)
    Column(
        Modifier
            .padding(vertical = 4.dp)
            .fillMaxWidth()
            .clip(shape)
            .border(1.dp, ink.copy(alpha = 0.18f), shape),
    ) {
        rows.forEachIndexed { r, cells ->
            if (r > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(ink.copy(alpha = 0.1f)))
            Row(
                Modifier.fillMaxWidth().height(androidx.compose.foundation.layout.IntrinsicSize.Min)
                    .background(if (r == 0) color.popC.copy(alpha = 0.13f) else Color.Transparent),
            ) {
                for (c in 0 until columns) {
                    if (c > 0) Box(Modifier.width(1.dp).fillMaxHeight().background(ink.copy(alpha = 0.1f)))
                    Box(Modifier.weight(1f).padding(horizontal = if (compact) 6.dp else 8.dp, vertical = if (compact) 4.dp else 7.dp)) {
                        val style = PeelType.body.copy(color = ink, fontSize = PeelType.body.fontSize * (if (compact) 0.78f else 0.93f),
                            fontWeight = if (r == 0) FontWeight.Bold else FontWeight.Normal)
                        cell(r, c, cells.getOrElse(c) { "" }, style)
                    }
                }
            }
        }
    }
}

/**
 * A note's text, styled the way Peel does it (read-only, used on cards).
 * Checkboxes can still be ticked.
 */
@Composable
fun NoteText(
    text: String,
    color: NoteColor,
    ink: Color = Ink,
    maxPieces: Int = Int.MAX_VALUE,
    skipTitle: Boolean = false,
    compact: Boolean = false,
    chords: Boolean = false,
    ingredientIcons: Boolean = false,
    onToggle: ((Int) -> Unit)? = null,
) {
    val iconLines = remember(text, ingredientIcons) { if (ingredientIcons) local.peel.android.model.Recipes.ingredientLines(text).toSet() else emptySet() }
    val all = remember(text) { pieces(text) }
    val shown = remember(all, skipTitle, maxPieces) {
        all.filter { !(skipTitle && it is Piece.Line && it.isTitle) }
            .dropWhile { it is Piece.Line && it.info.content.isBlank() && it.info.kind == LineKind.PLAIN }
            .take(maxPieces)
    }
    val chordColor = if (chords) color.popC else null
    Column(verticalArrangement = Arrangement.spacedBy(if (compact) 1.dp else 3.dp)) {
        for (piece in shown) when (piece) {
            is Piece.Divider -> DividerLine(ink)
            is Piece.Table -> TableView(piece.rows, color, ink, compact = compact)
            is Piece.Line -> {
                val info = piece.info
                var style = lineStyle(info, piece.isTitle, ink)
                if (compact) style = style.copy(fontSize = style.fontSize * 0.9f, lineHeight = 1.35.em)
                if (!piece.isTitle && info.kind == LineKind.PLAIN && info.content.isBlank()) {
                    Spacer(Modifier.height(if (compact) 4.dp else 8.dp))
                    continue
                }
                Row(
                    Modifier
                        .padding(start = (info.level * INDENT_STEP).dp, top = if (info.kind == LineKind.HEADING || info.kind == LineKind.SUBHEADING) 4.dp else 0.dp)
                        .quoteBar(info.kind == LineKind.QUOTE, color.popC),
                    verticalAlignment = Alignment.Top,
                ) {
                    if (info.isList) LineMarker(info, color, style, onToggle?.let { { it(piece.index) } })
                    if (piece.index in iconLines) local.peel.android.model.Recipes.iconFor(info.content)?.let { Text("$it ", style = style) }
                    val bold = piece.isTitle || style.fontWeight == FontWeight.Bold
                    val styled = remember(info.content, ink, bold, compact, chordColor) {
                        Markup.styled(info.content, ink, bodyIsBold = bold, clickableLinks = !compact, chordColor = chordColor).text
                    }
                    Text(
                        styled,
                        style = if (chords && !piece.isTitle) style.copy(fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace) else style,
                        maxLines = if (compact) 3 else Int.MAX_VALUE,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

fun Dp.half() = this / 2
