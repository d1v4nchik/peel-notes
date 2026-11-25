package local.peel.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import local.peel.android.model.LineInfo
import local.peel.android.model.LineKind
import local.peel.android.model.Markup
import local.peel.android.model.NoteColor
import local.peel.android.model.Tables

/** Invisible first character of every line field, so a backspace at the very start can be noticed. */
private const val ZW = "​"

class EditLine(val key: Long, prefix: String, content: String) {
    var prefix by mutableStateOf(prefix)
    var value by mutableStateOf(TextFieldValue(ZW + content, TextRange(1 + content.length)))
    val content: String get() = value.text.removePrefix(ZW)
    val info: LineInfo get() = Markup.line(prefix + content).let { if (it.prefix == prefix) it else LineInfo(LineKind.PLAIN, 0, "", prefix + content) }
    val raw: String get() = prefix + content

    fun setContent(text: String, cursor: Int = text.length) {
        value = TextFieldValue(ZW + text, TextRange(1 + cursor.coerceIn(0, text.length)))
    }
}

/** The note being edited, as a list of lines. */
class EditorState(text: String) {
    val lines = mutableStateListOf<EditLine>()
    var focusedKey by mutableStateOf<Long?>(null)
    var pendingFocus by mutableStateOf<Pair<Long, Int>?>(null)
    var onChanged: (() -> Unit)? = null
    private var nextKey = 0L

    init { load(text) }

    fun load(text: String) {
        lines.clear()
        for (line in text.split("\n")) lines += make(line)
    }

    private fun make(raw: String): EditLine {
        val info = Markup.line(raw)
        // Table rows and dividers keep their text as-is.
        return EditLine(nextKey++, info.prefix, info.content)
    }

    val text: String get() = lines.joinToString("\n") { it.raw }

    val focused: EditLine? get() = lines.firstOrNull { it.key == focusedKey }
    private fun indexOf(line: EditLine) = lines.indexOfFirst { it.key == line.key }

    private fun changed() = onChanged?.invoke()

    // MARK: Undo / redo (one step per pause in typing)

    private val past = ArrayDeque<String>()
    private val future = ArrayDeque<String>()
    private var snapshot: String? = null
    var canUndo by mutableStateOf(false)
        private set
    var canRedo by mutableStateOf(false)
        private set

    /** Called after each pause in typing: remembers where you were. */
    fun checkpoint() {
        val now = text
        val before = snapshot
        if (before == null) { snapshot = now; return }
        if (now == before) return
        past.addLast(before)
        if (past.size > 100) past.removeFirst()
        future.clear()
        snapshot = now
        canUndo = true; canRedo = false
    }

    fun undo(): String? {
        val back = past.removeLastOrNull() ?: return null
        future.addLast(text)
        load(back); snapshot = back
        canUndo = past.isNotEmpty(); canRedo = true
        return back
    }

    fun redo(): String? {
        val next = future.removeLastOrNull() ?: return null
        past.addLast(text)
        load(next); snapshot = next
        canUndo = true; canRedo = future.isNotEmpty()
        return next
    }

    fun focus(line: EditLine, cursor: Int) {
        pendingFocus = line.key to cursor
    }

    // MARK: Typing

    fun onValueChange(line: EditLine, new: TextFieldValue) {
        if (!new.text.startsWith(ZW)) {
            backspaceAtStart(line, new.text.replace(ZW, ""))
            return
        }
        val content = new.text.substring(1)
        if ('\n' in content) {
            newlines(line, content, new.selection.end - 1)
            return
        }
        line.value = new.copy(selection = TextRange(maxOf(1, new.selection.start), maxOf(1, new.selection.end)))
        // Typing a marker at the start of a plain line turns it into that kind of line.
        if (line.prefix.isEmpty()) {
            val typed = when {
                content.startsWith("[] ") || content.startsWith("[ ] ") -> "☐ " to content.substringAfter("] ")
                content.startsWith("* ") -> "• " to content.drop(2)
                else -> Markup.line(content).takeIf { it.prefix.isNotEmpty() }?.let { it.prefix to it.content }
            }
            if (typed != null) {
                line.prefix = typed.first
                line.setContent(typed.second, typed.second.length)
            }
        }
        changed()
    }

