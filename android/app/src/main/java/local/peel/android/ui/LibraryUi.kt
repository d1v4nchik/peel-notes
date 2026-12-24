package local.peel.android.ui

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.LruCache
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import local.peel.android.clip.Clipper
import local.peel.android.clip.MediaHit
import local.peel.android.clip.MediaSearch
import local.peel.android.data.Store
import local.peel.android.model.Bucket
import local.peel.android.model.Diaries
import local.peel.android.model.Diary
import local.peel.android.model.Media
import local.peel.android.model.Note
import local.peel.android.model.NoteColor
import local.peel.android.model.chords
import local.peel.android.model.diary
import local.peel.android.model.media
import local.peel.android.model.moveTo
import local.peel.android.model.withDiary
import local.peel.android.model.withIcon
import local.peel.android.model.withMedia
import java.net.HttpURLConnection
import java.net.URL
import java.time.LocalDate

// MARK: - Pictures from the web (search results)

private val webImages = object : LruCache<String, Bitmap>(24 * 1024 * 1024) {
    override fun sizeOf(key: String, value: Bitmap) = value.byteCount
}

@Composable
fun RemoteImage(url: String?, modifier: Modifier, corner: Dp = 8.dp) {
    val bitmap by produceState<Bitmap?>(webImages.get(url ?: ""), url) {
        if (url == null || value != null) return@produceState
        value = withContext(Dispatchers.IO) {
            runCatching {
                val c = URL(url).openConnection() as HttpURLConnection
                c.connectTimeout = 6_000; c.readTimeout = 10_000
                c.inputStream.use { BitmapFactory.decodeStream(it) }
            }.getOrNull()?.also { webImages.put(url, it) }
        }
    }
    Box(modifier.clip(RoundedCornerShape(corner)).background(Ink.copy(alpha = 0.06f))) {
        bitmap?.let { Image(it.asImageBitmap(), null, contentScale = ContentScale.Crop, modifier = Modifier.matchParentSize()) }
    }
}

// MARK: - Search for a book, movie or show

@Composable
fun MediaSearchSheet(start: Media.Type, onAdded: (String) -> Unit) {
    val context = LocalContext.current
    val clipper = remember { Clipper(context) }
    val scope = rememberCoroutineScope()
    var type by remember { mutableStateOf(start) }
    var query by remember { mutableStateOf("") }
    var hits by remember { mutableStateOf<List<MediaHit>>(emptyList()) }
    var searching by remember { mutableStateOf(false) }
    var adding by remember { mutableStateOf<MediaHit?>(null) }

    // Search as you type, after a short pause.
    LaunchedEffect(query, type) {
        if (query.isBlank()) { hits = emptyList(); return@LaunchedEffect }
        delay(350)
        searching = true
        hits = MediaSearch.search(clipper, type, query)
        searching = false
    }

    Column(Modifier.padding(horizontal = 18.dp).padding(bottom = 20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("Add to your library", style = PeelType.heading)
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(50)).background(Ink.copy(alpha = 0.06f)).padding(3.dp),
            horizontalArrangement = Arrangement.spacedBy(3.dp),
        ) {
            Media.Type.entries.forEach { t ->
                val on = t == type
                Box(
                    Modifier.weight(1f).clip(RoundedCornerShape(50)).background(if (on) NoteColor.Heart else Color.Transparent)
                        .clickable { type = t }.padding(vertical = 8.dp),
                    contentAlignment = Alignment.Center,
                ) { Text("${t.emoji} ${if (t == Media.Type.BOOK) "Books" else if (t == Media.Type.MOVIE) "Movies" else "Shows"}",
                    style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = if (on) Color.White else Ink)) }
            }
        }
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(50)).background(CardColor).glassEdge(RoundedCornerShape(50))
                .padding(horizontal = 16.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            BasicTextField(
                query, { query = it }, singleLine = true, textStyle = PeelType.body.copy(color = Ink),
                cursorBrush = SolidColor(NoteColor.Heart), modifier = Modifier.weight(1f),
                decorationBox = { inner ->
                    Box { if (query.isEmpty()) Text(if (type == Media.Type.BOOK) "Title or author…" else "Title…", style = PeelType.body.copy(color = Ink.copy(alpha = 0.4f))); inner() }
                },
            )
            if (searching) CircularProgressIndicator(Modifier.size(16.dp), color = NoteColor.Heart, strokeWidth = 2.dp)
        }
        LazyColumn(Modifier.heightIn(max = 460.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(hits, key = { (it.link ?: "") + it.title + it.year }) { hit ->
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(enabled = adding == null) {
                        adding = hit
                        scope.launch {
                            val result = MediaSearch.add(clipper, hit)
                            adding = null
                            result.noteIds.firstOrNull()?.let(onAdded)
                        }
                    }.padding(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    RemoteImage(hit.coverUrl, Modifier.size(width = 46.dp, height = 68.dp), 6.dp)
                    Gap(12.dp)
                    Column(Modifier.weight(1f)) {
                        Text(hit.title, style = PeelType.body.copy(fontWeight = FontWeight.SemiBold, color = Ink), maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(listOfNotNull(hit.by, hit.year).joinToString(" · "), style = PeelType.small.copy(color = Ink.copy(alpha = 0.55f)), maxLines = 1)
                    }
                    if (adding == hit) CircularProgressIndicator(Modifier.size(18.dp), color = NoteColor.Heart, strokeWidth = 2.dp)
                    else Text("＋", style = PeelType.heading.copy(color = NoteColor.Heart))
                }
            }
        }
        if (query.isNotBlank() && hits.isEmpty() && !searching) {
            Text("Nothing found yet. Try fewer words.", style = PeelType.small.copy(color = Ink.copy(alpha = 0.5f)))
        }
        Text(
            if (type == Media.Type.BOOK) "Books from Open Library" else "Movies from Apple's catalogue, shows from TVmaze",
            style = PeelType.small.copy(fontSize = 11.sp, color = Ink.copy(alpha = 0.35f)),
        )
    }
}

