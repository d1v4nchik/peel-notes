import AppKit
import AVKit
import SwiftUI
import WebKit

// MARK: - Playing videos and posts in place

/// Builds the player for a note's video or post: YouTube, Instagram, TikTok, Pinterest and X play in a small
/// web player; videos from the phone play with the Mac's own player. Used by sticky notes and the library.
enum VideoPlayer {
    /// Address to open the video or post on its own site.
    static func link(for note: Note) -> URL? {
        (note.video.map { "https://www.youtube.com/watch?v=\($0)" } ?? note.embed?.url).flatMap(URL.init(string:))
    }

    static func siteName(for note: Note) -> String {
        note.video != nil ? "YouTube" : note.embed?.siteName ?? "Browser"
    }

    static func youTubeID(for note: Note) -> String? {
        note.video ?? note.embed.flatMap { $0.kind == "youtube" ? YouTube.videoID(from: $0.url ?? "") : nil }
    }

    /// Nil if there's nothing to play (or the phone's video file hasn't arrived yet: `missingFile` is then true).
    static func makeView(for note: Note, store: Store, missingFile: inout Bool) -> NSView? {
        missingFile = false
        if let embed = note.embed, embed.kind == "video", let file = embed.file {
            let url = store.imageURL(file)
            guard FileManager.default.fileExists(atPath: url.path) else { missingFile = true; return nil }
            let view = AVPlayerView()
            view.player = AVPlayer(url: url)
            view.controlsStyle = .floating
            view.videoGravity = .resizeAspect
            view.player?.play()
            return view
        }
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        if #available(macOS 12.3, *) { configuration.preferences.isElementFullscreenEnabled = true }
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.setValue(false, forKey: "drawsBackground")
        if let video = youTubeID(for: note) {
            let html = """
            <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
            <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style></head>
            <body><iframe src="https://www.youtube.com/embed/\(video)?playsinline=1&autoplay=1&rel=0&modestbranding=1"
            allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen
            referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
            """
            // YouTube refuses to play (error 153) unless it knows which site the player is on.
            web.loadHTMLString(html, baseURL: URL(string: "https://peel.local/"))
            return web
        }
        if let url = note.embed?.playerURL {
            web.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
            web.load(URLRequest(url: url))
            return web
        }
        return nil
    }

    /// Stops sound and network for good (the note closed, or the player scrolled away).
    static func tearDown(_ view: NSView?) {
        if let player = view as? AVPlayerView { player.player?.pause(); player.player = nil }
        if let web = view as? WKWebView {
            web.stopLoading()
            web.loadHTMLString("", baseURL: nil)
        }
        view?.removeFromSuperview()
    }
}

/// A ▶ that works on the first click, even when the note isn't the front window.
final class PlayButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// The player inside SwiftUI (the library's detail pane).
struct VideoPlayerView: NSViewRepresentable {
    let note: Note
    let store: Store

    func makeNSView(context: Context) -> NSView {
        let box = NSView()
        var missing = false
        if let player = VideoPlayer.makeView(for: note, store: store, missingFile: &missing) {
            player.frame = box.bounds
            player.autoresizingMask = [.width, .height]
            box.addSubview(player)
        }
        return box
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {
        nsView.subviews.forEach(VideoPlayer.tearDown)
    }
}

/// A note's video or post in the library: its still with a ▶; click to play right there, at the same size.
struct EmbedCard: View {
    let note: Note
    let store: Store
    @State private var playing = false

