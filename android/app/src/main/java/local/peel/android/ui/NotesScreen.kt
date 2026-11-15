package local.peel.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.staggeredgrid.LazyVerticalStaggeredGrid
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridCells
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridItemSpan
import androidx.compose.foundation.lazy.staggeredgrid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import local.peel.android.data.Store
import local.peel.android.model.Markup
import local.peel.android.model.Note
import local.peel.android.model.embed
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.PlayArrow
import local.peel.android.model.NoteColor
import local.peel.android.sync.SyncStatus
import java.text.DateFormat
import java.util.Date

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun NotesScreen(
    store: Store,
    status: SyncStatus,
    onOpen: (String) -> Unit,
    onNew: (NoteColor) -> Unit,
    onNewRecipe: () -> Unit,
    onSync: () -> Unit,
    onSettings: () -> Unit,
) {
    val notes by store.notes.collectAsState()
    val library by store.tags.collectAsState()
    var query by remember { mutableStateOf("") }
    var tag by remember { mutableStateOf<String?>(null) }
    var picking by remember { mutableStateOf(false) }

    val visible = notes
        .filter { !it.isBlank }
        .filter { tag == null || tag in it.allTags }
        .filter { q -> query.isBlank() || q.text.contains(query, ignoreCase = true) || q.tags.any { it.contains(query, true) } }
        .let { list ->
            when (Prefs.sort.value) {
                SortChoice.EDITED -> list.sortedByDescending { it.updatedAt }
                SortChoice.CREATED -> list.sortedByDescending { it.createdAt }
                SortChoice.TITLE -> list.sortedBy { it.title.lowercase() }
                SortChoice.COLOR -> list.sortedWith(compareBy<Note> { it.color.ordinal }.thenByDescending { it.updatedAt })
            }
        }
    val stickies = visible.filter { it.isOpen }
    val saved = visible.filter { !it.isOpen }
    val tagsInUse = (library.map { it.name } + notes.flatMap { it.allTags }).distinct().filter { t -> notes.any { t in it.allTags } }

    Box(Modifier.fillMaxSize().background(Cream)) {
        LazyVerticalStaggeredGrid(
            columns = StaggeredGridCells.Fixed(Prefs.noteSize.value.columns),
            contentPadding = PaddingValues(start = 14.dp, end = 14.dp, bottom = 120.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalItemSpacing = 12.dp,
            modifier = Modifier.fillMaxSize(),
        ) {
            item(span = StaggeredGridItemSpan.FullLine) {
                Column(Modifier.statusBarsPadding().padding(top = 14.dp, start = 4.dp, end = 4.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("Peel", style = PeelType.title.copy(fontSize = 30.sp, fontWeight = FontWeight.ExtraBold, color = Ink))
                        Spacer(Modifier.weight(1f))
                        SyncPill(status, onSync)
                        Gap(8.dp)
                        Box(
                            Modifier.size(36.dp).clip(RoundedCornerShape(50)).background(CardColor).glassEdge(RoundedCornerShape(50))
                                .clickable(onClick = onSettings),
                            contentAlignment = Alignment.Center,
                        ) { Icon(androidx.compose.material.icons.Icons.Rounded.Settings, "Settings", tint = Ink.copy(alpha = 0.75f), modifier = Modifier.size(19.dp)) }
                    }
                    UpdateBanner()
                    Spacer(Modifier.height(12.dp))
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(50)).background(CardColor)
                            .glassEdge(RoundedCornerShape(50))
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(Icons.Rounded.Search, null, tint = Ink.copy(alpha = 0.4f), modifier = Modifier.size(20.dp))
                        Gap(8.dp)
                        BasicTextField(
                            query, { query = it }, singleLine = true,
                            textStyle = PeelType.body.copy(color = Ink), cursorBrush = SolidColor(NoteColor.Heart),
                            modifier = Modifier.weight(1f),
                            decorationBox = { inner ->
                                Box { if (query.isEmpty()) Text("Search notes", style = PeelType.body.copy(color = Ink.copy(alpha = 0.35f))); inner() }
                            },
                        )
                    }
                    if (tagsInUse.isNotEmpty()) {
                        Spacer(Modifier.height(10.dp))
                        LazyRow(horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                            item {
                                AllChip(selected = tag == null) { tag = null }
                            }
                            items(tagsInUse) { t -> TagChip(store, t, selected = tag == t) { tag = if (tag == t) null else t } }
                        }
                    }
                }
            }

            if (visible.isEmpty()) {
                item(span = StaggeredGridItemSpan.FullLine) { EmptyState(query.isNotBlank() || tag != null) }
            }
            if (stickies.isNotEmpty()) {
                item(span = StaggeredGridItemSpan.FullLine) { Section("Stickies", "on your Mac's desktop") }
                items(stickies, key = { it.id }) { NoteCard(store, it) { onOpen(it.id) } }
            }
            if (saved.isNotEmpty()) {
                item(span = StaggeredGridItemSpan.FullLine) { Section("Saved", null) }
                items(saved, key = { it.id }) { NoteCard(store, it) { onOpen(it.id) } }
            }
        }

        // New note: tap for your default colour, hold to pick one (or a recipe).
        val look = LocalLook.current
        val fab = when { look.dark -> Night.ink; look.glass -> NoteColor.Ink.copy(alpha = 0.86f); else -> NoteColor.Heart }
        Column(
            Modifier.align(Alignment.BottomEnd).navigationBarsPadding().padding(20.dp),
            horizontalAlignment = Alignment.End,
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            if (picking) {
                Column(
                    Modifier.shadow(8.dp, RoundedCornerShape(24.dp)).clip(RoundedCornerShape(24.dp)).background(CreamSolid)
                        .glassEdge(RoundedCornerShape(24.dp)).padding(10.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Row(
                        Modifier.clip(RoundedCornerShape(50)).clickable { picking = false; onNewRecipe() }.padding(horizontal = 6.dp, vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(Modifier.size(26.dp), contentAlignment = Alignment.Center) { Text("🍳", fontSize = 18.sp) }
                        Gap(8.dp)
                        Text("Recipe", style = PeelType.small.copy(fontWeight = FontWeight.SemiBold))
                    }
                    NoteColor.entries.forEach { c ->
                        Row(
                            Modifier.clip(RoundedCornerShape(50)).clickable { picking = false; onNew(c) }.padding(horizontal = 6.dp, vertical = 2.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            ColorDot(c, false, 26.dp) { picking = false; onNew(c) }
                            Gap(8.dp)
                            Text(c.label, style = PeelType.small.copy(fontWeight = FontWeight.SemiBold))
                        }
                    }
                }
            }
            Box(
                Modifier
                    .size(58.dp)
                    .shadow(8.dp, RoundedCornerShape(50), ambientColor = fab.copy(alpha = 0.5f), spotColor = fab.copy(alpha = 0.5f))
                    .clip(RoundedCornerShape(50))
                    .background(fab)
                    .glassEdge(RoundedCornerShape(50))
                    .combinedClickable(onClick = { if (picking) picking = false else onNew(Prefs.newColor.value) }, onLongClick = { picking = !picking }),
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.Rounded.Add, "New note", tint = if (LocalLook.current.dark) Night.base else Color.White, modifier = Modifier.size(28.dp)) }
        }
    }
}

@Composable
private fun AllChip(selected: Boolean, onClick: () -> Unit) {
    Text(
        "All", style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = if (selected) CreamSolid else Ink),
        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) Ink.copy(alpha = 0.8f) else CardColor)
            .glassEdge(RoundedCornerShape(50))
            .clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 5.dp),
    )
}

