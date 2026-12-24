import AppKit
import SwiftUI

private let libraryHeart = Color(nsColor: NoteColor.heart)

/// The big Peel window, like Notes on the iPhone: shelves on the left, cards in the middle, the chosen one on the right.
/// Same shelves as the phone: Recipes, Books, Movies & Shows, Bucket List, Diary, Chords, Videos.
final class LibraryModel: ObservableObject {
    @Published var shelf: Shelf = .all
    @Published var tag: String?
    @Published var query = ""
    @Published var selected: UUID?
    @Published var searching: Media.Kind?
}

struct LibraryActions {
    var open: (UUID) -> Void
    var delete: (UUID) -> Void
    var newNote: () -> Void
    var newDiary: () -> Void
    var newBucket: () -> Void
    var settings: () -> Void
    var makeCard: (UUID) -> Void
    var chooseCover: (UUID) -> Void = { _ in }
    var setColour: (UUID, NoteColor) -> Void = { _, _ in }
    var toggleTag: (UUID, String) -> Void = { _, _ in }
    var export: (UUID, ExportChoice) -> Void = { _, _ in }
    var editTags: () -> Void = {}
}

enum CardSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    /// About how wide a card is; columns share out what's left.
    var width: CGFloat { switch self { case .small: return 170; case .medium: return 220; case .large: return 290 } }
}

struct LibraryView: View {
    @ObservedObject var store: Store
    @ObservedObject var settings: Settings
    @ObservedObject var model: LibraryModel
    let actions: LibraryActions
    /// Which of Reading / Want / Read show on the Books and Movies & Shows shelves (all on unless switched off).
    @AppStorage("library.hiddenStatuses.books") private var hiddenBooks = ""
    @AppStorage("library.hiddenStatuses.screen") private var hiddenScreen = ""
    @AppStorage("library.cardSize") private var cardSize = CardSize.medium
    @AppStorage("library.sort") private var sort = PadSort.edited
    @FocusState private var searchFocused: Bool

    private var hasStatuses: Bool { model.shelf == .books || model.shelf == .screen }
    private var mediaType: Media.Kind { model.shelf == .books ? .book : .movie }
    /// Reading first, then the ones you want, then the ones you've finished.
    private static let sectionOrder: [Media.Status] = [.doing, .want, .done]

    private func isShown(_ status: Media.Status) -> Bool {
        !(model.shelf == .books ? hiddenBooks : hiddenScreen).split(separator: ",").contains(Substring(status.rawValue))
    }

    private func toggle(_ status: Media.Status) {
        var hidden = Set((model.shelf == .books ? hiddenBooks : hiddenScreen).split(separator: ",").map(String.init))
        if hidden.contains(status.rawValue) { hidden.remove(status.rawValue) } else { hidden.insert(status.rawValue) }
        let joined = hidden.sorted().joined(separator: ",")
        if model.shelf == .books { hiddenBooks = joined } else { hiddenScreen = joined }
    }

    /// Reading / Want / Read as independent on/off chips (no "All": turn them all on for everything).
    private var statusChips: some View {
        HStack(spacing: 6) {
            ForEach(Self.sectionOrder, id: \.self) { status in
                let on = isShown(status)
                Button { withAnimation(.easeOut(duration: 0.15)) { toggle(status) } } label: {
                    HStack(spacing: 5) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(on ? libraryHeart : .secondary)
                        Text(Media.shortLabel(status, for: mediaType))
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.primary.opacity(on ? 0.9 : 0.5))
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Capsule().fill(Color.primary.opacity(on ? 0.08 : 0)))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(on ? 0 : 0.14)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 28).padding(.bottom, 6)
    }

    private static let gap: CGFloat = 18

