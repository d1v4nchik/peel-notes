import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

enum NoteColor: String, Codable, CaseIterable, Identifiable {
    case butter, peach, blush, mint, sky, lilac
    /// Clean white paper with a golden accent, like the Notes app on iPhone.
    case paper

    var id: String { rawValue }
    /// The white one is the Apple Notes look.
    var label: String { self == .paper ? "Notes" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// The sheet of paper itself.
    var paper: NSColor {
        switch self {
        case .butter: return NSColor(hex: 0xFFF4B8)
        case .peach: return NSColor(hex: 0xFFDCC2)
        case .blush: return NSColor(hex: 0xFFD6E4)
        case .mint: return NSColor(hex: 0xD3F3DF)
        case .sky: return NSColor(hex: 0xD2E9FF)
        case .lilac: return NSColor(hex: 0xE6DBFF)
        case .paper: return .white
        }
    }

    /// The paper at night: dimmed, but still clearly this colour (same values as the phone).
    var night: NSColor {
        switch self {
        case .butter: return NSColor(hex: 0x4A4128)
        case .peach: return NSColor(hex: 0x4F372B)
        case .blush: return NSColor(hex: 0x4D2E3C)
        case .mint: return NSColor(hex: 0x2B4636)
        case .sky: return NSColor(hex: 0x283D52)
        case .lilac: return NSColor(hex: 0x3A3152)
        case .paper: return NSColor(hex: 0x2C2A26)
        }
    }

    /// A slightly deeper shade for the top strip, borders and buttons.
    var edge: NSColor {
        switch self {
        case .butter: return NSColor(hex: 0xFBE58F)
        case .peach: return NSColor(hex: 0xFFC79E)
        case .blush: return NSColor(hex: 0xFFBAD0)
        case .mint: return NSColor(hex: 0xB2E6C6)
        case .sky: return NSColor(hex: 0xB0D6FA)
        case .lilac: return NSColor(hex: 0xCFBDF9)
        case .paper: return NSColor(hex: 0xF6F3EB)
        }
    }

    /// Highlighter ink that shows up on this paper.
    var highlight: NSColor {
        switch self {
        case .butter: return NSColor(hex: 0xFFC93C, alpha: 0.8)
        case .peach: return NSColor(hex: 0xFF9F68, alpha: 0.7)
        case .blush: return NSColor(hex: 0xFF8FB3, alpha: 0.7)
        case .mint: return NSColor(hex: 0x7FD9A2, alpha: 0.75)
        case .sky: return NSColor(hex: 0x7DBDF5, alpha: 0.75)
        case .lilac: return NSColor(hex: 0xAE92F0, alpha: 0.65)
        case .paper: return NSColor(hex: 0xFFE27A, alpha: 0.9)
        }
    }

    /// A rich version of the colour, for ticked checkboxes, bullets and glass-theme buttons.
    var deep: NSColor {
        switch self {
        case .butter: return NSColor(hex: 0xD99A00)
        case .peach: return NSColor(hex: 0xE8722E)
        case .blush: return NSColor(hex: 0xE5487F)
        case .mint: return NSColor(hex: 0x2FA266)
        case .sky: return NSColor(hex: 0x2F80D8)
        case .lilac: return NSColor(hex: 0x8159DB)
        case .paper: return NSColor(hex: 0xE2A100)
        }
    }

    /// Colour of the note's little buttons.
    var accent: NSColor { self == .paper ? NSColor(hex: 0xE2A100) : NoteColor.ink }

    /// Highlight behind selected text.
    var selection: NSColor {
        self == .paper ? NSColor(hex: 0xFFE49A) : (edge.blended(withFraction: 0.12, of: .black) ?? edge)
    }

    static let ink = NSColor(hex: 0x4A3B32)
    static let heart = NSColor(hex: 0xFF6F9C)
    static let link = NSColor(hex: 0x2F66D0)
}

// MARK: - Tags

/// Tags Peel works out by itself from what a note is.
enum AutoTag {
    static let web = "🌐 web"
    static let screenshot = "📸 screenshot"
    static let picture = "🖼 picture"
    static let todo = "✅ to-do"
    static let all = [web, screenshot, picture, todo]
}

/// A tag you can rename, recolour or delete. Notes refer to tags by name.
struct TagInfo: Codable, Equatable, Identifiable {
    var name: String
    var hue: Int
    /// Shown before the name; picked from the emoji picker.
    var emoji: String?
    var id: String { name }

    var label: String { emoji.map { "\($0) \(name)" } ?? name }
}

enum Tags {
    static let suggested: [(String, String)] = [("⭐️", "important"), ("💡", "idea"), ("💼", "work"),
                                                ("🏠", "home"), ("🛒", "shopping"), ("💌", "personal")]

