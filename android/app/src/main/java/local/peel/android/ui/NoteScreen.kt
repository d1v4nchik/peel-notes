package local.peel.android.ui

import android.content.Intent
import android.graphics.BitmapFactory
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.FormatIndentDecrease
import androidx.compose.material.icons.automirrored.rounded.FormatIndentIncrease
import androidx.compose.material.icons.automirrored.rounded.FormatListBulleted
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.automirrored.rounded.Redo
import androidx.compose.material.icons.rounded.CheckCircleOutline
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.FormatBold
import androidx.compose.material.icons.rounded.FormatItalic
import androidx.compose.material.icons.rounded.FormatListNumbered
import androidx.compose.material.icons.rounded.FormatQuote
import androidx.compose.material.icons.rounded.FormatStrikethrough
import androidx.compose.material.icons.rounded.FormatUnderlined
import androidx.compose.material.icons.rounded.HorizontalRule
import androidx.compose.material.icons.rounded.Image
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.Sell
import androidx.compose.material.icons.rounded.TableChart
import androidx.compose.material.icons.rounded.Title
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import local.peel.android.data.Store
import local.peel.android.model.HighlightColor
import local.peel.android.model.LineKind
import local.peel.android.model.Markup
import local.peel.android.model.NoteColor
import local.peel.android.model.TagInfo
import local.peel.android.model.Tables
import local.peel.android.model.Tags
import local.peel.android.model.Recipes
import local.peel.android.model.embed
import local.peel.android.model.media
import local.peel.android.model.diary
import local.peel.android.model.kind
import local.peel.android.model.icon
import java.io.File

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun NoteScreen(store: Store, noteId: String, onClose: () -> Unit, onTossed: (String) -> Unit) {
    val notes by store.notes.collectAsState()
    val note = notes.firstOrNull { it.id == noteId }
    if (note == null) {
        LaunchedEffect(Unit) { onClose() }
        return
    }
    val color = note.color
    val context = LocalContext.current

    val editor = remember(noteId) { EditorState(note.text) }
    val recipe = rememberRecipeState(noteId)
    // A fresh note: start typing the title straight away.
    LaunchedEffect(noteId) {
        if (note.text.substringBefore('\n').isBlank()) editor.lines.firstOrNull()?.let { editor.focus(it, 0) }
    }
    var lastWritten by remember(noteId) { mutableStateOf(note.text) }
    var lastTyped by remember { mutableLongStateOf(0L) }
    val pen = Prefs.pen.value
    var showColors by remember { mutableStateOf(false) }
    var showTags by remember { mutableStateOf(false) }
    var showIcons by remember { mutableStateOf(false) }
    var showPens by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }

    editor.onChanged = { lastTyped = System.currentTimeMillis() }
    // Write edits back shortly after typing.
    LaunchedEffect(lastTyped) {
        if (lastTyped == 0L) return@LaunchedEffect
        delay(350)
        val text = editor.text
        if (text != lastWritten) {
            lastWritten = text
            store.update(noteId) { it.withText(text) }
        }
        editor.checkpoint()
    }
    // Changes from the Mac (or a widget) show up when you're not mid-sentence.
    LaunchedEffect(note.text) {
        if (note.text != lastWritten && System.currentTimeMillis() - lastTyped > 1500) {
            lastWritten = note.text
            editor.load(note.text)
        }
    }

    fun close() {
        val text = editor.text
        if (text != lastWritten) store.update(noteId) { it.withText(text) }
        val current = store.note(noteId)
        if (current != null && current.isBlank && !current.saved) store.toss(noteId)
        onClose()
    }
    BackHandler { close() }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) store.importImage(uri)?.let { name -> store.update(noteId) { it.withImage(name) } }
    }

    Column(
        Modifier
            .fillMaxSize()
            .background(color.paperC)
            .imePadding(),
    ) {
        // The strip along the top.
        Row(
            Modifier
                .fillMaxWidth()
                .background(color.stripC)
                .statusBarsPadding()
                .padding(horizontal = 4.dp, vertical = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = ::close) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Back", tint = color.accentC) }
            Spacer(Modifier.weight(1f))
            IconButton(onClick = { showColors = !showColors }) { Icon(Icons.Rounded.Palette, "Colour", tint = color.accentC) }
            IconButton(onClick = { showTags = true }) { Icon(Icons.Rounded.Sell, "Tags", tint = color.accentC) }
            IconButton(onClick = { store.update(noteId) { it.withSaved(!it.saved) } }) {
                Icon(
                    if (note.saved) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                    if (note.saved) "Saved" else "Save",
                    tint = if (note.saved) NoteColor.Heart else color.accentC,
                )
            }
            Box {
                IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.MoreVert, "More", tint = color.accentC) }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    DropdownMenuItem(
                        text = { Text(if (note.isOpen) "🗒  Take off the Mac's desktop" else "🗒  Stick on the Mac's desktop") },
                        onClick = { menu = false; store.update(noteId) { it.withOpen(!it.isOpen) } },
                    )
                    if (!Recipes.isRecipe(note)) DropdownMenuItem(text = { Text("🍳  Turn into a recipe") }, onClick = {
                        menu = false
                        val text = local.peel.android.model.RecipeImport.process(editor.text.substringBefore('\n'), editor.text.substringAfter('\n', ""))
                        store.addTag(Recipes.tagInfo)
                        store.update(noteId) { it.withText(text).withTags(it.tags + Recipes.TAG) }
                        editor.load(text)
                        lastWritten = text
                    })
                    DropdownMenuItem(text = { Text("${note.icon ?: "🙂"}  Choose an icon") }, onClick = { menu = false; showIcons = true })
                    DropdownMenuItem(text = { Text("🖼  Add a picture") }, onClick = {
                        menu = false
                        picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                    })
                    if (note.image != null) DropdownMenuItem(text = { Text("✂️  Remove picture") }, onClick = {
                        menu = false; store.update(noteId) { it.withImage(null) }
                    })
                    DropdownMenuItem(text = { Text("💌  Share as text") }, onClick = {
                        menu = false
                        val plain = editor.text.split("\n").joinToString("\n") { line ->
                            val info = Markup.line(line)
                            val marker = when (info.kind) {
                                LineKind.CHECK -> if (info.checked) "✓ " else "○ "
                                LineKind.BULLET -> "• "
                                LineKind.NUMBER -> info.number + ". "
                                else -> ""
                            }
                            "\t".repeat(info.level) + marker + Markup.stripInline(info.content)
                        }
                        context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, plain), null))
                    })
                    DropdownMenuItem(
                        text = { Text("Toss", color = NoteColor.Heart) },
                        leadingIcon = { Icon(Icons.Rounded.Delete, null, tint = NoteColor.Heart) },
                        onClick = { menu = false; store.toss(noteId); onTossed(note.title) },
                    )
                }
            }
        }

        if (showColors) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .background(color.stripC)
                    .padding(horizontal = 16.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                NoteColor.entries.forEach { c ->
                    ColorDot(c, c == color) { store.update(noteId) { it.withColor(c) } }
                }
            }
        }

        Box(Modifier.weight(1f)) {
        PaperPatternBackground(Modifier.matchParentSize(), Ink)
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 14.dp),
        ) {
            val embed = note.embed
            val media = note.media
            when {
                media != null -> MediaHeader(store, note, media)
                embed != null -> EmbedCard(store, note, embed)
                else -> note.image?.let { name -> NoteImage(store.imageFile(name)) }
            }
            note.diary?.let { DiaryHeader(store, note, it) }
            if (note.kind == "bucket") BucketHeader(note)
            if (note.kind == "chords") ChordsHeader(store, note, editor)
            editor.bucket = note.kind == "bucket"
            val isRecipe = Recipes.isRecipe(note)
            if (isRecipe) {
                RecipePanel(store, note, editor, recipe)
            }
            if (isRecipe && recipe.cooking) {
                // Cook mode: amounts scaled for your table, tap ingredients as you gather them.
                val base = Recipes.servings(note.text)?.first ?: 0
                NoteText(
                    Recipes.scaledText(note.text, base, recipe.peopleFor(base)), color, ingredientIcons = true,
                ) { line -> store.toggleCheckbox(noteId, line) }
            } else {
                NoteEditor(editor, color, chords = note.kind == "chords", ingredientIcons = isRecipe)
            }
            // Tapping the empty space below puts the cursor at the end.
            Box(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = 160.dp)
                    .clickable(indication = null, interactionSource = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }) {
                        editor.lines.lastOrNull()?.let { editor.focus(it, it.content.length) }
                    },
            )
        }
        }

        // Tags along the bottom.
        if (note.allTags.isNotEmpty()) {
            FlowRow(
                Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                note.allTags.forEach { TagChip(store, it, small = true) { showTags = true } }
            }
        }

        val showBar = when (Prefs.formatBar.value) {
            FormatBarMode.ALWAYS -> true
            FormatBarMode.NEVER -> false
            FormatBarMode.EDITING -> editor.focusedKey != null
        }
        if (showBar) {
            FormatBar(editor, color, pen, onPen = { Prefs.set(Prefs.pen, it) }, showPens = showPens, onShowPens = { showPens = it },
                onRestore = { t -> lastWritten = t; store.update(noteId) { it.withText(t) } },
                onPicture = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) })
        } else {
            Spacer(Modifier.navigationBarsPadding())
        }
    }

    if (showIcons) {
        ModalBottomSheet(onDismissRequest = { showIcons = false }, containerColor = CreamSolid) {
            IconPicker(store, note) { showIcons = false }
        }
    }
    if (showTags) {
        ModalBottomSheet(onDismissRequest = { showTags = false }, containerColor = CreamSolid) {
            TagPicker(store, note.tags) { tags -> store.update(noteId) { it.withTags(tags) } }
        }
    }
}