    private var tall: Bool { note.video == nil && note.embed?.kind != "video" && note.embed?.kind != "youtube" }
    /// Photo posts show their picture at its own shape; videos get a 16:9 or 9:16 frame.
    private var aspect: CGFloat {
        if note.playsVideo || playing { return tall ? 9.0 / 16 : 16.0 / 9 }
        guard let still = note.image, let size = store.pictureSize(still), size.height > 0 else { return 4.0 / 5 }
        return size.width / size.height
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear.aspectRatio(aspect, contentMode: .fit).overlay { ZStack {
                if playing {
                    VideoPlayerView(note: note, store: store)
                } else {
                    Group {
                        if let still = note.image { AsyncPicture(store: store, name: still, contentMode: .fill).allowsHitTesting(false) }
                        else { Color.black.opacity(0.85) }
                    }
                    if note.playsVideo { Button {
                        if note.embed?.kind == "video", let file = note.embed?.file,
                           !FileManager.default.fileExists(atPath: store.imageURL(file).path) { return }
                        playing = true
                    } label: {
                        Image(systemName: "play.circle.fill").font(.system(size: 52)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.35), radius: 6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Play here") }
                }
            } }
            .frame(maxWidth: tall ? 300 : .infinity)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onChange(of: note.id) { _ in playing = false }
            .onDisappear { playing = false }
            if let link = VideoPlayer.link(for: note) {
                HStack {
                    if playing { Button("Stop") { playing = false }.buttonStyle(.borderless) }
                    Spacer()
                    Link("Open in \(VideoPlayer.siteName(for: note)) ↗", destination: link)
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
            }
        }
    }
}

// MARK: - Pictures in SwiftUI, loaded off the main thread

extension Store {
    /// The picture from the bounded cache, decoding it in the background if needed.
    func loadImage(_ name: String) async -> NSImage? {
        if let ready = readyImage(name) { return ready }
        let url = imageURL(name)
        let decoded = await Task.detached(priority: .userInitiated) { decodePicture(at: url)?.image }.value
        // readyImage started a background decode too; whichever lands first fills the cache.
        return readyImage(name) ?? decoded
    }
}

struct AsyncPicture<Placeholder: View>: View {
    let store: Store
    let name: String
    var contentMode: ContentMode = .fill
    /// Shown while loading and whenever the file is missing or can't be read.
    let placeholder: Placeholder
    @State private var image: NSImage?

    init(store: Store, name: String, contentMode: ContentMode = .fill, @ViewBuilder placeholder: () -> Placeholder) {
        self.store = store; self.name = name; self.contentMode = contentMode; self.placeholder = placeholder()
    }

    var body: some View {
        ZStack {
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: contentMode).transition(.opacity) }
            else { placeholder }
        }
        .task(id: name) { await load() }
        // A picture that arrives later (fetched cover, phone sync) shows up without reopening anything.
        .onReceive(NotificationCenter.default.publisher(for: Store.pictureReady)) { note in
            guard (note.object as? String) == name, image == nil else { return }
            Task { await load() }
        }
    }

    private func load() async {
        let loaded = await store.loadImage(name)
        withAnimation(.easeOut(duration: 0.2)) { image = loaded }
    }
}

extension AsyncPicture where Placeholder == Color {
    init(store: Store, name: String, contentMode: ContentMode = .fill) {
        self.init(store: store, name: name, contentMode: contentMode) { Color.primary.opacity(0.05) }
    }
}

// MARK: - Book and film covers

/// With no usable cover: a soft gradient in the note's colour, the type's emoji and the title set nicely.
struct CoverPlaceholder: View {
    let note: Note
    let media: Media

    var body: some View {
        let palette = Palette(color: note.color)
        ZStack {
            LinearGradient(colors: palette.isDark
                           ? [Color(nsColor: note.color.night.blended(withFraction: 0.25, of: note.color.edge) ?? note.color.night), Color(nsColor: note.color.night)]
                           : [Color(nsColor: note.color.paper), Color(nsColor: note.color.edge)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 6) {
                Text(media.type.emoji).font(.system(size: 22))
                Text(media.title).font(.system(size: 15, weight: .bold, design: .serif))
                    .multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.7)
                if let by = media.by { Text(by).font(.system(size: 10.5, weight: .medium, design: .rounded)).opacity(0.7).lineLimit(1) }
            }
            .foregroundStyle(Color(nsColor: palette.ink))
            .padding(12)
        }
    }
}

/// A cover at 2:3 — or, with no cover (or one that can't be read), the designed placeholder; never a blank box.
/// A picture that isn't poster-shaped is shown whole over a soft blur of itself instead of being cropped to bits.
struct CoverArt: View {
    let note: Note
    let media: Media
    let store: Store
    var cornerRadius: CGFloat = 10

