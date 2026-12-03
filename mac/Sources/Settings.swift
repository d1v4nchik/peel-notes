import AppKit
import Combine

/// True while running the built-in self test: windows are invisible and nothing touches real notes or settings.
var Stealth = false

enum ScreenCorner: String, CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    var title: String {
        switch self {
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        }
    }

    var spoken: String { title.lowercased().replacingOccurrences(of: " ", with: "-") }
    var isRight: Bool { self == .topRight || self == .bottomRight }
    var isTop: Bool { self == .topLeft || self == .topRight }

    /// Where the tab sits. Top corners tuck under the menu bar instead of covering it.
    func anchor(on screen: NSScreen) -> NSPoint {
        NSPoint(x: isRight ? screen.frame.maxX : screen.frame.minX,
                y: isTop ? screen.visibleFrame.maxY : screen.frame.minY)
    }

    /// The real corner of the display, which also wakes the tab.
    func hotPoint(on screen: NSScreen) -> NSPoint {
        NSPoint(x: isRight ? screen.frame.maxX : screen.frame.minX,
                y: isTop ? screen.frame.maxY : screen.frame.minY)
    }

    /// Whether macOS already has its own hot-corner action here (Quick Note lives bottom-right by default).
    var systemActionInUse: Bool {
        let key = "wvous-" + (isTop ? "t" : "b") + (isRight ? "r" : "l") + "-corner"
        if let value = UserDefaults(suiteName: "com.apple.dock")?.object(forKey: key) as? Int {
            return value > 1
        }
        return self == .bottomRight
    }
}

enum FontStyle: String, CaseIterable, Identifiable {
    case rounded, noteworthy, chalkboard, marker, typewriter, serif

    var id: String { rawValue }

    var label: String {
        switch self {
        case .rounded: return "Rounded"
        case .noteworthy: return "Handwritten"
        case .chalkboard: return "Chalkboard"
        case .marker: return "Marker"
        case .typewriter: return "Typewriter"
        case .serif: return "Bookish"
        }
    }

    func font(size: CGFloat, bold: Bool) -> NSFont {
        func system(_ design: NSFontDescriptor.SystemDesign) -> NSFont {
            let base = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
            if let descriptor = base.fontDescriptor.withDesign(design), let font = NSFont(descriptor: descriptor, size: size) {
                return font
            }
            return base
        }
        let name: String
        switch self {
        case .rounded: return system(.rounded)
        case .serif: return system(.serif)
        case .noteworthy: name = bold ? "Noteworthy-Bold" : "Noteworthy-Light"
        case .chalkboard: name = bold ? "ChalkboardSE-Bold" : "ChalkboardSE-Regular"
        case .marker: name = bold ? "MarkerFelt-Wide" : "MarkerFelt-Thin"
        case .typewriter: name = bold ? "AmericanTypewriter-Bold" : "AmericanTypewriter"
        }
        return NSFont(name: name, size: size) ?? system(.rounded)
    }
}

enum TextSize: String, CaseIterable, Identifiable {
    case small, medium, large, huge
    var id: String { rawValue }
    var label: String { ["small": "S", "medium": "M", "large": "L", "huge": "XL"][rawValue] ?? "M" }
    var scale: CGFloat { ["small": 0.88, "medium": 1, "large": 1.18, "huge": 1.42][rawValue] ?? 1 }
    var bigger: TextSize { Self.allCases[min(Self.allCases.count - 1, (Self.allCases.firstIndex(of: self) ?? 1) + 1)] }
    var smaller: TextSize { Self.allCases[max(0, (Self.allCases.firstIndex(of: self) ?? 1) - 1)] }
}

enum Theme: String, CaseIterable, Identifiable {
    /// Cute: coloured paper like real stickies, with washi tape and a folded corner.
    case sticky
    /// Calm white cards with a thin line of the note's colour.
    case serious
    /// See-through Liquid Glass, tinted with the note's colour.
    case glass
    /// The dark Cute (chosen as Cute + Dark).
    case midnight

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sticky: return "Cute"
        case .serious: return "Serious"
        case .glass: return "Glass"
        case .midnight: return "Cute"
        }
    }

    static var glassAvailable: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }
}