/** Pictures already decoded, so scrolling back up the grid doesn't decode them again. */
private val noteImages = object : android.util.LruCache<String, androidx.compose.ui.graphics.ImageBitmap>(
    (Runtime.getRuntime().maxMemory() / 8).toInt().coerceAtMost(48 * 1024 * 1024),
) {
    override fun sizeOf(key: String, value: androidx.compose.ui.graphics.ImageBitmap) = value.width * value.height * 4
}

/**
 * A picture from Peel's folder. It's decoded off the main thread, at about the size it's shown,
 * so opening the app or scrolling never waits on a big photo.
 */
@Composable
fun NoteImage(file: File, modifier: Modifier = Modifier, maxHeight: Int = 320) {
    // Cards (short) get a small decode; a note's own picture gets a sharper one.
    val maxWidth = if (maxHeight <= 240) 700 else 1400
    val key = file.path + "@" + maxWidth
    val bitmap by androidx.compose.runtime.produceState(noteImages.get(key), key) {
        // A picture still coming over from the Mac shows up as soon as it lands.
        var tries = 0
        while (value == null && tries++ < 40) {
            value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                if (!file.exists() || file.length() == 0L) return@withContext null
                runCatching {
                    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeFile(file.path, bounds)
                    var sample = 1
                    while (bounds.outWidth / (sample * 2) >= maxWidth) sample *= 2
                    BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })?.asImageBitmap()
                }.getOrNull()?.also { noteImages.put(key, it) }
            }
            if (value == null) delay(3_000)
        }
    }
    val image = bitmap
    val onDisk = remember(key, image) { image != null || file.exists() }
    if (image == null) {
        Box(
            modifier.fillMaxWidth().heightIn(min = 80.dp).clip(RoundedCornerShape(14.dp)).background(Ink.copy(alpha = 0.05f)),
            contentAlignment = Alignment.Center,
        ) { if (!onDisk) Text("🖼 picture is on its way…", style = PeelType.small.copy(color = Ink.copy(alpha = 0.5f))) }
        return
    }
    Image(
        image, null,
        contentScale = ContentScale.Crop,
        modifier = modifier
            .padding(bottom = 10.dp)
            .fillMaxWidth()
            .heightIn(max = maxHeight.dp)
            .clip(RoundedCornerShape(14.dp)),
    )
}

