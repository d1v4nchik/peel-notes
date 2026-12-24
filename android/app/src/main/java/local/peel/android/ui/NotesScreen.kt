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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.border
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
import local.peel.android.model.media
import local.peel.android.model.moveTo
import local.peel.android.model.withMedia
import local.peel.android.model.diary
import local.peel.android.model.kind
import local.peel.android.model.icon
import local.peel.android.model.Recipes
import local.peel.android.model.Shelf
import local.peel.android.model.Media
import local.peel.android.model.chords
import kotlinx.serialization.json.JsonPrimitive
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.draw.drawBehind
import androidx.compose.foundation.layout.offset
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
    /** The note just tossed from its menu, while it can still be brought back. */
    var tossed by remember { mutableStateOf<String?>(null) }
    var shelf by remember { mutableStateOf(Shelf.ALL) }
    var mediaSheet by remember { mutableStateOf<Media.Type?>(null) }
    val statuses = Prefs.statusesFor(shelf).value
    val sort = Prefs.sort.value

    /** Starts a special note (diary, bucket list, chord sheet) and opens it. */
    fun startKind(kind: String) {
        val today = java.time.LocalDate.now().toString()
        val (text, color, extra) = when (kind) {
            "diary" -> Triple("", NoteColor.LILAC, mapOf("kind" to JsonPrimitive("diary"),
                "diary" to kotlinx.serialization.json.JsonObject(mapOf("date" to JsonPrimitive(today)))))
            "bucket" -> Triple("Bucket list\n☐ ", NoteColor.MINT, mapOf("kind" to JsonPrimitive("bucket")))
            else -> Triple("", NoteColor.SKY, mapOf("kind" to JsonPrimitive("chords"),
                "chords" to kotlinx.serialization.json.JsonObject(emptyMap())))
        }
        val note = store.create(color, text)
        store.update(note.id) { n -> n.with(*extra.toList().toTypedArray(), "saved" to JsonPrimitive(true), "isOpen" to JsonPrimitive(false)) }
        onOpen(note.id)
    }

    /** "＋ New …" on each shelf makes the right kind of note. */
    fun startOn(s: Shelf) {
        when (s) {
            Shelf.RECIPES -> onNewRecipe()
            Shelf.BOOKS -> mediaSheet = Media.Type.BOOK
            Shelf.SCREEN -> mediaSheet = Media.Type.MOVIE
            Shelf.BUCKET -> startKind("bucket")
            Shelf.DIARY -> startKind("diary")
            Shelf.CHORDS -> startKind("chords")
            else -> onNew(Prefs.newNoteColor())
        }
    }

    // Worked out only when the notes or a filter change, not on every frame.
    val counts = remember(notes) { Shelf.entries.associateWith { s -> notes.count { !it.isBlank && s.holds(it) } } }
    val statusCounts = remember(notes, shelf) {
        Media.Status.entries.associateWith { st -> notes.count { !it.isBlank && shelf.holds(it) && it.media?.status == st } }
    }
    val visible = remember(notes, query, tag, shelf, statuses, sort) {
        notes.asSequence()
            .filter { !it.isBlank }
            .filter { shelf.holds(it) }
            .filter { tag == null || tag in it.allTags }
            .filter { !shelf.hasStatus || it.media?.status in statuses }
            .filter { q -> query.isBlank() || q.text.contains(query, ignoreCase = true) || q.tags.any { it.contains(query, true) } }
            .toList()
            .let { list ->
                when (sort) {
                    SortChoice.EDITED -> list.sortedByDescending { it.updatedAt }
                    SortChoice.CREATED -> list.sortedByDescending { it.createdAt }
                    SortChoice.TITLE -> list.sortedBy { it.title.lowercase() }
                    SortChoice.COLOR -> list.sortedWith(compareBy<Note> { it.color.ordinal }.thenByDescending { it.updatedAt })
                }
            }
            .let { list -> if (shelf == Shelf.DIARY) list.sortedByDescending { it.diary?.date } else list }
    }
    // The grid's sections: a heading and its notes.
    val sections: List<GridSection> = remember(visible, shelf) {
        when {
            shelf == Shelf.ALL -> listOf(
                GridSection("Stickies", "on your Mac's desktop", visible.filter { it.isOpen }),
                GridSection("Saved", null, visible.filter { !it.isOpen }),
            )
            shelf.hasStatus -> listOf(Media.Status.DOING, Media.Status.WANT, Media.Status.DONE).map { st ->
                visible.filter { it.media?.status == st }.let { GridSection(shelf.statusLabel(st), "${it.size}", it) }
            }
            else -> listOf(GridSection("", null, visible))
        }.filter { it.notes.isNotEmpty() }
    }
    val tagsInUse = remember(notes, library) {
        val used = notes.flatMapTo(HashSet()) { it.allTags }
        (library.map { it.name } + used).distinct().filter { it in used }
    }

    Box(Modifier.fillMaxSize().background(Cream)) {
        LazyVerticalStaggeredGrid(
            columns = StaggeredGridCells.Fixed(if (shelf.hasStatus) maxOf(2, Prefs.noteSize.value.columns) else Prefs.noteSize.value.columns),
            contentPadding = PaddingValues(start = 14.dp, end = 14.dp, bottom = 120.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalItemSpacing = 12.dp,
            modifier = Modifier.fillMaxSize(),
        ) {
            item(span = StaggeredGridItemSpan.FullLine, key = "header", contentType = "header") {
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
                                Box {
                                    if (query.isEmpty()) Text(
                                        if (shelf == Shelf.ALL) "Search notes" else "Search ${shelf.label.lowercase()}",
                                        style = PeelType.body.copy(color = Ink.copy(alpha = 0.35f)),
                                    )
                                    inner()
                                }
                            },
                        )
                        if (query.isNotEmpty()) Text(
                            "✕", style = PeelType.small.copy(color = Ink.copy(alpha = 0.45f)),
                            modifier = Modifier.clip(RoundedCornerShape(50)).clickable { query = "" }.padding(horizontal = 6.dp),
                        )
                    }
                    // The library's shelves: always the main ones, the rest once you have something on them.
                    Spacer(Modifier.height(12.dp))
                    val shelves = Shelf.entries.filter { s ->
                        s in setOf(Shelf.ALL, Shelf.RECIPES, Shelf.BOOKS, Shelf.SCREEN) || s == shelf || (counts[s] ?: 0) > 0
                    }
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        items(shelves, key = { it.name }) { s ->
                            ShelfChip(s, s == shelf) { shelf = s; tag = null }
                        }
                    }
                    if (shelf.hasStatus) {
                        // Want to read / Reading / Read: each one on or off, as many as you like.
                        Spacer(Modifier.height(10.dp))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Media.Status.entries.forEach { st ->
                                StatusToggle(shelf.statusLabel(st), statusCounts[st] ?: 0, st in statuses) { Prefs.toggleStatus(shelf, st) }
                            }
                        }
                    }
                    if (shelf == Shelf.ALL && tagsInUse.isNotEmpty()) {
                        Spacer(Modifier.height(10.dp))
                        LazyRow(horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                            items(tagsInUse, key = { it }) { t -> TagChip(store, t, selected = tag == t) { tag = if (tag == t) null else t } }
                        }
                    }
                    if (shelf != Shelf.ALL) {
                        Spacer(Modifier.height(12.dp))
                        NewOnShelf(shelf) { startOn(shelf) }
                    }
                }
            }

            if (visible.isEmpty()) {
                item(span = StaggeredGridItemSpan.FullLine, key = "empty", contentType = "empty") {
                    EmptyState(shelf, filtered = query.isNotBlank() || tag != null, nothingOn = shelf.hasStatus && statuses.isEmpty())
                }
            }
            sections.forEach { section ->
                if (section.title.isNotEmpty()) {
                    item(span = StaggeredGridItemSpan.FullLine, key = "h-${section.title}", contentType = "section") {
                        Section(section.title, section.subtitle)
                    }
                }
                items(section.notes, key = { it.id }, contentType = { "note" }) { note ->
                    Box(Modifier.animateItem()) { NoteCard(store, note, onToss = { store.toss(note.id); tossed = note.title }) { onOpen(note.id) } }
                }
            }
        }

        // New note: tap for a new note, hold to pick a kind (recipe, book…) or a colour.
        val look = LocalLook.current
        val fab = when { look.dark -> Night.ink; look.glass || look.serious -> NoteColor.Ink.copy(alpha = 0.86f); else -> NoteColor.Heart }
        if (picking) {
            // Tapping anywhere else closes the menu.
            Box(
                Modifier.fillMaxSize().clickable(
                    indication = null, interactionSource = remember { androidx.compose.foundation.interaction.MutableInteractionSource() },
                ) { picking = false },
            )
        }
        Column(
            Modifier.align(Alignment.BottomEnd).navigationBarsPadding().padding(20.dp),
            horizontalAlignment = Alignment.End,
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            androidx.compose.animation.AnimatedVisibility(
                picking,
                enter = androidx.compose.animation.scaleIn(initialScale = 0.85f, transformOrigin = androidx.compose.ui.graphics.TransformOrigin(1f, 1f)) + androidx.compose.animation.fadeIn(),
                exit = androidx.compose.animation.scaleOut(targetScale = 0.85f, transformOrigin = androidx.compose.ui.graphics.TransformOrigin(1f, 1f)) + androidx.compose.animation.fadeOut(),
            ) {
                NewMenu(
                    onKind = { s -> picking = false; startOn(s) },
                    onColor = { c -> picking = false; onNew(c) },
                )
            }
            Box(
                Modifier
                    .size(58.dp)
                    .shadow(10.dp, RoundedCornerShape(50), ambientColor = fab.copy(alpha = 0.5f), spotColor = fab.copy(alpha = 0.5f))
                    .clip(RoundedCornerShape(50))
                    .background(fab)
                    .glassEdge(RoundedCornerShape(50))
                    .combinedClickable(onClick = { if (picking) picking = false else onNew(Prefs.newNoteColor()) }, onLongClick = { picking = !picking }),
                contentAlignment = Alignment.Center,
            ) {
                val turn by animateFloatAsState(if (picking) 45f else 0f, spring(dampingRatio = 0.5f), label = "fab")
                Icon(Icons.Rounded.Add, "New note", tint = if (LocalLook.current.dark) Night.base else Color.White, modifier = Modifier.size(28.dp).graphicsLayer { rotationZ = turn })
            }
        }
        tossed?.let { title ->
            androidx.compose.runtime.LaunchedEffect(title) { kotlinx.coroutines.delay(5_000); tossed = null }
            Row(
                Modifier.align(Alignment.BottomStart).navigationBarsPadding().padding(start = 20.dp, end = 96.dp, bottom = 26.dp)
                    .shadow(8.dp, RoundedCornerShape(50)).clip(RoundedCornerShape(50)).background(CreamSolid).glassEdge(RoundedCornerShape(50))
                    .padding(start = 18.dp, end = 8.dp, top = 6.dp, bottom = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("Tossed “$title”", style = PeelType.small.copy(color = Ink), maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                Text("Undo", style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = NoteColor.Heart),
                    modifier = Modifier.clip(RoundedCornerShape(50)).clickable { store.restoreLastTossed(); tossed = null }.padding(horizontal = 12.dp, vertical = 8.dp))
            }
        }
        mediaSheet?.let { start ->
            androidx.compose.material3.ModalBottomSheet(onDismissRequest = { mediaSheet = null }, containerColor = CreamSolid) {
                MediaSearchSheet(start) { id -> mediaSheet = null; onOpen(id) }
            }
        }
    }
}