@Composable
private fun Section(title: String, subtitle: String?) {
    Row(Modifier.padding(start = 6.dp, top = 10.dp), verticalAlignment = Alignment.Bottom) {
        Text(title, style = PeelType.small.copy(fontWeight = FontWeight.Bold, fontSize = 14.sp, letterSpacing = 0.4.sp, color = Ink.copy(alpha = 0.8f)))
        if (subtitle != null) {
            Gap(6.dp)
            Text(subtitle, style = PeelType.small.copy(color = Ink.copy(alpha = 0.45f)))
        }
    }
}

@Composable
private fun EmptyState(filtered: Boolean) {
    Column(Modifier.fillMaxWidth().padding(top = 70.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(if (filtered) "🔍" else "🌷", fontSize = 32.sp)
        Spacer(Modifier.height(10.dp))
        Text(if (filtered) "Nothing matches" else "No notes yet", style = PeelType.heading.copy(color = Ink))
        Text(
            if (filtered) "Try another word or tag" else "Tap + to write one, or pair with your Mac",
            style = PeelType.small.copy(color = Ink.copy(alpha = 0.5f)),
        )
    }
}

@Composable
fun SyncPill(status: SyncStatus, onClick: () -> Unit) {
    val (dot, label) = when (status) {
        SyncStatus.NotPaired -> NoteColor.Heart to "Pair with Mac"
        SyncStatus.Syncing -> NoteColor.SKY.deep to "Syncing"
        is SyncStatus.Synced -> NoteColor.MINT.deep to "Synced"
        is SyncStatus.Away -> Color(0xFFB9AFA8) to "Away"
        is SyncStatus.Problem -> NoteColor.PEACH.deep to "Sync"
    }
    Row(
        Modifier.clip(RoundedCornerShape(50)).background(CardColor).glassEdge(RoundedCornerShape(50))
            .clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(7.dp).clip(RoundedCornerShape(50)).background(dot))
        Gap(7.dp)
        Text(label, style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink.copy(alpha = 0.75f)))
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun NoteCard(store: Store, note: Note, onClick: () -> Unit) {
    val color = note.color
    val shape = RoundedCornerShape(18.dp)
    Column(
        Modifier
            .shadow(if (LocalLook.current.glass) 0.dp else 3.dp, shape, ambientColor = color.deep.copy(alpha = 0.25f), spotColor = color.deep.copy(alpha = 0.25f))
            .clip(shape)
            .background(color.paperC)
            .glassEdge(shape)
            .clickable(onClick = onClick),
    ) {
        Box(Modifier.fillMaxWidth().height(if (LocalLook.current.glass) 4.dp else 7.dp).background(color.stripC))
        Column(Modifier.padding(horizontal = 13.dp, vertical = 11.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            note.image?.let {
                Box(contentAlignment = Alignment.Center) {
                    NoteImage(store.imageFile(it), maxHeight = 130)
                    if (note.embed != null) Box(
                        Modifier.padding(bottom = 10.dp).size(34.dp).clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.85f)),
                        contentAlignment = Alignment.Center,
                    ) { Icon(androidx.compose.material.icons.Icons.Rounded.PlayArrow, null, tint = Color(0xFF2B2228), modifier = Modifier.size(22.dp)) }
                }
            }
            Text(
                Markup.styled(Markup.line(note.text.substringBefore('\n')).content, Ink, bodyIsBold = true).text.takeIf { it.isNotEmpty() }
                    ?: androidx.compose.ui.text.AnnotatedString(note.title),
                style = PeelType.subheading.copy(color = Ink),
                maxLines = 2, overflow = TextOverflow.Ellipsis,
            )
            NoteText(note.text, color, maxPieces = 7, skipTitle = true, compact = true) { line -> store.toggleCheckbox(note.id, line) }
            val (done, total) = note.checkboxCount
            val footer = buildList {
                if (total > 0) add("$done/$total ✓")
                note.sourceHost?.let { add("🌐 $it") }
            }
            if (footer.isNotEmpty() || note.tags.isNotEmpty()) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    note.tags.filter { !it.startsWith("✅") }.take(3).forEach { TagChip(store, it, small = true) }
                    footer.forEach {
                        Text(it, style = PeelType.small.copy(fontSize = 11.sp, color = color.popC, fontWeight = FontWeight.SemiBold),
                            modifier = Modifier.padding(top = 2.dp))
                    }
                }
            }
            Text(
                DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date.from(note.updatedAt)),
                style = PeelType.small.copy(fontSize = 10.5.sp, color = Ink.copy(alpha = 0.35f)),
            )
        }
    }
}