    private fun continuation(info: LineInfo): String {
        val tabs = "\t".repeat(info.level)
        return when (info.kind) {
            LineKind.BULLET -> info.prefix
            LineKind.NUMBER -> tabs + ((info.number.toIntOrNull() ?: 0) + 1) + ". "
            LineKind.CHECK -> "$tabs☐ "
            LineKind.QUOTE -> "> "
            else -> ""
        }
    }

    private fun newlines(line: EditLine, content: String, cursor: Int) {
        val parts = content.split("\n")
        val info = line.info
        val index = indexOf(line)
        // Enter on an empty list line ends the list.
        if (parts.size == 2 && parts[0].isEmpty() && info.kind != LineKind.PLAIN && index > 0) {
            line.prefix = if (info.isList && info.level > 0) Markup.prefix(info.kind, info.level - 1, info.number.toIntOrNull() ?: 1) else ""
            line.setContent(parts[1], 0)
            changed()
            return
        }
        line.setContent(parts[0])
        val added = mutableListOf<EditLine>()
        var carry = continuation(info)
        for (part in parts.drop(1)) {
            val own = Markup.line(part)
            val new = if (own.prefix.isNotEmpty() || parts.size > 2) EditLine(nextKey++, own.prefix, own.content)
            else EditLine(nextKey++, carry, part)
            added += new
            carry = continuation(new.info)
        }
        lines.addAll(index + 1, added)
        val last = added.last()
        val lastStart = content.lastIndexOf('\n') + 1
        val prefixMoved = last.prefix.length.takeIf { Markup.line(parts.last()).prefix.isNotEmpty() } ?: 0
        focus(last, (cursor - lastStart - prefixMoved).coerceIn(0, last.content.length))
        changed()
    }

    private fun backspaceAtStart(line: EditLine, rest: String) {
        val index = indexOf(line)
        val info = line.info
        when {
            line.prefix.isNotEmpty() -> {
                line.prefix = if (info.isList && info.level > 0) Markup.prefix(info.kind, info.level - 1, info.number.toIntOrNull() ?: 1, info.checked) else ""
                line.setContent(rest, 0)
            }
            index > 0 -> {
                val previous = lines[index - 1]
                when {
                    Markup.isDivider(previous.raw) -> {
                        lines.removeAt(index - 1)
                        line.setContent(rest, 0)
                        focus(line, 0)
                    }
                    Tables.isRow(previous.raw) -> line.setContent(rest, 0)
                    else -> {
                        val join = previous.content.length
                        previous.setContent(previous.content + rest, join)
                        lines.removeAt(index)
                        focus(previous, join)
                    }
                }
            }
            else -> line.setContent(rest, 0)
        }
        changed()
    }

    // MARK: The format bar

    fun setKind(kind: LineKind) {
        val line = focused ?: return
        val info = line.info
        line.prefix = if (info.kind == kind) "" else Markup.prefix(kind, if (info.isList) info.level else 0, previousNumber(line) + 1)
        changed()
    }

    private fun previousNumber(line: EditLine): Int {
        val index = indexOf(line)
        val before = lines.getOrNull(index - 1)?.info ?: return 0
        return if (before.kind == LineKind.NUMBER) before.number.toIntOrNull() ?: 0 else 0
    }

    fun cycleHeading() {
        val line = focused ?: return
        setKindExact(
            line, when (line.info.kind) {
                LineKind.HEADING -> LineKind.SUBHEADING
                LineKind.SUBHEADING -> LineKind.PLAIN
                else -> LineKind.HEADING
            }
        )
    }

    private fun setKindExact(line: EditLine, kind: LineKind) {
        line.prefix = Markup.prefix(kind)
        changed()
    }

    fun indent(by: Int) {
        val line = focused ?: return
        val info = line.info
        if (!info.isList) return
        val level = (info.level + by).coerceIn(0, 4)
        line.prefix = Markup.prefix(info.kind, level, info.number.toIntOrNull() ?: 1, info.checked)
        changed()
    }

    /** Bucket lists stamp the date when something's done. */
    var bucket = false