/// How notes look when Dark notes is on.
enum DarkLook: String, CaseIterable, Identifiable {
    /// The dimmed colour of the note (same as the phone at night).
    case charcoal
    /// Deep jewel tones of the note's colour.
    case jewel
    var id: String { rawValue }
    var label: String { ["charcoal": "Soft", "jewel": "Jewel"][rawValue]! }
}

enum FormatBarMode: String, CaseIterable, Identifiable {
    /// Slides in while you're typing in a note, out when you leave it.
    case editing
    case always
    case never
    var id: String { rawValue }
    var label: String {
        switch self {
        case .editing: return "While Typing"
        case .always: return "Always"
        case .never: return "Never"
        }
    }
}

enum PaperPattern: String, CaseIterable, Identifiable {
    case plain, dots, grid
    var id: String { rawValue }
    var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

enum PadSort: String, CaseIterable, Identifiable {
    case edited, created, title, color
    var id: String { rawValue }
    var label: String {
        switch self {
        case .edited: return "Recently Edited"
        case .created: return "Newest First"
        case .title: return "Title A–Z"
        case .color: return "Colour"
        }
    }
}

enum NoteSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var size: NSSize {
        switch self {
        case .small: return NSSize(width: 250, height: 210)
        case .medium: return NSSize(width: 264, height: 250)
        case .large: return NSSize(width: 340, height: 330)
        }
    }
}

final class Settings: ObservableObject {
    static let shared = Settings()
    static let changed = Notification.Name("PeelSettingsChanged")

    private let defaults: UserDefaults

    private init() {
        if CommandLine.arguments.contains("--selftest") || CommandLine.arguments.contains("--synctest") {
            let suite = CommandLine.arguments.contains("--synctest") ? "local.peel.synctest" : "local.peel.selftest"
            UserDefaults().removePersistentDomain(forName: suite)
            defaults = UserDefaults(suiteName: suite) ?? .standard
        } else {
            defaults = .standard
        }
    }

    /// Where settings live (the phone sync keeps its own bits here too).
    var storage: UserDefaults { defaults }

    private func notify() {
        objectWillChange.send()
        NotificationCenter.default.post(name: Settings.changed, object: nil)
    }

    var corner: ScreenCorner {
        get {
            if let raw = defaults.string(forKey: "corner"), let c = ScreenCorner(rawValue: raw) { return c }
            // First run: prefer bottom-right like Apple Notes, unless macOS is already using that corner.
            let order: [ScreenCorner] = [.bottomRight, .topRight, .bottomLeft, .topLeft]
            let pick = order.first { !$0.systemActionInUse } ?? .bottomRight
            defaults.set(pick.rawValue, forKey: "corner")
            return pick
        }
        set { defaults.set(newValue.rawValue, forKey: "corner"); notify() }
    }

    /// Show the little tab in the corner even when the pointer is elsewhere.
    var showTab: Bool {
        get { defaults.object(forKey: "showTab") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showTab"); notify() }
    }

    var pinNewNotes: Bool {
        get { defaults.object(forKey: "pinNewNotes") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "pinNewNotes"); notify() }
    }

    var lastColor: NoteColor {
        get { NoteColor(rawValue: defaults.string(forKey: "lastColor") ?? "") ?? .butter }
        set { defaults.set(newValue.rawValue, forKey: "lastColor"); notify() }
    }