    /// The emoji picker's choices, by group.
    static let emojiGroups: [(icon: String, emojis: [String])] = [
        ("⭐️", ["⭐️", "✨", "💡", "📌", "✅", "❗️", "❓", "⚡️", "🔔", "🎯", "💯", "🔥", "🏷", "🗂", "📍", "⏰"]),
        ("💖", ["❤️", "🩷", "💕", "💌", "🥰", "😊", "😎", "🤓", "😴", "🥳", "🤩", "😇", "🫶", "🙏", "👀", "💭"]),
        ("🌸", ["🌸", "🌷", "🌻", "🌿", "🍀", "🌙", "☁️", "🌈", "🌊", "🫧", "🐱", "🐶", "🐰", "🦋", "🐻", "🐝"]),
        ("🍓", ["🍓", "🍋", "🍑", "🍒", "🥑", "🍳", "🍕", "🍰", "🧁", "🍪", "☕️", "🧋", "🍵", "🍷", "🥗", "🍜"]),
        ("📚", ["📚", "📖", "✏️", "📝", "📅", "💼", "🎓", "🧠", "💻", "📱", "🎧", "🎨", "📷", "🎬", "🎮", "🎀"]),
        ("🏠", ["🏠", "🛒", "✈️", "🚗", "💪", "🧘", "🏃", "💰", "🧾", "🎁", "🛍", "🧹", "💊", "⛪️", "✝️", "🧸"]),
    ]

    /// Words people use in tag names → emoji that fit (checked before the emoji's own names).
    private static let emojiWords: [String: [String]] = [
        "bible": ["📖", "✝️", "🙏", "⛪️"], "church": ["⛪️", "🙏", "✝️"], "faith": ["🙏", "✝️", "🕊"],
        "pray": ["🙏", "✝️", "🕊"], "prayer": ["🙏", "✝️", "🕊"], "god": ["🙏", "✝️", "☀️"], "jesus": ["✝️", "🙏", "🕊"],
        "worship": ["🙏", "🎶", "⛪️"], "devotion": ["📖", "🙏", "☀️"],
        "study": ["📚", "✏️", "🧠", "🎓"], "school": ["🎓", "📚", "✏️", "🏫"], "class": ["🎓", "📚", "✏️"],
        "homework": ["📝", "✏️", "📚"], "exam": ["📝", "🧠", "⏰"], "uni": ["🎓", "📚"], "college": ["🎓", "📚"],
        "work": ["💼", "💻", "📊"], "job": ["💼", "💻"], "meeting": ["📅", "🗣", "💼"], "project": ["🗂", "📊", "🚀"],
        "home": ["🏠", "🛋", "🔑"], "house": ["🏠", "🔑"], "clean": ["🧹", "🧼", "✨"], "chores": ["🧹", "🧺"],
        "shopping": ["🛒", "🛍", "💳"], "grocery": ["🛒", "🥕", "🍎"], "groceries": ["🛒", "🥕", "🍎"],
        "food": ["🍳", "🍜", "🥗"], "recipe": ["🍳", "🥘", "🧁"], "recipes": ["🍳", "🥘", "🧁"], "cook": ["🍳", "🥘"],
        "baking": ["🧁", "🍰", "🍪"], "coffee": ["☕️", "🥐"], "tea": ["🍵", "🫖"],
        "music": ["🎧", "🎵", "🎸"], "song": ["🎵", "🎤", "🎧"], "songs": ["🎵", "🎤", "🎧"], "playlist": ["🎧", "🎵"],
        "travel": ["✈️", "🧳", "🗺"], "trip": ["✈️", "🧳", "🗺"], "holiday": ["🏖", "✈️", "🌴"], "vacation": ["🏖", "✈️", "🌴"],
        "money": ["💰", "💳", "🧾"], "budget": ["💰", "🧾", "📊"], "finance": ["💰", "📊"], "bills": ["🧾", "💳"],
        "health": ["💪", "🍎", "🩺"], "gym": ["💪", "🏋️", "🏃"], "fitness": ["💪", "🏃", "🧘"], "workout": ["💪", "🏋️"],
        "yoga": ["🧘", "🌿"], "run": ["🏃", "👟"], "sleep": ["😴", "🌙", "🛏"], "selfcare": ["🛁", "🧴", "✨"],
        "idea": ["💡", "✨", "🧠"], "ideas": ["💡", "✨", "🧠"], "important": ["⭐️", "❗️", "📌"], "urgent": ["🔥", "❗️", "⏰"],
        "todo": ["✅", "📝"], "tasks": ["✅", "📝"], "goal": ["🎯", "🏆"], "goals": ["🎯", "🏆"], "dream": ["🌙", "✨", "💭"],
        "love": ["❤️", "💕", "🌹"], "date": ["💕", "🌹", "🍷"], "friends": ["🫶", "👯", "💬"], "friend": ["🫶", "👯"],
        "family": ["🏡", "❤️", "👨‍👩‍👧"], "baby": ["👶", "🍼"], "birthday": ["🎂", "🎁", "🎉"], "gift": ["🎁", "🎀"], "gifts": ["🎁", "🎀"],
        "party": ["🎉", "🥳", "🎈"], "wedding": ["💍", "💐", "👰"],
        "book": ["📚", "📖", "🔖"], "books": ["📚", "📖", "🔖"], "reading": ["📖", "📚", "🔖"], "journal": ["📔", "✏️", "🌙"],
        "diary": ["📔", "🔒", "✏️"], "writing": ["✍️", "📝", "📔"], "poem": ["🪶", "📜"], "poetry": ["🪶", "📜"],
        "movie": ["🎬", "🍿"], "movies": ["🎬", "🍿"], "film": ["🎬", "🎞"], "show": ["📺", "🍿"], "game": ["🎮", "🕹"], "games": ["🎮", "🕹"],
        "art": ["🎨", "🖌", "✏️"], "design": ["🎨", "📐", "✨"], "draw": ["✏️", "🎨"], "photo": ["📷", "🖼"], "photos": ["📷", "🖼"],
        "code": ["💻", "👩‍💻", "⌨️"], "coding": ["💻", "👩‍💻"], "tech": ["💻", "📱"],
        "beauty": ["💄", "💅", "✨"], "makeup": ["💄", "💋"], "skincare": ["🧴", "✨", "🫧"], "hair": ["💇‍♀️", "🎀"],
        "fashion": ["👗", "👠", "🛍"], "outfit": ["👗", "👟"], "outfits": ["👗", "👟"], "clothes": ["👗", "👕"],
        "pet": ["🐾", "🐶", "🐱"], "pets": ["🐾", "🐶", "🐱"], "cat": ["🐱", "🐾"], "dog": ["🐶", "🐾"],
        "plant": ["🌿", "🪴", "🌱"], "plants": ["🌿", "🪴", "🌱"], "garden": ["🌷", "🌿", "🌻"], "nature": ["🌿", "🌸", "🏞"],
        "car": ["🚗", "🔑"], "doctor": ["🩺", "💊"], "meds": ["💊", "⏰"], "appointment": ["📅", "⏰"], "calendar": ["📅", "🗓"],
        "personal": ["💌", "🌸", "🔒"], "secret": ["🤫", "🔒"], "quotes": ["💬", "✨"], "quote": ["💬", "✨"],
        "random": ["🎲", "✨"], "misc": ["🗂", "✨"], "later": ["⏰", "🔖"], "links": ["🔗", "🌐"], "web": ["🌐", "🔗"],
    ]