    fun toggleCheck(line: EditLine) {
        val info = line.info
        if (info.kind != LineKind.CHECK) return
        if (bucket) {
            val toggled = local.peel.android.model.Bucket.toggled(line.raw)
            val newInfo = Markup.line(toggled)
            line.prefix = newInfo.prefix
            line.setContent(newInfo.content)
            changed()
            return
        }
        line.prefix = Markup.prefix(LineKind.CHECK, info.level, checked = !info.checked)
        changed()
    }

    fun inline(marker: String) {
        val line = focused ?: return
        val sel = line.value.selection
        val (content, s, e) = Markup.toggleInline(line.content, sel.min - 1, sel.max - 1, marker)
        line.value = TextFieldValue(ZW + content, TextRange(s + 1, e + 1))
        changed()
    }

    fun insertAfterFocused(rawLines: List<String>) {
        val line = focused ?: lines.last()
        val index = indexOf(line)
        val added = rawLines.map(::make)
        val tail = EditLine(nextKey++, "", "")
        lines.addAll(index + 1, added + tail)
        focus(tail, 0)
        changed()
    }

    // MARK: Recipes

    /** Puts an ingredient under the "Ingredients" heading (making one if needed). */
    fun insertIngredient(raw: String) {
        val info = Markup.line(raw)
        val heading = lines.indexOfFirst { Regex("""^#{1,2}\s*\W*\s*ingredients?\b.*""", RegexOption.IGNORE_CASE).matches(it.raw.trim()) }
        val new = EditLine(nextKey++, info.prefix, info.content)
        if (heading < 0) {
            lines.add(EditLine(nextKey++, "## ", "Ingredients"))
            lines.add(new)
        } else {
            var at = heading + 1
            while (at < lines.size && lines[at].info.isList) at++
            // Fill an empty "☐ " placeholder instead of adding below it.
            val empty = (heading + 1 until at).firstOrNull { lines[it].content.isBlank() }
            if (empty != null) lines[empty] = new else lines.add(at, new)
        }
        changed()
    }

    fun insertServings(people: Int) {
        lines.add(minOf(1, lines.size), EditLine(nextKey++, "", "🍽 Serves $people"))
        changed()
    }

    // MARK: Tables

    /** Cells as typed (only the one space either side of a | is markup), so spaces you type stay. */
    fun cells(raw: String): List<String> {
        val parts = raw.trim().split("|").toMutableList()
        if (parts.firstOrNull()?.isBlank() == true) parts.removeAt(0)
        if (parts.lastOrNull()?.isBlank() == true && parts.size > 0) parts.removeAt(parts.lastIndex)
        return parts.map { it.removePrefix(" ").removeSuffix(" ").let { c -> if (c.isBlank()) "" else c } }
    }

    fun setCell(lineIndex: Int, column: Int, text: String) {
        val line = lines.getOrNull(lineIndex) ?: return
        val cells = cells(line.raw).toMutableList()
        while (cells.size <= column) cells += ""
        cells[column] = text.replace("|", "/").replace("\n", " ")
        line.prefix = ""
        line.setContent("| " + cells.joinToString(" | ") + " |")
        changed()
    }

    fun addRow(tableEnd: Int, columns: Int) {
        lines.add(tableEnd + 1, EditLine(nextKey++, "", "|" + "  |".repeat(columns)))
        changed()
    }

    fun removeLines(range: IntRange) {
        repeat(range.last - range.first + 1) { lines.removeAt(range.first) }
        if (lines.isEmpty()) lines += EditLine(nextKey++, "", "")
        changed()
    }
}

/** Hides markup and styles the words, mapping cursor positions between the two. */
private class MarkupTransformation(val ink: Color, val bold: Boolean, val chordColor: Color? = null) : VisualTransformation {
    override fun filter(text: AnnotatedString): TransformedText {
        val raw = text.text
        val hasZw = raw.startsWith(ZW)
        val styled = Markup.styled(if (hasZw) raw.substring(1) else raw, ink, bold, chordColor = chordColor)
        val shift = if (hasZw) 1 else 0
        return TransformedText(styled.text, object : OffsetMapping {
            override fun originalToTransformed(offset: Int) = if (offset < shift) 0 else styled.originalToVisible(offset - shift)
            override fun transformedToOriginal(offset: Int) = styled.visibleToOriginal(offset) + shift
        })
    }

