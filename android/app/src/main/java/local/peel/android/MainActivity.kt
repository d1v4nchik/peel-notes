package local.peel.android

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import local.peel.android.data.Store
import local.peel.android.model.NoteColor
import local.peel.android.sync.SyncManager
import local.peel.android.ui.NoteScreen
import local.peel.android.ui.NotesScreen
import local.peel.android.ui.PeelTheme
import local.peel.android.ui.LocalLook
import local.peel.android.ui.GlassWash
import local.peel.android.ui.Ink
import local.peel.android.ui.Cream
import local.peel.android.ui.SyncScreen

sealed interface Screen {
    data object Home : Screen
    data class Edit(val id: String) : Screen
    data object Sync : Screen
    data object Settings : Screen
}

class MainActivity : ComponentActivity() {
    private val screen = mutableStateOf<Screen>(Screen.Home)

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
        val store = Store.get(this)
        savedInstanceState?.getString("editing")?.let { screen.value = Screen.Edit(it) }
        handle(intent)
        Updater.checkIfDue(this)

        setContent {
            PeelTheme {
                val look = LocalLook.current
                val dark = look.dark
                androidx.compose.runtime.DisposableEffect(dark) {
                    val bar = if (dark) SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
                    else SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT)
                    enableEdgeToEdge(statusBarStyle = bar, navigationBarStyle = bar)
                    onDispose {}
                }
                val status by SyncManager.status.collectAsState()
                val snackbar = remember { SnackbarHostState() }
                val scope = rememberCoroutineScope()
                // Glass paints a soft pastel wash behind the see-through notes.
                Box(
                    Modifier.fillMaxSize().let {
                        if (look.glass) it.background(androidx.compose.ui.graphics.Brush.linearGradient(if (look.dark) local.peel.android.ui.GlassWashDark else GlassWash)) else it
                    },
                ) {
                    // Screens slide and fade into each other.
                    androidx.compose.animation.AnimatedContent(
                        targetState = screen.value,
                        transitionSpec = {
                            val forward = targetState !is Screen.Home
                            (androidx.compose.animation.slideInHorizontally { w -> if (forward) w / 5 else -w / 5 } + androidx.compose.animation.fadeIn())
                                .togetherWith(androidx.compose.animation.slideOutHorizontally { w -> if (forward) -w / 8 else w / 8 } + androidx.compose.animation.fadeOut())
                        },
                        label = "screens",
                    ) { s -> when (s) {
                        Screen.Home -> NotesScreen(
                            store, status,
                            onOpen = { screen.value = Screen.Edit(it) },
                            onNew = { color -> screen.value = Screen.Edit(store.create(color).id) },
                            onNewRecipe = {
                                store.addTag(local.peel.android.model.Recipes.tagInfo)
                                val note = store.create(NoteColor.PEACH, "")
                                store.update(note.id) { it.withTags(listOf(local.peel.android.model.Recipes.TAG)) }
                                screen.value = Screen.Edit(note.id)
                            },
                            onSync = { screen.value = Screen.Sync },
                            onSettings = { screen.value = Screen.Settings },
                        )
                        is Screen.Edit -> NoteScreen(
                            store, s.id,
                            onClose = { screen.value = Screen.Home },
                            onTossed = { title ->
                                screen.value = Screen.Home
                                scope.launch {
                                    val result = snackbar.showSnackbar("Tossed “$title”", actionLabel = "Undo", withDismissAction = false)
                                    if (result == SnackbarResult.ActionPerformed) store.restoreLastTossed()
                                }
                            },
                        )
                        Screen.Sync -> SyncScreen(status) { screen.value = Screen.Home }
                        Screen.Settings -> local.peel.android.ui.SettingsScreen(status, onSync = { screen.value = Screen.Sync }) { screen.value = Screen.Home }
                    } }
                    SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 90.dp)) { data ->
                        Snackbar(data, containerColor = Ink, contentColor = local.peel.android.ui.CreamSolid, actionColor = NoteColor.BLUSH.edge,
                            shape = androidx.compose.foundation.shape.RoundedCornerShape(16.dp))
                    }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
        Updater.checkIfDue(this)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        (screen.value as? Screen.Edit)?.let { outState.putString("editing", it.id) }
    }

    /** Widgets open a note, or start a new one in a colour. */
    private fun handle(intent: Intent?) {
        intent ?: return
        val store = Store.get(this)
        intent.getStringExtra(EXTRA_NOTE)?.let { id -> if (store.note(id) != null) screen.value = Screen.Edit(id) }
        intent.getStringExtra(EXTRA_NEW)?.let { key ->
            screen.value = Screen.Edit(store.create(NoteColor.from(key), intent.getStringExtra(EXTRA_TEXT) ?: "").id)
        }
        // "Share → Peel" from another app.
        if (intent.action == Intent.ACTION_SEND) {
            val shared = intent.getStringExtra(Intent.EXTRA_TEXT).orEmpty()
            val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
            if (shared.isNotBlank()) {
                val text = if (subject != null && subject !in shared) "$subject\n$shared" else shared
                val note = store.create(NoteColor.BUTTER, text)
                // A shared link becomes the note's source, like a web clip on the Mac.
                val link = Regex("""https?://\S+""").find(shared)?.value
                if (link != null) store.update(note.id) { it.with("source" to kotlinx.serialization.json.JsonPrimitive(link)) }
                screen.value = Screen.Edit(note.id)
            }
            intent.action = null
        }
        intent.removeExtra(EXTRA_NOTE)
        intent.removeExtra(EXTRA_NEW)
    }

    companion object {
        const val EXTRA_NOTE = "local.peel.note"
        const val EXTRA_NEW = "local.peel.new"
        const val EXTRA_TEXT = "local.peel.text"
    }
}
