import AppKit
import QuartzCore
import SwiftUI

// MARK: - The pad: pull a fresh note, capture something, or open a saved one

private let inkColor = Color(nsColor: NoteColor.ink)
private let heartColor = Color(nsColor: NoteColor.heart)

/// What the pad is filtering by (the notes can ask it to show a tag).
final class PadModel: ObservableObject {
    @Published var tag: String?
    @Published var query = ""
    /// Showing the tag editor instead of the notes list.
    @Published var editingTags = false
    @Published var editTag: String?
    /// Picking notes to share together.
    @Published var selecting = false
    @Published var selected: Set<UUID> = []
    /// Notes picked; now choosing how to share them.
    @Published var choosingFormat = false
}

/// One way to share, as a little tile.
private struct ShareTile: View {
    let icon: String
    let title: String
    let detail: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(heartColor)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1)
                    Text(detail).font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.1 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct PadActions {
    var copy: ([Note]) -> Void
    var googleDocs: ([Note]) -> Void
    var save: ([Note], Exporter.FileFormat) -> Void
    var new: (NoteColor) -> Void
    var open: (UUID) -> Void
    var delete: (UUID) -> Void
    var togglePin: (UUID) -> Void
    var library: () -> Void
    var setIcon: (UUID, String?) -> Void
    var setColour: (UUID, NoteColor) -> Void
    var toggleTag: (UUID, String) -> Void
    var screenshot: () -> Void
    var clipPage: () -> Void
    var fromClipboard: () -> Void
    var tags: TagActions
}

private struct MiniSticky: View {
    let color: NoteColor
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(nsColor: Palette(color: color).swatchFill))
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color(nsColor: Palette(color: color).swatchEdge), lineWidth: 1.5)
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(nsColor: Palette(color: color).ink).opacity(hovering ? 0.85 : 0.4))
            }
            .frame(width: 32, height: 32)
            .shadow(color: .black.opacity(hovering ? 0.18 : 0.08), radius: hovering ? 5 : 2, y: 1)
            .rotationEffect(.degrees(hovering ? -6 : 0))
            .scaleEffect(hovering ? 1.12 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("New \(color.rawValue) note")
    }
}

private struct QuickButton: View {
    let emoji: String
    let title: String
    let tip: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(emoji).font(.system(size: 12))
                Text(title).font(.system(size: 11.5, weight: .semibold, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.primary.opacity(hovering ? 0.14 : 0.07)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tip)
    }
}

private struct TagChip: View {
    let tag: String
    let count: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(Tags.label(tag)).font(.system(size: 11, weight: .semibold, design: .rounded))
                Text("\(count)").font(.system(size: 10, weight: .bold, design: .rounded)).opacity(0.55)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(selected ? Color.white : Color(nsColor: Tags.hue(tag).text))
            .background(Capsule().fill(selected ? Color(nsColor: Tags.hue(tag).text) : Color(nsColor: Tags.hue(tag).background).opacity(0.85)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(selected ? "Show all notes" : "Only show notes tagged \(tag)")
    }
}

private struct NoteRow: View {
    let note: Note
    let thumbnail: NSImage?
    /// nil when not choosing notes; otherwise whether this one is ticked.
    var picked: Bool? = nil
    let onOpen: () -> Void
    let onDelete: () -> Void
    let onTogglePin: () -> Void
    let onSetIcon: (String?) -> Void
    let onSetColour: (UUID, NoteColor) -> Void
    let onToggleTag: (UUID, String) -> Void
    @State private var hovering = false
    @State private var choosingIcon = false
    @State private var iconHover = false

    private static let formatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    private var when: String {
        if Date().timeIntervalSince(note.updatedAt) < 60 { return "just now" }
        return Self.formatter.localizedString(for: note.updatedAt, relativeTo: Date())
    }

    private var detail: String {
        var parts = [when]
        if let host = note.sourceHost { parts.append(host) }
        if !note.snippet.isEmpty { parts.append(note.snippet) }
        return parts.joined(separator: " · ")
    }

    private func rowButton(_ icon: String, _ tip: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tip)
    }