    /// Every single-character emoji, with its official name, for matching words that aren't in the list above.
    private static let namedEmoji: [(emoji: String, words: Set<String>)] = {
        var result: [(String, Set<String>)] = []
        let ranges: [ClosedRange<UInt32>] = [0x1F300...0x1F5FF, 0x1F600...0x1F64F, 0x1F680...0x1F6FF, 0x1F900...0x1F9FF,
                                             0x1FA70...0x1FAFF, 0x2600...0x27BF]
        for range in ranges {
            for value in range {
                guard let scalar = Unicode.Scalar(value), scalar.properties.isEmojiPresentation,
                      let name = scalar.properties.name?.lowercased() else { continue }
                result.append((String(Character(scalar)), Set(name.split(separator: " ").map(String.init))))
            }
        }
        return result
    }()

    /// Emoji that fit a tag's name ("bible study" → 📖 ✝️ 🙏 ⛪️ 📚 …), best first.
    static func suggestedEmoji(for name: String, limit: Int = 8) -> [String] {
        let words = name.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 }
        var picks: [String] = []
        func add(_ emoji: String) { if !picks.contains(emoji) { picks.append(emoji) } }
        for word in words {
            for emoji in emojiWords[word] ?? emojiWords[String(word.dropLast())] ?? [] { add(emoji) }
        }
        // Words glued together ("houseplants", "biblestudy") still count.
        for word in words where picks.isEmpty {
            for (key, emojis) in emojiWords.sorted(by: { $0.key.count > $1.key.count })
            where key.count >= 4 && word != key && word.contains(key) {
                emojis.forEach(add)
            }
        }
        for word in words {
            let singular = word.hasSuffix("s") ? String(word.dropLast()) : word
            for entry in namedEmoji where entry.words.contains(word) || entry.words.contains(singular) {
                add(entry.emoji)
                if picks.count >= limit * 2 { break }
            }
        }
        return Array(picks.prefix(limit))
    }

    /// Splits "⭐️ important" into ("⭐️", "important"); plain names come back with no emoji.
    static func split(_ raw: String) -> (emoji: String?, name: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first, first.unicodeScalars.first?.properties.isEmojiPresentation == true
                || (first.unicodeScalars.count > 1 && first.unicodeScalars.first?.properties.isEmoji == true) else {
            return (nil, trimmed)
        }
        let rest = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? (nil, trimmed) : (String(first), rest)
    }

    /// What a tag looks like on a chip: its emoji (if any) and name.
    static func label(_ tag: String) -> String { Settings.shared.tagInfo(tag)?.label ?? tag }

    /// Pastel chip colours: (background, text).
    static let hues: [(UInt32, UInt32)] = [
        (0xFFE7A3, 0x8A5A00), (0xFFD3BD, 0x9A3F12), (0xFFD0E0, 0xA3194D), (0xC9F0D8, 0x16683F),
        (0xCFE5FF, 0x1D5A9E), (0xE3D6FF, 0x5532A8), (0xD8F1F0, 0x1F6B68), (0xF0E3D3, 0x6B4A2B),
    ]

    private static let fixed: [String: Int] = [
        AutoTag.web: 4, AutoTag.screenshot: 5, AutoTag.picture: 6, AutoTag.todo: 3,
        "important": 0, "idea": 1, "work": 7, "home": 3, "shopping": 6, "personal": 2,
    ]

