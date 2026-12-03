import AppKit

// Notes are stored as plain text with a little markup, and styled live as you type:
//   **bold**  *italic*  __underline__  ~~strike~~  ==highlight==  `code`
//   # heading   ## small heading   > quote   • bullet   1. numbered   ☐ / ☑ checkbox
//   list lines can start with tabs to indent them (Tab / ⇧Tab)
//   | tables | like | this |  (a header row, then |---|---| , then rows)      ---  divider
// Markup characters are always hidden, so nothing jumps around while you type.

extension NSAttributedString.Key {
    /// On a ☐ / ☑ character: Bool, whether it's ticked. Drawn as a round checkbox.
    static let peelCheckbox = NSAttributedString.Key("peelCheckbox")
    /// On an ingredient's checkbox: the emoji drawn next to it (🌾 flour, 🥚 eggs…).
    static let peelIngredient = NSAttributedString.Key("peelIngredient")
    /// On a quoted line: draws a soft bar down the left.
    static let peelQuote = NSAttributedString.Key("peelQuote")
    /// On a "•": Int, the indent level. Drawn as a dot, ring or dash.
    static let peelBullet = NSAttributedString.Key("peelBullet")
    /// On every row of a table: Int, which table. Drawn as a grid.
    static let peelTable = NSAttributedString.Key("peelTable")
    /// On a "---" line: drawn as a soft rule.
    static let peelDivider = NSAttributedString.Key("peelDivider")
    /// On a picture line: an `ImageInfo`. The layout manager draws the picture there.
    static let peelImage = NSAttributedString.Key("peelImage")
    /// On the first character of maths inside a sentence: an `InlineMathInfo`.
    static let peelInlineMath = NSAttributedString.Key("peelInlineMath")
}

/// A typeset formula sitting inside a line of text.
final class InlineMathInfo: NSObject {
    let image: NSImage
    /// How far the formula's baseline sits above its bottom edge.
    let baseline: CGFloat
    let latex: String
    init(image: NSImage, baseline: CGFloat, latex: String) {
        self.image = image
        self.baseline = baseline
        self.latex = latex
    }
}

/// A picture between the lines (one object per line, so neighbouring pictures never merge).
final class ImageInfo: NSObject {
    let file: String
    let size: NSSize
    /// The width written in the note (0 = as wide as the note).
    let requested: Int
    /// For formulas: the typeset formula (pictures load from disk instead).
    let rendered: NSImage?
    /// For formulas: the LaTeX behind it.
    let latex: String?
    init(file: String, size: NSSize, requested: Int, rendered: NSImage? = nil, latex: String? = nil) {
        self.file = file
        self.size = size
        self.requested = requested
        self.rendered = rendered
        self.latex = latex
    }
}

// MARK: - Colours for the current theme

struct Palette {
    let theme: Theme
    let color: NoteColor
    /// Dark notes (Midnight is the dark Cute; Serious and Glass have dark versions too).
    let dark: Bool
    /// The note's layout (poem, essay…).
    var layout: NoteLayout = .standard
    /// How wide the writing area is (pictures fit inside it).
    var contentWidth: CGFloat = 230
    /// Loads a picture from Peel's images folder.
    var image: ((String) -> NSImage?)? = nil
    /// A picture's size, from its file header (so laying out never has to decode the picture).
    var imageSize: ((String) -> NSSize?)? = nil
    /// A chord sheet (chords like [Am] drawn bold and monospace).
    var chordSheet = false

    /// Charcoal, jewel or pastel (when dark).
    let look: DarkLook

    init(theme: Theme = Settings.shared.theme, color: NoteColor, dark: Bool? = nil, look: DarkLook = Settings.shared.darkLook) {
        // Every colour follows Peel's style: in the dark even the white "Notes" one turns into dark Notes.
        self.look = look
        let isDark = dark ?? (theme == .midnight || Settings.shared.darkNotes)
        var resolved = theme == .glass && !Theme.glassAvailable ? Theme.sticky : theme
        if resolved == .sticky && isDark { resolved = .midnight }
        if resolved == .midnight && dark == false { resolved = .sticky }
        self.theme = resolved
        self.dark = resolved == .midnight || (resolved != .sticky && isDark)
        self.color = color
    }

    var isDark: Bool { dark }
    /// Cute (and its dark twin): washi tape and a folded corner.
    var isCute: Bool { theme == .sticky || theme == .midnight }

    private static let night = NSColor(hex: 0x1F1C23)
    /// Apple Notes' gold.
    static let gold = NSColor(hex: 0xE0A100)
    /// Notes in dark mode: charcoal paper, soft white ink, gold.
    static let notesDark = NSColor(hex: 0x1C1C1E)
    static let charcoal = NSColor(hex: 0x1E1E21)

    /// A deep, still-colourful version of the note's colour.
    static func jewel(_ color: NoteColor, brightness: CGFloat) -> NSColor {
        let deep = color.deep.usingColorSpace(.sRGB) ?? color.deep
        return NSColor(hue: deep.hueComponent, saturation: 0.55, brightness: brightness, alpha: 1)
    }

    /// The paper itself: the note's colour fills the whole note, in every style, light or dark
    /// (clear for glass, which draws its own tinted backdrop — see `glassFill`).
    var background: NSColor {
        switch theme {
        case .sticky: return color.paper
        case .glass: return .clear
        case .serious: return dark ? night : color.paper
        case .midnight: return night
        }
    }

    /// The dark paper: the phone's night colours, or deep jewel tones if you chose Jewel.
    private var night: NSColor { look == .jewel && color != .paper ? Palette.jewel(color, brightness: 0.30) : color.night }

    /// Glass: see-through, but tinted with the note's colour.
    var glassFill: NSColor {
        if dark { return color.night.withAlphaComponent(0.86) }
        return (NSColor.white.blended(withFraction: 0.85, of: color.paper) ?? color.paper).withAlphaComponent(0.78)
    }

    /// The header: the same colour as the body, a touch lighter (not a different band).
    private func lifted(_ base: NSColor) -> NSColor {
        base.blended(withFraction: dark ? 0.12 : 0.22, of: color.edge) ?? base
    }

    /// The little colour squares (pad, menus, settings) — they match how the note looks in this style.
    var swatchFill: NSColor {
        switch theme {
        case .midnight: return background
        case .glass: return color.paper.withAlphaComponent(dark ? 0.35 : 0.7)
        case .sticky: return color.paper
        case .serious: return dark ? (Palette.notesDark.blended(withFraction: 0.2, of: color.edge) ?? Palette.notesDark) : color.paper
        }
    }
    var swatchEdge: NSColor {
        if dark { return color == .paper ? Palette.gold.withAlphaComponent(0.8) : color.edge.withAlphaComponent(0.85) }
        return color.edge
    }