    /// The little square: a picture, the icon you picked, or the tags' emoji (two peek out when there are two).
    private var iconSquare: some View {
        let palette = Palette(color: note.color)
        let emoji = note.badgeEmoji
        return ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: palette.swatchFill))
            // Same order as the phone: your icon → the first tag's emoji → the picture → just the colour.
            if note.icon != nil, let first = emoji.first {
                Text(first).font(.system(size: 17))
            } else if thumbnail == nil || note.tags.contains(where: { Tags.emoji($0) != "#" }), let first = emoji.first {
                // No white circles: the emoji sits right on the note's colour; a second tag peeks from the corner.
                ZStack {
                    Text(first).font(.system(size: emoji.count > 1 ? 15 : 17))
                        .offset(x: emoji.count > 1 ? -3 : 0, y: emoji.count > 1 ? -3 : 0)
                    if emoji.count > 1 {
                        Text(emoji[1]).font(.system(size: 10)).offset(x: 8, y: 8)
                    }
                }
            } else if let thumbnail {
                Image(nsImage: thumbnail).resizable().scaledToFill()
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else if iconHover {
                Image(systemName: "face.smiling")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(nsColor: palette.ink).opacity(0.35))
            }
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: palette.swatchEdge), lineWidth: 1.5)
        }
        .frame(width: 32, height: 32)
    }

    var body: some View {
        HStack(spacing: 10) {
            if let picked {
                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(picked ? heartColor : Color.secondary.opacity(0.5))
                    .transition(.scale.combined(with: .opacity))
            }
            Button { choosingIcon = true } label: { iconSquare }
                .buttonStyle(.plain)
                .onHover { iconHover = $0 }
                .help("Pick an icon for this note")
                .popover(isPresented: $choosingIcon, arrowEdge: .leading) {
                    IconPicker(current: note.icon, suggestFrom: note.title) { picked in
                        onSetIcon(picked)
                        choosingIcon = false
                    }
                }
            .frame(width: 32, height: 32)
            .scaleEffect(iconHover ? 1.1 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: iconHover)
            .rotationEffect(.degrees(hovering ? -5 : 0))
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(note.title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    if note.isOpen {
                        Image(systemName: note.pinned ? "pin.fill" : "eye.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(detail)
                    .font(.system(size: 11, weight: .regular, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if hovering {
                rowButton(note.isOpen && note.pinned ? "pin.slash" : "pin",
                          note.isOpen && note.pinned ? "Stop keeping it on top" : "Open it and keep it on top", onTogglePin)
                rowButton("trash", "Delete this note", onDelete)
            } else if !note.allTags.isEmpty {
                HStack(spacing: 3) {
                    ForEach(Array(note.allTags.prefix(4)), id: \.self) { tag in
                        Circle().fill(Color(nsColor: Tags.hue(tag).text).opacity(0.75)).frame(width: 6, height: 6)
                    }
                }
                .help(note.allTags.joined(separator: ", "))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.07 : 0))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { hovering = $0 }
        .help(note.isOpen ? "On screen — click to bring it to the front" : "Open as a sticky")
        .contextMenu {
            // The same menu as in the library, minus what only makes sense there.
            Group {
                Button(action: onOpen) { Label("Open as a Sticky", systemImage: "note.text") }
                Button(action: onTogglePin) {
                    Label(note.isOpen && note.pinned ? "Stop Keeping on Top" : "Keep on Top", systemImage: note.isOpen && note.pinned ? "pin.slash" : "pin")
                }
                if let link = note.webLink {
                    Button { NSWorkspace.shared.open(link) } label: { Label("Open in \(note.webSiteName)", systemImage: "safari") }
                }
                Divider()
                NoteColourPicker(note: note, setColour: onSetColour)
                NoteTagsMenu(note: note, toggleTag: onToggleTag)
                Divider()
                Button(role: .destructive, action: onDelete) { Label("Delete", systemImage: "trash") }
            }
            .labelStyle(.titleAndIcon)
        }
    }
}

struct PadView: View {
    @ObservedObject var store: Store
    @ObservedObject var settings: Settings
    @ObservedObject var model: PadModel
    let actions: PadActions

    private var query: String { model.query }

    private struct NoteSection: Identifiable {
        let title: String
        let notes: [Note]
        var id: String { title }
    }

    /// Tags in use on saved notes, most used first.
    private var tagCounts: [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for note in store.saved { for tag in note.allTags { counts[tag, default: 0] += 1 } }
        return counts.map { (tag: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag < $1.tag }
    }

    private var activeTag: String? {
        guard let selected = model.tag, tagCounts.contains(where: { $0.tag == selected }) else { return nil }
        return selected
    }

    private var results: [Note] {
        var notes = store.saved
        if let tag = activeTag { notes = notes.filter { $0.allTags.contains(tag) } }
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            notes = notes.filter { note in
                note.text.localizedCaseInsensitiveContains(q)
                    || note.allTags.contains { $0.localizedCaseInsensitiveContains(q) }
                    || (note.sourceHost?.localizedCaseInsensitiveContains(q) ?? false)
            }
        }
        switch settings.padSort {
        case .edited: break
        case .created: notes.sort { $0.createdAt > $1.createdAt }
        case .title: notes.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .color:
            let order = NoteColor.allCases
            notes.sort { (order.firstIndex(of: $0.color) ?? 0, $1.updatedAt) < (order.firstIndex(of: $1.color) ?? 0, $0.updatedAt) }
        }
        return notes
    }

    private var sections: [NoteSection] {
        let notes = results
        switch settings.padSort {
        case .title:
            return [NoteSection(title: "", notes: notes)]
        case .color:
            return NoteColor.allCases.compactMap { color in
                let group = notes.filter { $0.color == color }
                return group.isEmpty ? nil : NoteSection(title: color.label, notes: group)
            }
        case .edited, .created:
            // Grouped the way the Notes app does it.
            let byCreation = settings.padSort == .created
            let calendar = Calendar.current
            let weekAgo = Date().addingTimeInterval(-7 * 86_400)
            var today: [Note] = [], week: [Note] = [], earlier: [Note] = []
            for note in notes {
                let date = byCreation ? note.createdAt : note.updatedAt
                if calendar.isDateInToday(date) {
                    today.append(note)
                } else if date > weekAgo {
                    week.append(note)
                } else {
                    earlier.append(note)
                }
            }
            return [NoteSection(title: "Today", notes: today), NoteSection(title: "Previous 7 Days", notes: week),
                    NoteSection(title: "Earlier", notes: earlier)].filter { !$0.notes.isEmpty }
        }
    }

    /// Stickies that are out but not saved — listed so a buried one is never lost.
    private var loose: [Note] {
        guard activeTag == nil, query.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        return store.loose.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .kerning(0.6)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .padding(.leading, 8)
            .padding(.top, 8)
            .padding(.bottom, 2)
    }

    private func row(_ note: Note) -> some View {
        NoteRow(note: note,
                thumbnail: note.image.flatMap { store.thumbnail($0) },
                picked: model.selecting ? model.selected.contains(note.id) : nil,
                onOpen: {
                    if model.selecting {
                        withAnimation(.easeInOut(duration: 0.12)) {
                            if model.selected.contains(note.id) { model.selected.remove(note.id) } else { model.selected.insert(note.id) }
                        }
                    } else {
                        actions.open(note.id)
                    }
                },
                onDelete: { actions.delete(note.id) },
                onTogglePin: { actions.togglePin(note.id) },
                onSetIcon: { actions.setIcon(note.id, $0) },
                onSetColour: actions.setColour,
                onToggleTag: actions.toggleTag)
    }

    /// The notes ticked while choosing, in the order they're listed.
    private var picked: [Note] {
        (store.loose + store.saved).filter { model.selected.contains($0.id) }
    }

    /// Bottom bar while choosing notes to share.
    private var shareBar: some View {
        let shownIDs = Set((loose + results).map(\.id))
        let allPicked = !shownIDs.isEmpty && shownIDs.isSubset(of: model.selected)
        return HStack(spacing: 10) {
            Text(model.selected.isEmpty ? "tap notes to pick" : "\(model.selected.count) picked")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            Button(allPicked ? "none" : "all") {
                withAnimation(.easeInOut(duration: 0.12)) { model.selected = allPicked ? [] : shownIDs }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(heartColor)
            Spacer(minLength: 4)
            Button("cancel") { endSelecting() }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { model.choosingFormat = true }
            } label: {
                Text("share")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(heartColor))
            }
            .buttonStyle(.plain)
            .disabled(model.selected.isEmpty)
            .opacity(model.selected.isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.07)))
    }

    /// After picking: how do you want to share them?
    private var formatCard: some View {
        let count = model.selected.count
        let options: [(String, String, String, () -> Void)] = [
            ("doc.on.clipboard", "Copy", "paste anywhere", { actions.copy(picked) }),
            ("doc.richtext", "Google Docs", "new doc", { actions.googleDocs(picked) }),
            ("doc.text", "Word", ".docx", { actions.save(picked, .word) }),
            ("doc.fill", "PDF", "to print", { actions.save(picked, .pdf) }),
            ("number", "Markdown", ".md", { actions.save(picked, .markdown) }),
            ("pencil.and.outline", "Pages", "rich text", { actions.save(picked, .richText) }),
        ]
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("share \(count) note\(count == 1 ? "" : "s") as…")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { model.choosingFormat = false }
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Back to picking")
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    ShareTile(icon: option.0, title: option.1, detail: option.2) {
                        option.3()
                        endSelecting()
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.07)))
    }

    private func endSelecting() {
        withAnimation(.easeInOut(duration: 0.18)) {
            model.selecting = false
            model.choosingFormat = false
            model.selected = []
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            label("pull a fresh one")
            HStack(spacing: 8) {
                ForEach(NoteColor.allCases) { color in
                    MiniSticky(color: color) { actions.new(color) }
                }
            }
            .padding(.top, 9)

            HStack(spacing: 6) {
                QuickButton(emoji: "🌐", title: "clip page", tip: "Clip the web page you're looking at (⌃⌥C). Copy some text first to include it.",
                            action: actions.clipPage)
                QuickButton(emoji: "📸", title: "snap", tip: "Drag out part of the screen onto a note (⌃⌥S)", action: actions.screenshot)
                QuickButton(emoji: "📋", title: "paste", tip: "New note from what you last copied (⌃⌥V)", action: actions.fromClipboard)
            }
            .padding(.top, 11)

            Divider().padding(.vertical, 13)

            HStack(spacing: 5) {
                label("saved")
                Image(systemName: "heart.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(heartColor)
                if !store.saved.isEmpty {
                    Text("\(store.saved.count)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if model.selecting {
                            model.selecting = false
                            model.choosingFormat = false
                            model.selected = []
                        } else {
                            model.selecting = true
                            model.selected = []
                        }
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(model.selecting ? heartColor : .secondary)
                        .frame(width: 22, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(results.isEmpty && loose.isEmpty)
                .help("Pick notes to send to Google Docs, Word, PDF…")
                Button(action: actions.library) {
                    Image(systemName: "rectangle.grid.2x2")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open the big Peel window: books, movies, diary, bucket list, recipes…")
                Menu {
                    Picker("Sort", selection: Binding(get: { settings.padSort }, set: { settings.padSort = $0 })) {
                        ForEach(PadSort.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Sort: \(settings.padSort.label)")
            }

            if !model.editingTags && (store.saved.count > 4 || !query.isEmpty) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("search notes, tags, sites", text: $model.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, design: .rounded))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
                .padding(.top, 9)
            }

            if !model.editingTags && (!tagCounts.isEmpty || !settings.tagLibrary.isEmpty) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(tagCounts, id: \.tag) { entry in
                            TagChip(tag: entry.tag, count: entry.count, selected: activeTag == entry.tag) {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    model.tag = activeTag == entry.tag ? nil : entry.tag
                                }
                            }
                            .contextMenu {
                                if settings.tagInfo(entry.tag) != nil {
                                    Button("Edit Tag…") {
                                        model.editTag = entry.tag
                                        withAnimation(.easeInOut(duration: 0.18)) { model.editingTags = true }
                                    }
                                }
                            }
                        }
                        Button {
                            model.editTag = nil
                            withAnimation(.easeInOut(duration: 0.18)) { model.editingTags = true }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "pencil").font(.system(size: 9, weight: .bold))
                                Text("tags").font(.system(size: 11, weight: .semibold, design: .rounded))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .foregroundStyle(.secondary)
                            .background(Capsule().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Add, rename, recolour or delete tags")
                    }
                }
                .padding(.top, 9)
            }

            if model.editingTags {
                TagEditorView(settings: settings, store: store, noteID: nil, editing: model.editTag, actions: actions.tags) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        model.editingTags = false
                        model.editTag = nil
                    }
                }
                .padding(.top, 10)
                .padding(.horizontal, -12)
                .transition(.opacity)
                Spacer(minLength: 0)
            } else if results.isEmpty && loose.isEmpty {
                VStack(spacing: 6) {
                    Text(store.saved.isEmpty ? "♡" : "(·_·)")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(heartColor.opacity(0.8))
                    Text(store.saved.isEmpty ? "nothing saved yet" : "no notes match")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    if store.saved.isEmpty {
                        Text("tap save ♡ on a note\nand it'll live here")
                            .font(.system(size: 11.5, design: .rounded))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if !loose.isEmpty {
                            sectionTitle("On Screen, Not Saved")
                            ForEach(loose) { row($0) }
                        }
                        ForEach(sections) { section in
                            if !section.title.isEmpty { sectionTitle(section.title) }
                            ForEach(section.notes) { row($0) }
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, -8)
                .animation(.easeInOut(duration: 0.2), value: results.map(\.id))
            }
            if model.selecting {
                Group {
                    if model.choosingFormat { formatCard } else { shareBar }
                }
                .padding(.top, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(16)
        .frame(width: PadController.size.width, height: PadController.size.height, alignment: .top)
    }
}

// MARK: - Window plumbing

/// SwiftUI content that reacts to the very first click, even while another app is in front.
final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

func roundedMask(radius: CGFloat) -> NSImage {
    let side = radius * 2 + 1
    let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
        NSColor.black.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        return true
    }
    image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    image.resizingMode = .stretch
    return image
}

final class PadPanel: KeyPanel {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) { onCancel?() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onCancel?() } else { super.keyDown(with: event) }
    }
}

final class PadController: NSObject, NSWindowDelegate {
    static let size = NSSize(width: 304, height: 500)

    let panel: PadPanel
    let model = PadModel()
    private(set) var hosting: ClickThroughHostingView<PadView>!
    private unowned let app: AppDelegate
    private var outsideClicks: Any?
    private var closing = false
    private var backdrop: NSView!
    private var shownTheme: Theme?

    var isOpen: Bool { panel.isVisible && !closing }

    init(app: AppDelegate) {
        self.app = app
        let rect = NSRect(origin: .zero, size: Self.size)
        panel = PadPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }

        let actions = PadActions(
            copy: { [weak self] notes in
                guard let self, Exporter.copy(notes, store: self.app.store) else { return }
                self.close()
                self.app.toast.show("copied \(notes.count) note\(notes.count == 1 ? "" : "s") ♡ paste into Google Docs, Pages, Word or Notion")
            },
            googleDocs: { [weak self] notes in
                guard let self else { return }
                self.close()
                Exporter.sendToGoogleDocs(notes, app: self.app)
            },
            save: { [weak self] notes, format in
                guard let self else { return }
                self.close()
                Exporter.save(notes, format: format, app: self.app)
            },
            new: { [weak self] color in
                self?.close()
                self?.app.newNote(color: color)
            },
            open: { [weak self] id in
                self?.close()
                self?.app.openNote(id)
            },
            delete: { [weak self] id in self?.app.tossNote(id) },
            togglePin: { [weak self] id in
                self?.close()
                self?.app.togglePinFromList(id)
            },
            library: { [weak self] in
                self?.close()
                self?.app.library.show()
            },
            setIcon: { [weak self] id, icon in
                self?.app.store.update(id) { $0.icon = icon }
            },
            setColour: { [weak self] id, colour in self?.app.setColour(id, colour) },
            toggleTag: { [weak self] id, tag in self?.app.tagActions(for: id).toggle(tag) },
            screenshot: { [weak self] in
                self?.close()
                self?.app.clipper.screenshot()
            },
            clipPage: { [weak self] in
                self?.close()
                self?.app.clipper.clipPage()
            },
            fromClipboard: { [weak self] in
                self?.close()
                self?.app.clipper.newFromClipboard()
            },
            tags: app.tagActions(for: nil)
        )
        hosting = ClickThroughHostingView(rootView: PadView(store: app.store, settings: app.settings, model: model, actions: actions))
        hosting.frame = rect
        hosting.autoresizingMask = [.width, .height]
        installBackdrop()
        NotificationCenter.default.addObserver(forName: Settings.changed, object: nil, queue: .main) { [weak self] _ in
            if self?.shownTheme != Settings.shared.theme { self?.installBackdrop() }
        }
    }

    /// Liquid Glass for the glass theme, frosted glass otherwise.
    private func installBackdrop() {
        shownTheme = app.settings.theme
        let rect = NSRect(origin: .zero, size: Self.size)
        hosting.removeFromSuperview()
        let view: NSView
        if app.settings.theme == .glass, #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: rect)
            glass.cornerRadius = 24
            let holder = NSView(frame: rect)
            holder.addSubview(hosting)
            glass.contentView = holder
            view = glass
        } else {
            let blur = NSVisualEffectView(frame: rect)
            blur.material = .popover
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.maskImage = roundedMask(radius: 22)
            blur.addSubview(hosting)
            view = blur
        }
        backdrop = view
        panel.contentView = view
        panel.invalidateShadow()
    }

    /// Opens the pad already filtered to one tag.
    func open(tag: String?) {
        model.tag = tag
        model.query = ""
        if !isOpen { open() }
    }

    func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        let corner = app.settings.corner
        let screen = app.corner.currentScreen
        let anchor = corner.anchor(on: screen)
        let visible = screen.visibleFrame
        let size = Self.size
        let gap = PeelView.fullSize.height + 6

        var x = corner.isRight ? anchor.x - size.width - 12 : anchor.x + 12
        var y = corner.isTop ? anchor.y - gap - size.height : anchor.y + gap
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        let final = NSRect(x: x, y: y, width: size.width, height: size.height)
        closing = false
        panel.alphaValue = 0
        panel.setFrame(final.offsetBy(dx: 0, dy: corner.isTop ? 10 : -10), display: true)
        panel.orderFrontRegardless()
        if Stealth {
            panel.setFrame(final, display: true)
        } else {
            panel.makeKey()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.25, 1)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(final, display: true)
            }
            outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.close()
            }
        }
        app.corner.expand()
        app.corner.refresh()
    }

    func close() {
        guard isOpen else { return }
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        model.editingTags = false
        model.selecting = false
        model.choosingFormat = false
        model.selected = []
        guard !Stealth else {
            panel.orderOut(nil)
            app.corner.refresh()
            return
        }
        closing = true
        model.editingTags = false
        model.selecting = false
        model.selected = []
        app.corner.refresh()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.closing else { return }
            self.closing = false
            self.panel.orderOut(nil)
            self.app.corner.refresh()
        })
    }

    func windowDidResignKey(_ notification: Notification) {
        // Clicking a sticky (or anything else) dismisses the pad; clicks on the corner tab toggle it themselves.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isOpen, !self.panel.isKeyWindow else { return }
            let mouse = NSEvent.mouseLocation
            if self.app.corner.panel.frame.contains(mouse) && NSEvent.pressedMouseButtons != 0 { return }
            // The sort menu briefly takes focus; that isn't "clicking away".
            if self.panel.frame.contains(mouse) { return }
            self.close()
        }
    }
}

