import AppKit
import SwiftUI

/*
 * The library's cards. Pictures are the interface: a photo post, pin or cover is shown whole, at its own shape,
 * with nothing on top of it but a tiny badge; its words sit quietly underneath. Written notes stay little sheets
 * of their own colour. Everything you can do to a note is in one menu, the same wherever you right-click.
 */

// MARK: - Pictures at card size

/// Card-sized copies of pictures (sharp on Retina, a fraction of the memory), made off the main thread.
enum CardPictures {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 160 * 1024 * 1024
        return cache
    }()

    static func ready(_ name: String) -> NSImage? { cache.object(forKey: name as NSString) }

    static func load(_ name: String, store: Store) async -> NSImage? {
        if let ready = ready(name) { return ready }
        let url = store.imageURL(name)
        let small = await Task.detached(priority: .userInitiated) { shrink(url) }.value
        guard let small else { return nil }
        let image = NSImage(cgImage: small, size: NSSize(width: small.width, height: small.height))
        cache.setObject(image, forKey: name as NSString, cost: small.bytesPerRow * small.height)
        return image
    }

    private static func shrink(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 900,
        ] as CFDictionary)
    }
}

/// A picture that fills exactly the space it's given. (A plain scaled-to-fill image reports its own, larger size,
/// which is how wide covers used to spill over the sidebar.)
struct CardPicture<Placeholder: View>: View {
    let store: Store
    let name: String
    var contentMode: ContentMode = .fill
    let placeholder: Placeholder
    @State private var image: NSImage?

    init(store: Store, name: String, contentMode: ContentMode = .fill, @ViewBuilder placeholder: () -> Placeholder) {
        self.store = store; self.name = name; self.contentMode = contentMode; self.placeholder = placeholder()
        _image = State(initialValue: CardPictures.ready(name))
    }

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: contentMode)
                        .allowsHitTesting(false).transition(.opacity)
                } else {
                    placeholder
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: name) { await load() }
            .onReceive(NotificationCenter.default.publisher(for: Store.pictureReady)) { note in
                guard (note.object as? String) == name, image == nil else { return }
                Task { await load() }
            }
    }

    private func load() async {
        if let ready = CardPictures.ready(name) { image = ready; return }
        let loaded = await CardPictures.load(name, store: store)
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) { image = loaded }
    }
}

extension CardPicture where Placeholder == Color {
    init(store: Store, name: String, contentMode: ContentMode = .fill) {
        self.init(store: store, name: name, contentMode: contentMode) { Color.primary.opacity(0.05) }
    }
}

// MARK: - What a card shows

enum CardLook: Equatable {
    /// A book, film or show: its cover.
    case cover
    /// Mostly a picture: a post, pin, screenshot or photo, with its words underneath.
    case picture(String)
    /// Something you wrote (with its picture along the top, if it has one).
    case written(String?)
}

struct CardLine: Identifiable {
    let id: Int
    let text: String
    /// Ticked or not, for checklist lines.
    let done: Bool?
}

extension Note {
    var cardLook: CardLook {
        if media != nil { return .cover }
        guard let picture = image ?? embed?.images.first else { return .written(nil) }
        let special = kind != nil || isRecipe || embed?.kind == "substack" || text.contains("☐") || text.contains("☑")
        if !special, isPost || hasPlayer || bodyLines.count < 160 { return .picture(picture) }
        return .written(picture)
    }

    /// The title without the words sites add to theirs ("Ana on Instagram: “sunday…”", "Sofa ideas | Pinterest").
    var cardTitle: String {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "" }
        var s = title
        if let r = s.range(of: #"^.{1,60}? on Instagram: ["“]?"#, options: .regularExpression) {
            let caption = s[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " \"“”"))
            if !caption.isEmpty { s = caption }
        }
        return s.replacingOccurrences(of: #"\s*[|·•-]\s*(Pinterest|Instagram|TikTok|YouTube|X)\s*$"#, with: "", options: .regularExpression)
    }

    /// The first lines after the title, with their checkboxes.
    func cardLines(_ limit: Int) -> [CardLine] {
        var lines: [CardLine] = []
        var seenTitle = false
        for raw in text.split(whereSeparator: \.isNewline) {
            let plain = Note.plain(raw)
            guard !plain.isEmpty else { continue }
            if !seenTitle { seenTitle = true; continue }
            let start = raw.drop { $0 == "\t" || $0 == " " }
            lines.append(CardLine(id: lines.count, text: plain, done: start.hasPrefix("☑") ? true : (start.hasPrefix("☐") ? false : nil)))
            if lines.count == limit { break }
        }
        return lines
    }
}

extension Store {
    /// Width ÷ height for a picture on a card: its own shape, within reason.
    func cardAspect(_ name: String) -> CGFloat {
        guard let size = pictureSize(name), size.height > 0 else { return 0.8 }
        return min(max(size.width / size.height, 0.5), 2)
    }
}