/** "Peel 1.1 is ready" when there's an update waiting on GitHub. */
@Composable
private fun UpdateBanner() {
    val context = androidx.compose.ui.platform.LocalContext.current
    val state by local.peel.android.Updater.state.collectAsState()
    val text = when (val u = state) {
        is local.peel.android.UpdateState.Available -> "Peel ${u.version} is ready"
        is local.peel.android.UpdateState.Downloading -> "Downloading Peel ${u.version}… ${(u.progress * 100).toInt()}%"
        is local.peel.android.UpdateState.Ready -> "Peel ${u.version} is downloaded"
        else -> return
    }
    Spacer(Modifier.height(10.dp))
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(50)).background(CardColor).glassEdge(RoundedCornerShape(50))
            .padding(start = 16.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(7.dp).clip(RoundedCornerShape(50)).background(NoteColor.Heart))
        Gap(9.dp)
        Text(text, style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink), modifier = Modifier.weight(1f))
        when (val u = state) {
            is local.peel.android.UpdateState.Available -> PillButton("Update", NoteColor.Heart, Color.White) { local.peel.android.Updater.download(context) }
            is local.peel.android.UpdateState.Ready -> PillButton("Install", NoteColor.Heart, Color.White) { local.peel.android.Updater.install(context, u.file) }
            else -> {}
        }
    }
}