/** A heading in the grid and the notes under it. */
private class GridSection(val title: String, val subtitle: String?, val notes: List<Note>)

/** One shelf along the top: "📚 Books". */
@Composable
private fun ShelfChip(shelf: Shelf, on: Boolean, onClick: () -> Unit) {
    val look = LocalLook.current
    Row(
        Modifier.clip(RoundedCornerShape(50))
            .background(if (on) Ink.copy(alpha = if (look.dark) 0.9f else 0.85f) else CardColor)
            .let { if (on) it else it.glassEdge(RoundedCornerShape(50)) }
            .clickable(onClick = onClick)
            .padding(start = 10.dp, end = 13.dp, top = 7.dp, bottom = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(shelf.emoji, fontSize = 14.sp)
        Gap(6.dp)
        Text(shelf.label, style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = if (on) CreamSolid else Ink.copy(alpha = 0.8f)))
    }
}

/** Want to read / Reading / Read, each switched on or off by itself. */
@Composable
private fun StatusToggle(label: String, count: Int, on: Boolean, onClick: () -> Unit) {
    val accent = Ink
    Row(
        Modifier.clip(RoundedCornerShape(50))
            .background(if (on) accent.copy(alpha = if (LocalLook.current.dark) 0.16f else 0.09f) else Color.Transparent)
            .border(1.dp, accent.copy(alpha = if (on) 0f else 0.16f), RoundedCornerShape(50))
            .clickable(onClick = onClick)
            .padding(start = 8.dp, end = 12.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RoundCheckbox(on, accent.copy(alpha = 0.85f), 16.dp)
        Gap(6.dp)
        Text(label, style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink.copy(alpha = if (on) 0.9f else 0.5f)))
        if (count > 0) {
            Gap(5.dp)
            Text("$count", style = PeelType.small.copy(fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Ink.copy(alpha = if (on) 0.45f else 0.3f)))
        }
    }
}