// MARK: - The card

struct LibraryCard: View {
    let note: Note
    let store: Store
    let actions: LibraryActions
    let selected: Bool
    @State private var hovering = false

    private var palette: Palette { Palette(color: note.color) }

    var body: some View {
        Group {
            switch note.cardLook {
            case .cover: if let media = note.media { CoverTile(note: note, media: media, store: store, actions: actions, selected: selected) }
            case .picture(let name): picture(name)
            case .written(let name): written(name)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.78), value: hovering)
        .onHover { hovering = $0 }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(note.title)
    }

    private func picture(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardPicture(store: store, name: name)
                .aspectRatio(store.cardAspect(name), contentMode: .fit)
                .modifier(CardFrame(radius: 12, selected: selected, hovering: hovering))
                .overlay(alignment: .bottomLeading) { badge.padding(9) }
                .overlay(alignment: .topTrailing) { CardMenuButton(note: note, store: store, actions: actions, visible: hovering) }
            if !note.cardTitle.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.cardTitle).font(.system(size: 12.5, weight: .medium, design: .rounded)).lineLimit(2)
                    if note.webLink != nil {
                        Text(note.webSiteName).font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(.horizontal, 3)
            }
        }
    }

    /// Only what the picture can't say by itself: it plays, or there are more photos behind it.
    @ViewBuilder private var badge: some View {
        let photos = Set([note.image].compactMap { $0 } + (note.embed?.images ?? [])).count
        if note.playsVideo {
            Image(systemName: "play.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(.black.opacity(0.45), in: Circle())
        } else if photos > 1 {
            HStack(spacing: 4) { Image(systemName: "square.on.square"); Text("\(photos)") }
                .font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(.white)
                .padding(.horizontal, 8).frame(height: 22).background(.black.opacity(0.45), in: Capsule())
        }
    }

    private func written(_ name: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let name { CardPicture(store: store, name: name).aspectRatio(max(1, store.cardAspect(name)), contentMode: .fit) }
            VStack(alignment: .leading, spacing: 7) {
                if let label = note.kindLabel {
                    Text(label).font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(nsColor: palette.isDark ? palette.pop : palette.color.deep)).lineLimit(2)
                }
                // A diary entry's label already says the date its title would repeat.
                if note.diary.map({ Kinds.diaryHeading($0.date) }) != note.title {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if let icon = note.icon, note.diary == nil { Text(icon) }
                        Text(note.cardTitle.isEmpty ? note.title : note.cardTitle).lineLimit(3)
                    }
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                }
                let lines = note.cardLines(name == nil ? 8 : 4)
                if !lines.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(lines) { line in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if let done = line.done {
                                    Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 10.5))
                                        .foregroundStyle(Color(nsColor: palette.pop))
                                }
                                Text(line.text).strikethrough(line.done == true).lineLimit(line.done == nil ? 4 : 2)
                                    .opacity(line.done == true ? 0.5 : 0.78)
                            }
                        }
                    }
                    .font(.system(size: 12, design: note.kind == "chords" ? .monospaced : .rounded))
                    .lineSpacing(2)
                }
                if let host = note.sourceHost {
                    Text(host).font(.system(size: 11, design: .rounded)).opacity(0.45).lineLimit(1).padding(.top, 2)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color(nsColor: palette.ink))
        .background(Color(nsColor: palette.theme == .glass ? (palette.isDark ? note.color.night : note.color.paper) : palette.background))
        .overlay(alignment: .leading) {
            if palette.theme == .serious { Rectangle().fill(Color(nsColor: palette.line)).frame(width: 3) }
        }
        .modifier(CardFrame(radius: 12, selected: selected, hovering: hovering))
        .overlay(alignment: .top) {
            if palette.isCute {
                Rectangle().fill(Color(nsColor: note.color.edge).opacity(0.75)).frame(width: 46, height: 12)
                    .rotationEffect(.degrees(-3)).offset(y: -5)
            }
        }
        .overlay(alignment: .topTrailing) { CardMenuButton(note: note, store: store, actions: actions, visible: hovering) }
    }
}

/// Rounded corners, a hairline, a soft shadow that lifts under the pointer, and the ring around the chosen card.
struct CardFrame: ViewModifier {
    var radius: CGFloat
    let selected: Bool
    let hovering: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
            .shadow(color: .black.opacity(hovering ? 0.2 : 0.08), radius: hovering ? 14 : 5, y: hovering ? 7 : 2)
            .overlay(RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                .strokeBorder(selected ? Color(nsColor: NoteColor.heart) : .clear, lineWidth: 2).padding(-3))
            .offset(y: hovering ? -2 : 0)
    }
}