    override fun equals(other: Any?) = other is MarkupTransformation && other.ink == ink && other.bold == bold && other.chordColor == chordColor
    override fun hashCode() = ink.hashCode() * 31 + bold.hashCode()
}

@OptIn(ExperimentalComposeUiApi::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun NoteEditor(state: EditorState, color: NoteColor, ink: Color = Ink, chords: Boolean = false, ingredientIcons: Boolean = false) {
    val iconLines = if (ingredientIcons) local.peel.android.model.Recipes.ingredientLines(state.text).toSet() else emptySet()
    val groups = Tables.groups(state.lines.map { it.raw })
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        var i = 0
        while (i < state.lines.size) {
            val index = i
            val table = groups.firstOrNull { it.first == index }
            if (table != null) {
                TableEditor(state, table, color, ink)
                i = table.last + 1
                continue
            }
            val line = state.lines[index]
            if (index > 0 && Markup.isDivider(line.raw)) {
                DividerLine(ink, Modifier.combinedClickable(onClick = {}, onLongClick = { state.removeLines(index..index) }))
                i++
                continue
            }
            LineField(state, line, index == 0, color, ink, chords, index in iconLines)
            i++
        }
    }
}

@Composable
private fun LineField(state: EditorState, line: EditLine, isTitle: Boolean, color: NoteColor, ink: Color, chords: Boolean = false, icon: Boolean = false) {
    val info = line.info
    val style = lineStyle(info, isTitle, ink)
    val requester = remember(line.key) { FocusRequester() }
    val chordColor = if (chords) color.popC else null
    val transformation = remember(ink, style.fontWeight, chordColor) { MarkupTransformation(ink, isTitle || style.fontWeight == FontWeight.Bold, chordColor) }
    LaunchedEffect(state.pendingFocus) {
        val pending = state.pendingFocus ?: return@LaunchedEffect
        if (pending.first == line.key) {
            line.value = line.value.copy(selection = TextRange(1 + pending.second.coerceIn(0, line.content.length)))
            runCatching { requester.requestFocus() }
            state.pendingFocus = null
        }
    }
    Row(
        Modifier
            .fillMaxWidth()
            .padding(start = (info.level * INDENT_STEP).dp, top = if (info.kind == LineKind.HEADING || info.kind == LineKind.SUBHEADING) 6.dp else 0.dp)
            .quoteBar(info.kind == LineKind.QUOTE, color.popC),
        verticalAlignment = Alignment.Top,
    ) {
        if (info.isList) LineMarker(info, color, style) { state.toggleCheck(line) }
        if (icon) local.peel.android.model.Recipes.iconFor(line.content)?.let { Text("$it ", style = style) }
        BasicTextField(
            value = line.value,
            onValueChange = { state.onValueChange(line, it) },
            textStyle = style,
            visualTransformation = transformation,
            cursorBrush = SolidColor(color.popC),
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
            modifier = Modifier
                .weight(1f)
                .focusRequester(requester)
                .onFocusChanged {
                    if (it.isFocused) state.focusedKey = line.key
                    else if (state.focusedKey == line.key) state.focusedKey = null
                },
            decorationBox = { inner ->
                Box {
                    if (isTitle && line.content.isEmpty()) Text("Title", style = style.copy(color = ink.copy(alpha = 0.3f)))
                    inner()
                }
            },
        )
    }
}

@Composable
private fun TableEditor(state: EditorState, range: IntRange, color: NoteColor, ink: Color) {
    val rowLines = range.filter { it != range.first + 1 }
    val rows = rowLines.map { state.cells(state.lines[it].raw) }
    val columns = rows.maxOfOrNull { it.size } ?: 1
    Column {
        TableView(rows, color, ink) { r, c, text, style ->
            BasicTextField(
                value = text,
                onValueChange = { state.setCell(rowLines[r], c, it) },
                textStyle = style,
                cursorBrush = SolidColor(color.popC),
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(bottom = 4.dp)) {
            SmallPill("+ row", color) { state.addRow(range.last, columns) }
            SmallPill("remove table", color) { state.removeLines(range) }
        }
    }
}

@Composable
fun SmallPill(label: String, color: NoteColor, onClick: () -> Unit) {
    Text(
        label,
        style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink.copy(alpha = 0.75f)),
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(color.popC.copy(alpha = 0.16f))
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 5.dp),
    )
}