    /// The colour a brand-new tag starts with (always the same for the same name).
    static func defaultHue(_ tag: String) -> Int {
        fixed[tag] ?? Int(tag.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value } % UInt32(hues.count))
    }

    static func colors(hue: Int) -> (background: NSColor, text: NSColor) {
        let pair = hues[((hue % hues.count) + hues.count) % hues.count]
        return (NSColor(hex: pair.0), NSColor(hex: pair.1))
    }

    static func hue(_ tag: String) -> (background: NSColor, text: NSColor) {
        colors(hue: Settings.shared.tagInfo(tag)?.hue ?? defaultHue(tag))
    }

    /// The tag's emoji, or "#" when it has none.
    static func emoji(_ tag: String) -> String {
        if let info = Settings.shared.tagInfo(tag) { return info.emoji ?? "#" }
        guard let first = tag.first, !first.isLetter, !first.isNumber, !first.isWhitespace, first != "#" else { return "#" }
        return String(first)
    }
}

// MARK: - Note

/// How a note's text is laid out, like page styles in Docs.
enum NoteLayout: String, Codable, CaseIterable, Identifiable {
    case standard, poem, essay
    var id: String { rawValue }
    /// The three layouts offered in menus.
    static let choices: [NoteLayout] = [.standard, .poem, .essay]
    var label: String {
        switch self {
        case .standard: return "Standard"
        case .poem: return "Poem"
        case .essay: return "Essay"
        }
    }
    var detail: String {
        switch self {
        case .standard: return "everyday notes"
        case .poem: return "centred, airy lines"
        case .essay: return "justified, indented paragraphs"
        }
    }
    var icon: String {
        switch self {
        case .standard: return "text.alignleft"
        case .poem: return "text.aligncenter"
        case .essay: return "text.justify"
        }
    }
}

/// A picture sitting between the lines of a note: `![](file.png){width}` on a line of its own.
enum InlineImage {
    static let pattern = try! NSRegularExpression(pattern: #"^!\[\]\(([A-Za-z0-9._-]+)\)(?:\{(\d{1,4})\})?$"#)

    static func parse(_ line: String) -> (file: String, width: Int)? {
        let ns = line as NSString
        guard let match = pattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let width = match.range(at: 2).location == NSNotFound ? 0 : Int(ns.substring(with: match.range(at: 2))) ?? 0
        return (ns.substring(with: match.range(at: 1)), width)
    }

    /// width 0 = as wide as the note.
    static func markup(_ file: String, width: Int = 0) -> String {
        width > 0 ? "![](\(file)){\(width)}" : "![](\(file))"
    }

    /// Every picture file mentioned in some text.
    static func files(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { parse(String($0))?.file }
    }
}

/// YouTube video ids from the usual address shapes.
enum YouTube {
    static func videoID(from string: String) -> String? {
        guard let url = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)), let host = url.host?.lowercased() else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        var id: String?
        if host.hasSuffix("youtu.be") {
            id = parts.first
        } else if host.contains("youtube.com") || host.contains("youtube-nocookie.com") {
            if parts.first == "watch" || parts.isEmpty {
                id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
            } else if ["shorts", "embed", "live", "v"].contains(parts.first ?? "") {
                id = parts.dropFirst().first
            }
        }
        guard let id, id.range(of: #"^[A-Za-z0-9_-]{6,20}$"#, options: .regularExpression) != nil else { return nil }
        return id
    }
}

/// Any JSON value, so fields Peel doesn't know about (sent by a newer phone app) survive untouched.
enum JSONValue: Codable, Equatable {
    case string(String), number(Double), bool(Bool), null, array([JSONValue]), object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .null: try c.encodeNil()
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

struct Note: Identifiable, Equatable, Encodable {
    var id = UUID()
    /// Fields from other versions of Peel (e.g. the phone app) that this one doesn't know; kept as they are.
    var extras: [String: JSONValue] = [:]
    /// Plain text with light markup (**bold**, # heading, ☐ checkbox…) that's styled live.
    var text = ""
    var color: NoteColor = .butter
    /// Always on top of other windows.
    var pinned = true
    /// Kept in the saved list. Unsaved notes are loose stickies you still have to decide about.
    var saved = false
    /// Currently on screen as a sticky.
    var isOpen = true
    var frame: CGRect?
    /// Tags you added yourself (automatic ones are worked out, not stored).
    var tags: [String] = []
    /// The web page this was clipped from.
    var source: String?
    /// File name of an attached picture in Peel's images folder.
    var image: String?
    var isScreenshot = false
    /// Never see-through, even when "see-through at rest" is on.
    var solid = false
    var layout: NoteLayout = .standard
    /// Folded up to just its top strip; `expandedHeight` is how tall it was.
    var collapsed = false
    var expandedHeight: Double?
    var expandedWidth: Double?
    /// Photo / video notes: show just the picture, words tucked away.
    var captionHidden = false
    /// A YouTube video id, shown as a player at the top of the note.
    var video: String?
    /// The emoji you picked for this note in the pad (shared with the phone as "icon").
    var icon: String?
    var createdAt = Date()
    var updatedAt = Date()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, text, color, pinned, saved, isOpen, frame, tags, source, image, isScreenshot, solid, layout, collapsed, expandedHeight, expandedWidth, captionHidden, video, icon, createdAt, updatedAt
    }