// MARK: - The panel at the top of a special note

/**
 * Every special note (recipe, book, diary, bucket list, chords) keeps its controls in one soft panel,
 * the note's own colour a step deeper, with a small label on top. Same shape, same spacing, everywhere.
 */
@Composable
fun NotePanel(color: NoteColor, label: String? = null, trailing: String? = null, content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit) {
    Column(
        Modifier.fillMaxWidth().padding(bottom = 12.dp).clip(RoundedCornerShape(20.dp)).background(color.panelC)
            .padding(horizontal = 14.dp, vertical = 12.dp).animateContentSize(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (label != null) Row(verticalAlignment = Alignment.CenterVertically) {
            Text(label, style = PeelType.small.copy(fontSize = 12.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.2.sp, color = color.popC), modifier = Modifier.weight(1f))
            trailing?.let { Text(it, style = PeelType.small.copy(color = Ink.copy(alpha = 0.55f))) }
        }
        content()
    }
}

/** A row of choices where one is picked (Want to read / Reading / Read). */
@Composable
fun Segmented(options: List<String>, selected: Int, color: NoteColor, onPick: (Int) -> Unit) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(50)).background(Ink.copy(alpha = if (LocalLook.current.dark) 0.08f else 0.05f)).padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        options.forEachIndexed { i, label ->
            val on = i == selected
            Box(
                Modifier.weight(1f).clip(RoundedCornerShape(50)).background(if (on) color.popC else Color.Transparent)
                    .clickable { onPick(i) }.padding(vertical = 8.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(label, maxLines = 1, style = PeelType.small.copy(fontWeight = FontWeight.Bold,
                    color = if (on) (if (LocalLook.current.dark) Night.base else Color.White) else Ink.copy(alpha = 0.75f)))
            }
        }
    }
}