    /// Serious notes: the thin line of the note's colour down the left side.
    var line: NSColor { color == .paper ? Palette.gold : (dark ? color.edge : color.deep) }

    /// The strip along the top.
    var strip: NSColor {
        switch theme {
        // Cute: the paper runs right to the top, so the washi tape shows (like the phone).
        case .sticky: return lifted(color.paper)
        // Glass: a little more of the note's colour than the body, still see-through.
        case .glass: return lifted(glassFill.withAlphaComponent(1)).withAlphaComponent(dark ? 0.35 : 0.3)
        case .serious, .midnight: return lifted(background)
        }
    }

    /// Headers of recipes, books, diary entries, lists and chord sheets: the note's colour a step deeper.
    var panel: NSColor {
        if dark { return color.night.blended(withFraction: 0.16, of: color.edge) ?? color.night }
        return color == .paper ? NSColor(hex: 0xF6F1E3) : (color.paper.blended(withFraction: 0.5, of: color.edge) ?? color.edge)
    }

    /// Footer and format bar.
    var shelf: NSColor {
        switch theme {
        case .sticky: return NoteColor.ink.withAlphaComponent(0.045)
        case .glass: return NSColor.labelColor.withAlphaComponent(0.05)
        case .serious: return dark ? NSColor.white.withAlphaComponent(0.04) : NSColor.black.withAlphaComponent(0.03)
        case .midnight: return NSColor.white.withAlphaComponent(0.04)
        }
    }

    var glassTint: NSColor? { color == .paper ? nil : (dark ? color.deep.withAlphaComponent(0.45) : color.paper.withAlphaComponent(0.55)) }

    var ink: NSColor {
        switch theme {
        case .sticky: return color == .paper ? NSColor(hex: 0x1D1D1F) : NoteColor.ink
        case .glass: return .labelColor
        case .serious: return dark ? NSColor(hex: 0xF2F2F7) : NSColor(hex: 0x1D1D1F)
        case .midnight: return color == .paper || look == .charcoal ? NSColor(hex: 0xF2F2F7) : NSColor(hex: 0xF7F2EA)
        }
    }

    /// Little buttons.
    var accent: NSColor {
        switch theme {
        case .sticky: return color.accent
        case .glass: return color == .paper ? color.deep : NSColor.labelColor.withAlphaComponent(0.75)
        case .serious: return dark ? (color == .paper ? Palette.gold : NSColor.white.withAlphaComponent(0.85)) : NSColor(hex: 0x1D1D1F).withAlphaComponent(0.55)
        case .midnight:
            if color == .paper { return Palette.gold }
            // Buttons sit on the coloured strip: soft white reads on every colour.
            return look == .charcoal ? NSColor.white.withAlphaComponent(0.85) : color.paper
        }
    }

    /// Ticked checkboxes, bullets and numbers.
    var pop: NSColor {
        if color == .paper && dark { return Palette.gold }
        // At night: the pastel edge colour, which reads on the dimmed paper.
        return dark ? color.edge : color.deep
    }

    var selection: NSColor {
        switch theme {
        case .sticky: return color.selection
        case .glass, .serious: return (dark ? color.edge : color.deep).withAlphaComponent(dark ? 0.3 : 0.22)
        case .midnight: return color.edge.withAlphaComponent(0.3)
        }
    }

    var highlight: NSColor { dark ? color.deep.withAlphaComponent(0.55) : color.highlight }
    var link: NSColor { dark ? NSColor(hex: 0x8DB8FF) : NoteColor.link }

    var appearance: NSAppearance? { NSAppearance(named: dark ? .darkAqua : .aqua) }
}

// MARK: - Fonts

enum Fonts {
    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.rounded),
           let font = NSFont(descriptor: descriptor, size: size) {
            return font
        }
        return base
    }

    static var scale: CGFloat { Settings.shared.textSize.scale }
    static func font(_ size: CGFloat, bold: Bool = false) -> NSFont { Settings.shared.fontStyle.font(size: size, bold: bold) }

    static var title: NSFont { font(18 * scale, bold: true) }
    static var heading: NSFont { font(16.5 * scale, bold: true) }
    static var subheading: NSFont { font(14.5 * scale, bold: true) }
    static var body: NSFont { font(14.5 * scale) }
    /// Markup characters shrink to nothing.
    static let hidden = NSFont.systemFont(ofSize: 0.1)
}

enum Block: Equatable {
    case heading, subheading, quote, bullet, number, check

    var prefix: String {
        switch self {
        case .heading: return "# "
        case .subheading: return "## "
        case .quote: return "> "
        case .bullet: return "• "
        case .number: return "1. "
        case .check: return "☐ "
        }
    }

    /// How many tabs a list line is indented by.
    static func level(ofPrefix prefix: String) -> Int { prefix.prefix { $0 == "\t" }.count }

    /// The marker without its indent: "\t\t☐ " → "☐ ".
    static func marker(ofPrefix prefix: String) -> String { String(prefix.drop { $0 == "\t" }) }

    static func kind(ofPrefix raw: String) -> Block? {
        let prefix = marker(ofPrefix: raw)
        switch prefix {
        case "# ": return .heading
        case "## ": return .subheading
        case "> ": return .quote
        case "• ", "- ": return .bullet
        case "☐ ", "☑ ": return .check
        default: return prefix.first?.isNumber == true ? .number : nil
        }
    }
}

enum Markup {
    private static func regex(_ pattern: String) -> NSRegularExpression {
        // Patterns are fixed strings checked by the self test.
        try! NSRegularExpression(pattern: pattern)
    }