    static let checkboxes: Set<Character> = ["☐", "☑"]

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(text, forKey: .text)
        try c.encode(color, forKey: .color)
        try c.encode(pinned, forKey: .pinned)
        try c.encode(saved, forKey: .saved)
        try c.encode(isOpen, forKey: .isOpen)
        try c.encodeIfPresent(frame, forKey: .frame)
        try c.encode(tags, forKey: .tags)
        try c.encodeIfPresent(source, forKey: .source)
        try c.encodeIfPresent(image, forKey: .image)
        try c.encode(isScreenshot, forKey: .isScreenshot)
        try c.encode(solid, forKey: .solid)
        try c.encode(layout, forKey: .layout)
        try c.encode(collapsed, forKey: .collapsed)
        try c.encodeIfPresent(expandedHeight, forKey: .expandedHeight)
        try c.encodeIfPresent(expandedWidth, forKey: .expandedWidth)
        try c.encode(captionHidden, forKey: .captionHidden)
        try c.encodeIfPresent(video, forKey: .video)
        try c.encodeIfPresent(icon, forKey: .icon)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        if !extras.isEmpty {
            var other = encoder.container(keyedBy: AnyKey.self)
            for (key, value) in extras { try other.encode(value, forKey: AnyKey(key)) }
        }
    }

    fileprivate static func unknownFields(in decoder: Decoder) -> [String: JSONValue] {
        guard let all = try? decoder.container(keyedBy: AnyKey.self) else { return [:] }
        let known = Set(CodingKeys.allCases.map(\.rawValue) + ["sticker"])
        var out: [String: JSONValue] = [:]
        for key in all.allKeys where !known.contains(key.stringValue) {
            if let value = try? all.decode(JSONValue.self, forKey: key) { out[key.stringValue] = value }
        }
        return out
    }

    /// A line with its markup stripped, for titles and previews.
    static func plain(_ line: Substring) -> String {
        var s = String(line)
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        if InlineImage.parse(trimmed) != nil { return "" }
        if let latex = MathRender.formula(in: trimmed) { return MathRender.plain(latex) }
        s = MathRender.replacingInline(in: s, with: MathRender.plain)
        // Dividers and the |---| line under a table header say nothing.
        if trimmed == "---" || Tables.isSeparator(trimmed) { return "" }
        // A table row reads as its cells: "Day, Column 2, Column 3".
        if Tables.isRow(trimmed) { s = Tables.cells(trimmed).filter { !$0.isEmpty }.joined(separator: ", ") }
        if let range = s.range(of: #"^\t*(#{1,2} |> |• |- |☐ |☑ |\d{1,3}\. )?"#, options: .regularExpression) {
            s.removeSubrange(range)
        }
        for style in InlineStyle.allCases { s = style.strip(s) }
        for marker in ["**", "__", "~~", "`"] { s = s.replacingOccurrences(of: marker, with: "") }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private var cleanLines: [String] {
        text.split(whereSeparator: \.isNewline).map(Note.plain).filter { !$0.isEmpty }
    }

    var sourceHost: String? {
        guard let source, let host = URL(string: source)?.host else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && image == nil && source == nil }

    var title: String {
        if let first = cleanLines.first { return first }
        if image != nil { return isScreenshot ? "Screenshot" : "Picture" }
        return sourceHost ?? "Empty note"
    }

    var snippet: String { cleanLines.dropFirst().joined(separator: " · ") }
    /// The lines after the title, kept as lines (cards in the library show them like the note).
    var bodyLines: String { cleanLines.dropFirst().joined(separator: "\n") }

    var autoTags: [String] {
        var result: [String] = []
        if source != nil { result.append(AutoTag.web) }
        if image != nil { result.append(isScreenshot ? AutoTag.screenshot : AutoTag.picture) }
        if text.contains("☐") { result.append(AutoTag.todo) }
        return result
    }

    /// What the pad shows for this note when there's no picture: your icon, else its tags' emoji.
    var badgeEmoji: [String] {
        if let icon { return [icon] }
        return allTags.map(Tags.emoji).filter { $0 != "#" }
    }

    /// Tags you chose, then the ones Peel adds by itself.
    var allTags: [String] {
        var seen = Set<String>()
        return (tags.filter { !AutoTag.all.contains($0) } + autoTags).filter { seen.insert($0).inserted }
    }
}

extension Note: Decodable {
    private enum LegacyKeys: String, CodingKey { case sticker }

