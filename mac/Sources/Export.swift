import AppKit
import ApplicationServices
import UniformTypeIdentifiers

/// Turns notes into documents that look like they do in Peel: headings, bold, highlights,
/// checklists, quotes, links and pictures all come across to Google Docs, Pages, Word and Notion.
enum Exporter {
    // MARK: Fonts that exist in Google Docs, with the Mac font as a fallback for Pages and Word.

    private static func fontFamily(_ style: FontStyle) -> String {
        switch style {
        case .rounded: return "'Nunito', 'SF Pro Rounded', -apple-system, 'Helvetica Neue', sans-serif"
        case .noteworthy: return "'Caveat', 'Noteworthy', cursive"
        case .chalkboard: return "'Patrick Hand', 'Chalkboard SE', cursive"
        case .marker: return "'Permanent Marker', 'Marker Felt', cursive"
        case .typewriter: return "'Courier Prime', 'American Typewriter', 'Courier New', monospace"
        case .serif: return "'Lora', 'New York', Georgia, serif"
        }
    }

    private static func hex(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? color
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)),
                      Int(round(c.blueComponent * 255)))
    }

    /// A solid version of a see-through colour, as it would look on white paper.
    private static func onWhite(_ color: NSColor) -> NSColor {
        let c = color.usingColorSpace(.sRGB) ?? color
        return NSColor.white.blended(withFraction: c.alphaComponent, of: c.withAlphaComponent(1)) ?? c
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: HTML (what Google Docs and Notion read when you paste)

    private static func inlineHTML(_ raw: String, color: NoteColor) -> String {
        // Links first, on the raw text, so their addresses aren't mangled by other markup.
        var pieces: [(String, Bool)] = []   // (text, isAlreadyHTML)
        let ns = raw as NSString
        var cursor = 0
        // Maths inside the sentence becomes a small formula picture; links stay links.
        var spans: [(NSRange, String)] = Markup.linkRanges(in: raw).map { range, url in
            (range, "<a href=\"\(escape(url.absoluteString))\" style=\"color:#2F66D0\">\(escape(ns.substring(with: range)))</a>")
        }
        for match in MathRender.inlinePattern.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            let latex = ns.substring(with: match.range(at: 1))
            if let picture = MathRender.png(latex, size: 15, color: NSColor(hex: 0x3B302A)) {
                spans.append((match.range, "<img src=\"data:image/png;base64,\(picture.data.base64EncodedString())\" width=\"\(picture.width)\" "
                              + "alt=\"\(escape(MathRender.plain(latex)))\" style=\"vertical-align:middle\">"))
            }
        }
        spans.sort { $0.0.location < $1.0.location }
        for (range, html) in spans where range.location >= cursor {
            if range.location > cursor { pieces.append((ns.substring(with: NSRange(location: cursor, length: range.location - cursor)), false)) }
            pieces.append((html, true))
            cursor = NSMaxRange(range)
        }
        if cursor < ns.length { pieces.append((ns.substring(from: cursor), false)) }

        let pop = hex(color.deep)
        let rules: [(NSRegularExpression, String)] = [
            (Markup.code, "<code style=\"font-family:'Roboto Mono',Menlo,monospace;background-color:#F1ECE6\">$1</code>"),
            (Markup.bold, "<b>$1</b>"),
            (Markup.underline, "<u>$1</u>"),
            (Markup.strike, "<s>$1</s>"),
            (Markup.italic, "<i>$1</i>"),
        ]
        _ = pop
        return pieces.map { text, isHTML in
            guard !isHTML else { return text }
            var out = escape(text)
            for (regex, template) in rules {
                out = regex.stringByReplacingMatches(in: out, range: NSRange(location: 0, length: (out as NSString).length), withTemplate: template)
            }
            // Highlights keep their pen colour.
            for match in Markup.highlight.matches(in: out, range: NSRange(location: 0, length: (out as NSString).length)).reversed() {
                let ns = out as NSString
                let pen = HighlightColor(marker: ns.substring(with: match.range(at: 1)))
                let span = "<span style=\"background-color:\(hex(pen.ink))\">\(ns.substring(with: match.range(at: 2)))</span>"
                out = ns.replacingCharacters(in: match.range, with: span)
            }
            return out
        }.joined()
    }

    /// Peel's round checkbox as a tiny picture (used where an app has no checkboxes of its own).
    private static var boxCache: [String: String] = [:]
    private static func checkboxPNG(checked: Bool, color: NoteColor) -> String {
        let key = "\(checked)-\(color.rawValue)"
        if let cached = boxCache[key] { return cached }
        let side: CGFloat = 32
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            NoteLayoutManager.drawCheckbox(in: rect.insetBy(dx: 2, dy: 2), checked: checked, palette: Palette(theme: .sticky, color: color))
            return true
        }
        let data = pngData(from: image)?.base64EncodedString() ?? ""
        boxCache[key] = data
        return data
    }

    /// `forDocs` writes checklists the way Google Docs writes its own, so they paste in as real checkboxes.
    static func html(for note: Note, store: Store, settings: Settings = .shared, forDocs: Bool = false, fragment: Bool = false) -> String {
        let family = fontFamily(settings.fontStyle)
        let ink = "#3B302A"
        let soft = "#8C8079"
        // The note's layout carries over (poems stay centred, essays justified…).
        let align: String
        switch note.layout {
        case .poem: align = ";text-align:center;line-height:1.75"
        case .essay: align = ";text-align:justify;text-indent:22pt"
        case .standard: align = ""
        }
        let headingAlign = note.layout == .poem ? ";text-align:center" : ""
        let base = "font-family:\(family);color:\(ink);font-size:11.5pt;line-height:1.45" + align
        let listBase = "font-family:\(family);color:\(ink);font-size:11.5pt;line-height:1.45"
        var out: [String] = []
        /// Open lists, one per indent level: (kind, closing tag).
        var open: [(key: String, tag: String)] = []

        func closeList() {
            while let list = open.popLast() { out.append("</\(list.tag)>") }
        }
        /// Opens (nested) lists so the next item sits at `level` in a list of type `key`.
        func list(_ tag: String, level: Int, key: String? = nil, style: String = "") {
            let key = key ?? tag
            while open.count > level + 1 { out.append("</\(open.removeLast().tag)>") }
            if open.count == level + 1, open[level].key != key { out.append("</\(open.removeLast().tag)>") }
            while open.count < level + 1 {
                out.append("<\(tag) style=\"margin:2pt 0;\(style)\">")
                open.append((key, tag))
            }
        }

        let lines = note.text.components(separatedBy: "\n")
        let tables = Tables.groups(lines)
        let border = "#E3D9CF"
        let header = hex(onWhite(note.color.highlight.withAlphaComponent(0.35)))
        for (index, line) in lines.enumerated() {
            // Tables become real tables.
            if let table = tables.first(where: { $0.contains(index) }) {
                guard index == table.lowerBound else { continue }
                closeList()
                var rows: [String] = []
                for (offset, rowIndex) in table.enumerated() where offset != 1 {
                    let cells = Tables.cells(lines[rowIndex]).map { cell -> String in
                        let fill = offset == 0 ? "background-color:\(header);font-weight:700;" : ""
                        return "<td style=\"\(base);\(fill)border:1px solid \(border);padding:4pt 8pt;vertical-align:top\">\(inlineHTML(cell, color: note.color))</td>"
                    }
                    rows.append("<tr>" + cells.joined() + "</tr>")
                }
                out.append("<table style=\"border-collapse:collapse;margin:6pt 0\">" + rows.joined() + "</table>")
                continue
            }
            // Formulas go across as crisp pictures.
            if let latex = MathRender.formula(in: line) {
                closeList()
                if let picture = MathRender.png(latex, size: 18, color: NSColor(hex: 0x3B302A)) {
                    out.append("<p style=\"margin:6pt 0;text-align:center\"><img src=\"data:image/png;base64,\(picture.data.base64EncodedString())\" width=\"\(picture.width)\" alt=\"\(escape(MathRender.plain(latex)))\"></p>")
                }
                continue
            }
            // Pictures between the lines, at the size you gave them.
            if let picture = InlineImage.parse(line.trimmingCharacters(in: .whitespaces)) {
                closeList()
                if let data = try? Data(contentsOf: store.imageURL(picture.file)), let image = NSImage(data: data) {
                    let width = picture.width > 0 ? picture.width : Int(min(image.size.width, 520))
                    out.append("<p style=\"margin:4pt 0\(headingAlign)\"><img src=\"data:image/png;base64,\(data.base64EncodedString())\" width=\"\(width)\"></p>")
                }
                continue
            }
            if index > 0, line.trimmingCharacters(in: .whitespaces) == "---" {
                closeList()
                out.append("<hr style=\"border:none;border-top:1px dashed #D8CEC4;margin:8pt 0\">")
                continue
            }
            let prefix = Markup.blockPrefix(of: line)
            let kind = prefix.flatMap(Block.kind(ofPrefix:))
            let content = prefix.map { String(line.dropFirst($0.count)) } ?? line
            let body = inlineHTML(content, color: note.color)
            let level = prefix.map(Block.level(ofPrefix:)) ?? 0
            let indent = level > 0 ? ";margin-left:\(level * 22)pt" : ""

            if index == 0 && !fragment && kind != .bullet && kind != .number && kind != .check {
                closeList()
                out.append("<h1 style=\"font-family:\(family);color:\(ink);font-size:20pt;font-weight:700;margin:0 0 6pt 0\(headingAlign)\">\(body)</h1>")
                continue
            }
            switch kind {
            case .heading?:
                closeList()
                out.append("<h2 style=\"font-family:\(family);color:\(ink);font-size:15pt;font-weight:700;margin:10pt 0 3pt 0\(headingAlign)\">\(body)</h2>")
            case .subheading?:
                closeList()
                out.append("<h3 style=\"font-family:\(family);color:\(ink);font-size:12.5pt;font-weight:700;margin:8pt 0 2pt 0\(headingAlign)\">\(body)</h3>")
            case .quote?:
                closeList()
                out.append("<blockquote style=\"\(base);color:#6E625B;font-style:italic;border-left:3pt solid \(hex(note.color.deep));margin:4pt 0;padding-left:10pt\">\(body)</blockquote>")
            case .bullet?:
                list("ul", level: level)
                out.append("<li style=\"\(listBase)\">\(body)</li>")
            case .number?:
                list("ol", level: level)
                out.append("<li style=\"\(listBase)\">\(body)</li>")
            case .check? where forDocs:
                // Google Docs won't take checkboxes from outside, so they come across as real text
                // ☐ / ☑ characters in the note's colour — no pictures, no list indent.
                closeList()
                let done = prefix.map(Block.marker(ofPrefix:))?.hasPrefix("☑") == true
                let item = done ? "<span style=\"color:\(soft);text-decoration:line-through\">\(body)</span>" : body
                out.append("<p style=\"\(base);margin:0 0 3pt 0\(indent)\"><span style=\"color:\(hex(note.color.deep));font-size:13pt\">"
                           + "\(done ? "☑" : "☐")</span>&nbsp;&nbsp;\(item)</p>")
            case .check?:
                // Checklists are plain lines with a box, so no app adds a bullet as well.
                closeList()
                let done = prefix.map(Block.marker(ofPrefix:))?.hasPrefix("☑") == true
                let item = done ? "<span style=\"color:\(soft);text-decoration:line-through\">\(body)</span>" : body
                out.append("<p style=\"\(base);margin:0 0 2pt 0\(indent)\"><span style=\"color:\(hex(note.color.deep))\">\(done ? "☑" : "☐")</span>&nbsp;\(item)</p>")
            case nil:
                closeList()
                out.append(line.trimmingCharacters(in: .whitespaces).isEmpty
                           ? "<p style=\"\(base);margin:0\">&nbsp;</p>"
                           : "<p style=\"\(base);margin:0 0 2pt 0\">\(body)</p>")
            }
        }
        closeList()

        // A YouTube video: its picture links to the video.
        if let video = note.video {
            out.append("<p style=\"\(listBase);margin:6pt 0\">▶︎ <a href=\"https://www.youtube.com/watch?v=\(video)\" style=\"color:#2F66D0\">Watch on YouTube</a></p>")
        }

        // Pictures (each goes in at the same place, so last one first).
        for name in note.photos.reversed() {
            guard let data = try? Data(contentsOf: store.imageURL(name)), let image = NSImage(data: data) else { continue }
            let width = Int(min(image.size.width, 560))
            out.insert("<p style=\"margin:0 0 8pt 0\"><img src=\"data:image/png;base64,\(data.base64EncodedString())\" width=\"\(width)\" alt=\"\(escape(note.title))\"></p>", at: note.text.isEmpty ? 0 : 1)
        }

        // Where it came from, and its tags, in small print (not for bits copied out of a note).
        var footer: [String] = []
        if fragment { return out.joined(separator: "\n") }
        if let source = note.source, let host = note.sourceHost {
            footer.append("🌐 <a href=\"\(escape(source))\" style=\"color:\(soft)\">\(escape(host))</a>")
        }
        let tags = note.allTags.filter { $0 != AutoTag.todo }
        if !tags.isEmpty { footer.append(tags.map { escape(Tags.label($0)) }.joined(separator: "  ·  ")) }
        if !footer.isEmpty {
            out.append("<p style=\"font-family:\(family);color:\(soft);font-size:9pt;margin:8pt 0 0 0\">\(footer.joined(separator: "  ·  "))</p>")
        }
        return out.joined(separator: "\n")
    }

    static func html(for notes: [Note], store: Store, forDocs: Bool = false, fragment: Bool = false) -> String {
        let body = notes.map { html(for: $0, store: store, forDocs: forDocs, fragment: fragment) }.joined(separator: "\n<hr style=\"border:none;border-top:1px solid #E6DED6;margin:14pt 0\">\n")
        return "<!doctype html><html><head><meta charset=\"utf-8\"></head><body>\n\(body)\n</body></html>"
    }

    // MARK: Plain text and Markdown

    private static func stripInline(_ text: String) -> String {
        var out = MathRender.replacingInline(in: text, with: MathRender.plain)
        for (regex, template) in [(Markup.bold, "$1"), (Markup.underline, "$1"), (Markup.strike, "$1"),
                                  (Markup.highlight, "$2"), (Markup.italic, "$1"), (Markup.code, "$1")] {
            out = regex.stringByReplacingMatches(in: out, range: NSRange(location: 0, length: (out as NSString).length), withTemplate: template)
        }
        return out
    }

    static func plainText(for note: Note) -> String {
        note.text.components(separatedBy: "\n").map { line -> String in
            if InlineImage.parse(line.trimmingCharacters(in: .whitespaces)) != nil { return "🖼" }
            if let latex = MathRender.formula(in: line) { return MathRender.plain(latex) }
            guard let prefix = Markup.blockPrefix(of: line), let kind = Block.kind(ofPrefix: prefix) else { return stripInline(line) }
            let content = stripInline(String(line.dropFirst(prefix.count)))
            switch kind {
            case .heading, .subheading: return content
            case .quote: return "“" + content + "”"
            default: return prefix + content
            }
        }.joined(separator: "\n") + (note.source.map { "\n\n" + $0 } ?? "")
    }

    static func markdown(for note: Note) -> String {
        var lines = note.text.components(separatedBy: "\n").enumerated().map { index, line -> String in
            if let prefix = Markup.blockPrefix(of: line), let kind = Block.kind(ofPrefix: prefix) {
                let content = String(line.dropFirst(prefix.count))
                let pad = String(repeating: "  ", count: Block.level(ofPrefix: prefix))
                let mark = Block.marker(ofPrefix: prefix)
                switch kind {
                case .heading: return "## " + content
                case .subheading: return "### " + content
                case .quote: return "> " + content
                case .bullet: return pad + "- " + content
                case .number: return pad + mark + content
                case .check: return pad + (mark.hasPrefix("☑") ? "- [x] " : "- [ ] ") + content
                }
            }
            return index == 0 && !line.isEmpty ? "# " + line : line
        }
        // Maths inside sentences: $…$ as Markdown writes it.
        lines = lines.map { MathRender.replacingInline(in: $0) { "$" + $0 + "$" } }
        // Markdown has one highlighter, so every pen becomes ==this==.
        lines = lines.map { line in
            Markup.highlight.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length), withTemplate: "==$2==")
        }
        if let source = note.source { lines.append(""); lines.append("Source: <\(source)>") }
        let tags = note.tags.filter { !AutoTag.all.contains($0) }
        if !tags.isEmpty { lines.append(""); lines.append("Tags: " + tags.joined(separator: ", ")) }
        return lines.joined(separator: "\n")
    }

    // MARK: Rich text (Pages, Word, Notes, Mail)

    static func attributed(fromHTML html: String) -> NSAttributedString? {
        guard let data = html.data(using: .utf8) else { return nil }
        return try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.html,
                                                             .characterEncoding: String.Encoding.utf8.rawValue],
                                       documentAttributes: nil)
    }

    // MARK: Actions

    /// Peel's own text, so copying between notes keeps everything exactly (tables, maths, pictures).
    static let peelType = NSPasteboard.PasteboardType("local.peel.markup")

    /// Puts the note on the clipboard in every flavour, so it pastes nicely wherever it goes.
    @discardableResult
    static func copy(_ notes: [Note], store: Store, to pasteboard: NSPasteboard = .general, fragment: Bool = false) -> Bool {
        guard !notes.isEmpty else { return false }
        let page = html(for: notes, store: store, fragment: fragment)
        pasteboard.clearContents()
        pasteboard.declareTypes([peelType, .html, .rtfd, .rtf, .string], owner: nil)
        pasteboard.setString(notes.map(\.text).joined(separator: "\n\n"), forType: peelType)
        // Web apps (Google Docs, Notion) read the HTML; Pages, Word and Notes read the rich text.
        pasteboard.setString(html(for: notes, store: store, forDocs: true, fragment: fragment), forType: .html)
        if let rich = attributed(fromHTML: page) {
            let all = NSRange(location: 0, length: rich.length)
            if let rtfd = rich.rtfd(from: all, documentAttributes: [:]) { pasteboard.setData(rtfd, forType: .rtfd) }
            if let rtf = rich.rtf(from: all, documentAttributes: [:]) { pasteboard.setData(rtf, forType: .rtf) }
        }
        pasteboard.setString(notes.map(plainText(for:)).joined(separator: "\n\n———\n\n"), forType: .string)
        return true
    }

    static func copyMarkdown(_ notes: [Note], to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(notes.map(markdown(for:)).joined(separator: "\n\n---\n\n"), forType: .string)
    }

    /// A small diary of Google Docs pastes, so problems can be tracked down.
    static func log(_ line: String, app: AppDelegate) {
        guard !Stealth else { return }
        let file = app.store.url.deletingLastPathComponent().appendingPathComponent("peel.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let entry = Data("\(stamp) \(line)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(entry)
            try? handle.close()
        } else {
            try? entry.write(to: file)
        }
    }

    /// Copies the notes, opens a fresh Google Doc, and pastes them in once it's ready.
    /// Pasting for you needs Accessibility permission; without it you press ⌘V yourself.
    static func sendToGoogleDocs(_ notes: [Note], app: AppDelegate) {
        guard copy(notes, store: app.store), let url = URL(string: "https://docs.new") else { return }
        let browser = NSWorkspace.shared.urlForApplication(toOpen: url).flatMap { Bundle(url: $0)?.bundleIdentifier }
        let trusted = AXIsProcessTrusted()
        log("docs: start — browser \(browser ?? "?"), allowed to paste: \(trusted)", app: app)

        guard trusted else {
            // Ask properly (once), and show exactly where the switch is.
            let alert = NSAlert()
            alert.messageText = "Let Peel paste into Google Docs for you?"
            alert.informativeText = """
            Your note is copied. Peel can press ⌘V in the new doc for you, but macOS needs your OK first:

            System Settings › Privacy & Security › Accessibility › turn on Peel

            You only do this once. Until then, just press ⌘V in the doc.
            """
            alert.addButton(withTitle: "Open Accessibility Settings")
            alert.addButton(withTitle: "Just Open the Doc")
            alert.window.level = .modalPanel
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                // Puts Peel in the list (asking with the system prompt), then opens the right page.
                let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(options)
                if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(settings)
                }
                app.toast.show("turn on Peel in the list, then try “Open in Google Docs” again ♡", seconds: 10)
                return
            }
            NSWorkspace.shared.open(url)
            app.toast.show("copied ♡ press ⌘V in the new doc", seconds: 8)
            return
        }
        NSWorkspace.shared.open(url)
        app.toast.show("opening a new google doc… peel will paste in a moment ♡", seconds: 6)
        waitThenPaste(browser: browser, app: app, started: Date())
    }

    /// Waits until the new doc is open in the front browser tab, then presses ⌘V there.
    private static func waitThenPaste(browser: String?, app: AppDelegate, started: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let elapsed = Date().timeIntervalSince(started)
            guard elapsed < 25 else {
                log("docs: gave up waiting after 25s", app: app)
                app.toast.show("the doc took a while to open — press ⌘V in it to paste")
                return
            }
            guard let front = NSWorkspace.shared.frontmostApplication,
                  browser == nil || front.bundleIdentifier == browser else {
                waitThenPaste(browser: browser, app: app, started: started)
                return
            }
            app.clipper.currentPage(of: front) { page in
                let ready: Bool
                if let page {
                    ready = page.url.contains("docs.google.com/document/d/")
                } else {
                    ready = elapsed > 7   // can't read the address; give the doc a few seconds instead
                }
                guard ready else { waitThenPaste(browser: browser, app: app, started: started); return }
                log("docs: doc is open (\(page?.url ?? "address unknown")) after \(Int(elapsed))s", app: app)
                // Let the editor finish loading, and only paste if you're still on that browser.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == front.processIdentifier else {
                        log("docs: you switched away, not pasting", app: app)
                        app.toast.show("press ⌘V in the doc to paste your note")
                        return
                    }
                    pressCommandV()
                    log("docs: pressed ⌘V", app: app)
                }
            }
        }
    }

    private static func pressCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let key = CGKeyCode(9)   // V
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    enum FileFormat: CaseIterable {
        case word, pdf, markdown, richText

        var label: String {
            switch self {
            case .word: return "Word Document"
            case .pdf: return "PDF"
            case .markdown: return "Markdown"
            case .richText: return "Rich Text (Pages, TextEdit)"
            }
        }

        var ext: String {
            switch self {
            case .word: return "docx"
            case .pdf: return "pdf"
            case .markdown: return "md"
            case .richText: return "rtfd"
            }
        }
    }

    static func data(for notes: [Note], format: FileFormat, store: Store) -> Data? {
        switch format {
        case .markdown:
            return notes.map(markdown(for:)).joined(separator: "\n\n---\n\n").data(using: .utf8)
        case .word, .richText:
            guard let rich = attributed(fromHTML: html(for: notes, store: store)) else { return nil }
            let all = NSRange(location: 0, length: rich.length)
            if format == .richText { return rich.rtfd(from: all, documentAttributes: [:]) }
            return try? rich.data(from: all, documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
        case .pdf:
            guard let rich = attributed(fromHTML: html(for: notes, store: store)) else { return nil }
            return pdf(rich)
        }
    }

    /// Lays the text out on A4 pages.
    private static func pdf(_ text: NSAttributedString) -> Data? {
        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 595, height: 842)
        info.topMargin = 56; info.bottomMargin = 56; info.leftMargin = 60; info.rightMargin = 60
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.textStorage?.setAttributedString(text)
        view.isVerticallyResizable = true
        view.textContainer?.widthTracksTextView = true
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        let used = view.layoutManager?.usedRect(for: view.textContainer!).height ?? 100
        view.setFrameSize(NSSize(width: width, height: max(used + 20, 100)))
        let data = NSMutableData()
        let operation = NSPrintOperation.pdfOperation(with: view, inside: view.bounds, to: data, printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        guard operation.run() else { return nil }
        return data as Data
    }

    static func save(_ notes: [Note], format: FileFormat, app: AppDelegate) {
        guard let first = notes.first else { return }
        let panel = NSSavePanel()
        let base = notes.count == 1 ? first.title : "Peel notes"
        let cleaned = base.components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>")).joined(separator: " ")
        panel.nameFieldStringValue = String(cleaned.prefix(60)).trimmingCharacters(in: .whitespaces) + "." + format.ext
        if let type = UTType(filenameExtension: format.ext) { panel.allowedContentTypes = [type] }
        panel.level = .modalPanel
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = data(for: notes, format: format, store: app.store) else {
            app.toast.show("couldn't make that file, sorry")
            return
        }
        do {
            if format == .richText {
                // .rtfd is a folder-style document.
                let wrapper = FileWrapper(serializedRepresentation: data) ?? FileWrapper(regularFileWithContents: data)
                try? FileManager.default.removeItem(at: url)
                try wrapper.write(to: url, options: .atomic, originalContentsURL: nil)
            } else {
                try data.write(to: url, options: .atomic)
            }
            app.toast.show("saved \(url.lastPathComponent)", actionTitle: "show") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        } catch {
            app.toast.show("couldn't save: \(error.localizedDescription)")
        }
    }

    /// AirDrop, Mail, Messages, Notes… whatever the Mac offers.
    static func share(_ note: Note, app: AppDelegate, from view: NSView) {
        var items: [Any] = []
        if let rich = attributed(fromHTML: html(for: [note], store: app.store)) { items.append(rich) }
        items += note.photos.map { app.store.imageURL($0) }
        if let source = note.source, let url = URL(string: source) { items.append(url) }
        let picker = NSSharingServicePicker(items: items)
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    /// The share menu used on notes and in the pad.
    static func menu(for notes: @escaping () -> [Note], app: AppDelegate) -> [NSMenuItem] {
        var items: [NSMenuItem] = [
            ActionItem("Copy for Docs", image: symbol("doc.on.clipboard", size: 12, weight: .regular)) {
                if copy(notes(), store: app.store) { app.toast.show("copied ♡ paste into Google Docs, Pages, Word or Notion") }
            },
            ActionItem("Open in Google Docs", image: symbol("doc.richtext", size: 12, weight: .regular)) {
                sendToGoogleDocs(notes(), app: app)
            },
            ActionItem("Copy as Markdown", image: symbol("number", size: 12, weight: .regular)) {
                copyMarkdown(notes())
                app.toast.show("copied as markdown")
            },
            .separator(),
        ]
        for format in FileFormat.allCases {
            items.append(ActionItem("Save as \(format.label)…") { save(notes(), format: format, app: app) })
        }
        return items
    }
}