// MARK: - Toast ("note tossed · undo")

private struct ToastView: View {
    let message: String
    let actionTitle: String?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420, alignment: .leading)
            if let actionTitle {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(nsColor: NoteColor.ink))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color(nsColor: NoteColor.butter.paper)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, actionTitle == nil ? 16 : 8)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(nsColor: NoteColor.ink).opacity(0.94)))
        .fixedSize()
    }
}

final class ToastController {
    private let panel: NSPanel
    private var dismissal: DispatchWorkItem?
    /// The last message shown (the self test reads this).
    private(set) var lastMessage: String?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    func show(_ message: String, actionTitle: String? = nil, seconds: Double = 6, action: (() -> Void)? = nil) {
        lastMessage = message
        guard !Stealth else { return }
        let view = ClickThroughHostingView(rootView: ToastView(message: message, actionTitle: actionTitle) { [weak self] in
            self?.hide()
            action?()
        })
        let size = view.fittingSize
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        panel.contentView = view
        panel.setFrame(NSRect(x: visible.midX - size.width / 2, y: visible.minY + 44, width: size.width, height: size.height),
                       display: true)
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 1
        }

        dismissal?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        dismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func hide() {
        dismissal?.cancel()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: { [panel] in
            if panel.alphaValue == 0 { panel.orderOut(nil) }
        })
    }
}