    /// Reads notes written by any earlier version; anything missing gets a sensible default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        color = NoteColor(rawValue: try c.decodeIfPresent(String.self, forKey: .color) ?? "") ?? .butter
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? true
        saved = try c.decodeIfPresent(Bool.self, forKey: .saved) ?? false
        isOpen = try c.decodeIfPresent(Bool.self, forKey: .isOpen) ?? false
        frame = try? c.decodeIfPresent(CGRect.self, forKey: .frame)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        source = try c.decodeIfPresent(String.self, forKey: .source)
        image = try c.decodeIfPresent(String.self, forKey: .image)
        isScreenshot = try c.decodeIfPresent(Bool.self, forKey: .isScreenshot) ?? false
        solid = try c.decodeIfPresent(Bool.self, forKey: .solid) ?? false
        // (Earlier "centered" and "compact" layouts fold into poem and standard.)
        let rawLayout = try c.decodeIfPresent(String.self, forKey: .layout) ?? ""
        layout = NoteLayout(rawValue: rawLayout) ?? (rawLayout == "centered" ? .poem : .standard)
        video = try c.decodeIfPresent(String.self, forKey: .video)
        icon = (try? c.decodeIfPresent(String.self, forKey: .icon)).flatMap { $0?.isEmpty == false ? $0 : nil }
        collapsed = try c.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
        expandedHeight = try c.decodeIfPresent(Double.self, forKey: .expandedHeight)
        expandedWidth = try c.decodeIfPresent(Double.self, forKey: .expandedWidth)
        captionHidden = try c.decodeIfPresent(Bool.self, forKey: .captionHidden) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        extras = Note.unknownFields(in: decoder)

        // Version 1 had a single emoji "sticker"; it becomes a tag.
        if let legacy = try? decoder.container(keyedBy: LegacyKeys.self),
           let sticker = try? legacy.decodeIfPresent(String.self, forKey: .sticker),
           !sticker.isEmpty, !tags.contains(sticker) {
            tags.append(sticker)
        }
    }
}

// MARK: - Store

final class Store: ObservableObject {
    @Published private(set) var notes: [Note] = []
    @Published private(set) var lastTossed: Note?

    let url: URL
    private var pendingSave: DispatchWorkItem?