/** A card's picture, filling exactly the shape it's given (so nothing jumps when it loads). */
@Composable
fun CardImage(file: File, aspect: Float) {
    val key = file.path + "@700"
    val bitmap by androidx.compose.runtime.produceState(noteImages.get(key), key) {
        var tries = 0
        while (value == null && tries++ < 40) {
            value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                if (file.length() == 0L) return@withContext null
                runCatching {
                    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeFile(file.path, bounds)
                    var sample = 1
                    while (bounds.outWidth / (sample * 2) >= 700) sample *= 2
                    BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })?.asImageBitmap()
                }.getOrNull()?.also { noteImages.put(key, it) }
            }
            if (value == null) delay(3_000)
        }
    }
    Box(Modifier.fillMaxWidth().aspectRatio(aspect)) {
        bitmap?.let { Image(it, null, contentScale = ContentScale.Crop, modifier = Modifier.matchParentSize()) }
    }
}

/** Forget a picture we decoded (when the file under that name changes, e.g. a sync brought a new one). */
fun forgetNoteImage(name: String) {
    noteImages.snapshot().keys.filter { it.substringBeforeLast('@').endsWith("/$name") }.forEach { noteImages.remove(it) }
}

@Composable
private fun FormatBar(
    editor: EditorState, color: NoteColor, pen: HighlightColor,
    onPen: (HighlightColor) -> Unit, showPens: Boolean, onShowPens: (Boolean) -> Unit, onPicture: () -> Unit,
    onRestore: (String) -> Unit = {},
) {
    val kind = editor.focused?.info?.kind
    Column(Modifier.fillMaxWidth().background(color.stripC).navigationBarsPadding()) {
        if (showPens) {
            Row(Modifier.padding(horizontal = 14.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                HighlightColor.entries.forEach { p ->
                    Box(
                        Modifier
                            .size(28.dp)
                            .clip(RoundedCornerShape(50))
                            .background(p.ink)
                            .clickable { onPen(p); onShowPens(false); editor.inline(p.marker) },
                    )
                }
            }
        }
        Row(
            Modifier
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 6.dp, vertical = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            FormatButton(Icons.AutoMirrored.Rounded.Undo, "Undo", color, enabled = editor.canUndo) { editor.undo()?.let(onRestore) }
            FormatButton(Icons.AutoMirrored.Rounded.Redo, "Redo", color, enabled = editor.canRedo) { editor.redo()?.let(onRestore) }
            BarGap(color)
            FormatButton(Icons.Rounded.CheckCircleOutline, "Checkbox", color, kind == LineKind.CHECK) { editor.setKind(LineKind.CHECK) }
            FormatButton(Icons.AutoMirrored.Rounded.FormatListBulleted, "Bullets", color, kind == LineKind.BULLET) { editor.setKind(LineKind.BULLET) }
            FormatButton(Icons.Rounded.FormatListNumbered, "Numbers", color, kind == LineKind.NUMBER) { editor.setKind(LineKind.NUMBER) }
            FormatButton(Icons.Rounded.Title, "Heading", color, kind == LineKind.HEADING || kind == LineKind.SUBHEADING) { editor.cycleHeading() }
            FormatButton(Icons.Rounded.FormatQuote, "Quote", color, kind == LineKind.QUOTE) { editor.setKind(LineKind.QUOTE) }
            BarGap(color)
            FormatButton(Icons.Rounded.FormatBold, "Bold", color) { editor.inline("**") }
            FormatButton(Icons.Rounded.FormatItalic, "Italic", color) { editor.inline("*") }
            FormatButton(Icons.Rounded.FormatUnderlined, "Underline", color) { editor.inline("__") }
            FormatButton(Icons.Rounded.FormatStrikethrough, "Strike", color) { editor.inline("~~") }
            // The highlighter: tap to use the last pen, hold to pick a colour.
            Box(
                Modifier
                    .size(44.dp)
                    .clip(RoundedCornerShape(50))
                    .combinedClickable(onClick = { editor.inline(pen.marker) }, onLongClick = { onShowPens(!showPens) }),
                contentAlignment = Alignment.Center,
            ) {
                Box(Modifier.size(22.dp).clip(RoundedCornerShape(6.dp)).background(pen.ink))
                Text("A", style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = Ink))
            }
            BarGap(color)
            FormatButton(Icons.AutoMirrored.Rounded.FormatIndentDecrease, "Outdent", color) { editor.indent(-1) }
            FormatButton(Icons.AutoMirrored.Rounded.FormatIndentIncrease, "Indent", color) { editor.indent(1) }
            FormatButton(Icons.Rounded.HorizontalRule, "Divider", color) { editor.insertAfterFocused(listOf("---")) }
            FormatButton(Icons.Rounded.TableChart, "Table", color) { editor.insertAfterFocused(Tables.template().split("\n")) }
            FormatButton(Icons.Rounded.Image, "Picture", color, onClick = onPicture)
        }
    }
}