    static let block = regex(#"^(?:## |# |> |\t{0,4}(?:• |- |☐ |☑ |\d{1,3}\. ))"#)
    static let bold = regex(#"\*\*(?=\S)(.+?)(?<=\S)\*\*"#)
    static let italic = regex(#"(?<![\*\w])\*(?=[^\s\*])([^\*\n]+?)(?<=[^\s\*])\*(?![\*\w])"#)
    static let underline = regex(#"__(?=\S)(.+?)(?<=\S)__"#)
    static let strike = regex(#"~~(?=\S)(.+?)(?<=\S)~~"#)
    /// ==yellow==, or =p=pink=p=, =g=green=g=, =b=blue=b=, =o=orange=o=, =l=lilac=l=
    static let highlight = regex(#"(==|=[pgbol]=)(?=\S)(.+?)(?<=\S)\1"#)
    static let code = regex(#"`([^`\n]+)`"#)
    static let links = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// The block marker a line starts with ("# ", "• ", "3. ", "☐ "…), if any.
    static func blockPrefix(of line: String) -> String? {
        let ns = line as NSString
        guard let match = block.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: match.range)
    }

    /// Web addresses written out in full (a bare "example.com" stays plain text).
    static func linkRanges(in text: String) -> [(NSRange, URL)] {
        let ns = text as NSString
        var result: [(NSRange, URL)] = []
        links?.enumerateMatches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match, let url = match.url, let scheme = url.scheme?.lowercased(),
                  ["http", "https", "mailto"].contains(scheme) else { return }
            let written = ns.substring(with: match.range).lowercased()
            guard written.contains("://") || written.hasPrefix("mailto:") else { return }
            result.append((match.range, url))
        }
        return result
    }
}

extension NSRange {
    /// nil for "not found" results.
    var toOptional: NSRange? { location == NSNotFound ? nil : self }
}

// MARK: - Tables

/// A text container that can be wider than the note: only table rows use the extra width
/// (so they scroll sideways); every other line still wraps at the note's edge.
final class WideTextContainer: NSTextContainer {
    /// Where ordinary lines wrap; nil when the container is just the note's width.
    var visibleWidth: CGFloat?

    override func lineFragmentRect(forProposedRect proposedRect: NSRect, at characterIndex: Int,
                                   writingDirection baseWritingDirection: NSWritingDirection,
                                   remaining remainingRect: UnsafeMutablePointer<NSRect>?) -> NSRect {
        var rect = super.lineFragmentRect(forProposedRect: proposedRect, at: characterIndex,
                                          writingDirection: baseWritingDirection, remaining: remainingRect)
        if let visibleWidth, let storage = layoutManager?.textStorage, characterIndex < storage.length,
           storage.attribute(.peelTable, at: characterIndex, effectiveRange: nil) == nil {
            rect.size.width = max(20, min(rect.width, visibleWidth - rect.minX))
        }
        return rect
    }
}

/// A markdown-style table: a header row, a |---| line, then rows.
struct TableBlock {
    /// Line ranges (without the newline), in order. Index 1 is the |---| line.
    var rows: [NSRange]
}

enum Tables {
    private static let separator = try! NSRegularExpression(pattern: #"^\s*\|(\s*:?-{2,}:?\s*\|)+\s*$"#)

    static func isRow(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).hasPrefix("|") }

    static func isSeparator(_ line: String) -> Bool {
        separator.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil
    }

    /// Groups of table lines, given every line of a note (by index).
    static func groups(_ lines: [String]) -> [ClosedRange<Int>] {
        var result: [ClosedRange<Int>] = []
        var index = 0
        while index < lines.count {
            guard isRow(lines[index]) else { index += 1; continue }
            var end = index
            while end + 1 < lines.count, isRow(lines[end + 1]) { end += 1 }
            if end > index, isSeparator(lines[index + 1]) { result.append(index...end) }
            index = end + 1
        }
        return result
    }

    static func blocks(in text: NSString) -> [TableBlock] {
        var lines: [String] = []
        var ranges: [NSRange] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byLines) { line, range, _, _ in
            lines.append(line ?? "")
            ranges.append(range)
        }
        return groups(lines).map { TableBlock(rows: Array(ranges[$0])) }
    }

    /// Where the | characters are in a line (absolute positions).
    static func pipes(in text: NSString, line: NSRange) -> [Int] {
        var result: [Int] = []
        var previous: unichar = 0
        for i in line.location..<NSMaxRange(line) {
            let c = text.character(at: i)
            if c == 124, previous != 92 { result.append(i) }   // "|" not after "\"
            previous = c
        }
        return result
    }

    /// The cells of a row ("| a | b |" → ["a", "b"]).
    static func cells(_ line: String) -> [String] {
        var parts = line.trimmingCharacters(in: .whitespaces).components(separatedBy: "|")
        if parts.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { parts.removeFirst() }
        if parts.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { parts.removeLast() }
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func template(columns: Int = 3, rows: Int = 2) -> String {
        let header = "| " + (1...columns).map { "Column \($0)" }.joined(separator: " | ") + " |"
        let line = "|" + Array(repeating: "---|", count: columns).joined()
        let row = "|" + Array(repeating: "  |", count: columns).joined()
        return ([header, line] + Array(repeating: row, count: rows)).joined(separator: "\n")
    }
}

// MARK: - What's under the cursor (lights up the format buttons)

/// Highlighter pens.
enum HighlightColor: String, CaseIterable, Identifiable {
    case yellow, pink, green, blue, orange, purple

    var id: String { rawValue }
    var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// The hidden marker written around highlighted words.
    var marker: String {
        switch self {
        case .yellow: return "=="
        case .pink: return "=p="
        case .green: return "=g="
        case .blue: return "=b="
        case .orange: return "=o="
        case .purple: return "=l="
        }
    }

    init(marker: String) {
        self = HighlightColor.allCases.first { $0.marker == marker } ?? .yellow
    }

    /// The pen colour itself (also used in exports).
    var ink: NSColor {
        switch self {
        case .yellow: return NSColor(hex: 0xFFE14D)
        case .pink: return NSColor(hex: 0xFFA3C8)
        case .green: return NSColor(hex: 0xA8E6A1)
        case .blue: return NSColor(hex: 0x9FD2FF)
        case .orange: return NSColor(hex: 0xFFC078)
        case .purple: return NSColor(hex: 0xD3B8FF)
        }
    }

    func fill(_ palette: Palette) -> NSColor { ink.withAlphaComponent(palette.isDark ? 0.42 : 0.85) }

    var swatch: NSImage {
        NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            self.ink.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 2.5), xRadius: 3, yRadius: 3).fill()
            return true
        }
    }
}

enum InlineStyle: String, CaseIterable {
    case bold = "**", italic = "*", underline = "__", strike = "~~", highlight = "==", code = "`"

    var regex: NSRegularExpression {
        switch self {
        case .bold: return Markup.bold
        case .italic: return Markup.italic
        case .underline: return Markup.underline
        case .strike: return Markup.strike
        case .highlight: return Markup.highlight
        case .code: return Markup.code
        }
    }

    /// Which regex group holds the words (highlights have the pen colour in group 1).
    var contentGroup: Int { self == .highlight ? 2 : 1 }
    var contentTemplate: String { "$\(contentGroup)" }

    /// Any of the markers that mean this style (all highlighter colours count as highlight).
    static func forMarker(_ marker: String) -> InlineStyle? {
        if let style = InlineStyle(rawValue: marker) { return style }
        return HighlightColor.allCases.contains { $0.marker == marker } ? .highlight : nil
    }

    /// Takes this style off everything inside `text` (so wrapping never nests markers).
    func strip(_ text: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: contentTemplate)
    }

    /// The marked-up run that contains the cursor (or the whole selection), if any.
    func run(in text: String, around selection: NSRange) -> (whole: NSRange, inner: NSRange, marker: String)? {
        let ns = text as NSString
        let line = ns.lineRange(for: NSRange(location: min(selection.location, ns.length), length: 0))
        for match in regex.matches(in: text, range: line) {
            let inner = match.range(at: contentGroup)
            let marker = ns.substring(with: NSRange(location: match.range.location, length: inner.location - match.range.location))
            if selection.length == 0 {
                if selection.location >= inner.location && selection.location <= NSMaxRange(inner) { return (match.range, inner, marker) }
            } else if NSIntersectionRange(inner, selection).length == selection.length || NSEqualRanges(match.range, selection) {
                return (match.range, inner, marker)
            }
        }
        return nil
    }

    func match(in text: String, around selection: NSRange) -> NSRange? { run(in: text, around: selection)?.whole }
}

enum Styler {
    static func bodyAttributes(_ palette: Palette) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2.5
        paragraph.paragraphSpacing = 2
        return [.font: Fonts.body, .foregroundColor: palette.ink, .paragraphStyle: paragraph]
    }