    init(url: URL) {
        self.url = url
        load()
    }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Peel", isDirectory: true).appendingPathComponent("notes.json")
    }

    var saved: [Note] { notes.filter(\.saved).sorted { $0.updatedAt > $1.updatedAt } }
    var open: [Note] { notes.filter(\.isOpen) }
    /// Stickies on screen that haven't been saved yet.
    var loose: [Note] { notes.filter { $0.isOpen && !$0.saved } }

    func note(_ id: UUID) -> Note? { notes.first { $0.id == id } }

    @discardableResult
    func create(color: NoteColor, pinned: Bool, text: String = "") -> Note {
        insert(Note(text: text, color: color, pinned: pinned))
    }

    @discardableResult
    func insert(_ note: Note) -> Note {
        notes.append(note)
        scheduleSave()
        return note
    }

    /// Mutate a note. `touch` bumps its "last edited" time (use it for real edits, not for moving the window).
    func update(_ id: UUID, touch: Bool = false, _ change: (inout Note) -> Void) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        var note = notes[i]
        change(&note)
        if touch { note.updatedAt = Date() }
        guard note != notes[i] else { return }
        notes[i] = note
        scheduleSave()
    }

    /// Renames a tag on every note that has it.
    func renameTag(_ old: String, to new: String) {
        var changed = false
        for index in notes.indices where notes[index].tags.contains(old) {
            var tags = notes[index].tags.map { $0 == old ? new : $0 }
            var seen = Set<String>()
            tags = tags.filter { seen.insert($0).inserted }
            notes[index].tags = tags
            changed = true
        }
        if changed { scheduleSave() }
    }

    /// Takes a tag off every note.
    func removeTag(_ tag: String) {
        var changed = false
        for index in notes.indices where notes[index].tags.contains(tag) {
            notes[index].tags.removeAll { $0 == tag }
            changed = true
        }
        if changed { scheduleSave() }
    }

    func count(of tag: String) -> Int { notes.filter { $0.tags.contains(tag) }.count }

    // MARK: Changes coming from the phone

    /// Adds a note, or replaces the one with the same id.
    func upsert(_ note: Note) {
        if let i = notes.firstIndex(where: { $0.id == note.id }) { notes[i] = note } else { notes.append(note) }
        scheduleSave()
    }

    /// Removes a note for good (no "bring back tossed note").
    func remove(_ id: UUID) {
        notes.removeAll { $0.id == id }
        scheduleSave()
    }

    /// Called after every save (the phone sync keeps its change list up to date from here).
    var onSaved: (() -> Void)?

    func toss(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        let note = notes.remove(at: i)
        if !note.isBlank { lastTossed = note }
        scheduleSave()
    }

    func restoreLastTossed() -> Note? {
        guard var note = lastTossed else { return nil }
        lastTossed = nil
        note.isOpen = true
        notes.append(note)
        scheduleSave()
        return note
    }

    // MARK: Pictures

    /// Posted (on the main thread) with the file name as `object` when a picture has finished loading
    /// in the background, or has just arrived from the phone. Notes showing it lay themselves out again.
    static let pictureReady = Notification.Name("PeelPictureReady")

    var imagesDirectory: URL { url.deletingLastPathComponent().appendingPathComponent("images", isDirectory: true) }

    func imageURL(_ name: String) -> URL { imagesDirectory.appendingPathComponent(name) }

    /// A fresh path for a picture that's about to be written (the folder is created if needed).
    func newImageURL(extension ext: String = "png") -> URL {
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        return imageURL(UUID().uuidString + "." + ext)
    }

    /// Saves a picture made by `pictureData(from:)` (JPEG for photos, PNG for screenshots and see-through pictures).
    func saveImage(_ data: Data) -> String? {
        let isJPEG = data.count > 2 && data[data.startIndex] == 0xFF && data[data.startIndex + 1] == 0xD8
        let destination = newImageURL(extension: isJPEG ? "jpg" : "png")
        do {
            try data.write(to: destination, options: .atomic)
            return destination.lastPathComponent
        } catch {
            NSLog("Peel: couldn't save picture: \(error)")
            return nil
        }
    }

    /// Loads a picture straight away (for one-off uses: opening, copying, sizing a new note).
    func image(_ name: String) -> NSImage? {
        if let cached = pictureCache.object(forKey: name as NSString) { return cached }
        guard let loaded = decodePicture(at: imageURL(name)) else { return nil }
        pictureCache.setObject(loaded.image, forKey: name as NSString, cost: loaded.cost)
        return loaded.image
    }

    /// Decoded pictures, up to about 256 MB; the least used are let go first.
    private let pictureCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 256 * 1024 * 1024
        return cache
    }()
    private let thumbnailCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 400
        return cache
    }()
    private var sizes: [String: NSSize] = [:]
    private var loading = Set<String>()
    /// Files that couldn't be decoded (not retried on every redraw until they change).
    private var unreadable = Set<String>()
    private static let decodeQueue = DispatchQueue(label: "peel.pictures", qos: .userInitiated, attributes: .concurrent)

    /// The same, kept in memory (pictures between the lines are drawn often).
    func cachedImage(_ name: String) -> NSImage? { image(name) }

    /// For drawing: the picture if it's ready, otherwise nil — it's then decoded in the background and
    /// `pictureReady` is posted, so typing and scrolling never wait for a big photo.
    func readyImage(_ name: String) -> NSImage? {
        if let cached = pictureCache.object(forKey: name as NSString) { return cached }
        guard !loading.contains(name), !unreadable.contains(name) else { return nil }
        loading.insert(name)
        let url = imageURL(name)
        Store.decodeQueue.async { [weak self] in
            let loaded = decodePicture(at: url)
            DispatchQueue.main.async {
                guard let self else { return }
                self.loading.remove(name)
                guard let loaded else { self.unreadable.insert(name); return }
                self.pictureCache.setObject(loaded.image, forKey: name as NSString, cost: loaded.cost)
                NotificationCenter.default.post(name: Store.pictureReady, object: name)
            }
        }
        return nil
    }

    /// A picture's size in points, read from the file's header only (cheap). Nil if the file isn't here yet.
    func pictureSize(_ name: String) -> NSSize? {
        if let known = sizes[name] { return known }
        guard let size = pictureHeaderSize(at: imageURL(name)) else { return nil }
        sizes[name] = size
        return size
    }

    /// A picture arrived (from the phone, or a download): notes showing it lay themselves out again.
    func pictureArrived(_ name: String) {
        sizes[name] = nil
        unreadable.remove(name)
        pictureCache.removeObject(forKey: name as NSString)
        thumbnailCache.removeObject(forKey: name as NSString)
        NotificationCenter.default.post(name: Store.pictureReady, object: name)
    }

    func thumbnail(_ name: String) -> NSImage? {
        if let cached = thumbnailCache.object(forKey: name as NSString) { return cached }
        let side: CGFloat = 96
        guard let source = CGImageSourceCreateWithURL(imageURL(name) as CFURL, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side * 2 * 2,
              ] as CFDictionary), small.width > 0, small.height > 0 else { return nil }
        let full = NSSize(width: small.width, height: small.height)
        let scale = max(side / full.width, side / full.height)
        let size = NSSize(width: full.width * scale, height: full.height * scale)
        let thumb = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            NSGraphicsContext.current?.cgContext.interpolationQuality = .high
            NSGraphicsContext.current?.cgContext.draw(small, in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                                                         width: size.width, height: size.height))
            return true
        }
        thumbnailCache.setObject(thumb, forKey: name as NSString)
        return thumb
    }

    /// Removes picture files no note points at any more.
    func sweepOrphanImages() {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: imagesDirectory.path) else { return }
        // Every file a note uses: its picture, pictures between the lines, book / film covers,
        // phone videos and carousel photos (the same list phone sync uses).
        var used = Set(notes.flatMap(\.pictureFiles))
        if let tossed = lastTossed { used.formUnion(tossed.pictureFiles) }
        for file in files where !used.contains(file) {
            // Pictures that just arrived from the phone may belong to a note that hasn't synced yet.
            let modified = (try? FileManager.default.attributesOfItem(atPath: imageURL(file).path)[.modificationDate]) as? Date
            if let modified, Date().timeIntervalSince(modified) < 600 { continue }
            try? FileManager.default.removeItem(at: imageURL(file))
        }
    }

    // MARK: Disk

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            notes = try decoder.decode([Note].self, from: data)
            // Blank stickies nobody saved aren't worth bringing back.
            notes.removeAll { !$0.saved && $0.isBlank }
        } catch {
            // Never overwrite a file we couldn't read: keep a copy next to it.
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = url.deletingLastPathComponent().appendingPathComponent("notes.unreadable-\(stamp).json")
            try? FileManager.default.copyItem(at: url, to: backup)
            NSLog("Peel: couldn't read notes.json (\(error)); kept a copy at \(backup.path)")
        }
    }

    func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveInBackground() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// One writer at a time, off the main thread, so typing never waits for the notes file.
    private static let saveQueue = DispatchQueue(label: "peel.save", qos: .utility)

    private static func write(_ notes: [Note], to url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(notes).write(to: url, options: .atomic)
        } catch {
            NSLog("Peel: couldn't save notes: \(error)")
        }
    }

    /// The debounced save while you type: a snapshot is encoded and written in the background.
    private func saveInBackground() {
        pendingSave = nil
        let snapshot = notes, url = url
        Store.saveQueue.async {
            Store.write(snapshot, to: url)
            DispatchQueue.main.async { [weak self] in self?.onSaved?() }
        }
    }

    /// Saves right now and waits (quitting, syncing).
    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        let snapshot = notes, url = url
        Store.saveQueue.sync { Store.write(snapshot, to: url) }
        onSaved?()
    }
}