    var body: some View {
        Color.clear
            .aspectRatio(2.0 / 3, contentMode: .fit)
            .overlay {
                if let cover = media.cover {
                    if let size = store.pictureSize(cover), Posters.isBanner(size) {
                        CardPicture(store: store, name: cover).blur(radius: 18).scaleEffect(1.2)
                        CardPicture(store: store, name: cover, contentMode: .fit)
                    } else {
                        CardPicture(store: store, name: cover) { CoverPlaceholder(note: note, media: media) }
                    }
                } else {
                    CoverPlaceholder(note: note, media: media)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            .contentShape(Rectangle())
    }
}

/// One cover in the Books / Movies & Shows gallery. The section says which shelf it's on, so nothing covers the art.
struct CoverTile: View {
    let note: Note
    let media: Media
    let store: Store
    let actions: LibraryActions
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        let palette = Palette(color: note.color)
        VStack(alignment: .leading, spacing: 3) {
            CoverArt(note: note, media: media, store: store)
                .modifier(CardFrame(radius: 10, selected: selected, hovering: hovering))
                .overlay(alignment: .topTrailing) { CardMenuButton(note: note, store: store, actions: actions, visible: hovering) }
                .padding(.bottom, 7)
            Text(media.title).font(.system(size: 12.5, weight: .semibold, design: .rounded)).lineLimit(2)
            if let line = [media.by, media.year].compactMap({ $0 }).joined(separator: " · ").nonEmpty {
                Text(line).font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary).lineLimit(1)
            }
            if let rating = media.rating, rating > 0 {
                Stars(rating: rating, size: 9, color: Color(nsColor: palette.isDark ? palette.pop : note.color.deep)).padding(.top, 2)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.78), value: hovering)
        .onHover { hovering = $0 }
        .contentShape(Rectangle())
    }
}

/// The top of a book or film note: the cover large on the left over a soft, blurred wash of itself,
/// title, by · year, facts and stars on the right. `compact` adds the status control (sticky notes).
struct MediaHero: View {
    let note: Note
    let media: Media
    let store: Store
    var compact = false

    var body: some View {
        let palette = Palette(color: note.color)
        HStack(alignment: .top, spacing: compact ? 12 : 16) {
            CoverArt(note: note, media: media, store: store, cornerRadius: 10)
                .frame(width: compact ? 92 : 124)
                .shadow(color: .black.opacity(0.3), radius: 10, y: 6)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(media.type.emoji) \(media.type.label)").font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(nsColor: palette.isDark ? palette.pop : note.color.deep))
                Text(media.title).font(.system(size: compact ? 15 : 19, weight: .bold, design: .rounded)).lineLimit(3)
                if let line = [media.by, media.year].compactMap({ $0 }).joined(separator: " · ").nonEmpty {
                    Text(line).font(.system(size: 12, weight: .medium, design: .rounded)).opacity(0.75).lineLimit(2)
                }
                let facts = [media.pages.map { "\($0) pages" }, media.runtime.map { "\($0) min" }].compactMap { $0 } + media.genres.prefix(2)
                if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(.system(size: 11, design: .rounded)).opacity(0.6).lineLimit(2) }
                Stars(rating: media.rating ?? 0, size: compact ? 12 : 15, color: .orange) { value in
                    store.update(note.id, touch: true) { n in var m = n.media; m?.rating = value > 0 ? value : nil; n.media = m }
                }
                .padding(.top, 3)
                if compact {
                    Spacer(minLength: 4)
                    StatusPicker(note: note, media: media, store: store)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color(nsColor: palette.ink))
        .padding(compact ? 12 : 16)
        .background {
            ZStack {
                Color(nsColor: palette.isDark ? note.color.night : note.color.paper)
                if let cover = media.cover {
                    AsyncPicture(store: store, name: cover, contentMode: .fill)
                        .blur(radius: 28).opacity(palette.isDark ? 0.35 : 0.45).scaleEffect(1.3)
                }
                // A wash of the note's colour, so text stays readable over any cover.
                Color(nsColor: palette.isDark ? note.color.night : note.color.paper).opacity(0.55)
            }
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: compact ? 0 : 20, style: .continuous))
    }
}

/// Want / Reading / Read (or Watchlist / Watching / Watched).
struct StatusPicker: View {
    let note: Note
    let media: Media
    let store: Store

    var body: some View {
        Picker("", selection: Binding(get: { media.status }, set: { status in
            store.update(note.id, touch: true) { $0.media = media.moved(to: status) }
        })) {
            ForEach(Media.Status.allCases, id: \.self) { Text(Media.shortLabel($0, for: media.type)).tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden().controlSize(.small)
    }
}
