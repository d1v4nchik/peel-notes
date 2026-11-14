package local.peel.android.widget

import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.staggeredgrid.LazyVerticalStaggeredGrid
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridCells
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridItemSpan
import androidx.compose.foundation.lazy.staggeredgrid.items
import androidx.compose.material3.Text
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.state.updateAppWidgetState
import androidx.glance.state.PreferencesGlanceStateDefinition
import kotlinx.coroutines.launch
import local.peel.android.data.Store
import local.peel.android.model.NoteColor
import local.peel.android.ui.NoteCard
import local.peel.android.ui.PeelTheme
import local.peel.android.ui.PeelType
import local.peel.android.ui.Ink
import local.peel.android.ui.CreamSolid

/** Shown when you add (or hold to reconfigure) a note widget: pick which note it shows. */
class ChooseNoteActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        val widgetId = intent?.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
            ?: AppWidgetManager.INVALID_APPWIDGET_ID
        setResult(RESULT_CANCELED, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) { finish(); return }
        val store = Store.get(this)

        setContent {
            PeelTheme {
                val notes by store.notes.collectAsState()
                val scope = rememberCoroutineScope()
                val choices = notes.filter { !it.isBlank }.sortedWith(compareByDescending<local.peel.android.model.Note> { it.text.contains('☐') }.thenByDescending { it.updatedAt })
                LazyVerticalStaggeredGrid(
                    columns = StaggeredGridCells.Fixed(2),
                    contentPadding = PaddingValues(14.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalItemSpacing = 12.dp,
                    modifier = Modifier.fillMaxSize().background(CreamSolid),
                ) {
                    item(span = StaggeredGridItemSpan.FullLine) {
                        Column(Modifier.statusBarsPadding().padding(4.dp)) {
                            Text("Which note? 💛", style = PeelType.title)
                            Text(
                                if (choices.isEmpty()) "No notes yet. The widget will show your newest one."
                                else "Its checkboxes can be ticked right on your home screen.",
                                style = PeelType.small.copy(color = Ink.copy(alpha = 0.55f)),
                            )
                        }
                    }
                    items(choices, key = { it.id }) { note ->
                        NoteCard(store, note) {
                            scope.launch {
                                val glanceId = GlanceAppWidgetManager(this@ChooseNoteActivity).getGlanceIdBy(widgetId)
                                updateAppWidgetState(this@ChooseNoteActivity, PreferencesGlanceStateDefinition, glanceId) {
                                    it.toMutablePreferences().apply { this[NOTE_KEY] = note.id }
                                }
                                NoteWidget().update(this@ChooseNoteActivity, glanceId)
                                setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
                                finish()
                            }
                        }
                    }
                }
            }
        }
    }
}