// MARK: - Picture files

/// A picture's size in points, from its header (pixels, and the dots-per-inch Retina screenshots carry).
func pictureHeaderSize(at url: URL) -> NSSize? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          var width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
          var height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, width > 0, height > 0 else { return nil }
    if let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue, orientation >= 5 { swap(&width, &height) }
    let dpi = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
    let scale = dpi > 72.5 ? dpi / 72 : 1
    return NSSize(width: width / scale, height: height / scale)
}

/// Decodes a picture fully (safe to call off the main thread). The cost is its size in memory.
func decodePicture(at url: URL) -> (image: NSImage, cost: Int)? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let size = pictureHeaderSize(at: url) else { return nil }
    // Thumbnail-with-transform decodes and applies the photo's rotation in one go.
    let longest = max(size.width, size.height) * 3
    guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: max(longest, 1),
    ] as CFDictionary) else { return nil }
    return (NSImage(cgImage: cg, size: size), cg.bytesPerRow * cg.height)
}

/// What Peel stores for a picture: photos as JPEG (quality 0.85), screenshots and see-through pictures as PNG,
/// never more than 2400 pixels on the long side, and tagged with the right dots-per-inch so a Retina
/// screenshot comes back at its real size.
func pictureData(from image: NSImage, keepPNG: Bool = false) -> Data? {
    guard image.size.width > 0, image.size.height > 0 else { return nil }
    var rect = NSRect(origin: .zero, size: image.size)
    // The sharpest version on offer (a Retina screenshot has twice the pixels of its size).
    let pixelsWide = image.representations.map(\.pixelsWide).max() ?? 0
    let scale = max(1, CGFloat(pixelsWide) / image.size.width)
    guard var cg = image.cgImage(forProposedRect: &rect, context: nil, hints: [
        NSImageRep.HintKey(rawValue: "NSImageHintCTM"): NSAffineTransform(transform: AffineTransform(scale: scale)),
    ]) else { return nil }
    // Downscale big photos.
    let limit = 2400
    var pointSize = image.size
    if max(cg.width, cg.height) > limit {
        let factor = CGFloat(limit) / CGFloat(max(cg.width, cg.height))
        let w = max(1, Int((CGFloat(cg.width) * factor).rounded())), h = max(1, Int((CGFloat(cg.height) * factor).rounded()))
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let smaller = context.makeImage() else { return nil }
        cg = smaller
        if CGFloat(w) < pointSize.width { pointSize = NSSize(width: CGFloat(w), height: CGFloat(h)) }
    }
    let alpha = cg.alphaInfo
    let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(alpha) && imageHasTransparency(cg)
    let png = keepPNG || hasAlpha
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, (png ? UTType.png : UTType.jpeg).identifier as CFString, 1, nil) else { return nil }
    let dpi = 72 * Double(cg.width) / Double(pointSize.width)
    var props: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
    if !png { props[kCGImageDestinationLossyCompressionQuality] = 0.85 }
    CGImageDestinationAddImage(destination, cg, props as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
}

/// Whether any pixel is see-through (checked on a small copy, so it's quick).
private func imageHasTransparency(_ image: CGImage) -> Bool {
    // The context lets the system own its pixel memory (handing it `&array` let it write into memory that
    // was no longer valid once the call returned — a random-crash bug).
    let side = 64
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
    context.clear(CGRect(x: 0, y: 0, width: side, height: side))
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    guard let raw = context.data else { return true }
    let pixels = raw.bindMemory(to: UInt8.self, capacity: side * side * 4)
    return stride(from: 3, to: side * side * 4, by: 4).contains { pixels[$0] < 250 }
}

/// Decodes downloaded bytes and stores them the same way (for covers, previews and web pictures; works off the main thread).
func pictureData(downloaded data: Data) -> Data? {
    guard let image = NSImage(data: data) else { return nil }
    return pictureData(from: image)
}