// MARK: - A book / movie / show note

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MediaHeader(store: Store, note: Note, media: Media) {
    val context = LocalContext.current
    val color = note.color
    var more by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().padding(bottom = 4.dp).animateContentSize(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            media.cover?.let {
                Box(Modifier.width(110.dp).height(165.dp).shadow(6.dp, RoundedCornerShape(12.dp)).clip(RoundedCornerShape(12.dp)).background(Ink.copy(alpha = 0.06f))) {
                    NoteImage(store.imageFile(it), Modifier, maxHeight = 165)
                }
                Gap(14.dp)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text("${media.type.emoji} ${media.type.label}", style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = color.popC))
                Text(media.title, style = PeelType.title.copy(color = Ink))
                listOfNotNull(media.by, media.year).joinToString(" · ").takeIf { it.isNotBlank() }?.let {
                    Text(it, style = PeelType.body.copy(color = Ink.copy(alpha = 0.65f)))
                }
                val facts = listOfNotNull(media.pages?.let { "$it pages" }, media.runtime?.let { "${it / 60}h ${it % 60}m".removePrefix("0h ") })
                (facts + media.genres.take(2)).takeIf { it.isNotEmpty() }?.let {
                    Text(it.joinToString(" · "), style = PeelType.small.copy(color = Ink.copy(alpha = 0.5f)))
                }
                Spacer(Modifier.height(4.dp))
                StarRating(media.rating, color.popC) { r -> store.update(note.id) { it.withMedia(media.copy(rating = r)) } }
            }
        }
        // Want / Reading / Read: one of them, with the dates stamped for you.
        NotePanel(color) {
            Segmented(Media.Status.entries.map { media.statusLabel(it) }, Media.Status.entries.indexOf(media.status), color) { i ->
                store.update(note.id) { it.withMedia(media.moveTo(Media.Status.entries[i])) }
            }
            val dates = listOfNotNull(media.startedAt?.let { "Started ${pretty(it)}" }, media.finishedAt?.let { "Finished ${pretty(it)}" })
            if (dates.isNotEmpty()) Text(dates.joinToString(" · "), style = PeelType.small.copy(color = Ink.copy(alpha = 0.55f)))
        }
        media.summary?.let {
            Text(
                it, style = PeelType.small.copy(color = Ink.copy(alpha = 0.7f), fontSize = 13.5.sp, lineHeight = 19.sp),
                maxLines = if (more) Int.MAX_VALUE else 3, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.clickable { more = !more },
            )
        }
        media.link?.let { link ->
            SmallPill("Open on ${media.siteLabel ?: "the web"}", color) { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link))) }
        }
        Text("Your thoughts", style = PeelType.small.copy(fontSize = 12.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.2.sp, color = color.popC))
    }
}

private fun pretty(date: String) = runCatching {
    val d = LocalDate.parse(date.take(10))
    "${d.dayOfMonth} ${d.month.getDisplayName(java.time.format.TextStyle.SHORT, java.util.Locale.getDefault())} ${d.year}"
}.getOrDefault(date)

/** Five stars; tap the left half of a star for a half. */
@Composable
fun StarRating(rating: Double?, color: Color, size: Dp = 26.dp, onRate: ((Double?) -> Unit)? = null) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        for (i in 1..5) {
            val fill = ((rating ?: 0.0) - (i - 1)).coerceIn(0.0, 1.0)
            val bounce by animateFloatAsState(if (fill > 0) 1f else 0.92f, spring(Spring.DampingRatioMediumBouncy), label = "star")
            Box(
                Modifier.size(size).scale(bounce).let { m ->
                    if (onRate == null) m else m.pointerInput(rating) {
                        detectTapGestures { offset: androidx.compose.ui.geometry.Offset ->
                            val value = if (offset.x < this.size.width / 2) i - 0.5 else i.toDouble()
                            onRate(if (value == rating) null else value)
                        }
                    }
                },
                contentAlignment = Alignment.Center,
            ) {
                Text("★", fontSize = (size.value * 0.82f).sp, color = color.copy(alpha = 0.18f))
                if (fill > 0) Box(Modifier.matchParentSize().clip(HalfShape(fill.toFloat())), contentAlignment = Alignment.Center) {
                    Text("★", fontSize = (size.value * 0.82f).sp, color = color)
                }
            }
        }
        if (onRate != null && rating != null) {
            Gap(6.dp)
            Text(if (rating % 1.0 == 0.0) rating.toInt().toString() else rating.toString(), style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = color))
        }
    }
}

private class HalfShape(val fraction: Float) : androidx.compose.ui.graphics.Shape {
    override fun createOutline(size: androidx.compose.ui.geometry.Size, layoutDirection: androidx.compose.ui.unit.LayoutDirection, density: androidx.compose.ui.unit.Density) =
        androidx.compose.ui.graphics.Outline.Rectangle(androidx.compose.ui.geometry.Rect(0f, 0f, size.width * fraction, size.height))
}

// MARK: - Diary

