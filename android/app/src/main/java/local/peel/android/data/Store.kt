package local.peel.android.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import local.peel.android.model.Note
import local.peel.android.model.NoteColor
import local.peel.android.model.kind
import local.peel.android.model.stringOrNull
import local.peel.android.model.TagInfo
import local.peel.android.model.Tags
import java.io.File
import java.util.UUID

/** What the phone remembers about syncing: the last version of each note it got from the Mac. */
@Serializable
data class SyncState(
    val since: Long = 0,
    /** Note id → the Mac's rev and the note as it was then (the base for three-way merges). */
    val bases: Map<String, Base> = emptyMap(),
    /** Notes changed here and not yet sent. */
    val dirty: Set<String> = emptySet(),
    /** Notes tossed here and not yet sent: id → baseRev. */
    val deletes: Map<String, Long> = emptyMap(),
    val tagsBase: List<TagInfo>? = null,
    val tagsDirty: Boolean = false,
    /** Every picture each note uses, as the Mac listed them. */
    val images: Map<String, List<String>> = emptyMap(),
) {
    @Serializable
    data class Base(val rev: Long, val note: JsonObject)
}

/**
 * All notes, the tag library and sync bookkeeping, kept in the app's private folder.
 * One instance per process, shared by the app, the widgets and the background sync.
 */
@androidx.compose.runtime.Stable
class Store private constructor(private val context: Context) {
    private val dir = context.filesDir
    private val notesFile = File(dir, "notes.json")
    private val tagsFile = File(dir, "tags.json")
    private val syncFile = File(dir, "sync-state.json")
    val imagesDir = File(dir, "images").apply { mkdirs() }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val lock = Any()

    private val _notes = MutableStateFlow(loadNotes())
    val notes: StateFlow<List<Note>> = _notes.asStateFlow()

    private val _tags = MutableStateFlow(loadTags())
    val tags: StateFlow<List<TagInfo>> = _tags.asStateFlow()

    @Volatile var sync: SyncState = runCatching { json.decodeFromString<SyncState>(syncFile.readText()) }.getOrDefault(SyncState())
        private set

    /** Bumped on every local change, so a sync that was in flight knows what changed meanwhile. */
    private val localVersions = mutableMapOf<String, Long>()
    private var versionCounter = 0L

    var lastTossed: Note? = null
        private set

    /** Called after anything changes (sync scheduling, widget refresh). */
    var onLocalChange: (() -> Unit)? = null
    var onAnyChange: (() -> Unit)? = null

    fun note(id: String): Note? = _notes.value.firstOrNull { it.id.equals(id, ignoreCase = true) }

    // MARK: Editing

    fun create(color: NoteColor, text: String = ""): Note {
        val note = Note.create(color, text)
        synchronized(lock) {
            _notes.update { it + note }
            markDirty(note.id)
        }
        // A blank note isn't sent until it has something in it.
        persist()
        if (!note.isBlank) onLocalChange?.invoke()
        return note
    }

    fun update(id: String, change: (Note) -> Note) {
        var changed = false
        synchronized(lock) {
            _notes.update { list ->
                list.map { note ->
                    if (note.id != id) note else {
                        val updated = change(note)
                        if (updated != note) changed = true
                        updated
                    }
                }
            }
            if (changed) markDirty(id)
        }
        if (changed) { persist(); onLocalChange?.invoke() }
    }

    private fun markDirty(id: String) {
        localVersions[id] = ++versionCounter
        sync = sync.copy(dirty = sync.dirty + id)
    }

    fun toss(id: String) {
        val note = note(id) ?: return
        synchronized(lock) {
            _notes.update { list -> list.filterNot { it.id == id } }
            lastTossed = note.takeIf { !it.isBlank }
            val base = sync.bases[id]
            sync = sync.copy(
                dirty = sync.dirty - id,
                deletes = if (base != null) sync.deletes + (id to base.rev) else sync.deletes,
            )
            localVersions[id] = ++versionCounter
        }
        persist()
        onLocalChange?.invoke()
    }

    fun restoreLastTossed(): Note? {
        val note = lastTossed ?: return null
        lastTossed = null
        synchronized(lock) {
            _notes.update { it + note }
            sync = sync.copy(deletes = sync.deletes - note.id)
            markDirty(note.id)
        }
        persist()
        onLocalChange?.invoke()
        return note
    }

