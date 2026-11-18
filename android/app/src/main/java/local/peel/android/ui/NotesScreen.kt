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
import local.peel.android.model.media
import local.peel.android.model.diary
import local.peel.android.model.kind
import local.peel.android.model.icon
import local.peel.android.model.Recipes
import local.peel.android.model.Shelf
import local.peel.android.model.Media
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
    var shelf by remember { mutableStateOf(Shelf.ALL) }
    var mediaStatus by remember { mutableStateOf<Media.Status?>(null) }
    var mediaSheet by remember { mutableStateOf<Media.Type?>(null) }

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

    val visible = notes
        .filter { !it.isBlank }
        .filter { tag == null || tag in it.allTags }
        .filter { shelf.holds(it) }
        .filter { mediaStatus == null || it.media?.status == mediaStatus }
        .filter { q -> query.isBlank() || q.text.contains(query, ignoreCase = true) || q.tags.any { it.contains(query, true) } }
        .let { list ->
            when (Prefs.sort.value) {
                SortChoice.EDITED -> list.sortedByDescending { it.updatedAt }
                SortChoice.CREATED -> list.sortedByDescending { it.createdAt }
                SortChoice.TITLE -> list.sortedBy { it.title.lowercase() }
                SortChoice.COLOR -> list.sortedWith(compareBy<Note> { it.color.ordinal }.thenByDescending { it.updatedAt })
            }
        }
        .let { list -> if (shelf == Shelf.DIARY) list.sortedByDescending { it.diary?.date } else list }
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
                    // The library's shelves.
                    Spacer(Modifier.height(10.dp))
                    val shelves = Shelf.entries.filter { s ->
                        s in setOf(Shelf.ALL, Shelf.RECIPES, Shelf.BOOKS, Shelf.SCREEN) || s == shelf || notes.any { s.holds(it) }
                    }
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        items(shelves) { s ->
                            val on = s == shelf
                            Text(
                                s.label,
                                style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = if (on) CreamSolid else Ink.copy(alpha = 0.75f)),
                                modifier = Modifier.clip(RoundedCornerShape(50)).background(if (on) Ink.copy(alpha = 0.85f) else Color.Transparent)
                                    .clickable { shelf = s; mediaStatus = null }.padding(horizontal = 12.dp, vertical = 6.dp),
                            )
                        }
                    }
                    if (shelf == Shelf.BOOKS || shelf == Shelf.SCREEN) {
                        Spacer(Modifier.height(8.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            val book = shelf == Shelf.BOOKS
                            listOf(null, Media.Status.WANT, Media.Status.DOING, Media.Status.DONE).forEach { st ->
                                val label = when (st) { null -> "All"; Media.Status.WANT -> if (book) "Want to read" else "Watchlist"
                                    Media.Status.DOING -> if (book) "Reading" else "Watching"; Media.Status.DONE -> if (book) "Read" else "Watched" }
                                TagLikePill(label, mediaStatus == st) { mediaStatus = st }
                            }
                            Spacer(Modifier.weight(1f))
                            PillButton("＋ Add", NoteColor.Heart, Color.White) { mediaSheet = if (book) Media.Type.BOOK else Media.Type.MOVIE }
                        }
                    }
                    if (tagsInUse.isNotEmpty() && shelf == Shelf.ALL) {
                        Spacer(Modifier.height(10.dp))
                        LazyRow(horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                            items(tagsInUse) { t -> TagChip(store, t, selected = tag == t) { tag = if (tag == t) null else t } }
                        }
                    }
                }
            }

            if (visible.isEmpty()) {
                item(span = StaggeredGridItemSpan.FullLine) { EmptyState(query.isNotBlank() || tag != null) }
            }
            if (shelf != Shelf.ALL) {
                items(visible, key = { it.id }) { Box(Modifier.animateItem()) { NoteCard(store, it) { onOpen(it.id) } } }
            } else {
                if (stickies.isNotEmpty()) {
                    item(span = StaggeredGridItemSpan.FullLine, key = "h-stickies") { Section("Stickies", "on your Mac's desktop") }
                    items(stickies, key = { it.id }) { Box(Modifier.animateItem()) { NoteCard(store, it) { onOpen(it.id) } } }
                }
                if (saved.isNotEmpty()) {
                    item(span = StaggeredGridItemSpan.FullLine, key = "h-saved") { Section("Saved", null) }
                    items(saved, key = { it.id }) { Box(Modifier.animateItem()) { NoteCard(store, it) { onOpen(it.id) } } }
                }
            }
        }

        // New note: tap for your default colour, hold to pick one (or a recipe).
        val look = LocalLook.current
        val fab = when { look.dark -> Night.ink; look.glass || look.serious -> NoteColor.Ink.copy(alpha = 0.86f); else -> NoteColor.Heart }
        Column(
            Modifier.align(Alignment.BottomEnd).navigationBarsPadding().padding(20.dp),
            horizontalAlignment = Alignment.End,
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            androidx.compose.animation.AnimatedVisibility(
                picking,
                enter = androidx.compose.animation.scaleIn(transformOrigin = androidx.compose.ui.graphics.TransformOrigin(1f, 1f)) + androidx.compose.animation.fadeIn(),
                exit = androidx.compose.animation.scaleOut(transformOrigin = androidx.compose.ui.graphics.TransformOrigin(1f, 1f)) + androidx.compose.animation.fadeOut(),
            ) {
                Column(
                    Modifier.shadow(8.dp, RoundedCornerShape(24.dp)).clip(RoundedCornerShape(24.dp)).background(CreamSolid)
                        .glassEdge(RoundedCornerShape(24.dp)).padding(10.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    listOf(
                        "🍳" to "Recipe", "📚" to "Book", "🎬" to "Movie or show", "📔" to "Diary entry", "🪣" to "Bucket list", "🎸" to "Chord sheet",
                    ).forEach { (emoji, label) ->
                        Row(
                            Modifier.clip(RoundedCornerShape(50)).clickable {
                                picking = false
                                when (label) {
                                    "Recipe" -> onNewRecipe()
                                    "Book" -> mediaSheet = Media.Type.BOOK
                                    "Movie or show" -> mediaSheet = Media.Type.MOVIE
                                    "Diary entry" -> startKind("diary")
                                    "Bucket list" -> startKind("bucket")
                                    else -> startKind("chords")
                                }
                            }.padding(horizontal = 6.dp, vertical = 2.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Box(Modifier.size(26.dp), contentAlignment = Alignment.Center) { Text(emoji, fontSize = 18.sp) }
                            Gap(8.dp)
                            Text(label, style = PeelType.small.copy(fontWeight = FontWeight.SemiBold))
                        }
                    }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(Ink.copy(alpha = 0.08f)))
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
                    .combinedClickable(onClick = { if (picking) picking = false else onNew(Prefs.newNoteColor()) }, onLongClick = { picking = !picking }),
                contentAlignment = Alignment.Center,
            ) {
                val turn by animateFloatAsState(if (picking) 45f else 0f, spring(dampingRatio = 0.5f), label = "fab")
                Icon(Icons.Rounded.Add, "New note", tint = if (LocalLook.current.dark) Night.base else Color.White, modifier = Modifier.size(28.dp).graphicsLayer { rotationZ = turn })
            }
        }
        mediaSheet?.let { start ->
            androidx.compose.material3.ModalBottomSheet(onDismissRequest = { mediaSheet = null }, containerColor = CreamSolid) {
                MediaSearchSheet(start) { id -> mediaSheet = null; onOpen(id) }
            }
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
    val look = LocalLook.current
    val color = note.color
    val interaction = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.96f else 1f, spring(dampingRatio = 0.55f, stiffness = 500f), label = "press")
    // Cute notes sit a little crooked, like real ones stuck on a wall.
    val tilt = if (look.cute) (((note.id.hashCode() % 7) + 7) % 7 - 3) * 0.5f else 0f
    val shape = when { look.cute -> RoundedCornerShape(3.dp); look.serious -> RoundedCornerShape(12.dp); else -> RoundedCornerShape(18.dp) }
    val media = note.media
    val diary = note.diary
    val bar = color.popC

    Box(Modifier.graphicsLayer { scaleX = scale; scaleY = scale; rotationZ = tilt }.padding(top = if (look.cute) 6.dp else 0.dp)) {
        Column(
            Modifier
                .shadow(if (look.cute) 6.dp else if (look.glass || look.serious) 0.dp else 3.dp, shape,
                    ambientColor = color.deep.copy(alpha = 0.3f), spotColor = color.deep.copy(alpha = 0.3f))
                .clip(shape)
                .background(color.paperC)
                .glassEdge(shape)
                .let { if (look.serious) it.drawBehind { drawRect(bar, size = androidx.compose.ui.geometry.Size(3.dp.toPx(), size.height)) } else it }
                .clickable(interaction, androidx.compose.material3.ripple(), onClick = onClick),
        ) {
            if (!look.serious && !look.cute) Box(Modifier.fillMaxWidth().height(if (look.glass) 4.dp else 7.dp).background(color.stripC))
            Column(
                Modifier.padding(start = if (look.serious) 16.dp else 13.dp, end = 13.dp, top = if (look.cute) 16.dp else 11.dp, bottom = 11.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                if (media != null) {
                    media.cover?.let { Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp))) { NoteImage(store.imageFile(it), maxHeight = 230) } }
                    Text(media.title, style = PeelType.subheading.copy(color = Ink), maxLines = 2, overflow = TextOverflow.Ellipsis)
                    listOfNotNull(media.by, media.year).joinToString(" · ").takeIf { it.isNotBlank() }?.let {
                        Text(it, style = PeelType.small.copy(color = Ink.copy(alpha = 0.55f)), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    if (media.rating != null) StarRating(media.rating, color.popC, 15.dp)
                    Text(media.statusLabel(), style = PeelType.small.copy(fontSize = 11.sp, fontWeight = FontWeight.Bold, color = color.popC))
                    return@Column
                }
                note.image?.let {
                    Box(contentAlignment = Alignment.Center) {
                        NoteImage(store.imageFile(it), maxHeight = 130)
                        if (note.embed?.playable == true) Box(
                            Modifier.padding(bottom = 10.dp).size(34.dp).clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.85f)),
                            contentAlignment = Alignment.Center,
                        ) { Icon(androidx.compose.material.icons.Icons.Rounded.PlayArrow, null, tint = Color(0xFF2B2228), modifier = Modifier.size(22.dp)) }
                    }
                }
                if (diary != null) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(local.peel.android.model.Diaries.heading(diary.date), style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = color.popC), modifier = Modifier.weight(1f))
                        diary.mood?.let { Text(it, fontSize = 20.sp) }
                    }
                }
                Row(verticalAlignment = Alignment.Top) {
                    note.icon?.let { Text("$it ", style = PeelType.subheading) }
                    Text(
                        Markup.styled(Markup.line(note.text.substringBefore('\n')).content, Ink, bodyIsBold = true).text.takeIf { it.isNotEmpty() }
                            ?: androidx.compose.ui.text.AnnotatedString(note.title),
                        style = PeelType.subheading.copy(color = Ink, fontWeight = if (look.serious) FontWeight.SemiBold else FontWeight.Bold),
                        maxLines = 2, overflow = TextOverflow.Ellipsis,
                    )
                }
                if (note.kind == "bucket") {
                    val (done, total) = note.checkboxCount
                    Box(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(50)).background(Ink.copy(alpha = 0.07f))) {
                        Box(Modifier.fillMaxWidth(if (total == 0) 0f else done.toFloat() / total).height(6.dp).clip(RoundedCornerShape(50)).background(color.popC))
                    }
                }
                NoteText(
                    note.text, color, maxPieces = 7, skipTitle = true, compact = true,
                    chords = note.kind == "chords", ingredientIcons = Recipes.isRecipe(note),
                ) { line -> store.toggleCheckbox(note.id, line) }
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

@Composable
private fun TagLikePill(label: String, on: Boolean, onClick: () -> Unit) {
    Text(
        label, style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, fontSize = 12.sp, color = if (on) CreamSolid else Ink.copy(alpha = 0.7f)),
        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (on) Ink.copy(alpha = 0.8f) else CardColor)
            .clickable(onClick = onClick).padding(horizontal = 10.dp, vertical = 5.dp),
    )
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