    static func titleAttributes(_ palette: Palette) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacing = 6
        return [.font: Fonts.title, .foregroundColor: palette.ink, .paragraphStyle: paragraph]
    }

    private static func headingAttributes(_ font: NSFont, _ palette: Palette) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacingBefore = 5
        paragraph.paragraphSpacing = 3
        return [.font: font, .foregroundColor: palette.ink, .paragraphStyle: paragraph]
    }

    /// Restyles the whole note.
    /// The widest table from the last `apply`, at the size it's drawn (0 if none) — wider than the note means it scrolls sideways.
    static var widestTable: CGFloat = 0

    static func apply(to storage: NSTextStorage, palette: Palette) {
        let text = storage.string as NSString
        let full = NSRange(location: 0, length: text.length)
        widestTable = 0
        guard full.length > 0 else { return }

        let ink = palette.ink
        let body = bodyAttributes(palette)
        let title = titleAttributes(palette)
        let bodyFont = Fonts.body
        storage.setAttributes(body, range: full)
        var markers: [NSRange] = []
        var listMarkers: [(NSRange, CGFloat)] = []

        let tables = Tables.blocks(in: text)
        let tableLines = Set(tables.flatMap { $0.rows.map(\.location) })

        // Lines the layout (poem, essay…) applies to: (whole paragraph, is it the title / a heading).
        var flowing: [(NSRange, Bool)] = []

        // Lines: title, headings, quotes, lists, dividers, pictures.
        text.enumerateSubstrings(in: full, options: .byLines) { line, range, enclosing, _ in
            guard let line else { return }
            if tableLines.contains(range.location) { return }
            if let latex = MathRender.formula(in: line) {
                styleFormula(latex, range: range, enclosing: enclosing, in: storage, palette: palette)
                return
            }
            if let picture = InlineImage.parse(line.trimmingCharacters(in: .whitespaces)) {
                stylePicture(picture, range: range, enclosing: enclosing, in: storage, palette: palette)
                return
            }
            let isTitle = range.location == 0
            if !isTitle, line.trimmingCharacters(in: .whitespaces) == "---" {
                storage.addAttributes([.foregroundColor: NSColor.clear, .peelDivider: true], range: range)
                return
            }
            if isTitle { storage.addAttributes(title, range: enclosing) }
            let blockKind = Markup.blockPrefix(of: line).flatMap(Block.kind(ofPrefix:))
            if blockKind == nil || blockKind == .heading || blockKind == .subheading {
                flowing.append((enclosing, isTitle || blockKind != nil))
            }
            guard let prefix = Markup.blockPrefix(of: line), let kind = Block.kind(ofPrefix: prefix) else { return }

            let prefixLength = (prefix as NSString).length
            let prefixRange = NSRange(location: range.location, length: prefixLength)
            let content = NSRange(location: range.location + prefixLength, length: range.length - prefixLength)
            let lineFont = isTitle ? Fonts.title : bodyFont
            let base = ((isTitle ? title : body)[.paragraphStyle] as? NSParagraphStyle) ?? NSParagraphStyle.default

            switch kind {
            case .heading, .subheading:
                if !isTitle {
                    storage.addAttributes(headingAttributes(kind == .heading ? Fonts.heading : Fonts.subheading, palette), range: enclosing)
                }
                markers.append(prefixRange)
            case .quote:
                let paragraph = (base.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                paragraph.firstLineHeadIndent = 14
                paragraph.headIndent = 14
                storage.addAttributes([.paragraphStyle: paragraph, .obliqueness: 0.12, .peelQuote: true,
                                       .foregroundColor: ink.withAlphaComponent(0.7)], range: enclosing)
                markers.append(prefixRange)
            case .bullet, .number, .check:
                // Every list marker sits in the same-width column, so all list text lines up,
                // and wrapped lines line up with the text, not the marker.
                let level = Block.level(ofPrefix: prefix)
                let indent = CGFloat(level) * round(lineFont.pointSize * 1.45)
                let column = round(lineFont.pointSize * 1.55)
                let paragraph = (base.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                paragraph.firstLineHeadIndent = indent
                paragraph.headIndent = indent + column
                paragraph.paragraphSpacing = 3.5
                paragraph.tabStops = []
                paragraph.defaultTabInterval = 0.01   // the indent tabs take no room of their own
                storage.addAttribute(.paragraphStyle, value: paragraph, range: enclosing)
                if level > 0 { markers.append(NSRange(location: range.location, length: level)) }

                let markerRange = NSRange(location: range.location + level, length: prefixLength - level)
                let first = NSRange(location: markerRange.location, length: 1)
                listMarkers.append((markerRange, column))
                switch kind {
                case .check:
                    let checked = Block.marker(ofPrefix: prefix).hasPrefix("☑")
                    storage.addAttributes([.peelCheckbox: checked, .foregroundColor: NSColor.clear], range: first)
                    if checked, content.length > 0 {
                        storage.addAttributes([
                            .foregroundColor: ink.withAlphaComponent(0.4),
                            .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                            .strikethroughColor: ink.withAlphaComponent(0.3),
                        ], range: content)
                    }
                case .bullet:
                    storage.addAttributes([.peelBullet: level, .foregroundColor: NSColor.clear], range: first)
                default:
                    storage.addAttributes([.foregroundColor: palette.pop,
                                           .font: Fonts.font(lineFont.pointSize * 0.92, bold: true)], range: markerRange)
                }
            }
        }

        // Links become clickable.
        let links = Markup.linkRanges(in: storage.string)
        for (range, url) in links { storage.addAttribute(.link, value: url, range: range) }

        func inline(_ regex: NSRegularExpression, markerLength: Int, _ style: (NSRange) -> Void) {
            for match in regex.matches(in: storage.string, options: [], range: full) {
                if links.contains(where: { NSIntersectionRange($0.0, match.range).length > 0 }) { continue }
                style(match.range(at: 1))
                markers.append(NSRange(location: match.range.location, length: markerLength))
                markers.append(NSRange(location: NSMaxRange(match.range) - markerLength, length: markerLength))
            }
        }

        func fontRuns(in range: NSRange) -> [(NSFont, NSRange)] {
            var runs: [(NSFont, NSRange)] = []
            storage.enumerateAttribute(.font, in: range, options: []) { value, sub, _ in
                runs.append(((value as? NSFont) ?? bodyFont, sub))
            }
            return runs
        }

        inline(Markup.bold, markerLength: 2) { range in
            for (font, sub) in fontRuns(in: range) {
                let bolder = Fonts.font(font.pointSize, bold: true)
                storage.addAttribute(.font, value: bolder, range: sub)
                // Already-bold lines (the title, headings) get a heavier stroke so bold still shows.
                if bolder.fontName == font.fontName { storage.addAttribute(.strokeWidth, value: -2.5, range: sub) }
            }
        }
        inline(Markup.italic, markerLength: 1) { storage.addAttribute(.obliqueness, value: 0.2, range: $0) }
        inline(Markup.underline, markerLength: 2) {
            storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: $0)
        }
        inline(Markup.strike, markerLength: 2) {
            storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: $0)
        }
        // Highlighter pens: the marker says which colour.
        for match in Markup.highlight.matches(in: storage.string, options: [], range: full) {
            if links.contains(where: { NSIntersectionRange($0.0, match.range).length > 0 }) { continue }
            let open = match.range(at: 1)
            let pen = HighlightColor(marker: text.substring(with: open))
            storage.addAttribute(.backgroundColor, value: pen.fill(palette), range: match.range(at: 2))
            markers.append(open)
            markers.append(NSRange(location: NSMaxRange(match.range) - open.length, length: open.length))
        }
        inline(Markup.code, markerLength: 1) { range in
            for (font, sub) in fontRuns(in: range) {
                storage.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: font.pointSize * 0.9, weight: .regular), range: sub)
            }
            storage.addAttribute(.backgroundColor, value: ink.withAlphaComponent(0.08), range: range)
        }

        applyLayout(palette.layout, to: flowing, in: storage)

        // Markup characters are invisible.
        for marker in markers {
            storage.addAttributes([.font: Fonts.hidden, .foregroundColor: NSColor.clear], range: marker)
            storage.removeAttribute(.backgroundColor, range: marker)
            storage.removeAttribute(.strokeWidth, range: marker)
        }

        // We just replaced every font, so let the system swap fallback fonts back in for ♡, emoji…
        storage.fixFontAttribute(in: full)

        // Maths inside sentences: hidden source, a typeset formula drawn in its place.
        styleInlineMath(in: storage, palette: palette, bodyFont: bodyFont)

        // Tables: hide the pipes, line the columns up, and let the layout manager draw the grid.
        for table in tables {
            styleTable(table, in: storage, palette: palette, bodyFont: bodyFont)
        }

        // Stretch the space after each marker so the text starts exactly at the list column.
        for (marker, column) in listMarkers where marker.length >= 2 {
            let natural = storage.attributedSubstring(from: marker).size().width
            let space = NSRange(location: NSMaxRange(marker) - 1, length: 1)
            storage.addAttribute(.kern, value: max(0, column - natural), range: space)
        }

        if palette.chordSheet { styleChords(in: storage, palette: palette) }
        styleIngredients(in: storage)
    }

    /// Recipes: under the ingredients heading, each ☐ line gets a little emoji for what it is.
    static func styleIngredients(in storage: NSTextStorage) {
        let text = storage.string as NSString
        guard text.range(of: "## ").location != NSNotFound else { return }
        var inIngredients = false
        var location = 0
        while location < text.length {
            let range = text.lineRange(for: NSRange(location: location, length: 0))
            let line = text.substring(with: range).trimmingCharacters(in: .newlines)
            if line.hasPrefix("#") {
                inIngredients = Recipes.isIngredientHeader(line.trimmingCharacters(in: CharacterSet(charactersIn: "# ")))
            } else if inIngredients, line.hasPrefix("☐ ") || line.hasPrefix("☑ "), let icon = Recipes.icon(for: String(line.dropFirst(2))) {
                let space = NSRange(location: range.location + 1, length: 1)
                let font = (storage.attribute(.font, at: min(range.location + 2, text.length - 1), effectiveRange: nil) as? NSFont) ?? Fonts.body
                let width = (icon as NSString).size(withAttributes: [.font: font]).width + 5
                let kern = (storage.attribute(.kern, at: space.location, effectiveRange: nil) as? CGFloat) ?? 0
                storage.addAttribute(.kern, value: kern + width, range: space)
                storage.addAttribute(.peelIngredient, value: icon, range: NSRange(location: range.location, length: 1))
            }
            location = NSMaxRange(range)
        }
    }

    /// Chord sheets: monospace so chords sit over the right words, and [Am] in bold in the note's colour.
    static func styleChords(in storage: NSTextStorage, palette: Palette) {
        let text = storage.string as NSString
        let first = text.lineRange(for: NSRange(location: 0, length: 0))
        guard NSMaxRange(first) < text.length else { return }
        let sheet = NSRange(location: NSMaxRange(first), length: text.length - NSMaxRange(first))
        let size = Fonts.body.pointSize * 0.9
        storage.enumerateAttribute(.font, in: sheet, options: []) { value, range, _ in
            guard let font = value as? NSFont, font.pointSize >= 1 else { return }
            let bold = NSFontManager.shared.traits(of: font).contains(.boldFontMask)
            storage.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular), range: range)
        }
        for match in Kinds.chord.matches(in: storage.string, range: sheet) {
            storage.addAttributes([.font: NSFont.monospacedSystemFont(ofSize: size, weight: .bold), .foregroundColor: palette.pop],
                                  range: match.range(at: 1))
            for bracket in [NSRange(location: match.range.location, length: 1), NSRange(location: NSMaxRange(match.range) - 1, length: 1)] {
                storage.addAttribute(.foregroundColor, value: palette.pop.withAlphaComponent(0.35), range: bracket)
            }
        }
    }
}

