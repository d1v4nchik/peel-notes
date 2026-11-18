package local.peel.android.model

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.em

/*
 * Notes are plain text with a little markup, the same as Peel on the Mac:
 *   **bold**  *italic*  __underline__  ~~strike~~  ==highlight== (=p=pink=p= …)  `code`
 *   # heading   ## small heading   > quote   • bullet   1. numbered   ☐ / ☑ checkbox
 *   list lines can start with tabs to indent them;  | tables | with a |---| line;  --- divider
 * Markup characters are never shown.
 */

enum class LineKind { PLAIN, HEADING, SUBHEADING, QUOTE, BULLET, NUMBER, CHECK }

/** What a line starts with. `prefix` is everything before the words (tabs included). */
data class LineInfo(val kind: LineKind, val level: Int, val prefix: String, val content: String) {
    val checked: Boolean get() = kind == LineKind.CHECK && prefix.trimStart('\t').startsWith("☑")
    val isList: Boolean get() = kind == LineKind.BULLET || kind == LineKind.NUMBER || kind == LineKind.CHECK
    /** "3" for "3. ". */
    val number: String get() = prefix.trimStart('\t').substringBefore('.')
}

object Markup {
    private val block = Regex("""^(?:## |# |> |\t{0,4}(?:• |- |☐ |☑ |\d{1,3}\. ))""")
    val bold = Regex("""\*\*(?=\S)(.+?)(?<=\S)\*\*""")
    val italic = Regex("""(?<![*\w])\*(?=[^\s*])([^*\n]+?)(?<=[^\s*])\*(?![*\w])""")
    val underline = Regex("""__(?=\S)(.+?)(?<=\S)__""")
    val strike = Regex("""~~(?=\S)(.+?)(?<=\S)~~""")
    val highlight = Regex("""(==|=[pgbol]=)(?=\S)(.+?)(?<=\S)\1""")
    val code = Regex("""`([^`\n]+)`""")
    private val link = Regex("""(?:https?://|mailto:)[^\s<>()"']+[^\s<>()"'.,;:!?]""", RegexOption.IGNORE_CASE)

    fun line(text: String): LineInfo {
        val prefix = block.find(text)?.value ?: return LineInfo(LineKind.PLAIN, 0, "", text)
        val level = prefix.takeWhile { it == '\t' }.length
        val marker = prefix.drop(level)
        val kind = when {
            marker == "# " -> LineKind.HEADING
            marker == "## " -> LineKind.SUBHEADING
            marker == "> " -> LineKind.QUOTE
            marker == "• " || marker == "- " -> LineKind.BULLET
            marker == "☐ " || marker == "☑ " -> LineKind.CHECK
            marker.firstOrNull()?.isDigit() == true -> LineKind.NUMBER
            else -> LineKind.PLAIN
        }
        return LineInfo(kind, level, prefix, text.substring(prefix.length))
    }

    fun prefix(kind: LineKind, level: Int = 0, number: Int = 1, checked: Boolean = false): String {
        val tabs = "\t".repeat(level)
        return when (kind) {
            LineKind.PLAIN -> ""
            LineKind.HEADING -> "# "
            LineKind.SUBHEADING -> "## "
            LineKind.QUOTE -> "> "
            LineKind.BULLET -> "$tabs• "
            LineKind.NUMBER -> "$tabs$number. "
            LineKind.CHECK -> tabs + if (checked) "☑ " else "☐ "
        }
    }

    fun isDivider(line: String) = line.trim() == "---"

    /** A line with its markup stripped, for titles and previews. */
    fun plain(line: String): String {
        val trimmed = line.trim()
        if (trimmed == "---" || Tables.isSeparator(trimmed)) return ""
        var s = if (Tables.isRow(trimmed)) Tables.cells(trimmed).filter { it.isNotEmpty() }.joinToString(", ") else line
        s = s.substring(line(s).prefix.length)
        s = stripInline(s)
        return s.trim()
    }

    fun stripInline(text: String): String {
        var s = text
        s = bold.replace(s, "$1")
        s = italic.replace(s, "$1")
        s = underline.replace(s, "$1")
        s = strike.replace(s, "$1")
        s = highlight.replace(s, "$2")
        s = code.replace(s, "$1")
        for (marker in listOf("**", "__", "~~", "`")) s = s.replace(marker, "")
        return s
    }