    @ViewBuilder private func grid(_ notes: [Note], width: CGFloat) -> some View {
        // Masonry, like the phone: cards stack in columns with no gaps under the short ones.
        let columns = max(1, Int(((width + Self.gap) / (cardSize.width + Self.gap)).rounded()))
        let column = (width - CGFloat(columns - 1) * Self.gap) / CGFloat(columns)
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(Array(masonry(notes, columns: columns, width: column).enumerated()), id: \.offset) { _, stack in
                LazyVStack(spacing: Self.gap + 2) {
                    ForEach(stack) { note in
                        pickable(LibraryCard(note: note, store: store, actions: actions, selected: model.selected == note.id), note)
                    }
                }
                .frame(width: max(1, column), alignment: .top)
            }
        }
    }

    /// Books and films as a gallery of covers.
    private func coverGrid(_ notes: [Note]) -> some View {
        let width = cardSize.width * 0.72
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: width, maximum: width * 1.35), spacing: 22, alignment: .top)], alignment: .leading, spacing: 28) {
            ForEach(notes) { note in
                if let media = note.media {
                    pickable(CoverTile(note: note, media: media, store: store, actions: actions, selected: model.selected == note.id), note)
                }
            }
        }
    }

    /// Click to look at it on the right, double-click to open it as a sticky, right-click for everything else.
    private func pickable<Card: View>(_ card: Card, _ note: Note) -> some View {
        card
            .onTapGesture(count: 2) { actions.open(note.id) }
            .onTapGesture { withAnimation(.easeOut(duration: 0.18)) { model.selected = note.id } }
            .contextMenu { NoteMenu(note: note, store: store, actions: actions) }
    }

    /// Books / films grouped Reading → Want → Read (only the ones switched on).
    private func sections(_ notes: [Note]) -> some View {
        VStack(alignment: .leading, spacing: 30) {
            ForEach(Self.sectionOrder.filter(isShown), id: \.self) { status in
                let group = notes.filter { $0.media?.status == status }
                if !group.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(Media.shortLabel(status, for: mediaType)).font(.system(size: 17, weight: .medium, design: .serif))
                            Text("\(group.count)").font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(.tertiary)
                        }
                        coverGrid(group)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Puts each card in the shortest column so far (by a close guess at its height).
    private func masonry(_ notes: [Note], columns: Int, width: CGFloat) -> [[Note]] {
        var out = Array(repeating: [Note](), count: columns)
        var heights = Array(repeating: CGFloat(0), count: columns)
        for note in notes {
            let i = heights.firstIndex(of: heights.min() ?? 0) ?? 0
            out[i].append(note)
            heights[i] += Self.gap + cardHeight(note, width: width)
        }
        return out
    }

    private func cardHeight(_ note: Note, width: CGFloat) -> CGFloat {
        switch note.cardLook {
        case .cover: return width * 1.5 + 55
        case .picture(let name): return width / store.cardAspect(name) + (note.cardTitle.isEmpty ? 0 : 50)
        case .written(let name):
            let perLine = max(10, (width - 32) / 6.5)
            let lines = note.cardLines(name == nil ? 8 : 4).reduce(CGFloat(0)) { $0 + min(4, (CGFloat($1.text.count) / perLine).rounded(.up)) }
            return (name.map { width / max(1, store.cardAspect($0)) } ?? 0) + 56 + lines * 19
        }
    }

    /// Right-click on the empty part of the page: make something, or change how the page looks.
    @ViewBuilder private var pageMenu: some View {
        Button("New Note") { actions.newNote() }
        Menu("New") { newItems }
        Divider()
        if model.shelf != .diary {
            Picker("Sort By", selection: $sort) { ForEach(PadSort.allCases) { Text($0.label).tag($0) } }.pickerStyle(.menu)
        }
        Picker("Card Size", selection: $cardSize) { ForEach(CardSize.allCases) { Text($0.label).tag($0) } }.pickerStyle(.menu)
    }

    @ViewBuilder private var newItems: some View {
        Button("Diary Entry for Today") { actions.newDiary() }
        Button("Bucket List") { actions.newBucket() }
        Divider()
        Button("Book…") { model.searching = .book }
        Button("Movie…") { model.searching = .movie }
        Button("Show…") { model.searching = .show }
    }

    private var notes: [Note] {
        let q = model.query.trimmingCharacters(in: .whitespaces).lowercased()
        return store.notes
            .filter { model.shelf.holds($0) }
            .filter { !hasStatuses || model.tag != nil || isShown($0.media?.status ?? .want) }
            .filter { model.tag == nil || $0.allTags.contains(model.tag!) }
            .filter { q.isEmpty || $0.text.lowercased().contains(q) || ($0.media?.by?.lowercased().contains(q) ?? false)
                || $0.allTags.contains { $0.lowercased().contains(q) } }
            .sorted { a, b in
                if model.shelf == .diary { return (a.diary?.date ?? "") > (b.diary?.date ?? "") }
                switch sort {
                case .edited: return a.updatedAt > b.updatedAt
                case .created: return a.createdAt > b.createdAt
                case .title: return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
                case .color:
                    let order = NoteColor.allCases
                    let x = order.firstIndex(of: a.color) ?? 0, y = order.firstIndex(of: b.color) ?? 0
                    return x == y ? a.updatedAt > b.updatedAt : x < y
                }
            }
    }

    /// How many notes each shelf holds (one pass over the notes, not one per shelf).
    private var shelfCounts: [Shelf: Int] {
        var counts: [Shelf: Int] = [:]
        for note in store.notes { for shelf in Shelf.allCases where shelf.holds(note) { counts[shelf, default: 0] += 1 } }
        return counts
    }

    private var tags: [String] {
        var counts: [String: Int] = [:]
        for note in store.notes { for tag in note.tags { counts[tag, default: 0] += 1 } }
        return counts.sorted { $0.value > $1.value }.map(\.key)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 200)
                .background(Color.primary.opacity(0.035))
            Divider()
            VStack(spacing: 0) {
                toolbar
                if hasStatuses && model.tag == nil { statusChips }
                GeometryReader { geo in
                    ScrollView {
                        let shown = notes
                        Group {
                            if shown.isEmpty {
                                empty
                            } else if hasStatuses && model.tag == nil {
                                sections(shown)
                            } else {
                                grid(shown, width: geo.size.width - 56)
                            }
                        }
                        .padding(.horizontal, 28).padding(.top, 14).padding(.bottom, 40)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .top)
                        .background(Color.clear.contentShape(Rectangle()).onTapGesture(perform: deselect))
                    }
                    .contextMenu { pageMenu }
                }
            }
            .frame(minWidth: 380)
            if let id = model.selected, let note = store.note(id) {
                Divider()
                LibraryDetail(note: note, store: store, actions: actions, close: deselect)
                    .frame(width: 380)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .background(Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: 0x1B1A1D) : NSColor(hex: 0xF8F7F6) }))
        .background {
            // Esc closes the note on the right; ⌘F goes to the search line.
            Button("") { deselect() }.keyboardShortcut(.cancelAction).opacity(0)
            Button("") { searchFocused = true }.keyboardShortcut("f").opacity(0)
        }
        .onAppear { CoverRepair.run(store) }
        .sheet(item: Binding(get: { model.searching.map(SearchKind.init) }, set: { model.searching = $0?.kind })) { item in
            MediaSearchSheet(kind: item.kind, store: store) { id in
                model.searching = nil
                if let id { model.shelf = item.kind == .book ? .books : .screen; model.selected = id }
            }
        }
    }

    private func deselect() { withAnimation(.easeOut(duration: 0.18)) { model.selected = nil } }

    private struct SearchKind: Identifiable { let kind: Media.Kind; var id: String { kind.rawValue } }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text("Peel").font(.system(size: 22, weight: .heavy, design: .rounded)).padding(.horizontal, 10).padding(.top, 34).padding(.bottom, 10)
                let counts = shelfCounts
                ForEach(Shelf.allCases) { shelf in
                    let count = counts[shelf] ?? 0
                    sideRow(shelf.label, symbol: shelf.symbol, count: count, on: model.shelf == shelf && model.tag == nil) {
                        model.shelf = shelf; model.tag = nil
                    }
                }
                sideRow("Settings", symbol: "gearshape", count: 0, on: false) { actions.settings() }
                    .padding(.top, 6)
                if !tags.isEmpty {
                    Text("TAGS").font(.system(size: 10.5, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4)
                    let tagCounts = store.notes.reduce(into: [String: Int]()) { counts, note in note.tags.forEach { counts[$0, default: 0] += 1 } }
                    ForEach(tags, id: \.self) { tag in
                        sideRow(Tags.split(tag).name, emoji: Tags.emoji(tag), count: tagCounts[tag] ?? 0,
                                on: model.tag == tag) { model.shelf = .all; model.tag = tag }
                            .contextMenu { Button("Edit Tags…") { actions.editTags() } }
                    }
                }
            }
            .padding(8)
        }
    }

    private func sideRow(_ title: String, symbol: String? = nil, emoji: String? = nil, count: Int, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).frame(width: 18).foregroundStyle(on ? AnyShapeStyle(libraryHeart) : AnyShapeStyle(.secondary)) }
                if let emoji { Text(emoji == "#" ? "🏷" : emoji).frame(width: 18) }
                Text(title).lineLimit(1)
                Spacer()
                if count > 0 { Text("\(count)").foregroundStyle(.secondary) }
            }
            .font(.system(size: 13, weight: on ? .semibold : .medium, design: .rounded))
            .foregroundStyle(Color.primary.opacity(on ? 1 : 0.8))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(on ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// One big quiet search line says where you are and finds things; no bar of buttons.
    private var toolbar: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            let place = (model.tag.map { Tags.split($0).name } ?? model.shelf.label).lowercased()
            TextField("", text: $model.query, prompt: Text("Search \(place)…").italic())
                .textFieldStyle(.plain)
                .font(.system(size: 27, weight: .regular, design: .serif))
                .focused($searchFocused)
            if !model.query.isEmpty {
                Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .buttonStyle(.plain).help("Clear the search")
            }
            Menu {
                Button("Note") { actions.newNote() }
                newItems
            } label: {
                Image(systemName: "plus").font(.system(size: 15, weight: .semibold))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .fixedSize()
            .help("New note, diary entry, bucket list, or add a book / movie / show")
        }
        .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 14)
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text(["books": "📚", "screen": "🍿", "diary": "📔", "bucket": "🌠", "chords": "🎸", "recipes": "🍳", "videos": "🎬"][model.shelf.rawValue] ?? "🗒")
                .font(.system(size: 40))
            Text(emptyText).font(.system(size: 13, design: .rounded)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            switch model.shelf {
            case .books: Button("Add a Book…") { model.searching = .book }
            case .screen: HStack { Button("Add a Movie…") { model.searching = .movie }; Button("Add a Show…") { model.searching = .show } }
            case .diary: Button("Write Today's Entry") { actions.newDiary() }
            case .bucket: Button("Start a Bucket List") { actions.newBucket() }
            default: EmptyView()
            }
        }
        .frame(maxWidth: .infinity).padding(.top, 90)
    }

    private var emptyText: String {
        switch model.shelf {
        case .books: return "Books you want to read, are reading, or loved.\nOr share a Goodreads / Fable link with Peel."
        case .screen: return "Your watchlist. Search, or share an IMDb, Letterboxd, Trakt or Simkl link."
        case .chords: return "Clip a song from Ultimate Guitar and its chords land here."
        case .recipes: return "Notes tagged recipe."
        case .videos: return "Videos, Instagram photos, Pinterest pins and other posts you clip land here."
        default: return model.query.isEmpty ? "Nothing here yet." : "No notes match."
        }
    }
}

