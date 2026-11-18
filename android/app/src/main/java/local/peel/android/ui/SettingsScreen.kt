package local.peel.android.ui

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import local.peel.android.UpdateState
import local.peel.android.Updater
import local.peel.android.model.NoteColor
import local.peel.android.sync.SyncStatus

/** Everything you can change, in groups. (Pairing with the Mac has its own screen.) */
@Composable
fun SettingsScreen(status: SyncStatus, onSync: () -> Unit, onClose: () -> Unit) {
    BackHandler(onBack = onClose)
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val update by Updater.state.collectAsState()

    Column(
        Modifier
            .fillMaxSize()
            .background(Cream)
            .statusBarsPadding()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 18.dp)
            .navigationBarsPadding(),
    ) {
        IconButton(onClick = onClose, modifier = Modifier.padding(top = 4.dp)) {
            Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Back", tint = Ink)
        }
        Text("Settings", style = PeelType.title.copy(fontSize = 26.sp, fontWeight = FontWeight.ExtraBold), modifier = Modifier.padding(start = 4.dp))
        Spacer(Modifier.height(14.dp))
        Preview()

        Group("Appearance") {
            Choice("Style", Prefs.style, StyleChoice.entries) { it.label }
            Choice("Light or dark", Prefs.appearance, Appearance.entries) { it.label }
            Choice("Font", Prefs.font, FontChoice.entries, preview = true) { it.label }
            Choice("Text size", Prefs.textSize, TextSizeChoice.entries) { it.label }
            Choice("Paper", Prefs.pattern, PaperPattern.entries) { it.label }
        }

        Group("Notes") {
            Choice("Note size", Prefs.noteSize, NoteSizeChoice.entries) { it.label }
            Choice("Sort by", Prefs.sort, SortChoice.entries) { it.label }
            Column {
                Label("New notes start as")
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    // 🎲 = a surprise colour each time.
                    val random = Prefs.randomColor.value == OnOff.ON
                    Box(
                        Modifier.size(32.dp).clip(RoundedCornerShape(50)).background(if (random) NoteColor.Heart else Ink.copy(alpha = 0.08f))
                            .clickable { Prefs.set(Prefs.randomColor, OnOff.ON) },
                        contentAlignment = Alignment.Center,
                    ) { Text("🎲", fontSize = 16.sp) }
                    NoteColor.entries.forEach { c ->
                        ColorDot(c, !random && Prefs.newColor.value == c, 32.dp) { Prefs.set(Prefs.newColor, c); Prefs.set(Prefs.randomColor, OnOff.OFF) }
                    }
                }
            }
        }

        Group("Editing") {
            Choice("Format bar", Prefs.formatBar, FormatBarMode.entries) { it.label }
        }

        Group("Sync") {
            LinkRow(
                "Mac sync",
                when (status) {
                    SyncStatus.NotPaired -> "Not paired yet"
                    SyncStatus.Syncing -> "Syncing…"
                    is SyncStatus.Synced -> "Paired and up to date"
                    is SyncStatus.Away -> "Paired · Mac not on this Wi‑Fi"
                    is SyncStatus.Problem -> status.message
                },
                onSync,
            )
        }

        Group("Updates") {
            Choice("Check every day", Prefs.autoUpdate, OnOff.entries) { it.label }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("Peel ${Updater.currentVersion(context)}", style = PeelType.body.copy(fontWeight = FontWeight.SemiBold, color = Ink))
                    Text(
                        when (val u = update) {
                            UpdateState.Idle -> "Look for a new version"
                            UpdateState.Checking -> "Looking…"
                            UpdateState.UpToDate -> "You have the newest version ✓"
                            is UpdateState.Available -> "Peel ${u.version} is ready"
                            is UpdateState.Downloading -> "Downloading… ${(u.progress * 100).toInt()}%"
                            is UpdateState.Ready -> "Downloaded. Tap Install"
                            is UpdateState.Failed -> u.message
                        },
                        style = PeelType.small.copy(color = Ink.copy(alpha = 0.55f)),
                    )
                }
                when (val u = update) {
                    is UpdateState.Available -> PillButton("Update", NoteColor.Heart, Color.White) { Updater.download(context) }
                    is UpdateState.Ready -> PillButton("Install", NoteColor.Heart, Color.White) { Updater.install(context, u.file) }
                    is UpdateState.Downloading, UpdateState.Checking -> {}
                    else -> PillButton("Check now", Ink.copy(alpha = 0.08f), Ink) { scope.launch { Updater.check(context, manual = true) } }
                }
            }
        }

        Group("About") {
            LinkRow("Peel on GitHub", "Downloads for Mac and Android, and how everything works") {
                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(Updater.REPO_URL)))
            }
        }
        Spacer(Modifier.height(30.dp))
    }
}

@Composable
private fun LinkRow(title: String, subtitle: String, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(onClick = onClick).padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, style = PeelType.body.copy(fontWeight = FontWeight.SemiBold, color = Ink))
            Text(subtitle, style = PeelType.small.copy(color = Ink.copy(alpha = 0.55f)))
        }
        Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = Ink.copy(alpha = 0.4f))
    }
}

@Composable
private fun Group(title: String, content: @Composable ColumnScope.() -> Unit) {
    Spacer(Modifier.height(22.dp))
    Text(
        title.uppercase(),
        style = PeelType.small.copy(fontWeight = FontWeight.Bold, fontSize = 12.sp, letterSpacing = 1.sp, color = Ink.copy(alpha = 0.5f)),
        modifier = Modifier.padding(start = 6.dp, bottom = 8.dp),
    )
    val shape = RoundedCornerShape(22.dp)
    Column(
        Modifier.fillMaxWidth().clip(shape).background(CardColor).glassEdge(shape).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        content = content,
    )
}

@Composable
private fun Label(text: String) {
    Text(text, style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink.copy(alpha = 0.7f)), modifier = Modifier.padding(start = 2.dp, bottom = 6.dp))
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
                .background(Ink.copy(alpha = 0.05f))
                .horizontalScroll(rememberScrollState())
                .padding(3.dp),
            horizontalArrangement = Arrangement.spacedBy(3.dp),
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
                        .padding(horizontal = 14.dp, vertical = 7.dp),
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
    Column(Modifier.fillMaxWidth().clip(shape).background(color.paperC).glassEdge(shape)) {
        Box(Modifier.fillMaxWidth().height(6.dp).background(color.stripC))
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