/** "＋ New recipe", "＋ Add a book"… at the top of a shelf. */
@Composable
private fun NewOnShelf(shelf: Shelf, onClick: () -> Unit) {
    val label = when (shelf) {
        Shelf.RECIPES -> "New recipe"; Shelf.BOOKS -> "Add a book"; Shelf.SCREEN -> "Add a movie or show"
        Shelf.BUCKET -> "New bucket list"; Shelf.DIARY -> "Write today's entry"; Shelf.CHORDS -> "New chord sheet"
        else -> "New note"
    }
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp))
            .border(1.5.dp, Ink.copy(alpha = 0.12f), RoundedCornerShape(16.dp))
            .clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text("＋", style = PeelType.small.copy(fontWeight = FontWeight.Bold, fontSize = 15.sp, color = Ink.copy(alpha = 0.55f)))
        Gap(8.dp)
        Text(label, style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink.copy(alpha = 0.65f)))
    }
}

/** Held +: what kind of note, or which colour. */
@Composable
private fun NewMenu(onKind: (Shelf) -> Unit, onColor: (NoteColor) -> Unit) {
    val shape = RoundedCornerShape(26.dp)
    Column(
        Modifier.width(272.dp).shadow(12.dp, shape).clip(shape).background(CreamSolid).glassEdge(shape).padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        val kinds = listOf(Shelf.RECIPES, Shelf.BOOKS, Shelf.SCREEN, Shelf.DIARY, Shelf.BUCKET, Shelf.CHORDS)
        kinds.chunked(3).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { s ->
                    Column(
                        Modifier.weight(1f).clip(RoundedCornerShape(16.dp)).background(CardColor).clickable { onKind(s) }
                            .padding(vertical = 10.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Text(s.emoji, fontSize = 20.sp)
                        Spacer(Modifier.height(3.dp))
                        Text(
                            when (s) { Shelf.RECIPES -> "Recipe"; Shelf.BOOKS -> "Book"; Shelf.SCREEN -> "Movie"; Shelf.DIARY -> "Diary"; Shelf.BUCKET -> "Bucket list"; else -> "Chords" },
                            style = PeelType.small.copy(fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = Ink.copy(alpha = 0.8f)),
                        )
                    }
                }
            }
        }
        Text("Or a plain note", style = PeelType.small.copy(fontSize = 11.5.sp, color = Ink.copy(alpha = 0.45f)), modifier = Modifier.padding(start = 4.dp, top = 4.dp))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            NoteColor.entries.forEach { c -> ColorDot(c, false, 30.dp) { onColor(c) } }
        }
    }
}