/// ⋯ in a card's corner while the pointer is over it: the right-click menu, for when you don't think to right-click.
struct CardMenuButton: View {
    let note: Note
    let store: Store
    let actions: LibraryActions
    let visible: Bool

    var body: some View {
        Menu { NoteMenu(note: note, store: store, actions: actions) } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .frame(width: 28, height: 28)
        .background(.black.opacity(0.45), in: Circle())
        .padding(8)
        // Hidden rather than removed, so the menu stays put when the pointer moves onto it.
        .opacity(visible ? 1 : 0)
        .help("More")
        .accessibilityLabel("More for \(note.title)")
    }
}

// MARK: - The menu

enum ExportChoice { case docs, googleDocs, markdown, file(Exporter.FileFormat) }

/// Right-click on a note, anywhere in the library. What you need most comes first, only things that apply to this
/// note are listed, there are three groups at most, and Delete is on its own at the bottom.
struct NoteMenu: View {
    let note: Note
    let store: Store
    let actions: LibraryActions

    var body: some View {
        Group {
            Button { actions.open(note.id) } label: { Label("Open as a Sticky", systemImage: "note.text") }
            if let link = note.webLink {
                Button { NSWorkspace.shared.open(link) } label: { Label("Open in \(note.webSiteName)", systemImage: "safari") }
            }
            shareMenu
            Divider()
            if let media = note.media {
                Picker(selection: Binding(get: { media.status }, set: { status in
                    store.update(note.id, touch: true) { $0.media = media.moved(to: status) }
                })) {
                    ForEach([Media.Status.want, .doing, .done], id: \.self) { Text(Media.shortLabel($0, for: media.type)).tag($0) }
                } label: { Label("Shelf", systemImage: "books.vertical") }
                .pickerStyle(.menu)
                Picker(selection: Binding(get: { Int((media.rating ?? 0).rounded()) }, set: { stars in
                    store.update(note.id, touch: true) { n in var m = n.media; m?.rating = stars > 0 ? Double(stars) : nil; n.media = m }
                })) {
                    ForEach([5, 4, 3, 2, 1], id: \.self) { Text(String(repeating: "★", count: $0)).tag($0) }
                    Text("No Rating").tag(0)
                } label: { Label("Rating", systemImage: "star") }
                .pickerStyle(.menu)
                Button { actions.chooseCover(note.id) } label: { Label("Choose Cover…", systemImage: "photo") }
            } else if note.kind == nil, SpecialLinks.link(in: note) != nil {
                Button { actions.makeCard(note.id) } label: { Label("Turn into a Card", systemImage: "wand.and.stars") }
            }
            NoteColourPicker(note: note, setColour: actions.setColour)
            NoteTagsMenu(note: note, toggleTag: actions.toggleTag)
            Divider()
            Button(role: .destructive) { actions.delete(note.id) } label: { Label("Delete", systemImage: "trash") }
        }
        .labelStyle(.titleAndIcon)
    }

    private var shareMenu: some View {
        Menu {
            if let link = note.webLink {
                Button("Copy Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link.absoluteString, forType: .string)
                }
            }
            if let picture = note.media?.cover ?? note.image {
                Button("Copy Picture") {
                    guard let image = store.image(picture) else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([image])
                }
            }
            Button("Copy for Docs") { actions.export(note.id, .docs) }
            Button("Copy as Markdown") { actions.export(note.id, .markdown) }
            Divider()
            Button("Open in Google Docs") { actions.export(note.id, .googleDocs) }
            ForEach(Exporter.FileFormat.allCases, id: \.self) { format in
                Button("Save as \(format.label)…") { actions.export(note.id, .file(format)) }
            }
        } label: { Label("Copy & Share", systemImage: "square.and.arrow.up") }
    }
}

struct NoteColourPicker: View {
    let note: Note
    let setColour: (UUID, NoteColor) -> Void

    var body: some View {
        Picker(selection: Binding(get: { note.color }, set: { setColour(note.id, $0) })) {
            ForEach(NoteColor.allCases) { colour in
                Label { Text(colour.label) } icon: { Image(nsImage: swatch(colour)) }.tag(colour)
            }
        } label: { Label("Colour", systemImage: "paintpalette") }
        .pickerStyle(.menu)
    }
}

/// Tick tags on and off without opening the note.
struct NoteTagsMenu: View {
    let note: Note
    let toggleTag: (UUID, String) -> Void

    var body: some View {
        let library = Settings.shared.tagLibrary.map(\.name)
        if !library.isEmpty {
            Menu {
                ForEach(library, id: \.self) { tag in
                    Toggle(Tags.label(tag), isOn: Binding(get: { note.tags.contains(tag) }, set: { _ in toggleTag(note.id, tag) }))
                }
            } label: { Label("Tags", systemImage: "tag") }
        }
    }
}