    fun links(text: String): List<IntRange> = link.findAll(text).map { it.range }.toList()

    /**
     * Styles one line's words: markers disappear, styles apply.
     * Returns the styled text and, for each character of the original, whether it's visible.
     */
    fun styled(
        content: String,
        ink: Color,
        bodyIsBold: Boolean = false,
        clickableLinks: Boolean = false,
        chordColor: Color? = null,
    ): Styled {
        val hidden = BooleanArray(content.length)
        // Light ink means a dark page: softer pens, brighter links (like the Mac's midnight theme).
        val dark = ink.luminance() > 0.5f
        val linkColor = if (dark) Color(0xFF8DB8FF) else NoteColor.Link
        val spans = mutableListOf<Triple<SpanStyle, Int, Int>>()
        val linkRanges = links(content)
        fun clashesWithLink(r: IntRange) = linkRanges.any { it.first <= r.last && r.first <= it.last }

        fun inline(regex: Regex, markerLength: Int, style: (Int, Int) -> SpanStyle) {
            for (m in regex.findAll(content)) {
                if (clashesWithLink(m.range)) continue
                val g = m.groups[1]!!.range
                spans += Triple(style(g.first, g.last + 1), g.first, g.last + 1)
                for (i in 0 until markerLength) {
                    hidden[m.range.first + i] = true
                    hidden[m.range.last - i] = true
                }
            }
        }

        inline(bold, 2) { _, _ -> SpanStyle(fontWeight = if (bodyIsBold) FontWeight.Black else FontWeight.Bold) }
        inline(italic, 1) { _, _ -> SpanStyle(fontStyle = FontStyle.Italic) }
        inline(underline, 2) { _, _ -> SpanStyle(textDecoration = TextDecoration.Underline) }
        inline(strike, 2) { _, _ -> SpanStyle(textDecoration = TextDecoration.LineThrough) }
        for (m in highlight.findAll(content)) {
            if (clashesWithLink(m.range)) continue
            val open = m.groups[1]!!
            val words = m.groups[2]!!.range
            val pen = HighlightColor.from(open.value)
            spans += Triple(SpanStyle(background = pen.ink.copy(alpha = if (dark) 0.42f else 0.85f)), words.first, words.last + 1)
            for (i in 0 until open.value.length) {
                hidden[m.range.first + i] = true
                hidden[m.range.last - i] = true
            }
        }
        inline(code, 1) { _, _ ->
            SpanStyle(fontFamily = FontFamily.Monospace, fontSize = 0.9.em, background = ink.copy(alpha = 0.08f))
        }

        // Chord sheets: [Am] shows as a bold chord in the note's colour.
        if (chordColor != null) for (m in ChordSheets.chord.findAll(content)) {
            hidden[m.range.first] = true; hidden[m.range.last] = true
            spans += Triple(SpanStyle(color = chordColor, fontWeight = FontWeight.Bold), m.range.first + 1, m.range.last)
        }
        // Build the visible string and the maps between the two.
        val visibleIndex = IntArray(content.length + 1)
        val sb = StringBuilder()
        val toOriginal = ArrayList<Int>(content.length + 1)
        for (i in content.indices) {
            visibleIndex[i] = sb.length
            if (!hidden[i]) {
                toOriginal += i
                sb.append(content[i])
            }
        }
        visibleIndex[content.length] = sb.length
        toOriginal += content.length

        val builder = AnnotatedString.Builder(sb.toString())
        for ((style, start, end) in spans) {
            val s = visibleIndex[start]
            val e = visibleIndex[end]
            if (e > s) builder.addStyle(style, s, e)
        }
        // Underline + strike on the same words both show.
        for (link in linkRanges) {
            val s = visibleIndex[link.first]
            val e = visibleIndex[link.last + 1]
            if (e <= s) continue
            builder.addStyle(SpanStyle(color = linkColor, textDecoration = TextDecoration.Underline), s, e)
            if (clickableLinks) {
                builder.addLink(
                    LinkAnnotation.Url(content.substring(link), TextLinkStyles(SpanStyle(color = linkColor))),
                    s, e,
                )
            }
        }
        return Styled(builder.toAnnotatedString(), visibleIndex, toOriginal.toIntArray())
    }