@Composable
private fun Section(title: String, subtitle: String?) {
    Row(Modifier.padding(start = 6.dp, top = 12.dp, bottom = 2.dp), verticalAlignment = Alignment.Bottom) {
        Text(title, style = PeelType.small.copy(fontWeight = FontWeight.Bold, fontSize = 14.sp, letterSpacing = 0.3.sp, color = Ink.copy(alpha = 0.8f)))
        if (subtitle != null) {
            Gap(6.dp)
            Text(subtitle, style = PeelType.small.copy(color = Ink.copy(alpha = 0.4f)))
        }
    }
}

@Composable
private fun EmptyState(shelf: Shelf, filtered: Boolean, nothingOn: Boolean) {
    val (emoji, title, hint) = when {
        nothingOn -> Triple(shelf.emoji, "Everything's switched off",
            "Turn on ${shelf.statusLabel(Media.Status.WANT)}, ${shelf.statusLabel(Media.Status.DOING)} or ${shelf.statusLabel(Media.Status.DONE)}")
        filtered -> Triple("🔍", "Nothing matches", "Try another word or tag")
        shelf == Shelf.ALL -> Triple("🌷", "No notes yet", "Tap + to write one, or pair with your Mac")
        else -> Triple(shelf.emoji, "Nothing here yet", "Tap the button above to start")
    }
    Column(Modifier.fillMaxWidth().padding(top = 56.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(emoji, fontSize = 32.sp)
        Spacer(Modifier.height(10.dp))
        Text(title, style = PeelType.heading.copy(color = Ink))
        Text(hint, style = PeelType.small.copy(color = Ink.copy(alpha = 0.5f)), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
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

/** Width ÷ height of a picture, from its header only; remembered, because cards ask again as you scroll. */
private val aspects = java.util.concurrent.ConcurrentHashMap<String, Float>()
private fun aspectOf(file: java.io.File): Float = aspects[file.path] ?: run {
    val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
    android.graphics.BitmapFactory.decodeFile(file.path, o)
    if (o.outWidth <= 0 || o.outHeight <= 0) return 0.8f
    (o.outWidth.toFloat() / o.outHeight).coerceIn(0.5f, 2f).also { aspects[file.path] = it }
}

/**
 * Covers, posts, pins and photos: the picture is the card, whole and at its own shape, with its words quietly
 * underneath. Null for notes you wrote, which stay little sheets of their colour.
 */
private fun pictureOf(note: Note): String? {
    note.media?.let { return it.cover }
    val picture = note.image ?: note.embed?.images?.firstOrNull() ?: return null
    if (note.kind != null || Recipes.isRecipe(note) || note.checkboxCount.second > 0 || note.embed?.kind == local.peel.android.model.Embed.Kind.SUBSTACK) return null
    return picture.takeIf { note.embed?.isPost == true || note.snippet.length < 160 }
}

@Composable
fun NoteCard(store: Store, note: Note, onToss: (() -> Unit)? = null, onClick: () -> Unit) {
    var menu by remember(note.id) { mutableStateOf(false) }
    val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
    // No menu where you're only choosing a note (the widget).
    val hold = { if (onToss != null) { haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.LongPress); menu = true } }
    Box {
        val picture = pictureOf(note)
        if (picture != null) PictureCard(store, note, picture, hold, onClick) else WrittenCard(store, note, hold, onClick)
        if (onToss != null) CardMenu(store, note, menu, onClick, onToss) { menu = false }
    }
}

/** Hold a card: the few things you do most, only the ones that fit this note, with Toss at the end. */
@Composable
private fun CardMenu(store: Store, note: Note, open: Boolean, onOpen: () -> Unit, onToss: () -> Unit, onClose: () -> Unit) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val media = note.media
    val link = note.embed?.url ?: media?.link ?: note.source
    androidx.compose.material3.DropdownMenu(open, onClose, shape = RoundedCornerShape(18.dp), containerColor = CreamSolid) {
        @Composable
        fun item(label: String, tint: Color = Ink, action: () -> Unit) = androidx.compose.material3.DropdownMenuItem(
            text = { Text(label, style = PeelType.body.copy(color = tint)) }, onClick = { onClose(); action() },
        )
        item("Open", action = onOpen)
        if (link != null) item("Open in ${note.embed?.takeIf { it.kind != local.peel.android.model.Embed.Kind.PHOTOS }?.kind?.label ?: media?.siteLabel ?: "browser"}") {
            runCatching { context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(link))) }
        }
        if (link != null) item("Share link") {
            val send = android.content.Intent(android.content.Intent.ACTION_SEND).setType("text/plain").putExtra(android.content.Intent.EXTRA_TEXT, link)
            context.startActivity(android.content.Intent.createChooser(send, null))
        }
        androidx.compose.material3.HorizontalDivider(color = Ink.copy(alpha = 0.08f))
        if (media != null) Media.Status.entries.filter { it != media.status }.forEach { status ->
            item("Move to ${media.statusLabel(status)}") { store.update(note.id) { it.withMedia(media.moveTo(status)) } }
        }
        item(if (note.isOpen) "Take off the Mac's desktop" else "Stick on the Mac's desktop") { store.update(note.id) { it.withOpen(!it.isOpen) } }
        Row(Modifier.padding(horizontal = 12.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
            NoteColor.entries.forEach { c -> ColorDot(c, c == note.color, 26.dp) { onClose(); store.update(note.id) { it.withColor(c) } } }
        }
        androidx.compose.material3.HorizontalDivider(color = Ink.copy(alpha = 0.08f))
        item("Toss", NoteColor.Heart, onToss)
    }
}

@Composable
private fun PictureCard(store: Store, note: Note, picture: String, onHold: () -> Unit, onClick: () -> Unit) {
    val media = note.media
    val file = store.imageFile(picture)
    val shape = RoundedCornerShape(if (media != null) 12.dp else 16.dp)
    val interaction = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.97f else 1f, spring(dampingRatio = 0.6f, stiffness = 600f), label = "press")
    val photos = (listOfNotNull(note.image) + note.embed?.images.orEmpty()).distinct().size
    Column(Modifier.graphicsLayer { scaleX = scale; scaleY = scale }) {
        Box(
            Modifier.fillMaxWidth().shadow(3.dp, shape).clip(shape).background(note.color.paperC)
                .combinedClickable(interaction, androidx.compose.material3.ripple(), onLongClick = onHold, onClick = onClick),
        ) {
            CardImage(file, if (media != null) 2f / 3 else aspectOf(file))
            val badge = Modifier.align(Alignment.BottomStart).padding(8.dp)
            if (note.embed?.isVideoIn(note) == true) Box(
                badge.size(28.dp).clip(RoundedCornerShape(50)).background(Color.Black.copy(alpha = 0.45f)), contentAlignment = Alignment.Center,
            ) { Icon(Icons.Rounded.PlayArrow, "Video", tint = Color.White, modifier = Modifier.size(18.dp)) }
            else if (media == null && photos > 1) Text(
                "$photos photos", style = PeelType.small.copy(fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Color.White),
                modifier = badge.clip(RoundedCornerShape(50)).background(Color.Black.copy(alpha = 0.45f)).padding(horizontal = 8.dp, vertical = 3.dp),
            )
        }
        val title = media?.title ?: note.title.takeIf { note.text.isNotBlank() }
        val under = if (media != null) listOfNotNull(media.by, media.year).joinToString(" · ") else note.embed?.takeIf { it.kind != local.peel.android.model.Embed.Kind.PHOTOS }?.kind?.label ?: note.sourceHost.orEmpty()
        Column(Modifier.padding(start = 4.dp, end = 4.dp, top = 7.dp, bottom = 4.dp)) {
            title?.let { Text(it, style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink), maxLines = 2, overflow = TextOverflow.Ellipsis) }
            if (under.isNotBlank()) Text(under, style = PeelType.small.copy(fontSize = 11.5.sp, color = Ink.copy(alpha = 0.45f)), maxLines = 1, overflow = TextOverflow.Ellipsis)
            media?.rating?.let { StarRating(it, note.color.popC, 14.dp) }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun WrittenCard(store: Store, note: Note, onHold: () -> Unit, onClick: () -> Unit) {
    val look = LocalLook.current
    val color = note.color
    val interaction = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.97f else 1f, spring(dampingRatio = 0.6f, stiffness = 600f), label = "press")
    // Cute notes sit a little crooked, like real ones stuck on a wall.
    val tilt = if (look.cute) (((note.id.hashCode() % 7) + 7) % 7 - 3) * 0.5f else 0f
    val shape = when { look.cute -> RoundedCornerShape(4.dp); look.serious -> RoundedCornerShape(14.dp); else -> RoundedCornerShape(22.dp) }
    val media = note.media
    val paper = color.paperC
    // Liquid glass: a soft light along the top of the pane.
    val sheen = if (look.glass) Color.White.copy(alpha = if (look.dark) 0.07f else 0.5f) else Color.Transparent

    Box(Modifier.graphicsLayer { scaleX = scale; scaleY = scale; rotationZ = tilt }.padding(top = if (look.cute) 6.dp else 0.dp)) {
        Column(
            Modifier
                .shadow(if (look.cute) 6.dp else if (look.glass) 0.dp else 1.dp, shape,
                    ambientColor = color.deep.copy(alpha = 0.3f), spotColor = color.deep.copy(alpha = 0.3f))
                .clip(shape)
                .background(paper)
                .drawBehind {
                    if (sheen.alpha > 0f) drawRect(
                        androidx.compose.ui.graphics.Brush.verticalGradient(listOf(sheen, Color.Transparent), endY = size.height * 0.45f),
                    )
                }
                .glassEdge(shape)
                .combinedClickable(interaction, androidx.compose.material3.ripple(), onLongClick = onHold, onClick = onClick),
        ) {
            Column(
                Modifier.padding(start = 13.dp, end = 13.dp, top = if (look.cute) 16.dp else 12.dp, bottom = 11.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                if (media != null) {
                    media.cover?.let { Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp))) { NoteImage(store.imageFile(it), maxHeight = 230) } }
                    KindBadge(note)
                    Text(media.title, style = PeelType.subheading.copy(color = Ink), maxLines = 2, overflow = TextOverflow.Ellipsis)
                    listOfNotNull(media.by, media.year).joinToString(" · ").takeIf { it.isNotBlank() }?.let {
                        Text(it, style = PeelType.small.copy(color = Ink.copy(alpha = 0.55f)), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    if (media.rating != null) StarRating(media.rating, color.popC, 15.dp)
                    return@Column
                }
                note.image?.let {
                    Box(contentAlignment = Alignment.Center) {
                        NoteImage(store.imageFile(it), maxHeight = 130)
                        if (note.embed?.isVideoIn(note) == true) Box(
                            Modifier.padding(bottom = 10.dp).size(34.dp).clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.85f)),
                            contentAlignment = Alignment.Center,
                        ) { Icon(androidx.compose.material.icons.Icons.Rounded.PlayArrow, null, tint = Color(0xFF2B2228), modifier = Modifier.size(22.dp)) }
                    }
                }
                KindBadge(note)
                Row(verticalAlignment = Alignment.Top) {
                    note.icon?.let { Text("$it ", style = PeelType.subheading) }
                    val firstLine = note.text.substringBefore('\n')
                    val ink = Ink
                    val title = remember(firstLine, ink) {
                        Markup.styled(Markup.line(firstLine).content, ink, bodyIsBold = true).text
                    }
                    Text(
                        title.takeIf { it.isNotEmpty() } ?: androidx.compose.ui.text.AnnotatedString(note.title),
                        style = PeelType.subheading.copy(color = Ink, fontWeight = if (look.serious) FontWeight.SemiBold else FontWeight.Bold),
                        maxLines = 2, overflow = TextOverflow.Ellipsis,
                    )
                }
                NoteText(
                    note.text, color, maxPieces = 7, skipTitle = true, compact = true,
                    chords = note.kind == "chords", ingredientIcons = Recipes.isRecipe(note),
                ) { line -> store.toggleCheckbox(note.id, line) }
                val (done, total) = note.checkboxCount
                val footer = buildList {
                    if (total > 0 && note.kind != "bucket") add("$done/$total ✓")
                    note.sourceHost?.let { add("🌐 $it") }
                }
                val tags = note.tags.filter { !it.startsWith("✅") && !it.contains(Recipes.TAG, true) }.take(3)
                if (footer.isNotEmpty() || tags.isNotEmpty()) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        tags.forEach { TagChip(store, it, small = true) }
                        footer.forEach {
                            Text(it, style = PeelType.small.copy(fontSize = 11.sp, color = color.popC, fontWeight = FontWeight.SemiBold),
                                modifier = Modifier.padding(top = 2.dp))
                        }
                    }
                }
                Text(
                    remember(note.updatedAt) { DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date.from(note.updatedAt)) },
                    style = PeelType.small.copy(fontSize = 10.5.sp, color = Ink.copy(alpha = 0.35f)),
                )
            }
        }
        if (look.cute) {
            // A strip of washi tape holding it up, and a folded corner.
            Box(
                Modifier.align(Alignment.TopCenter).offset(y = (-6).dp).size(width = 58.dp, height = 18.dp)
                    .graphicsLayer { rotationZ = -tilt * 2 - 2f }
                    .background(color.edge.copy(alpha = if (look.dark) 0.45f else 0.7f)),
            )
            androidx.compose.foundation.Canvas(Modifier.align(Alignment.BottomEnd).size(18.dp)) {
                val p = androidx.compose.ui.graphics.Path().apply { moveTo(size.width, 0f); lineTo(0f, size.height); lineTo(size.width, size.height); close() }
                drawPath(p, if (look.dark) androidx.compose.ui.graphics.Color.Black.copy(alpha = 0.35f) else Color(0xFFFFF9F2))
                val fold = androidx.compose.ui.graphics.Path().apply { moveTo(size.width, 0f); lineTo(0f, size.height); lineTo(0f, 0f); close() }
                drawPath(fold, color.edge)
            }
        }
    }
}