extension Styler {
    /// Poem, centred, essay or compact: alignment and spacing for ordinary lines.
    static func applyLayout(_ layout: NoteLayout, to lines: [(NSRange, Bool)], in storage: NSTextStorage) {
        guard layout != .standard else { return }
        for (range, isHeading) in lines {
            guard range.length > 0,
                  let current = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle,
                  let style = current.mutableCopy() as? NSMutableParagraphStyle else { continue }
            switch layout {
            case .standard:
                break
            case .poem:
                style.alignment = .center
                style.lineSpacing = 6
                style.paragraphSpacing = isHeading ? 10 : 5
            case .essay:
                style.alignment = isHeading ? .natural : .justified
                if !isHeading { style.firstLineHeadIndent = 22 }
                style.lineSpacing = 3.5
                style.paragraphSpacing = 8
            }
            storage.addAttribute(.paragraphStyle, value: style, range: range)
        }
    }

    /// A formula line: typeset and drawn centred; the LaTeX underneath is hidden.
    static func styleFormula(_ latex: String, range: NSRange, enclosing: NSRange, in storage: NSTextStorage, palette: Palette) {
        var size = Fonts.body.pointSize * 1.45
        var image = MathRender.image(latex, size: size, color: palette.ink)
        let available = max(60, palette.contentWidth)
        if image.size.width > available {
            size = max(9, size * available / image.size.width)
            image = MathRender.image(latex, size: size, color: palette.ink)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = image.size.height + 8
        paragraph.maximumLineHeight = image.size.height + 8
        paragraph.alignment = .center
        let info = ImageInfo(file: "formula", size: image.size, requested: -1, rendered: image, latex: latex)
        storage.addAttributes([.paragraphStyle: paragraph, .peelImage: info], range: enclosing)
        storage.addAttributes([.font: Fonts.hidden, .foregroundColor: NSColor.clear], range: range)
    }

    static func styleInlineMath(in storage: NSTextStorage, palette: Palette, bodyFont: NSFont) {
        let text = storage.string as NSString
        for match in MathRender.inlinePattern.matches(in: storage.string, range: NSRange(location: 0, length: text.length)) {
            let latex = text.substring(with: match.range(at: 1))
            let lineStart = text.lineRange(for: NSRange(location: match.range.location, length: 0)).location
            let size = (lineStart == 0 ? Fonts.title.pointSize : bodyFont.pointSize) * 1.1
            let (image, baseline) = MathRender.render(latex, size: size, color: palette.ink, padding: 0.06)
            storage.addAttributes([.font: Fonts.hidden, .foregroundColor: NSColor.clear], range: match.range)
            storage.removeAttribute(.backgroundColor, range: match.range)
            let first = NSRange(location: match.range.location, length: 1)
            storage.addAttributes([.peelInlineMath: InlineMathInfo(image: image, baseline: baseline, latex: latex), .kern: image.size.width + 1], range: first)
            // The line grows to fit tall maths (fractions).
            let paragraph = text.paragraphRange(for: match.range)
            if let style = (storage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle)?
                .mutableCopy() as? NSMutableParagraphStyle, style.maximumLineHeight == 0 {
                style.minimumLineHeight = max(style.minimumLineHeight, image.size.height + 3)
                storage.addAttribute(.paragraphStyle, value: style, range: paragraph)
            }
        }
    }

    /// A picture line: the words vanish and the line becomes as tall as the picture.
    static func stylePicture(_ picture: (file: String, width: Int), range: NSRange, enclosing: NSRange,
                             in storage: NSTextStorage, palette: Palette) {
        let available = max(60, palette.contentWidth)
        let width = picture.width > 0 ? min(CGFloat(picture.width), available) : available
        var height: CGFloat = 70
        if let size = palette.imageSize?(picture.file) ?? palette.image?(picture.file)?.size, size.width > 0 {
            height = round(width * size.height / size.width)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = height + 12
        paragraph.maximumLineHeight = height + 12
        paragraph.alignment = palette.layout == .poem ? .center : .natural
        let info = ImageInfo(file: picture.file, size: NSSize(width: width, height: height), requested: picture.width)
        storage.addAttributes([.paragraphStyle: paragraph, .peelImage: info], range: enclosing)
        storage.addAttributes([.font: Fonts.hidden, .foregroundColor: NSColor.clear], range: range)
    }

    static func styleTable(_ table: TableBlock, in storage: NSTextStorage, palette: Palette, bodyFont: NSFont) {
        let text = storage.string as NSString
        let id = table.rows[0].location
        let pad: CGFloat = 8
        let available = max(120, palette.contentWidth - 4)

        /// Sets every visible character of the table to the table font at `size`
        /// (hidden markup and maths placeholders stay hidden), and returns the column widths.
        func measure(size: CGFloat) -> (widths: [CGFloat], layouts: [[(pipe: Int, cell: NSRange)]]) {
            for (index, row) in table.rows.enumerated() where index != 1 {
                // Maths in the cells follows the table's size.
                storage.enumerateAttribute(.peelInlineMath, in: row, options: []) { value, sub, _ in
                    guard let info = value as? InlineMathInfo else { return }
                    let (image, baseline) = MathRender.render(info.latex, size: size * 1.04, color: palette.ink, padding: 0.06)
                    storage.addAttributes([.peelInlineMath: InlineMathInfo(image: image, baseline: baseline, latex: info.latex),
                                           .kern: image.size.width + 1], range: sub)
                }
                storage.enumerateAttribute(.font, in: row, options: []) { value, sub, _ in
                    let current = (value as? NSFont) ?? bodyFont
                    if current.pointSize < 1 { return }
                    let bold = index == 0 || NSFontManager.shared.traits(of: current).contains(.boldFontMask)
                    storage.addAttribute(.font, value: Fonts.font(size, bold: bold), range: sub)
                }
                storage.removeAttribute(.strokeWidth, range: row)
            }
            var widths: [CGFloat] = []
            var layouts: [[(pipe: Int, cell: NSRange)]] = []
            for (index, row) in table.rows.enumerated() where index != 1 {
                let pipes = Tables.pipes(in: text, line: row)
                var cells: [(Int, NSRange)] = []
                for (column, pipe) in pipes.enumerated() where column < pipes.count - 1 {
                    let cell = NSRange(location: pipe + 1, length: pipes[column + 1] - pipe - 1)
                    let trimmed = trimmedRange(cell, in: text)
                    let width = trimmed.length > 0 ? storage.attributedSubstring(from: trimmed).size().width : 0
                    if widths.count <= column { widths.append(0) }
                    widths[column] = max(widths[column], width)
                    cells.append((pipe, cell))
                }
                layouts.append(cells)
            }
            return (widths, layouts)
        }

        // Too wide for the note? The table shrinks a little to fit; past that it stays readable and scrolls sideways.
        var size = bodyFont.pointSize * 0.93
        var (widths, layouts) = measure(size: size)
        let natural = widths.reduce(0) { $0 + $1 + pad * 2 } + 2
        if natural > available {
            size = max(bodyFont.pointSize * 0.66, size * available / natural)
            (widths, layouts) = measure(size: size)
        }
        widestTable = max(widestTable, widths.reduce(0) { $0 + $1 + pad * 2 } + 2 + pad)
        let font = Fonts.font(size)

        for (index, row) in table.rows.enumerated() {
            let enclosing = text.paragraphRange(for: row)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byClipping
            if index == 1 {
                // The |---| line folds away to nothing.
                paragraph.minimumLineHeight = 0.5
                paragraph.maximumLineHeight = 0.5
                storage.addAttributes([.font: Fonts.hidden, .foregroundColor: NSColor.clear, .paragraphStyle: paragraph,
                                       .peelTable: id], range: enclosing)
                continue
            }
            // Rows grow to fit maths (fractions) inside them.
            var tallest: CGFloat = 0
            storage.enumerateAttribute(.peelInlineMath, in: row, options: []) { value, _, _ in
                if let info = value as? InlineMathInfo { tallest = max(tallest, info.image.size.height) }
            }
            paragraph.minimumLineHeight = max(ceil(font.ascender - font.descender + font.leading) + 10, tallest + 8)
            storage.addAttributes([.paragraphStyle: paragraph, .peelTable: id, .baselineOffset: 4], range: enclosing)
        }

        for (index, row) in table.rows.enumerated() where index != 1 {
            for pipe in Tables.pipes(in: text, line: row) {
                storage.addAttributes([.foregroundColor: NSColor.clear, .font: font], range: NSRange(location: pipe, length: 1))
            }
        }

        // Pad every cell out to its column's width.
        for cells in layouts {
            for (column, entry) in cells.enumerated() where column < widths.count {
                let trimmed = trimmedRange(entry.cell, in: text)
                for space in [NSRange(location: entry.cell.location, length: trimmed.location - entry.cell.location),
                              NSRange(location: NSMaxRange(trimmed), length: NSMaxRange(entry.cell) - NSMaxRange(trimmed))]
                where space.length > 0 {
                    storage.addAttribute(.font, value: Fonts.hidden, range: space)
                }
                let used = trimmed.length > 0 ? storage.attributedSubstring(from: trimmed).size().width : 0
                let gap = NSRange(location: entry.pipe, length: 1)
                storage.addAttribute(.kern, value: pad, range: gap)
                let extra = widths[column] - used + pad
                if trimmed.length > 0 {
                    let last = NSRange(location: NSMaxRange(trimmed) - 1, length: 1)
                    let existing = (storage.attribute(.kern, at: last.location, effectiveRange: nil) as? CGFloat) ?? 0
                    storage.addAttribute(.kern, value: existing + extra, range: last)
                } else {
                    storage.addAttribute(.kern, value: pad + extra, range: gap)
                }
            }
        }
    }

    private static func trimmedRange(_ range: NSRange, in text: NSString) -> NSRange {
        var start = range.location, end = NSMaxRange(range)
        while start < end, text.character(at: start) == 32 { start += 1 }
        while end > start, text.character(at: end - 1) == 32 { end -= 1 }
        return NSRange(location: start, length: end - start)
    }
}

// MARK: - Drawing round checkboxes and quote bars

final class NoteLayoutManager: NSLayoutManager {
    var palette = Palette(color: .butter)
    /// The picture line being pointed at or worked on (shows its outline and resize handle).
    var activeImage: Int?

    /// Where a picture is drawn, in text-container coordinates.
    func imageRect(_ info: ImageInfo, at index: Int) -> NSRect? {
        guard let storage = textStorage, let container = textContainers.first, index < storage.length else { return nil }
        let glyph = glyphIndexForCharacter(at: index)
        let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let pad = container.lineFragmentPadding
        let available = container.size.width - pad * 2
        let style = storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
        let x = line.minX + pad + (style?.alignment == .center ? max(0, (available - info.size.width) / 2) : 0)
        return NSRect(x: x, y: line.minY + (info.rendered != nil ? 4 : 6), width: info.size.width, height: info.size.height)
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, let container = textContainers.first else { return }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)

        storage.enumerateAttribute(.peelQuote, in: characters, options: []) { value, range, _ in
            guard value != nil else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var top = CGFloat.greatestFiniteMagnitude, bottom: CGFloat = 0
            enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
                top = min(top, used.minY)
                bottom = max(bottom, used.maxY)
            }
            guard bottom > top else { return }
            let x = origin.x + container.lineFragmentPadding + 2
            let bar = NSBezierPath(roundedRect: NSRect(x: x, y: origin.y + top + 2, width: 3, height: bottom - top - 4), xRadius: 1.5, yRadius: 1.5)
            palette.pop.withAlphaComponent(0.55).setFill()
            bar.fill()
        }

        storage.enumerateAttribute(.peelImage, in: characters, options: []) { value, range, _ in
            guard let info = value as? ImageInfo, var rect = imageRect(info, at: range.location) else { return }
            rect.origin.x += origin.x
            rect.origin.y += origin.y
            if let formula = info.rendered {
                // Formulas: no frame; a soft glow when pointed at.
                if activeImage == range.location {
                    palette.pop.withAlphaComponent(0.12).setFill()
                    NSBezierPath(roundedRect: rect.insetBy(dx: -4, dy: -2), xRadius: 8, yRadius: 8).fill()
                }
                formula.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                return
            }
            let shape = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            if let image = palette.image?(info.file) {
                image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                palette.ink.withAlphaComponent(0.06).setFill()
                rect.fill()
            }
            NSGraphicsContext.restoreGraphicsState()
            if activeImage == range.location {
                shape.lineWidth = 2
                palette.pop.setStroke()
                shape.stroke()
                // Resize handle, bottom-right.
                let knob = NSRect(x: rect.maxX - 8, y: rect.maxY - 8, width: 14, height: 14)
                NSColor.white.setFill()
                NSBezierPath(ovalIn: knob).fill()
                let ring = NSBezierPath(ovalIn: knob.insetBy(dx: 1, dy: 1))
                ring.lineWidth = 2
                palette.pop.setStroke()
                ring.stroke()
            } else {
                shape.lineWidth = 1
                palette.ink.withAlphaComponent(0.1).setStroke()
                shape.stroke()
            }
        }

        storage.enumerateAttribute(.peelInlineMath, in: characters, options: []) { value, range, _ in
            guard let info = value as? InlineMathInfo else { return }
            let glyph = glyphIndexForCharacter(at: range.location)
            let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let position = location(forGlyphAt: glyph)
            let lifted = (storage.attribute(.baselineOffset, at: range.location, effectiveRange: nil) as? CGFloat) ?? 0
            let baseline = origin.y + line.minY + position.y - lifted
            let size = info.image.size
            let rect = NSRect(x: origin.x + line.minX + position.x, y: baseline - (size.height - info.baseline), width: size.width, height: size.height)
            info.image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }

        storage.enumerateAttribute(.peelDivider, in: characters, options: []) { value, range, _ in
            guard value != nil else { return }
            let glyph = glyphIndexForCharacter(at: range.location)
            let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let y = origin.y + line.midY
            let inset = container.lineFragmentPadding + 2
            let rule = NSBezierPath()
            rule.move(to: NSPoint(x: origin.x + inset, y: y))
            rule.line(to: NSPoint(x: origin.x + container.size.width - inset, y: y))
            rule.lineWidth = 1.5
            rule.lineCapStyle = .round
            rule.setLineDash([2, 5], count: 2, phase: 0)
            palette.ink.withAlphaComponent(0.25).setStroke()
            rule.stroke()
        }

        var drawnTables = Set<Int>()
        storage.enumerateAttribute(.peelTable, in: characters, options: []) { value, _, _ in
            guard let id = value as? Int, drawnTables.insert(id).inserted else { return }
            drawTable(id, storage: storage, origin: origin)
        }

        /// Where a list marker sits: its left edge, the baseline, and the font of the words after it.
        func spot(_ index: Int) -> (x: CGFloat, baseline: CGFloat, font: NSFont) {
            let glyph = glyphIndexForCharacter(at: index)
            let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let position = location(forGlyphAt: glyph)
            let font = (storage.attribute(.font, at: min(index + 2, storage.length - 1), effectiveRange: nil) as? NSFont) ?? Fonts.body
            return (origin.x + line.minX + position.x, origin.y + line.minY + position.y, font)
        }

        storage.enumerateAttribute(.peelCheckbox, in: characters, options: []) { value, range, _ in
            guard let checked = value as? Bool else { return }
            let (x, baseline, font) = spot(range.location)
            let diameter = round(font.capHeight * 1.6)
            let centerY = baseline - font.capHeight / 2
            let circle = NSRect(x: x + 1, y: centerY - diameter / 2, width: diameter, height: diameter)
            NoteLayoutManager.drawCheckbox(in: circle, checked: checked, palette: palette)
            if let icon = storage.attribute(.peelIngredient, at: range.location, effectiveRange: nil) as? String {
                let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: font.pointSize * 0.9)]
                let size = (icon as NSString).size(withAttributes: attributes)
                // Sits just after the box, where the extra space was made for it.
                let spaceGlyph = glyphIndexForCharacter(at: range.location + 1)
                let afterBox = origin.x + lineFragmentRect(forGlyphAt: spaceGlyph, effectiveRange: nil).minX + location(forGlyphAt: spaceGlyph).x
                let x = max(circle.maxX + 4, afterBox + 4)
                (icon as NSString).draw(at: NSPoint(x: x, y: centerY - size.height / 2), withAttributes: attributes)
            }
        }

        storage.enumerateAttribute(.peelBullet, in: characters, options: []) { value, range, _ in
            guard let level = value as? Int else { return }
            let (x, baseline, font) = spot(range.location)
            let size = max(5, round(font.xHeight * 0.62))
            let center = NSPoint(x: x + font.pointSize * 0.42, y: baseline - font.xHeight / 2)
            let rect = NSRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
            switch level % 3 {
            case 0:
                palette.pop.setFill()
                NSBezierPath(ovalIn: rect).fill()
            case 1:
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 0.7, dy: 0.7))
                ring.lineWidth = 1.4
                palette.pop.setStroke()
                ring.stroke()
            default:
                palette.pop.withAlphaComponent(0.8).setFill()
                NSBezierPath(roundedRect: NSRect(x: rect.minX, y: center.y - 1, width: size, height: 2), xRadius: 1, yRadius: 1).fill()
            }
        }
    }

    private func drawTable(_ id: Int, storage: NSTextStorage, origin: NSPoint) {
        guard id < storage.length else { return }
        var whole = NSRange()
        _ = storage.attribute(.peelTable, at: id, longestEffectiveRange: &whole, in: NSRange(location: 0, length: storage.length))
        let text = storage.string as NSString
        var rows: [NSRect] = []
        var firstLine: NSRange?
        text.enumerateSubstrings(in: whole, options: [.byLines, .substringNotRequired]) { _, range, _, _ in
            let glyph = self.glyphIndexForCharacter(at: range.location)
            let rect = self.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            let line = self.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            if line.height < 3 { return }   // the folded |---| line
            rows.append(NSRect(x: line.minX, y: line.minY, width: rect.width, height: line.height))
            if firstLine == nil { firstLine = range }
        }
        guard let firstLine, let top = rows.first, let bottom = rows.last else { return }

        // Column lines go where the header row's pipes are.
        let xs = Tables.pipes(in: text, line: firstLine).map { pipe -> CGFloat in
            let glyph = glyphIndexForCharacter(at: pipe)
            let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            return origin.x + line.minX + location(forGlyphAt: glyph).x + 1
        }
        guard let left = xs.first, let right = xs.last, right > left else { return }
        let frame = NSRect(x: left, y: origin.y + top.minY + 1, width: right - left, height: bottom.maxY - top.minY - 2)
        let outline = NSBezierPath(roundedRect: frame, xRadius: 7, yRadius: 7)

        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        palette.pop.withAlphaComponent(palette.isDark ? 0.22 : 0.13).setFill()
        NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: top.height - 1).fill()
        palette.ink.withAlphaComponent(0.1).setFill()
        for row in rows.dropFirst() { NSRect(x: frame.minX, y: origin.y + row.minY, width: frame.width, height: 1).fill() }
        for x in xs.dropFirst().dropLast() { NSRect(x: x, y: frame.minY, width: 1, height: frame.height).fill() }
        NSGraphicsContext.restoreGraphicsState()

        outline.lineWidth = 1
        palette.ink.withAlphaComponent(0.18).setStroke()
        outline.stroke()
    }

    static func drawCheckbox(in circle: NSRect, checked: Bool, palette: Palette) {
        if checked {
            palette.pop.setFill()
            NSBezierPath(ovalIn: circle).fill()
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: circle.minX + circle.width * 0.28, y: circle.midY + circle.height * 0.02))
            tick.line(to: NSPoint(x: circle.minX + circle.width * 0.44, y: circle.midY + circle.height * 0.18))
            tick.line(to: NSPoint(x: circle.minX + circle.width * 0.73, y: circle.midY - circle.height * 0.17))
            tick.lineWidth = max(1.6, circle.width * 0.13)
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            (palette.isDark ? NSColor(hex: 0x1F1C23) : NSColor.white).setStroke()
            tick.stroke()
        } else {
            let ring = NSBezierPath(ovalIn: circle.insetBy(dx: 0.8, dy: 0.8))
            ring.lineWidth = 1.6
            palette.pop.withAlphaComponent(palette.isDark ? 0.7 : 0.55).setStroke()
            ring.stroke()
        }
    }
}

extension NSColor {
    /// Brightness that works for any colour space.
    var brightnessComponentSafe: CGFloat { (usingColorSpace(.sRGB) ?? self).brightnessComponent }
}