    /** Ticks or unticks the checkbox on one line (used by the widget and the reader). */
    fun toggleCheckbox(id: String, lineIndex: Int) {
        update(id) { note ->
            val lines = note.text.split("\n").toMutableList()
            if (lineIndex !in lines.indices) return@update note
            val line = lines[lineIndex]
            val tabs = line.takeWhile { it == '\t' }
            val rest = line.drop(tabs.length)
            lines[lineIndex] = when {
                // Bucket lists remember when you did it.
                note.kind == "bucket" && (rest.startsWith("☐ ") || rest.startsWith("☑ ")) -> local.peel.android.model.Bucket.toggled(line)
                rest.startsWith("☐ ") -> "$tabs☑ ${rest.drop(2)}"
                rest.startsWith("☑ ") -> "$tabs☐ ${rest.drop(2)}"
                else -> return@update note
            }
            note.withText(lines.joinToString("\n"))
        }
    }

    // MARK: Tags

    fun tagInfo(name: String): TagInfo? = _tags.value.firstOrNull { it.name == name }
    fun tagLabel(name: String) = tagInfo(name)?.label ?: name
    fun tagColors(name: String) = Tags.colors(tagInfo(name)?.hue ?: Tags.defaultHue(name))

    fun setTags(library: List<TagInfo>) {
        synchronized(lock) {
            _tags.value = library
            sync = sync.copy(tagsDirty = true)
        }
        persist()
        onLocalChange?.invoke()
    }

    fun addTag(info: TagInfo) {
        if (tagInfo(info.name) == null) setTags(_tags.value + info)
    }

    fun renameTag(old: String, new: TagInfo) {
        setTags(_tags.value.map { if (it.name == old) new else it })
        if (old != new.name) {
            _notes.value.filter { old in it.tags }.forEach { note ->
                update(note.id) { it.withTags(it.tags.map { t -> if (t == old) new.name else t }) }
            }
        }
    }

    fun deleteTag(name: String) {
        setTags(_tags.value.filterNot { it.name == name })
        _notes.value.filter { name in it.tags }.forEach { note -> update(note.id) { it.withTags(it.tags - name) } }
    }

    // MARK: Pictures

    fun imageFile(name: String) = File(imagesDir, name)

    fun hasImage(name: String) = imageFile(name).let { it.exists() && it.length() > 0 }