// MARK: - Cards

struct Stars: View {
    let rating: Double
    var size: CGFloat = 16
    var color: Color = .orange
    var onPick: ((Double) -> Void)? = nil

    var body: some View {
        HStack(spacing: size * 0.2) {
            ForEach(1...5, id: \.self) { i in
                let full = rating >= Double(i), half = !full && rating >= Double(i) - 0.5
                Image(systemName: full ? "star.fill" : (half ? "star.leadinghalf.filled" : "star"))
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(full || half ? color : Color.secondary.opacity(0.45))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // Tap a star for that many; tap it again for half a star less; once more to clear.
                        let value = Double(i)
                        onPick?(rating == value ? value - 0.5 : (rating == value - 0.5 ? 0 : value))
                    }
            }
        }
    }
}

// MARK: - The chosen note

struct LibraryDetail: View {
    let note: Note
    let store: Store
    let actions: LibraryActions
    var close: () -> Void = {}

    private var palette: Palette { Palette(color: note.color) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let media = note.media {
                    MediaHero(note: note, media: media, store: store)
                    KindPanel(label: Media.shortLabel(media.status, for: media.type), palette: palette) { mediaDetails(media) }
                }
                if note.playsVideo { EmbedCard(note: note, store: store).id(note.id) }
                if let diary = note.diary { KindPanel(label: "📔 Diary", palette: palette) { diaryHeader(diary) } }
                if note.media == nil, !note.playsVideo {
                    // A picture, or a photo post: its picture (and the rest of a carousel), no player.
                    let pictures = (note.image.map { [$0] } ?? []) + (note.embed?.images ?? []).filter { $0 != note.image }
                    if pictures.count == 1 {
                        AsyncPicture(store: store, name: pictures[0], contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else if pictures.count > 1 {
                        ScrollView(.horizontal, showsIndicators: true) {
                            HStack(spacing: 8) {
                                ForEach(pictures, id: \.self) { file in
                                    AsyncPicture(store: store, name: file, contentMode: .fit).frame(height: 260)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        }
                    }
                    if note.hasPlayer, let link = VideoPlayer.link(for: note) {
                        HStack { Spacer(); Link("Open in \(VideoPlayer.siteName(for: note)) ↗", destination: link) }
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                }
                if let chords = note.chords {
                    KindPanel(label: "🎸 Chords", palette: palette) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(chords.song ?? note.title).font(.system(size: 17, weight: .bold, design: .rounded))
                            if let line = [chords.artist, chords.key.map { "Key of " + $0 }, chords.capo.map { "capo " + $0 }].compactMap({ $0 }).joined(separator: " · ").nonEmpty {
                                Text(line).font(.system(size: 12, weight: .semibold, design: .rounded)).opacity(0.7)
                            }
                        }
                    }
                }
                if note.kind == "bucket" {
                    let count = note.checklistCount
                    KindPanel(label: "🪣 Bucket list", palette: palette) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(note.title).font(.system(size: 17, weight: .bold, design: .rounded))
                            Text("\(count.done) of \(count.all) done").font(.system(size: 12, weight: .semibold, design: .rounded)).opacity(0.7)
                            ProgressView(value: Double(count.done), total: Double(max(1, count.all))).tint(Color(nsColor: palette.pop))
                        }
                    }
                } else if note.media == nil, note.diary == nil, note.chords == nil, note.isRecipe {
                    KindPanel(label: "🍳 Recipe", palette: palette) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(note.title).font(.system(size: 17, weight: .bold, design: .rounded))
                            if let serves = Recipes.servesIn(note.text) {
                                Text("serves \(serves)").font(.system(size: 12, weight: .semibold, design: .rounded)).opacity(0.7)
                            }
                        }
                    }
                }
                if let embed = note.embed, embed.kind == "substack", let audio = embed.audio, let url = URL(string: audio) {
                    Link(destination: url) { Label("Listen to this essay", systemImage: "headphones") }
                }
                Text(note.media != nil ? "Your thoughts" : "")
                    .font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
                    .frame(height: note.media != nil ? nil : 0)
                LibraryEditor(noteID: note.id, store: store)
                    .frame(minHeight: 340)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: palette.theme == .glass ? (palette.isDark ? note.color.night : note.color.paper) : palette.background)))
                footer
            }
            .padding(18)
            .padding(.top, 26)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 2) {
                Menu { NoteMenu(note: note, store: store, actions: actions) } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More")
                Button(action: close) { Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Close (esc)")
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.top, 8).padding(.trailing, 12)
        }
    }

    /// The note's tags and colour, and the way out to the desktop.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !note.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(note.tags, id: \.self) { tag in
                            Text(Tags.label(tag)).font(.system(size: 11, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .foregroundStyle(Color(nsColor: Tags.hue(tag).text))
                                .background(Capsule().fill(Color(nsColor: Tags.hue(tag).background).opacity(0.85)))
                        }
                    }
                }
            }
            HStack(spacing: 2) {
                ForEach(NoteColor.allCases) { colour in
                    let swatch = Palette(color: colour)
                    Button { actions.setColour(note.id, colour) } label: {
                        Circle().fill(Color(nsColor: swatch.swatchFill))
                            .overlay(Circle().strokeBorder(Color(nsColor: swatch.swatchEdge), lineWidth: 1))
                            .frame(width: 16, height: 16)
                            .padding(3)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(note.color == colour ? 0.5 : 0), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain).help(colour.label)
                }
                Spacer()
                Button { actions.open(note.id) } label: { Label("Open as a Sticky", systemImage: "note.text") }.fixedSize()
            }
        }
        .padding(.top, 4)
    }

    /// Under the hero: status, dates, the blurb and the link.
    private func mediaDetails(_ media: Media) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            StatusPicker(note: note, media: media, store: store)
            if let dates = [media.startedAt.map { "Started " + $0 }, media.finishedAt.map { "Finished " + $0 }].compactMap({ $0 }).joined(separator: " · ").nonEmpty {
                Text(dates).font(.system(size: 11, design: .rounded)).opacity(0.65)
            }
            if let summary = media.summary {
                Text(summary).font(.system(size: 12, design: .rounded)).opacity(0.8).lineLimit(8)
            }
            if let link = media.link, let url = URL(string: link) {
                Link("Open on \(media.siteLabel ?? "the web") ↗", destination: url).font(.system(size: 12, weight: .semibold, design: .rounded))
            }
        }
    }

    private func diaryHeader(_ diary: Diary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Kinds.diaryHeading(diary.date)).font(.system(size: 18, weight: .bold, design: .rounded))
            HStack(spacing: 4) {
                ForEach(Diary.moods, id: \.self) { mood in
                    Button { store.update(note.id, touch: true) { $0.diary = Diary(date: diary.date, mood: diary.mood == mood ? nil : mood) } } label: {
                        Text(mood).font(.system(size: 18)).padding(3)
                            .background(Circle().fill(diary.mood == mood ? libraryHeart.opacity(0.25) : .clear))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Searching for books, movies and shows

struct MediaSearchSheet: View {
    let kind: Media.Kind
    let store: Store
    let done: (UUID?) -> Void
    @State private var query = ""
    @State private var hits: [MediaHit] = []
    @State private var busy = false
    @State private var adding: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add a \(kind.label.lowercased()) \(kind.emoji)").font(.system(size: 16, weight: .bold, design: .rounded))
            HStack {
                TextField(kind == .book ? "Title or author" : "Title", text: $query).textFieldStyle(.roundedBorder).onSubmit(run)
                Button("Search", action: run).keyboardShortcut(.defaultAction)
            }
            if busy { ProgressView().frame(maxWidth: .infinity) }
            List(hits) { hit in
                HStack(spacing: 10) {
                    AsyncImage(url: hit.coverURL) { $0.resizable().scaledToFill() } placeholder: { Color.primary.opacity(0.06) }
                        .frame(width: 36, height: 52).clipShape(RoundedRectangle(cornerRadius: 4))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hit.title).font(.system(size: 13, weight: .semibold, design: .rounded))
                        Text([hit.by, hit.year].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if adding == hit.id { ProgressView().controlSize(.small) } else {
                        Button("Add") { add(hit) }.disabled(adding != nil)
                    }
                }
            }
            .frame(minHeight: 300)
            HStack { Text(kind == .book ? "from Open Library" : "from Apple's catalogue").font(.system(size: 10)).foregroundStyle(.tertiary); Spacer(); Button("Cancel") { done(nil) } }
        }
        .padding(18)
        .frame(width: 460, height: 480)
    }

    private func run() {
        busy = true
        let q = query
        Task { @MainActor in
            hits = await MediaSearch.search(kind, q)
            busy = false
        }
    }

    private func add(_ hit: MediaHit) {
        adding = hit.id
        Task { @MainActor in
            let note = await MediaSearch.note(for: hit, store: store)
            store.upsert(note)
            adding = nil
            done(note.id)
        }
    }
}

// MARK: - Window

final class LibraryWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    let model = LibraryModel()
    let hosting: NSHostingView<LibraryView>

    init(app: AppDelegate) {
        var actions = LibraryActions(
            open: { [weak app] id in app?.openNote(id) },
            delete: { [weak app] id in app?.tossNote(id) },
            newNote: { [weak app] in app?.newNote() },
            newDiary: { [weak app] in
                guard let app else { return }
                let today = Kinds.day()
                // Today's page opens right here in the library, ready to write.
                if app.store.notes.first(where: { $0.diary?.date == today }) == nil { app.store.upsert(Kinds.diaryNote()) }
                app.library.model.shelf = .diary
                app.library.model.selected = app.store.notes.first(where: { $0.diary?.date == today })?.id
            },
            newBucket: { [weak app] in
                guard let app else { return }
                defer { app.library.model.shelf = .bucket }
                let note = Kinds.bucketNote()
                app.store.upsert(note)
                app.library.model.selected = note.id
            },
            settings: { [weak app] in app?.showSettings() },
            makeCard: { [weak app] id in
                guard let app, let old = app.store.note(id), let link = SpecialLinks.link(in: old) else { return }
                app.toast.show("reading that page…")
                Task { @MainActor in
                    guard var card = await SpecialLinks.note(for: link, store: app.store) else {
                        app.toast.show("couldn't read that page"); return
                    }
                    // Same note, now a card: keeps its place, tags and when it was made.
                    card.id = old.id
                    card.createdAt = old.createdAt
                    card.tags = old.tags
                    card.isOpen = old.isOpen
                    card.frame = old.frame
                    app.store.upsert(card)
                    app.toast.show("made a card ♡ \(card.title)")
                }
            }
        )
        actions.chooseCover = { [weak app] id in
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.image]
            guard let app, panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url),
                  let data = pictureData(from: image), let name = app.store.saveImage(data) else { return }
            app.store.update(id, touch: true) { note in var media = note.media; media?.cover = name; note.media = media }
        }
        actions.setColour = { [weak app] id, colour in app?.setColour(id, colour) }
        actions.toggleTag = { [weak app] id, tag in app?.tagActions(for: id).toggle(tag) }
        actions.editTags = { [weak app] in
            app?.pad.open()
            app?.pad.model.editingTags = true
        }
        actions.export = { [weak app] id, choice in
            guard let app, let note = app.store.note(id) else { return }
            switch choice {
            case .docs:
                if Exporter.copy([note], store: app.store) { app.toast.show("copied ♡ paste into Google Docs, Pages, Word or Notion") }
            case .googleDocs: Exporter.sendToGoogleDocs([note], app: app)
            case .markdown:
                Exporter.copyMarkdown([note])
                app.toast.show("copied as markdown")
            case .file(let format): Exporter.save([note], format: format, app: app)
            }
        }
        hosting = NSHostingView(rootView: LibraryView(store: app.store, settings: app.settings, model: model, actions: actions))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 680),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Peel"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 720, height: 420)
        window.contentView = hosting
        window.setFrameAutosaveName("PeelLibrary")
        if window.frame.origin == .zero { window.center() }
        super.init()
        window.delegate = self
        NotificationCenter.default.addObserver(forName: Settings.changed, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let next = NSAppearance(named: Settings.shared.darkNotes ? .darkAqua : .aqua)
            guard self.window.appearance?.name != next?.name else { return }
            if let view = self.window.contentView { crossfade(view, duration: 0.35) }
            self.window.appearance = next
        }
        if Stealth { window.alphaValue = 0 }
    }

    func show(shelf: Shelf? = nil) {
        if let shelf { model.shelf = shelf; model.tag = nil }
        // Follows Peel's own light / dark notes, not the Mac's.
        window.appearance = NSAppearance(named: Settings.shared.darkNotes ? .darkAqua : .aqua)
        if Stealth { window.orderFrontRegardless(); return }
        // A regular app while the window is open, so it gets a Dock icon and ⌘-Tab like Notes.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if !Stealth { NSApp.setActivationPolicy(.accessory) }
    }
}

