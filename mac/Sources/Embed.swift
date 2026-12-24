import Foundation

/// A video or post shown at the top of a note — the same `embed` field the phone app writes.
/// `kind`: youtube, instagram, tiktok, video, pinterest, x, substack — or photos, a picture note with several
/// pictures of your own (the first is the note's `image`, the rest are in `images`).
struct Embed: Equatable {
    static let photos = "photos"

    var kind: String
    var url: String?
    var title: String?
    var file: String?
    var images: [String] = []
    var author: String?
    var caption: String?
    var audio: String?

    init(kind: String, url: String? = nil, title: String? = nil, file: String? = nil, images: [String] = [],
         author: String? = nil, caption: String? = nil, audio: String? = nil) {
        self.kind = kind; self.url = url; self.title = title; self.file = file
        self.images = images; self.author = author; self.caption = caption; self.audio = audio
    }

    init?(_ value: JSONValue?) {
        guard case .object(let o)? = value, case .string(let kind)? = o["kind"] else { return nil }
        func text(_ key: String) -> String? { if case .string(let s)? = o[key], !s.isEmpty { return s }; return nil }
        self.kind = kind
        url = text("url"); title = text("title"); file = text("file")
        author = text("author"); caption = text("caption"); audio = text("audio")
        if case .array(let list)? = o["images"] {
            images = list.compactMap { if case .string(let s) = $0 { return s }; return nil }
        }
    }

    var json: JSONValue {
        var o: [String: JSONValue] = ["kind": .string(kind)]
        for (key, value) in [("url", url), ("title", title), ("file", file), ("author", author), ("caption", caption), ("audio", audio)] {
            if let value { o[key] = .string(value) }
        }
        if !images.isEmpty { o["images"] = .array(images.map { .string($0) }) }
        return .object(o)
    }

    /// Where the player lives on the web, or nil if this isn't something that plays in a frame.
    var playerURL: URL? {
        guard let url, let link = URL(string: url) else { return nil }
        let parts = link.pathComponents.filter { $0 != "/" }
        switch kind {
        case "youtube":
            return YouTube.videoID(from: url).flatMap { URL(string: "https://www.youtube-nocookie.com/embed/\($0)?autoplay=1&playsinline=1&rel=0") }
        case "instagram":
            guard let i = parts.firstIndex(where: { ["p", "reel", "reels", "tv"].contains($0) }), i + 1 < parts.count else { return nil }
            let type = parts[i] == "p" ? "p" : "reel"
            return URL(string: "https://www.instagram.com/\(type)/\(parts[i + 1])/embed/captioned/")
        case "tiktok":
            guard let id = parts.last(where: { $0.allSatisfy(\.isNumber) && $0.count > 8 }) else { return nil }
            return URL(string: "https://www.tiktok.com/embed/v2/\(id)")
        case "pinterest":
            guard let i = parts.firstIndex(of: "pin"), i + 1 < parts.count else { return nil }
            return URL(string: "https://assets.pinterest.com/ext/embed.html?id=\(parts[i + 1])")
        case "x":
            guard let i = parts.firstIndex(of: "status"), i + 1 < parts.count else { return nil }
            return URL(string: "https://platform.twitter.com/embed/Tweet.html?id=\(parts[i + 1])&dnt=true")
        default:
            return nil
        }
    }

    /// Which kind a shared link is, if Peel knows how to show it.
    static func kind(for link: String) -> String? {
        guard let host = URL(string: link)?.host?.lowercased() else { return nil }
        if YouTube.videoID(from: link) != nil { return "youtube" }
        if host.hasSuffix("instagram.com") { return "instagram" }
        if host.hasSuffix("tiktok.com") { return "tiktok" }
        if host.contains("pinterest.") || host == "pin.it" { return "pinterest" }
        if host == "x.com" || host.hasSuffix(".x.com") || host.hasSuffix("twitter.com") { return "x" }
        if host.hasSuffix("substack.com") { return "substack" }
        return nil
    }

    var siteName: String {
        ["youtube": "YouTube", "instagram": "Instagram", "tiktok": "TikTok", "pinterest": "Pinterest",
         "x": "X", "substack": "Substack", "video": "video"][kind] ?? kind
    }
}

extension Note {
    /// The phone's `embed` field, kept in extras so nothing is lost when this Mac doesn't know a newer field.
    var embed: Embed? {
        get { Embed(extras["embed"]) }
        set { extras["embed"] = newValue?.json }
    }

    /// Every picture or video file this note uses (phone sync and the clean-up both go by this).
    var pictureFiles: [String] {
        var files: [String] = []
        if let image { files.append(image) }
        files += InlineImage.files(in: text)
        if let embed {
            if let file = embed.file { files.append(file) }
            files += embed.images
        }
        if let cover = media?.cover { files.append(cover) }
        return files
    }

    /// A real video (YouTube, TikTok, an Instagram reel, a video from the phone) — gets a ▶.
    /// Photo posts (Instagram photos and carousels, Pinterest pins, X posts) just show their picture.
    var playsVideo: Bool {
        if video != nil { return true }
        guard let embed else { return false }
        switch embed.kind {
        case "youtube", "tiktok": return true
        case "video": return embed.file != nil
        case "instagram":
            let parts = URL(string: embed.url ?? "")?.pathComponents ?? []
            return parts.contains { ["reel", "reels", "tv"].contains($0) }
        default: return false
        }
    }

    /// A post from Instagram, Pinterest or X: photos, carousels and pins count, not just videos.
    /// Older clips (and pictures dragged off those sites) only have the link they came from.
    var isPost: Bool {
        let kind = embed.flatMap { $0.kind == Embed.photos ? nil : $0.kind } ?? source.flatMap(Embed.kind(for:))
        return ["instagram", "pinterest", "x", "tiktok", "youtube"].contains(kind ?? "")
    }

    /// Where this note came from on the web, if anywhere.
    var webLink: URL? { VideoPlayer.link(for: self) ?? (media?.link ?? source).flatMap(URL.init(string:)) }

    /// "Instagram", "Simkl", "example.com".
    var webSiteName: String {
        if hasPlayer { return VideoPlayer.siteName(for: self) }
        return media?.siteLabel ?? webLink?.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? "Browser"
    }

    /// Something that plays at the top of the note: a YouTube id, or a post/video embed.
    var hasPlayer: Bool { video != nil || embed?.playerURL != nil || embed?.kind == "video" }
}
