package local.peel.android.widget

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.ActionParameters
import androidx.glance.action.actionParametersOf
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.lazy.LazyColumn
import androidx.glance.appwidget.lazy.items
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.updateAll
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.state.PreferencesGlanceStateDefinition
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextDecoration
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import local.peel.android.MainActivity
import local.peel.android.R
import local.peel.android.SyncWorker
import local.peel.android.data.Store
import local.peel.android.model.LineKind
import local.peel.android.model.Markup
import local.peel.android.model.Note
import local.peel.android.model.NoteColor
import local.peel.android.model.Tables
import local.peel.android.ui.Look
import local.peel.android.ui.Night
import local.peel.android.ui.Prefs
import local.peel.android.ui.StyleChoice
import local.peel.android.ui.Appearance
import local.peel.android.ui.inkFor
import local.peel.android.ui.paperFor
import local.peel.android.ui.popFor
import local.peel.android.ui.stripFor

object Widgets {
    suspend fun refreshAll(context: Context) {
        runCatching { NoteWidget().updateAll(context) }
        runCatching { QuickNoteWidget().updateAll(context) }
    }

    fun openNote(context: Context, id: String) = Intent(context, MainActivity::class.java)
        .setData(Uri.parse("peel://note/$id"))
        .putExtra(MainActivity.EXTRA_NOTE, id)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)

    fun newNote(context: Context, color: NoteColor) = Intent(context, MainActivity::class.java)
        .setData(Uri.parse("peel://new/${color.key}"))
        .putExtra(MainActivity.EXTRA_NEW, color.key)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
}

private fun cp(color: Color) = ColorProvider(color)

/** A colour that follows Peel's theme: Midnight, Glass, Sticky, or Auto (light by day, Midnight at night). */
private fun themed(make: (Look) -> Color): ColorProvider {
    val s = Prefs.style.value
    return when (Prefs.appearance.value) {
        Appearance.DARK -> ColorProvider(make(Prefs.lookFor(true, s)))
        Appearance.LIGHT -> ColorProvider(make(Prefs.lookFor(false, s)))
        Appearance.AUTO -> androidx.glance.color.ColorProvider(day = make(Prefs.lookFor(false, s)), night = make(Prefs.lookFor(true, s)))
    }
}

private val inkText = NoteColor.Ink

// MARK: - The note widget

val NOTE_KEY = stringPreferencesKey("noteId")
private val NOTE_PARAM = ActionParameters.Key<String>("note")
private val LINE_PARAM = ActionParameters.Key<Int>("line")

class NoteWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = NoteWidget()
}

/** One note on the home screen, with checkboxes you can tick. */
class NoteWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact
    override val stateDefinition = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val store = Store.get(context)
        provideContent {
            val chosen = currentState<Preferences>()[NOTE_KEY]
            val notes by store.notes.collectAsState()
            val note = chosen?.let { c -> notes.firstOrNull { it.id == c } }
                ?: notes.filter { !it.isBlank && it.text.contains('☐') }.maxByOrNull { it.updatedAt }
                ?: notes.filter { !it.isBlank }.maxByOrNull { it.updatedAt }
            NoteWidgetContent(context, note)
        }
    }
}