// MARK: - Writing right in the library (the same editor as the stickies)

struct LibraryEditor: NSViewRepresentable {
    let noteID: UUID
    let store: Store

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var noteID: UUID
        let store: Store
        weak var textView: NoteTextView?
        var palette = Palette(color: .butter)
        init(noteID: UUID, store: Store) { self.noteID = noteID; self.store = store }

        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange, changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters), textView?.hasMarkedText() != true else { return }
            Styler.apply(to: textStorage, palette: palette)
        }

        func textDidChange(_ notification: Notification) {
            guard let text = textView?.string else { return }
            store.update(noteID, touch: true) { $0.text = text }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(noteID: noteID, store: store) }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layout = NoteLayoutManager()
        storage.addLayoutManager(layout)
        let container = WideTextContainer(size: NSSize(width: 280, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        let textView = NoteTextView(frame: NSRect(x: 0, y: 0, width: 280, height: 400), textContainer: container)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [NSView.AutoresizingMask.width]
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.usesFindBar = true
        storage.delegate = context.coordinator
        textView.delegate = context.coordinator
        context.coordinator.textView = textView
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = textView
        load(into: textView, coordinator: context.coordinator, width: 280)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        let switched = context.coordinator.noteID != noteID
        context.coordinator.noteID = noteID
        // Changes from elsewhere (the sticky, the phone) show up here unless you're typing in it right now.
        let typing = textView.window?.firstResponder === textView
        if switched || (!typing && textView.string != store.note(noteID)?.text) {
            load(into: textView, coordinator: context.coordinator, width: max(120, scroll.contentSize.width))
        }
    }

    private func load(into textView: NoteTextView, coordinator: Coordinator, width: CGFloat) {
        guard let note = store.note(noteID), let storage = textView.textStorage,
              let layout = textView.layoutManager as? NoteLayoutManager else { return }
        var palette = Palette(color: note.color)
        palette.layout = note.layout
        palette.chordSheet = note.kind == "chords"
        palette.contentWidth = max(100, width - 20)
        palette.image = { [weak store] file in store?.cachedImage(file) }
        palette.imageSize = { [weak store] file in store?.pictureSize(file) }
        coordinator.palette = palette
        layout.palette = palette
        textView.stampsTicks = note.kind == "bucket"
        textView.insertionPointColor = palette.pop
        textView.selectedTextAttributes = [.backgroundColor: palette.selection]
        textView.appearance = palette.appearance
        storage.beginEditing()
        storage.setAttributedString(NSAttributedString(string: note.text))
        Styler.apply(to: storage, palette: palette)
        storage.endEditing()
        // Wide tables scroll sideways here too; everything else still wraps at the edge.
        if let container = textView.textContainer as? WideTextContainer {
            let visible = max(100, width - textView.textContainerInset.width * 2)
            let needed = Styler.widestTable + container.lineFragmentPadding * 2
            if needed > visible + 1 {
                container.widthTracksTextView = false
                container.visibleWidth = visible
                container.size = NSSize(width: needed, height: CGFloat.greatestFiniteMagnitude)
                textView.isHorizontallyResizable = true
                textView.autoresizingMask = []
                textView.setFrameSize(NSSize(width: needed + textView.textContainerInset.width * 2, height: textView.frame.height))
                textView.enclosingScrollView?.hasHorizontalScroller = true
            } else {
                container.visibleWidth = nil
                textView.isHorizontallyResizable = false
                textView.autoresizingMask = [NSView.AutoresizingMask.width]
                container.widthTracksTextView = true
                textView.enclosingScrollView?.hasHorizontalScroller = false
            }
            layout.invalidateLayout(forCharacterRange: NSRange(location: 0, length: storage.length), actualCharacterRange: nil)
        }
        textView.needsDisplay = true
    }
}