    /// Pick a different colour for every new note.
    var surpriseColors: Bool {
        // On by default, like the phone: every new note gets its own colour.
        get { defaults.object(forKey: "surpriseColors") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "surpriseColors"); notify() }
    }

    var fontStyle: FontStyle {
        get { FontStyle(rawValue: defaults.string(forKey: "fontStyle") ?? "") ?? .rounded }
        set { defaults.set(newValue.rawValue, forKey: "fontStyle"); notify() }
    }

    var textSize: TextSize {
        get { TextSize(rawValue: defaults.string(forKey: "textSize") ?? "") ?? .medium }
        set { defaults.set(newValue.rawValue, forKey: "textSize"); notify() }
    }

    /// The look of the notes. Cute + Dark comes back as `.midnight`.
    var theme: Theme {
        get {
            let style = self.style
            return style == .sticky && darkNotes ? .midnight : style
        }
        set {
            // Picking Midnight or Cute directly also says dark or light.
            if newValue == .midnight || newValue == .sticky { defaults.set(newValue == .midnight, forKey: "darkNotes") }
            defaults.set((newValue == .midnight ? Theme.sticky : newValue).rawValue, forKey: "theme")
            notify()
        }
    }

    /// Cute, Serious or Glass (light or dark is `darkNotes`).
    var style: Theme {
        get {
            let raw = defaults.string(forKey: "theme") ?? ""
            if raw == "midnight" { return .sticky }
            return Theme(rawValue: raw) ?? .sticky
        }
        set { defaults.set((newValue == .midnight ? Theme.sticky : newValue).rawValue, forKey: "theme"); notify() }
    }

    /// Which dark look the notes use.
    var darkLook: DarkLook {
        get { DarkLook(rawValue: defaults.string(forKey: "darkLook") ?? "") ?? .charcoal }
        set { defaults.set(newValue.rawValue, forKey: "darkLook"); notify() }
    }

    /// Dark notes, for every style (the phone app has the same switch).
    var darkNotes: Bool {
        get { defaults.object(forKey: "darkNotes") as? Bool ?? (defaults.string(forKey: "theme") == "midnight") }
        set { defaults.set(newValue, forKey: "darkNotes"); notify() }
    }

    var paperPattern: PaperPattern {
        get { PaperPattern(rawValue: defaults.string(forKey: "paperPattern") ?? "") ?? .plain }
        set { defaults.set(newValue.rawValue, forKey: "paperPattern"); notify() }
    }

    var noteSize: NoteSize {
        get { NoteSize(rawValue: defaults.string(forKey: "noteSize") ?? "") ?? .medium }
        set { defaults.set(newValue.rawValue, forKey: "noteSize"); notify() }
    }

    /// How solid a note is while you're not pointing at it or typing in it (1 = fully solid).
    var restingOpacity: Double {
        get { min(1, max(0.35, defaults.object(forKey: "restingOpacity") as? Double ?? 1)) }
        set { defaults.set(newValue, forKey: "restingOpacity"); notify() }
    }

    /// When the row of formatting buttons shows along the bottom of a note.
    var formatBar: FormatBarMode {
        get { FormatBarMode(rawValue: defaults.string(forKey: "formatBar") ?? "") ?? .editing }
        set { defaults.set(newValue.rawValue, forKey: "formatBar"); notify() }
    }

    /// The highlighter pen ⇧⌘H uses (the last one you picked).
    var lastHighlight: HighlightColor {
        get { HighlightColor(rawValue: defaults.string(forKey: "lastHighlight") ?? "") ?? .yellow }
        set { defaults.set(newValue.rawValue, forKey: "lastHighlight") }
    }

    // MARK: Tags

    private var cachedTags: [TagInfo]?

    /// Every tag, in the order you see them, with its colour.
    var tagLibrary: [TagInfo] {
        get {
            if let cachedTags { return cachedTags }
            let decoded = defaults.data(forKey: "tagLibrary").flatMap { try? JSONDecoder().decode([TagInfo].self, from: $0) } ?? []
            cachedTags = decoded
            return decoded
        }
        set {
            cachedTags = newValue
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "tagLibrary")
            notify()
        }
    }

    func tagInfo(_ name: String) -> TagInfo? { tagLibrary.first { $0.name == name } }

    var tagsSeeded: Bool {
        get { defaults.bool(forKey: "tagsSeeded") }
        set { defaults.set(newValue, forKey: "tagsSeeded") }
    }

    var padSort: PadSort {
        get { PadSort(rawValue: defaults.string(forKey: "padSort") ?? "") ?? .edited }
        set { defaults.set(newValue.rawValue, forKey: "padSort"); notify() }
    }

    /// Tags you made up yourself, so they stay in the tag menu even when no note uses them.
    var customTags: [String] {
        get { defaults.stringArray(forKey: "customTags") ?? [] }
        set { defaults.set(newValue, forKey: "customTags"); notify() }
    }

    /// Which "what's new" note has been shown.
    var seenVersion: Int {
        get { defaults.integer(forKey: "seenVersion") }
        set { defaults.set(newValue, forKey: "seenVersion") }
    }

    var welcomed: Bool {
        get { defaults.bool(forKey: "welcomed") }
        set { defaults.set(newValue, forKey: "welcomed") }
    }
}
