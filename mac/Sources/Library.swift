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
}

struct LibraryView: View {
    @ObservedObject var store: Store
    @ObservedObject var settings: Settings
    @ObservedObject var model: LibraryModel
    let actions: LibraryActions
    /// Which of Reading / Want / Read show on the Books and Movies & Shows shelves (all on unless switched off).
    @AppStorage("library.hiddenStatuses.books") private var hiddenBooks = ""
    @AppStorage("library.hiddenStatuses.screen") private var hiddenScreen = ""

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
                    HStack(spacing: 4) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 11, weight: .semibold))
                        Text(Media.shortLabel(status, for: mediaType))
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(on ? Color.white : .primary.opacity(0.7))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(on ? libraryHeart : Color.primary.opacity(0.06)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.bottom, 8)
    }

    @ViewBuilder private func grid(_ notes: [Note], width: CGFloat) -> some View {
        // Masonry, like the phone: cards stack in columns with no gaps under the short ones.
        let columns = max(1, Int((width - 32 + 14) / 214))
        HStack(alignment: .top, spacing: 14) {
            ForEach(Array(masonry(notes, columns: columns).enumerated()), id: \.offset) { _, column in
                LazyVStack(spacing: 14) {
                    ForEach(column) { note in card(note) }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }

    /// Books and films as a gallery of covers.
    private func coverGrid(_ notes: [Note]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 138, maximum: 180), spacing: 20, alignment: .top)], alignment: .leading, spacing: 24) {
            ForEach(notes) { note in
                if let media = note.media {
                    CoverTile(note: note, media: media, store: store, selected: model.selected == note.id)
                        .onTapGesture(count: 2) { actions.open(note.id) }
                        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { model.selected = note.id } }
                        .contextMenu {
                            Button("Open as a Sticky") { actions.open(note.id) }
                            Button("Delete", role: .destructive) { actions.delete(note.id) }
                        }
                }
            }
        }
    }

    /// Books / films grouped Reading → Want → Read (only the ones switched on).
    @ViewBuilder private func sections(_ notes: [Note], width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Self.sectionOrder.filter(isShown), id: \.self) { status in
                let group = notes.filter { $0.media?.status == status }
                if !group.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Text(Media.shortLabel(status, for: mediaType)).font(.system(size: 14, weight: .bold, design: .rounded))
                            Text("\(group.count)").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                        }
                        coverGrid(group)
                    }
                }
            }
        }
    }


    /// Puts each card in the shortest column so far (by a rough guess at its height).
    private func masonry(_ notes: [Note], columns: Int) -> [[Note]] {
        var out = Array(repeating: [Note](), count: columns)
        var heights = Array(repeating: CGFloat(0), count: columns)
        for note in notes {
            let i = heights.firstIndex(of: heights.min() ?? 0) ?? 0
            out[i].append(note)
            var h: CGFloat = 90
            if note.media?.cover != nil { h += 220 } else if note.image != nil { h += 130 }
            if note.media == nil { h += CGFloat(min(6, note.bodyLines.components(separatedBy: "\n").count + note.bodyLines.count / 40)) * 16 }
            heights[i] += h
        }
        return out
    }

    private func card(_ note: Note) -> some View {
        LibraryCard(note: note, store: store, selected: model.selected == note.id)
            .onTapGesture(count: 2) { actions.open(note.id) }
            .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { model.selected = note.id } }
            .contextMenu {
                Button("Open as a Sticky") { actions.open(note.id) }
                if note.media == nil, note.kind == nil, SpecialLinks.link(in: note) != nil {
                    Button("Turn into a Card") { actions.makeCard(note.id) }
                }
                Button("Delete", role: .destructive) { actions.delete(note.id) }
            }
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
                return a.updatedAt > b.updatedAt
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
                        if shown.isEmpty {
                            empty
                        } else if hasStatuses && model.tag == nil {
                            sections(shown, width: geo.size.width).padding(16)
                        } else {
                            grid(shown, width: geo.size.width).padding(16)
                        }
                    }
                }
            }
            .frame(minWidth: 380)
            if let id = model.selected, let note = store.note(id) {
                Divider()
                LibraryDetail(note: note, store: store, actions: actions)
                    .frame(width: 360)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onAppear { CoverRepair.run(store) }
        .sheet(item: Binding(get: { model.searching.map(SearchKind.init) }, set: { model.searching = $0?.kind })) { item in
            MediaSearchSheet(kind: item.kind, store: store) { id in
                model.searching = nil
                if let id { model.shelf = item.kind == .book ? .books : .screen; model.selected = id }
            }
        }
    }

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
                    }
                }
            }
            .padding(8)
        }
    }

    private func sideRow(_ title: String, symbol: String? = nil, emoji: String? = nil, count: Int, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).frame(width: 18).foregroundStyle(on ? Color.white : libraryHeart) }
                if let emoji { Text(emoji == "#" ? "🏷" : emoji).frame(width: 18) }
                Text(title).lineLimit(1)
                Spacer()
                if count > 0 { Text("\(count)").foregroundStyle(on ? Color.white.opacity(0.8) : .secondary) }
            }
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(on ? Color.white : .primary)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? libraryHeart : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Text(model.tag.map { Tags.split($0).name } ?? model.shelf.label)
                .font(.system(size: 20, weight: .bold, design: .rounded))
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $model.query).textFieldStyle(.plain)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .frame(width: 200)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            Menu {
                Button("New Note") { actions.newNote() }
                Button("Diary Entry for Today") { actions.newDiary() }
                Button("Bucket List") { actions.newBucket() }
                Divider()
                Button("Add a Book…") { model.searching = .book }
                Button("Add a Movie…") { model.searching = .movie }
                Button("Add a Show…") { model.searching = .show }
            } label: {
                Image(systemName: "plus").font(.system(size: 13, weight: .bold))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("New note, diary entry, bucket list, or add a book / movie / show")
        }
        .padding(.horizontal, 16).padding(.top, 30).padding(.bottom, 10)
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
        case .videos: return "YouTube, Instagram, TikTok, Pinterest and X clips."
        default: return model.query.isEmpty ? "Nothing here yet." : "No notes match."
        }
    }
}

