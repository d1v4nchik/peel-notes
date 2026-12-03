import AppKit
import SwiftUI

/// What the tag editor can do. The app provides these.
struct TagActions {
    /// Put a tag on / take it off the note being edited.
    var toggle: (String) -> Void
    /// Make a new tag; returns its final name.
    var create: (String) -> String
    var rename: (String, String) -> Void
    var recolor: (String, Int) -> Void
    var setEmoji: (String, String?) -> Void
    var delete: (String) -> Void
}

/// One small list for everything tags: find, add, tick onto a note, rename, recolour, delete.
struct TagEditorView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var store: Store
    /// The note being tagged; nil when managing tags from the pad.
    let noteID: UUID?
    let actions: TagActions
    var onDone: (() -> Void)?
    /// Fixed width in a popover; fills the space in Settings and the pad.
    var width: CGFloat? = 260

    @State private var field = ""
    @State private var editing: String?
    @State private var draft = ""
    @State private var confirmDelete: String?
    @State private var hovered: String?
    @State private var pickingEmoji = false
    @State private var emojiGroup = 0
    @FocusState private var fieldFocused: Bool
    @FocusState private var draftFocused: Bool

    init(settings: Settings, store: Store, noteID: UUID?, editing: String? = nil, actions: TagActions,
         onDone: (() -> Void)? = nil, width: CGFloat? = 260) {
        self.width = width
        self.settings = settings
        self.store = store
        self.noteID = noteID
        self.actions = actions
        self.onDone = onDone
        _editing = State(initialValue: editing)
        _draft = State(initialValue: editing ?? "")
    }

    private var noteTags: [String] { noteID.flatMap { store.note($0)?.tags } ?? [] }

    private var shown: [TagInfo] {
        let q = field.trimmingCharacters(in: .whitespaces)
        let all = settings.tagLibrary
        return q.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(Tags.split(q).name) }
    }

    private var canCreate: Bool {
        let q = field.trimmingCharacters(in: .whitespaces)
        let name = Tags.split(q).name
        return !name.isEmpty && !settings.tagLibrary.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private func submit() {
        let q = field.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        if let match = settings.tagLibrary.first(where: { $0.name.caseInsensitiveCompare(Tags.split(q).name) == .orderedSame }) {
            if noteID != nil, !noteTags.contains(match.name) { actions.toggle(match.name) }
        } else {
            let name = actions.create(q)
            if noteID != nil { actions.toggle(name) }
        }
        field = ""
    }

    private func startEditing(_ name: String) {
        withAnimation(.easeInOut(duration: 0.16)) {
            editing = name
            draft = name
            confirmDelete = nil
            pickingEmoji = false
        }
        DispatchQueue.main.async { draftFocused = true }
    }

    private func commitRename() {
        guard let old = editing else { return }
        // An emoji typed at the front of the name (e.g. from the Mac's picker) becomes the tag's emoji.
        let parts = Tags.split(draft)
        if let emoji = parts.emoji { actions.setEmoji(old, emoji) }
        let new = parts.name
        if !new.isEmpty, new != old, !settings.tagLibrary.contains(where: { $0.name == new }) {
            actions.rename(old, new)
        }
        withAnimation(.easeInOut(duration: 0.16)) { editing = nil }
    }

    private func dot(_ hue: Int, size: CGFloat = 10) -> some View {
        Circle().fill(Color(nsColor: Tags.colors(hue: hue).text).opacity(0.85)).frame(width: size, height: size)
    }

    private func normalRow(_ info: TagInfo) -> some View {
        let on = noteTags.contains(info.name)
        return HStack(spacing: 8) {
            dot(info.hue)
            if let emoji = info.emoji { Text(emoji).font(.system(size: 13)) }
            Text(info.name)
                .font(.system(size: 13, weight: on ? .semibold : .regular, design: .rounded))
                .lineLimit(1)
            Spacer(minLength: 4)
            if hovered == info.name {
                Button { startEditing(info.name) } label: {
                    Image(systemName: "pencil").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Rename, recolour or delete")
            } else if noteID == nil {
                Text("\(store.count(of: info.name))").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(.tertiary)
            }
            if noteID != nil {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(on ? Color(nsColor: Tags.colors(hue: info.hue).text) : Color.secondary.opacity(0.4))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(hovered == info.name ? 0.06 : 0)))
        .contentShape(Rectangle())
        .onHover { inside in hovered = inside ? info.name : (hovered == info.name ? nil : hovered) }
        .onTapGesture {
            if noteID != nil { withAnimation(.easeInOut(duration: 0.12)) { actions.toggle(info.name) } } else { startEditing(info.name) }
        }
    }

    private func editRow(_ info: TagInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button { withAnimation(.easeInOut(duration: 0.15)) { pickingEmoji.toggle() } } label: {
                    Group {
                        if let emoji = info.emoji { Text(emoji).font(.system(size: 15)) } else {
                            Image(systemName: "face.smiling").font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 26, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(pickingEmoji ? 0.12 : 0.06)))
                }
                .buttonStyle(.plain)
                .help("Pick an emoji")
                TextField("name", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .focused($draftFocused)
                    .onSubmit(commitRename)
                Button("done", action: commitRename)
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(nsColor: Tags.colors(hue: info.hue).text))
            }
            if pickingEmoji {
                VStack(alignment: .leading, spacing: 6) {
                    // Groups along the top, like the Mac's emoji picker.
                    HStack(spacing: 2) {
                        ForEach(Array(Tags.emojiGroups.enumerated()), id: \.offset) { index, group in
                            Button { emojiGroup = index } label: {
                                Text(group.icon).font(.system(size: 13)).frame(width: 26, height: 22)
                                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.primary.opacity(emojiGroup == index ? 0.12 : 0)))
                                    .opacity(emojiGroup == index ? 1 : 0.55)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer(minLength: 0)
                        Button("none") {
                            actions.setEmoji(info.name, nil)
                            withAnimation(.easeInOut(duration: 0.15)) { pickingEmoji = false }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    }
                    // Suggestions from the tag's name first, like the Mac's own picker.
                    let suggested = Tags.suggestedEmoji(for: draft.isEmpty ? info.name : draft)
                    if !suggested.isEmpty {
                        Text("suggested for “\(Tags.split(draft.isEmpty ? info.name : draft).name)”")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 2) {
                            ForEach(suggested, id: \.self) { emoji in
                                Button {
                                    actions.setEmoji(info.name, emoji)
                                    withAnimation(.easeInOut(duration: 0.15)) { pickingEmoji = false }
                                } label: {
                                    Text(emoji).font(.system(size: 16)).frame(width: 26, height: 26)
                                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(Color.primary.opacity(info.emoji == emoji ? 0.14 : 0.05)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Divider().padding(.vertical, 2)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 2), count: 8), spacing: 2) {
                        ForEach(Tags.emojiGroups[emojiGroup].emojis, id: \.self) { emoji in
                            Button {
                                actions.setEmoji(info.name, emoji)
                                withAnimation(.easeInOut(duration: 0.15)) { pickingEmoji = false }
                            } label: {
                                Text(emoji).font(.system(size: 16)).frame(width: 26, height: 26)
                                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.primary.opacity(info.emoji == emoji ? 0.14 : 0)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
                .transition(.opacity)
            }
            HStack(spacing: 7) {
                ForEach(0..<Tags.hues.count, id: \.self) { hue in
                    Button { actions.recolor(info.name, hue) } label: {
                        ZStack {
                            Circle().fill(Color(nsColor: Tags.colors(hue: hue).background))
                            Circle().strokeBorder(Color(nsColor: Tags.colors(hue: hue).text).opacity(hue == info.hue ? 0.9 : 0.25),
                                                  lineWidth: hue == info.hue ? 2 : 1)
                        }
                        .frame(width: 17, height: 17)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                if confirmDelete == info.name {
                    let count = store.count(of: info.name)
                    Button(count == 0 ? "delete" : "delete from \(count)") {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            actions.delete(info.name)
                            editing = nil
                            confirmDelete = nil
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.red)
                } else {
                    Button { withAnimation(.easeInOut(duration: 0.12)) { confirmDelete = info.name } } label: {
                        Image(systemName: "trash").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Delete this tag")
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: Tags.colors(hue: info.hue).background).opacity(0.45)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: canCreate ? "plus.circle.fill" : "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(canCreate ? Color(nsColor: NoteColor.heart) : .secondary)
                TextField(noteID == nil ? "new tag…" : "add or find a tag…", text: $field)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: .rounded))
                    .focused($fieldFocused)
                    .onSubmit(submit)
                if let onDone {
                    Button(action: onDone) {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Back to your notes")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.primary.opacity(0.07)))

            if canCreate {
                Text("press return to make “\(field.trimmingCharacters(in: .whitespaces))”")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(shown) { info in
                        if editing == info.name { editRow(info) } else { normalRow(info) }
                    }
                }
            }
            .frame(height: min(CGFloat(max(shown.count, 1)) * 32 + (editing != nil ? 48 : 0), 260))

            if shown.isEmpty && !canCreate {
                Text("no tags yet — type one above").font(.system(size: 12, design: .rounded)).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(width: onDone == nil ? width : nil)
        .frame(maxWidth: .infinity)
        .onAppear { if editing == nil { fieldFocused = true } else { draftFocused = true } }
    }
}

/// Shows the tag editor in a little popover next to a note.
final class TagPopover {
    private static var current: NSPopover?

    static func show(for noteID: UUID, editing: String? = nil, app: AppDelegate, relativeTo rect: NSRect, of view: NSView,
                     appearance: NSAppearance?) {
        current?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = !Stealth
        popover.appearance = appearance
        let editor = TagEditorView(settings: app.settings, store: app.store, noteID: noteID, editing: editing,
                                   actions: app.tagActions(for: noteID))
        popover.contentViewController = NSHostingController(rootView: editor)
        // The popover needs the keyboard so you can type a tag.
        if !Stealth { NSApp.activate(ignoringOtherApps: true) }
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        current = popover
    }
}