/**
 * The one small label every special note wears, in the same place and the same style:
 * "🍳 Recipe · serves 4", "📚 Reading", "🪣 3 of 7", "📔 Wednesday, 18 November 😊", "🎸 Key of G".
 */
@Composable
fun KindBadge(note: Note) {
    val color = note.color
    val media = note.media
    val diary = note.diary
    val (label, trailing) = when {
        media != null -> "${media.type.emoji} ${media.statusLabel()}" to null
        diary != null -> "📔 ${local.peel.android.model.Diaries.heading(diary.date)}" to diary.mood
        note.kind == "bucket" -> note.checkboxCount.let { (d, t) -> (if (t == 0) "🪣 Bucket list" else "🪣 $d of $t done") to null }
        note.kind == "chords" -> ("🎸 " + (note.chords?.key?.let { "Key of $it" } ?: "Chords")) to null
        Recipes.isRecipe(note) -> ("🍳 Recipe" + (Recipes.servings(note.text)?.first?.let { " · serves $it" } ?: "")) to null
        else -> return
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                label, maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = PeelType.small.copy(fontSize = 11.5.sp, fontWeight = FontWeight.Bold, color = color.popC),
                modifier = Modifier.weight(1f, fill = false).clip(RoundedCornerShape(50)).background(color.panelC).padding(horizontal = 9.dp, vertical = 3.dp),
            )
            trailing?.let { Spacer(Modifier.weight(1f)); Text(it, fontSize = 18.sp) }
        }
        if (note.kind == "bucket") {
            val (done, total) = note.checkboxCount
            Box(Modifier.fillMaxWidth().height(5.dp).clip(RoundedCornerShape(50)).background(color.panelC)) {
                Box(Modifier.fillMaxWidth(if (total == 0) 0f else done.toFloat() / total).height(5.dp).clip(RoundedCornerShape(50)).background(color.popC))
            }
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