// MARK: - Cards

struct LibraryCard: View {
    let note: Note
    let store: Store
    let selected: Bool
    @State private var hovering = false

    private var palette: Palette { Palette(color: note.color) }
    private var picture: NSImage? {
        (note.media?.cover ?? note.image).flatMap { store.thumbnail($0) ?? store.cachedImage($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let picture {
                Image(nsImage: picture).resizable().scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: note.media != nil ? 210 : 120)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(note.media != nil ? 0.18 : 0), radius: 4, y: 2)
            }
            // One small label saying what kind of note this is (same as the phone's list rows).
            if let label = note.kindLabel {
                Text(label).font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(nsColor: palette.isDark ? palette.pop : palette.color.deep)).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let icon = note.icon, note.diary == nil { Text(icon) }
                Text(note.title).font(.system(size: 14, weight: .bold, design: .rounded)).lineLimit(2)
            }
            if let media = note.media {
                if let line = [media.by, media.year].compactMap({ $0 }).joined(separator: " · ").nonEmpty {
                    Text(line).font(.system(size: 11.5, design: .rounded)).opacity(0.6).lineLimit(1)
                }
                if let rating = media.rating, rating > 0 { Stars(rating: rating, size: 10, color: Color(nsColor: palette.pop)) }
            } else if !note.bodyLines.isEmpty {
                Text(note.bodyLines).font(.system(size: 11.5, design: note.kind == "chords" ? .monospaced : .rounded))
                    .opacity(0.7).lineLimit(picture == nil ? 6 : 2)
            }
            HStack(spacing: 4) {
                if let host = note.sourceHost { Text("🌐 " + host).lineLimit(1) }
                Spacer(minLength: 0)
                Text(note.updatedAt, style: .date)
            }
            .font(.system(size: 10, design: .rounded)).opacity(0.45)
        }
        .foregroundStyle(Color(nsColor: palette.ink))
        .padding(12)
        .background(cardBackground)
        .overlay(alignment: .leading) {
            if palette.theme == .serious { Rectangle().fill(Color(nsColor: palette.line)).frame(width: 3).padding(.vertical, 1) }
        }
        .clipShape(RoundedRectangle(cornerRadius: palette.theme == .serious ? 10 : 12, style: .continuous))
        .overlay(alignment: .top) {
            if palette.isCute {
                Rectangle().fill(Color(nsColor: note.color.edge).opacity(0.75)).frame(width: 46, height: 12)
                    .rotationEffect(.degrees(-3)).offset(y: -5)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(selected ? libraryHeart : Color.black.opacity(palette.theme == .serious ? 0.08 : 0), lineWidth: selected ? 2 : 1))
        .rotationEffect(.degrees(palette.isCute ? (Double(abs(note.id.hashValue % 5)) - 2) * 0.5 : 0))
        .scaleEffect(hovering ? 1.02 : 1)
        .shadow(color: .black.opacity(hovering ? 0.14 : 0.07), radius: hovering ? 8 : 3, y: 2)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
        .onHover { hovering = $0 }
    }

    @ViewBuilder private var cardBackground: some View {
        if palette.theme == .glass {
            Color(nsColor: palette.isDark ? Palette.jewel(note.color, brightness: 0.26) : note.color.paper).opacity(palette.isDark ? 0.9 : 0.6)
        } else {
            Color(nsColor: palette.background)
        }
    }
}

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
                HStack {
                    Button { actions.open(note.id) } label: { Label("Open as a Sticky", systemImage: "note.text") }
                    Spacer()
                    Button(role: .destructive) { actions.delete(note.id) } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                }
                .padding(.top, 6)
            }
            .padding(16)
            .padding(.top, 22)
        }
    }

    private var preview: String {
        note.text.components(separatedBy: "\n").dropFirst(note.media != nil || note.diary != nil ? 1 : 0)
            .map { InlineImage.parse($0.trimmingCharacters(in: .whitespaces)) != nil ? "🖼" : $0 }
            .joined(separator: "\n")
            .replacingOccurrences(of: #"\*\*|__|~~|==|`"#, with: "", options: .regularExpression)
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
        let actions = LibraryActions(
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
        hosting = NSHostingView(rootView: LibraryView(store: app.store, settings: app.settings, model: model, actions: actions))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 680),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Peel"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 640, height: 420)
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
        if let diary { return "📔 " + Kinds.diaryHeading(diary.date) + (diary.mood.map { " · " + $0 } ?? "") }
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