@Composable
private fun BarGap(color: NoteColor) {
    Box(Modifier.padding(horizontal = 4.dp).size(width = 1.dp, height = 22.dp).background(color.accentC.copy(alpha = 0.2f)))
}

@Composable
private fun FormatButton(icon: ImageVector, label: String, color: NoteColor, on: Boolean = false, enabled: Boolean = true, onClick: () -> Unit) {
    Box(
        Modifier
            .size(44.dp)
            .clip(RoundedCornerShape(50))
            .background(if (on) color.popC.copy(alpha = 0.18f) else Color.Transparent)
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, label, tint = if (on) color.popC else color.accentC.copy(alpha = if (enabled) 0.85f else 0.25f), modifier = Modifier.size(22.dp))
    }
}

/** Pick tags for a note, make new ones, or tidy the library (hold a tag to edit it). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TagPicker(store: Store, selected: List<String>, onChange: (List<String>) -> Unit) {
    val library by store.tags.collectAsState()
    var name by remember { mutableStateOf("") }
    var emoji by remember { mutableStateOf<String?>(null) }
    var hue by remember { mutableStateOf<Int?>(null) }
    var editing by remember { mutableStateOf<TagInfo?>(null) }
    val current = remember(selected) { selected.toMutableList() }

    fun startEdit(info: TagInfo) {
        editing = info; name = info.name; emoji = info.emoji; hue = info.hue
    }

    Column(Modifier.padding(horizontal = 20.dp).padding(bottom = 28.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(if (editing != null) "Edit tag" else "Tags", style = PeelType.heading)
        if (editing == null) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                library.forEach { info ->
                    val on = info.name in current
                    Box(Modifier.combinedClickable(onClick = {
                        if (on) current.remove(info.name) else current.add(info.name)
                        onChange(current.toList())
                    }, onLongClick = { startEdit(info) })) {
                        TagChip(store, info.name, selected = on)
                    }
                }
            }
            Text("Hold a tag to rename or recolour it.", style = PeelType.small.copy(color = Ink.copy(alpha = 0.5f)))
        }

        // New tag / editing a tag.
        val (bg, fg) = Tags.colors(hue ?: Tags.defaultHue(name))
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(50)).background(bg).padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(emoji ?: "#", fontSize = 16.sp, color = fg)
            Gap(8.dp)
            BasicTextField(
                name, { name = it.take(30) },
                textStyle = PeelType.body.copy(color = fg, fontWeight = FontWeight.SemiBold),
                cursorBrush = SolidColor(fg), singleLine = true,
                modifier = Modifier.weight(1f),
                decorationBox = { inner ->
                    Box { if (name.isEmpty()) Text("New tag…", style = PeelType.body.copy(color = fg.copy(alpha = 0.5f))); inner() }
                },
            )
            if (name.isNotBlank()) Text(
                if (editing != null) "Done" else "Add",
                style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = fg),
                modifier = Modifier.clip(RoundedCornerShape(50)).clickable {
                    val (typedEmoji, plainName) = Tags.split(name)
                    val info = TagInfo(plainName, hue ?: Tags.defaultHue(plainName), emoji ?: typedEmoji)
                    val old = editing
                    if (old != null) store.renameTag(old.name, info)
                    else {
                        store.addTag(info)
                        current.add(info.name)
                        onChange(current.toList())
                    }
                    editing = null; name = ""; emoji = null; hue = null
                }.padding(horizontal = 10.dp, vertical = 4.dp),
            )
        }
        if (name.isNotBlank() || editing != null) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Tags.hues.forEachIndexed { index, (b, t) ->
                    Box(
                        Modifier.size(26.dp).clip(RoundedCornerShape(50)).background(if (hue == index) t else b)
                            .clickable { hue = index }.padding(4.dp).clip(RoundedCornerShape(50)).background(b),
                    )
                }
            }
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Tags.emojiChoices.forEach { e ->
                    Text(
                        e, fontSize = 22.sp,
                        modifier = Modifier.clip(RoundedCornerShape(8.dp))
                            .background(if (emoji == e) NoteColor.Heart.copy(alpha = 0.15f) else Color.Transparent)
                            .clickable { emoji = if (emoji == e) null else e }.padding(4.dp),
                    )
                }
            }
            editing?.let { info ->
                Text(
                    "Delete this tag", style = PeelType.small.copy(color = NoteColor.Heart, fontWeight = FontWeight.SemiBold),
                    modifier = Modifier.clip(RoundedCornerShape(50)).clickable {
                        store.deleteTag(info.name)
                        current.remove(info.name)
                        editing = null; name = ""; emoji = null; hue = null
                    }.padding(6.dp),
                )
            }
        }
    }
}
