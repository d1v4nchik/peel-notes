package local.peel.android

import androidx.compose.ui.graphics.Color
import local.peel.android.model.LineKind
import local.peel.android.model.Markup
import local.peel.android.model.Tables
import local.peel.android.model.Tags
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class MarkupTest {
    @Test fun lineKinds() {
        assertEquals(LineKind.CHECK, Markup.line("☐ milk").kind)
        assertTrue(Markup.line("☑ milk").checked)
        assertEquals(2, Markup.line("\t\t• deep").level)
        assertEquals("12", Markup.line("12. twelve").number)
        assertEquals(LineKind.HEADING, Markup.line("# Big").kind)
        assertEquals(LineKind.SUBHEADING, Markup.line("## Small").kind)
        assertEquals(LineKind.QUOTE, Markup.line("> wise").kind)
        assertEquals(LineKind.BULLET, Markup.line("- dash").kind)
        assertEquals(LineKind.PLAIN, Markup.line("#nospace").kind)
    }

    @Test fun markersAreHidden() {
        val s = Markup.styled("a **bold** and *it* and ==hi== =p=pink=p= `c` ~~x~~ __u__", Color.Black)
        assertEquals("a bold and it and hi pink c x u", s.text.text)
        // Cursor positions map both ways without going out of range.
        assertEquals(2, s.originalToVisible(4))
        assertEquals(4, s.visibleToOriginal(2))
    }

    @Test fun plainTitles() {
        assertEquals("Groceries", Markup.plain("# **Groceries**"))
        assertEquals("milk", Markup.plain("\t☐ milk"))
        assertEquals("Day, Plan", Markup.plain("| Day | Plan |"))
        assertEquals("", Markup.plain("|---|---|"))
    }

    @Test fun toggleBold() {
        val (on, s, e) = Markup.toggleInline("hello world", 0, 5, "**")
        assertEquals("**hello** world", on)
        assertEquals(2 to 7, s to e)
        val (off, _, _) = Markup.toggleInline(on, 4, 4, "**")
        assertEquals("hello world", off)
        val (pink, _, _) = Markup.toggleInline("==hi==", 3, 3, "=p=")
        assertEquals("=p=hi=p=", pink)
    }

    @Test fun tables() {
        val lines = listOf("x", "| a | b |", "|---|---|", "| 1 | 2 |", "y")
        assertEquals(listOf(1..3), Tables.groups(lines))
        assertEquals(listOf("a", "b"), Tables.cells("| a | b |"))
    }

    @Test fun tagsMatchTheMac() {
        assertEquals(0, Tags.defaultHue("important"))
        assertEquals("⭐️" to "important", Tags.split("⭐️ important"))
        assertEquals(null to "plain", Tags.split("plain"))
    }
}