@Composable
private fun NoteWidgetContent(context: Context, note: Note?) {
    if (note == null) {
        Box(
            GlanceModifier.fillMaxSize().background(ImageProvider(R.drawable.wg_card), colorFilter = ColorFilter.tint(themed { NoteColor.BUTTER.paperFor(it) }))
                .clickable(actionStartActivity(Widgets.newNote(context, NoteColor.BUTTER))),
            contentAlignment = Alignment.Center,
        ) {
            Text("🌷 Write your first note", style = TextStyle(color = themed { inkFor(it) }, fontSize = 14.sp, fontWeight = FontWeight.Medium))
        }
        return
    }
    val color = note.color
    val open = actionStartActivity(Widgets.openNote(context, note.id))
    val lines = note.text.split("\n")
    val tableLines = Tables.groups(lines).flatMap { it.toList() }.toSet()
    val separators = Tables.groups(lines).map { it.first + 1 }.toSet()
    val rows = lines.indices.drop(1).filter { it !in separators }.filter { lines[it].isNotBlank() }.take(40)
    val (done, total) = note.checkboxCount
    val small = LocalSize.current.height < 140.dp

    Column(
        GlanceModifier.fillMaxSize()
            .background(ImageProvider(R.drawable.wg_card), colorFilter = ColorFilter.tint(themed { color.paperFor(it) })),
    ) {
        // Title strip.
        Row(
            GlanceModifier.fillMaxWidth()
                .background(ImageProvider(R.drawable.wg_strip), colorFilter = ColorFilter.tint(themed { color.stripFor(it) }))
                .padding(horizontal = 14.dp, vertical = 9.dp)
                .clickable(open),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                note.title, maxLines = 1,
                style = TextStyle(color = themed { inkFor(it) }, fontSize = 15.sp, fontWeight = FontWeight.Bold),
                modifier = GlanceModifier.defaultWeight(),
            )
            if (total > 0) {
                Text(
                    if (done == total) "all done ✨" else "$done/$total",
                    style = TextStyle(color = themed { color.popFor(it) }, fontSize = 12.sp, fontWeight = FontWeight.Bold),
                )
            }
        }
        if (rows.isEmpty() && !small) {
            Box(GlanceModifier.fillMaxSize().clickable(open), contentAlignment = Alignment.Center) {
                Text(note.snippet.ifEmpty { "Tap to write ✏️" }, style = TextStyle(color = themed { inkFor(it).copy(alpha = 0.5f) }, fontSize = 13.sp))
            }
        }
        LazyColumn(GlanceModifier.fillMaxSize().padding(start = 12.dp, end = 12.dp, top = 4.dp, bottom = 8.dp)) {
            items(rows, itemId = { it.toLong() }) { index ->
                WidgetLine(context, note, index, lines[index], index in tableLines, open)
            }
        }
    }
}

@Composable
private fun WidgetLine(context: Context, note: Note, index: Int, raw: String, isTable: Boolean, open: androidx.glance.action.Action) {
    val color = note.color
    if (isTable) {
        val cells = Tables.cells(raw).filter { it.isNotEmpty() }
        Text(
            cells.joinToString("  ·  ") { Markup.stripInline(it) }, maxLines = 1,
            style = TextStyle(color = themed { inkFor(it) }, fontSize = 13.sp),
            modifier = GlanceModifier.fillMaxWidth().padding(vertical = 2.dp).clickable(open),
        )
        return
    }
    if (Markup.isDivider(raw)) {
        Box(GlanceModifier.fillMaxWidth().padding(vertical = 5.dp)) {
            Box(GlanceModifier.fillMaxWidth().height(1.dp).background(themed { inkFor(it).copy(alpha = 0.15f) })) {}
        }
        return
    }
    val info = Markup.line(raw)
    val text = Markup.stripInline(info.content)
    val style = when (info.kind) {
        LineKind.HEADING -> TextStyle(color = themed { inkFor(it) }, fontSize = 15.sp, fontWeight = FontWeight.Bold)
        LineKind.SUBHEADING -> TextStyle(color = themed { inkFor(it) }, fontSize = 14.sp, fontWeight = FontWeight.Bold)
        LineKind.QUOTE -> TextStyle(color = themed { inkFor(it).copy(alpha = 0.65f) }, fontSize = 13.5.sp)
        LineKind.CHECK -> if (info.checked)
            TextStyle(color = themed { inkFor(it).copy(alpha = 0.4f) }, fontSize = 14.sp, textDecoration = TextDecoration.LineThrough)
        else TextStyle(color = themed { inkFor(it) }, fontSize = 14.sp)
        else -> TextStyle(color = themed { inkFor(it) }, fontSize = 14.sp)
    }
    val tick = actionRunCallback<ToggleCheckbox>(actionParametersOf(NOTE_PARAM to note.id, LINE_PARAM to index))
    Row(
        GlanceModifier.fillMaxWidth().padding(start = (info.level * 16).dp, top = 3.dp, bottom = 3.dp)
            .clickable(if (info.kind == LineKind.CHECK) tick else open),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        when (info.kind) {
            LineKind.CHECK -> {
                Box(GlanceModifier.size(20.dp), contentAlignment = Alignment.Center) {
                    if (info.checked) {
                        Image(ImageProvider(R.drawable.wg_dot), null, GlanceModifier.size(19.dp), colorFilter = ColorFilter.tint(themed { color.popFor(it) }))
                        Image(ImageProvider(R.drawable.wg_tick), null, GlanceModifier.size(19.dp))
                    } else {
                        Image(ImageProvider(R.drawable.wg_ring), null, GlanceModifier.size(19.dp), colorFilter = ColorFilter.tint(themed { color.popFor(it).copy(alpha = 0.6f) }))
                    }
                }
                Spacer(GlanceModifier.width(8.dp))
            }
            LineKind.BULLET -> {
                Box(GlanceModifier.size(width = 20.dp, height = 14.dp), contentAlignment = Alignment.Center) {
                    val drawable = when (info.level % 3) { 0 -> R.drawable.wg_dot; 1 -> R.drawable.wg_ring_small; else -> R.drawable.wg_dash }
                    Image(ImageProvider(drawable), null, GlanceModifier.size(7.dp), colorFilter = ColorFilter.tint(themed { color.popFor(it) }))
                }
                Spacer(GlanceModifier.width(8.dp))
            }
            LineKind.NUMBER -> {
                Text("${info.number}.", style = TextStyle(color = themed { color.popFor(it) }, fontSize = 13.sp, fontWeight = FontWeight.Bold),
                    modifier = GlanceModifier.width(22.dp))
                Spacer(GlanceModifier.width(6.dp))
            }
            LineKind.QUOTE -> {
                Box(GlanceModifier.width(3.dp).height(16.dp).background(themed { color.popFor(it).copy(alpha = 0.5f) })) {}
                Spacer(GlanceModifier.width(8.dp))
            }
            else -> {}
        }
        Text(text, style = style, maxLines = 2)
    }
}