    /** Copies a picture from the gallery into Peel, shrunk to a sensible size. Returns its file name. */
    fun importImage(uri: Uri): String? = runCatching {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 2400) sample *= 2
        val bitmap = context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: return null
        val name = UUID.randomUUID().toString().uppercase() + ".jpg"
        imageFile(name).outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 88, it) }
        name
    }.getOrNull()

    fun imagesOf(note: Note): List<String> = (sync.images[note.id].orEmpty() + filesOf(note)).distinct()

    /** Every file a note uses: its picture, a video, carousel pictures, a cover. */
    fun filesOf(note: Note): List<String> {
        val embed = note.raw["embed"] as? JsonObject
        val media = note.raw["media"] as? JsonObject
        return (listOfNotNull(note.image, embed?.get("file")?.stringOrNull(), media?.get("cover")?.stringOrNull()) +
            (embed?.get("images") as? JsonArray)?.mapNotNull { it.stringOrNull() }.orEmpty()).distinct()
    }

    // MARK: Sync bookkeeping

    data class Outgoing(
        val since: Long,
        val changes: List<Triple<Note, SyncState.Base?, Long>>,
        val deletes: Map<String, Long>,
        val tags: Pair<List<TagInfo>?, List<TagInfo>>?,
        val versions: Map<String, Long>,
    )

    fun outgoing(): Outgoing = synchronized(lock) {
        val s = sync
        val changes = s.dirty.mapNotNull { id ->
            val note = note(id) ?: return@mapNotNull null
            if (note.isBlank && s.bases[id] == null) return@mapNotNull null
            Triple(note, s.bases[id], s.bases[id]?.rev ?: 0L)
        }
        Outgoing(
            since = s.since,
            changes = changes,
            deletes = s.deletes,
            tags = if (s.tagsDirty) s.tagsBase to _tags.value else null,
            versions = HashMap(localVersions),
        )
    }

    data class Incoming(
        val seq: Long,
        val full: Boolean,
        val notes: List<Triple<Long, List<String>, JsonObject>>,
        val deleted: List<String>,
        val tags: List<TagInfo>?,
    )

    /** Takes in what the Mac sent back. Anything edited here while the sync was in flight stays as edited. */
    fun apply(sent: Outgoing, incoming: Incoming) {
        synchronized(lock) {
            val editedMeanwhile = localVersions.filter { (id, v) -> sent.versions[id] != v }.keys
            val byId = _notes.value.associateBy { it.id.uppercase() }.toMutableMap()
            val bases = sync.bases.toMutableMap()
            val images = sync.images.toMutableMap()
            var dirty = sync.dirty - sent.changes.map { it.first.id }.toSet()
            dirty = dirty + editedMeanwhile.filter { byId.containsKey(it.uppercase()) }

            val listed = mutableSetOf<String>()
            for ((rev, imgs, raw) in incoming.notes) {
                val note = Note(raw)
                val key = note.id.uppercase()
                listed += key
                bases[note.id] = SyncState.Base(rev, raw)
                images[note.id] = imgs
                if (note.id in editedMeanwhile && byId.containsKey(key)) continue
                // Tossed here while this sync was on its way: it stays tossed (the delete goes up next time).
                if (sync.deletes.keys.any { it.equals(note.id, ignoreCase = true) } && note.id !in sent.deletes) continue
                byId[key] = note
            }
            for (id in incoming.deleted) {
                if (id in editedMeanwhile || dirty.any { it.equals(id, true) }) continue
                byId.remove(id.uppercase())
                bases.remove(id)
                images.remove(id)
            }
            if (incoming.full) {
                for (key in byId.keys.toList()) {
                    if (key !in listed && dirty.none { it.equals(key, true) } && bases.keys.any { it.equals(key, true) }) {
                        byId.remove(key)
                    }
                }
                bases.keys.retainAll { k -> listed.contains(k.uppercase()) }
            }
            val tagsDirty = sync.tagsDirty && _tags.value != sent.tags?.second
            if (incoming.tags != null) {
                if (!tagsDirty) _tags.value = incoming.tags
            }
            // Keep the order notes had, new ones at the end.
            val order = _notes.value.map { it.id.uppercase() }
            _notes.value = byId.values.sortedBy { order.indexOf(it.id.uppercase()).let { i -> if (i < 0) Int.MAX_VALUE else i } }
            sync = sync.copy(
                since = incoming.seq,
                bases = bases,
                dirty = dirty,
                deletes = sync.deletes - sent.deletes.keys,
                tagsBase = incoming.tags ?: sync.tagsBase,
                tagsDirty = tagsDirty,
                images = images,
            )
        }
        persist()
        onAnyChange?.invoke()
    }

    /** Forget everything sync-related (after unpairing). Notes stay. */
    fun resetSync() {
        synchronized(lock) {
            sync = SyncState(dirty = _notes.value.map { it.id }.toSet(), tagsDirty = true)
        }
        persist()
    }

    val hasPending: Boolean get() = sync.dirty.isNotEmpty() || sync.deletes.isNotEmpty() || sync.tagsDirty

    // MARK: Disk

    private var saveJob: Job? = null

    private fun persist() {
        onAnyChange?.invoke()
        saveJob?.cancel()
        saveJob = scope.launch {
            delay(300)
            saveNow()
        }
    }

    fun saveNow() = synchronized(lock) {
        write(notesFile, json.encodeToString(JsonArray.serializer(), JsonArray(_notes.value.map { it.raw })))
        write(tagsFile, json.encodeToString(_tags.value))
        write(syncFile, json.encodeToString(sync))
    }

    private fun write(file: File, text: String) {
        val tmp = File(file.parentFile, file.name + ".tmp")
        tmp.writeText(text)
        tmp.renameTo(file)
    }

    private fun loadNotes(): List<Note> {
        if (!notesFile.exists()) return emptyList()
        return runCatching {
            (Json.parseToJsonElement(notesFile.readText()) as JsonArray).mapNotNull { (it as? JsonObject)?.let(::Note) }
        }.getOrElse {
            notesFile.copyTo(File(dir, "notes.unreadable-${System.currentTimeMillis()}.json"), overwrite = true)
            emptyList()
        }
    }

    private fun loadTags(): List<TagInfo> =
        runCatching { json.decodeFromString<List<TagInfo>>(tagsFile.readText()) }.getOrNull()
            ?: Tags.suggested.map { (emoji, name) -> TagInfo(name, Tags.defaultHue(name), emoji) }

    companion object {
        val json = Json { ignoreUnknownKeys = true; explicitNulls = false; encodeDefaults = true }

        @Volatile private var instance: Store? = null
        fun get(context: Context): Store = instance ?: synchronized(this) {
            instance ?: Store(context.applicationContext).also { instance = it }
        }
    }
}