    class Styled(val text: AnnotatedString, private val visibleIndex: IntArray, private val toOriginal: IntArray) {
        fun originalToVisible(offset: Int) = visibleIndex[offset.coerceIn(0, visibleIndex.size - 1)]
        fun visibleToOriginal(offset: Int) = toOriginal[offset.coerceIn(0, toOriginal.size - 1)]
    }

    // MARK: Wrapping words in a style

    private fun regexFor(marker: String) = when (marker) {
        "**" -> bold
        "*" -> italic
        "__" -> underline
        "~~" -> strike
        "`" -> code
        else -> highlight
    }

    /**
     * Turns a style on or off for the selected part of a line (or the word under the cursor).
     * Returns the new line and the new selection, both in original-text positions.
     */
    fun toggleInline(content: String, start: Int, end: Int, marker: String): Triple<String, Int, Int> {
        val regex = regexFor(marker)
        val contentGroup = if (regex == highlight) 2 else 1
        // Already styled here? Take it off (or swap pen colour).
        for (m in regex.findAll(content)) {
            val inner = m.groups[contentGroup]!!.range
            val covers = if (start == end) start in inner.first..(inner.last + 1)
            else start >= inner.first && end <= inner.last + 1 || (start == m.range.first && end == m.range.last + 1)
            if (!covers) continue
            val open = m.value.substring(0, inner.first - m.range.first)
            val words = content.substring(inner.first, inner.last + 1)
            val newOpen = if (regex == highlight && open != marker) marker else ""
            val newContent = content.replaceRange(m.range, newOpen + words + newOpen)
            val delta = newOpen.length - open.length
            fun remap(p: Int) = when {
                p <= m.range.first -> p
                p < inner.first -> m.range.first + newOpen.length
                p <= inner.last + 1 -> p + delta
                p <= m.range.last + 1 -> inner.last + 1 + delta
                else -> p + 2 * delta
            }.coerceIn(0, newContent.length)
            return Triple(newContent, remap(start), remap(end))
        }
        var s = start
        var e = end
        if (s == e) {
            // No selection: use the word under the cursor.
            while (s > 0 && !content[s - 1].isWhitespace()) s--
            while (e < content.length && !content[e].isWhitespace()) e++
            if (s == e) return Triple(content, start, end)
        }
        // Don't wrap the spaces around the words.
        while (s < e && content[s].isWhitespace()) s++
        while (e > s && content[e - 1].isWhitespace()) e--
        if (s == e) return Triple(content, start, end)
        val words = content.substring(s, e)
        val newContent = content.substring(0, s) + marker + words + marker + content.substring(e)
        return Triple(newContent, s + marker.length, e + marker.length)
    }
}

object Tables {
    private val separator = Regex("""^\s*\|(\s*:?-{2,}:?\s*\|)+\s*$""")

    fun isRow(line: String) = line.trim().startsWith("|")
    fun isSeparator(line: String) = separator.matches(line)

    fun cells(line: String): List<String> {
        val parts = line.trim().split("|").toMutableList()
        if (parts.firstOrNull()?.isBlank() == true) parts.removeAt(0)
        if (parts.lastOrNull()?.isBlank() == true) parts.removeAt(parts.lastIndex)
        return parts.map { it.trim() }
    }

    fun row(cells: List<String>) = "| " + cells.joinToString(" | ") + " |"

    /** Groups of table lines (by index): a header, a |---| line, then rows. */
    fun groups(lines: List<String>): List<IntRange> {
        val result = mutableListOf<IntRange>()
        var index = 0
        while (index < lines.size) {
            if (!isRow(lines[index])) { index++; continue }
            var end = index
            while (end + 1 < lines.size && isRow(lines[end + 1])) end++
            if (end > index && isSeparator(lines[index + 1])) result += index..end
            index = end + 1
        }
        return result
    }

    fun template(columns: Int = 3, rows: Int = 2): String {
        val header = "| " + (1..columns).joinToString(" | ") { "Column $it" } + " |"
        val line = "|" + "---|".repeat(columns)
        val row = "|" + "  |".repeat(columns)
        return (listOf(header, line) + List(rows) { row }).joinToString("\n")
    }
}