@Composable
fun DiaryHeader(store: Store, note: Note, diary: Diary) {
    val color = note.color
    NotePanel(color, "📔 Diary") {
        Row(verticalAlignment = Alignment.CenterVertically) {
            SmallPill("‹", color) { store.update(note.id) { it.withDiary(diary.copy(date = LocalDate.parse(diary.date).minusDays(1).toString())) } }
            Text(Diaries.heading(diary.date), style = PeelType.heading.copy(color = Ink), modifier = Modifier.weight(1f),
                textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            SmallPill("›", color) { store.update(note.id) { it.withDiary(diary.copy(date = LocalDate.parse(diary.date).plusDays(1).toString())) } }
        }
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Diaries.moods.forEach { m ->
                val on = diary.mood == m
                val grow by animateFloatAsState(if (on) 1.15f else 1f, spring(Spring.DampingRatioMediumBouncy), label = "mood")
                Box(
                    Modifier.size(40.dp).scale(grow).clip(RoundedCornerShape(50))
                        .background(if (on) color.popC.copy(alpha = 0.25f) else Color.Transparent)
                        .clickable { store.update(note.id) { it.withDiary(diary.copy(mood = if (on) null else m)) } },
                    contentAlignment = Alignment.Center,
                ) { Text(m, fontSize = 21.sp, modifier = Modifier.graphicsLayer { alpha = if (diary.mood == null || on) 1f else 0.55f }) }
            }
        }
    }
}

// MARK: - Bucket list

@Composable
fun BucketHeader(note: Note) {
    val (done, total) = note.checkboxCount
    val progress by animateFloatAsState(if (total == 0) 0f else done.toFloat() / total, spring(Spring.DampingRatioLowBouncy), label = "bucket")
    NotePanel(note.color, "🪣 Bucket list", if (total == 0) "Add your dreams ✨" else "$done of $total done") {
        Box(Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(50)).background(Ink.copy(alpha = 0.07f))) {
            Box(Modifier.fillMaxWidth(progress).height(8.dp).clip(RoundedCornerShape(50)).background(note.color.popC))
        }
        Text("Tick one off and Peel notes the day you did it.", style = PeelType.small.copy(fontSize = 11.5.sp, color = Ink.copy(alpha = 0.45f)))
    }
}

// MARK: - Chord sheet

@Composable
fun ChordsHeader(store: Store, note: Note, editor: EditorState) {
    val context = LocalContext.current
    val chords = note.chords ?: return
    val color = note.color
    NotePanel(color, "🎸 Chords", listOfNotNull(chords.key?.let { "Key $it" }, chords.capo?.let { "Capo $it" }).joinToString(" · ").ifEmpty { null }) {
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            SmallPill("♭ −1", color) { transpose(store, note, editor, -1) }
            SmallPill("♯ +1", color) { transpose(store, note, editor, +1) }
            chords.link?.let { link -> SmallPill("Open on Ultimate Guitar", color) { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link))) } }
        }
    }
}

private val notes = listOf("C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B")
private val aliases = mapOf("Db" to "C#", "D#" to "Eb", "Gb" to "F#", "G#" to "Ab", "A#" to "Bb", "Cb" to "B", "Fb" to "E", "E#" to "F", "B#" to "C")

private fun shift(root: String, by: Int): String {
    val i = notes.indexOf(aliases[root] ?: root).takeIf { it >= 0 } ?: return root
    return notes[((i + by) % 12 + 12) % 12]
}

/** Moves every chord in the sheet up or down a semitone. */
private fun transpose(store: Store, note: Note, editor: EditorState, by: Int) {
    val text = local.peel.android.model.ChordSheets.chord.replace(editor.text) { m ->
        val chord = m.groupValues[1]
        val moved = Regex("""^([A-G][#b]?)(.*?)(?:/([A-G][#b]?))?$""").find(chord)?.let { c ->
            shift(c.groupValues[1], by) + c.groupValues[2] + (c.groupValues[3].takeIf { it.isNotEmpty() }?.let { "/" + shift(it, by) } ?: "")
        } ?: chord
        "[$moved]"
    }
    editor.load(text)
    store.update(note.id) { it.withText(text) }
}

// MARK: - Choosing a note's icon

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun IconPicker(store: Store, note: Note, onDone: () -> Unit) {
    Column(Modifier.padding(horizontal = 18.dp).padding(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("Pick an icon", style = PeelType.heading)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            (listOf("📌", "🌷", "🍳", "📚", "🎬", "🎸", "🪣", "📔", "💭", "✨") + local.peel.android.model.Tags.emojiChoices).distinct().forEach { e ->
                Text(e, fontSize = 26.sp, modifier = Modifier.clip(RoundedCornerShape(10.dp)).clickable {
                    store.update(note.id) { it.withIcon(e) }; onDone()
                }.padding(6.dp))
            }
        }
        SmallPill("No icon", note.color) { store.update(note.id) { it.withIcon(null) }; onDone() }
    }
}