class ToggleCheckbox : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        val note = parameters[NOTE_PARAM] ?: return
        val line = parameters[LINE_PARAM] ?: return
        Store.get(context).toggleCheckbox(note, line)
        NoteWidget().updateAll(context)
        SyncWorker.kick(context)
    }
}

// MARK: - Quick new note

class QuickNoteWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = QuickNoteWidget()
}

/** A little card of paper colours: tap one to start a note in it. */
class QuickNoteWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val store = Store.get(context)
        provideContent {
            val notes by store.notes.collectAsState()
            val todo = notes.sumOf { n -> n.text.lines().count { it.trimStart('\t').startsWith("☐ ") } }
            val wide = LocalSize.current.width > 200.dp
            Column(
                GlanceModifier.fillMaxSize()
                    .background(ImageProvider(R.drawable.wg_card), colorFilter = ColorFilter.tint(themed { if (it.glass) (if (it.dark) Night.base.copy(alpha = 0.72f) else Color.White.copy(alpha = 0.6f)) else if (it.serious) (if (it.dark) Color(0xFF1C1C1F) else Color.White) else if (it.dark) Night.chrome else NoteColor.Cream }))
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Row(
                    GlanceModifier.fillMaxWidth().clickable(actionStartActivity(Widgets.newNote(context, NoteColor.BUTTER))),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("New note", style = TextStyle(color = themed { inkFor(it) }, fontSize = 15.sp, fontWeight = FontWeight.Bold),
                        modifier = GlanceModifier.defaultWeight())
                    if (wide && todo > 0) Text("$todo to-do${if (todo == 1) "" else "s"}", style = TextStyle(color = cp(NoteColor.Heart), fontSize = 12.sp, fontWeight = FontWeight.Medium))
                }
                Spacer(GlanceModifier.height(8.dp))
                Row(GlanceModifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                    val width = LocalSize.current.width
                    val colors = NoteColor.entries.take(if (width >= 300.dp) 7 else if (width >= 250.dp) 6 else if (width >= 200.dp) 5 else 4)
                    colors.forEachIndexed { i, c ->
                        // (A widget row holds at most 10 things, so the gaps are padding, not spacers.)
                        Box(
                            GlanceModifier.padding(start = if (i > 0) 7.dp else 0.dp)
                                .clickable(actionStartActivity(Widgets.newNote(context, c))),
                        ) {
                            Box(GlanceModifier.size(30.dp), contentAlignment = Alignment.Center) {
                                Image(ImageProvider(R.drawable.wg_dot), c.label, GlanceModifier.size(30.dp), colorFilter = ColorFilter.tint(cp(c.edge)))
                                Image(ImageProvider(R.drawable.wg_dot), null, GlanceModifier.size(24.dp), colorFilter = ColorFilter.tint(themed { c.paperFor(it) }))
                            }
                        }
                    }
                }
            }
        }
    }
}