// MARK: - Kind labels and header panels (the same look as the phone)

extension Note {
    /// Ticked and total checkboxes.
    var checklistCount: (done: Int, all: Int) {
        var done = 0, all = 0
        for line in text.split(whereSeparator: \.isNewline) {
            if line.contains("☑") { done += 1; all += 1 } else if line.contains("☐") { all += 1 }
        }
        return (done, all)
    }

    /// One small label for list rows: "🍳 Recipe · serves 4", "📚 Reading", "🪣 3 of 7 done",
    /// "📔 Wednesday, 3 December · 😊", "🎸 Key of G". Nil for ordinary notes.
    var kindLabel: String? {
        if let media { return "\(media.type.emoji) " + Media.shortLabel(media.status, for: media.type) }
        if let diary { return "📔 " + Kinds.diaryHeading(diary.date) + (diary.mood.map { "\u{00A0}" + $0 } ?? "") }
        if kind == "chords" {
            let info = chords
            return "🎸 " + (info?.key.map { "Key of " + $0 } ?? "Chords") + (info?.capo.map { " · capo " + $0 } ?? "")
        }
        if kind == "bucket" { let c = checklistCount; return "🪣 \(c.done) of \(c.all) done" }
        if isRecipe { return "🍳 Recipe" + (Recipes.servesIn(text).map { " · serves \($0)" } ?? "") }
        return nil
    }
}

/// The one header style for recipes, books, films, diary entries, lists and chord sheets:
/// a soft panel in the note's colour (a step deeper), with a small bold label in the accent colour.
struct KindPanel<Content: View>: View {
    let label: String
    let palette: Palette
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Color(nsColor: palette.isDark ? palette.pop : palette.color.deep))
            content()
        }
        .foregroundStyle(Color(nsColor: palette.ink))
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(nsColor: palette.panel)))
    }
}
