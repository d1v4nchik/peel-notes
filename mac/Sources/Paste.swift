import AppKit

/// Turns whatever you copied into tidy Peel text: web pages, Google Docs, Word, Pages, Notes and
/// Notion (HTML / rich text), spreadsheets (tabs / CSV), Markdown, and odd things like LaTeX tables.
enum PasteConverter {
    /// A picture still downloading when the paste happened; its placeholder line gets swapped in later.
    struct PendingImage {
        let token: String
        let url: URL
    }

    struct Result {
        var text: String
        var pending: [PendingImage] = []
        /// True when the paste had real structure (tables, lists, styles) worth keeping.
        var rich: Bool
    }

    // MARK: Entry point

    static func convert(_ pasteboard: NSPasteboard, store: Store) -> Result? {
        let types = pasteboard.types ?? []
        if types.contains(.html), let html = pasteboard.string(forType: .html), !html.isEmpty {
            var result = fromHTML(html, store: store)
            // Some apps put a cleaner plain version alongside; prefer it if the HTML gave nothing.
            if result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let plain = pasteboard.string(forType: .string) {
                result = fromText(plain)
            }
            return result
        }
        for type in [NSPasteboard.PasteboardType.rtfd, .rtf] where types.contains(type) {
            if let data = pasteboard.data(forType: type),
               let rich = try? NSAttributedString(data: data, options: [:], documentAttributes: nil) {
                return fromAttributed(rich, store: store)
            }
        }
        if let text = pasteboard.string(forType: .string) { return fromText(text) }
        return nil
    }

    // MARK: Rich text (Pages, Notes, TextEdit, Word)

    static func fromAttributed(_ rich: NSAttributedString, store: Store) -> Result {
        // Pictures inside the rich text are saved first and left behind as little tokens.
        let copy = NSMutableAttributedString(attributedString: rich)
        var tokens: [String: String] = [:]
        copy.enumerateAttribute(.attachment, in: NSRange(location: 0, length: copy.length), options: .reverse) { value, range, _ in
            guard let attachment = value as? NSTextAttachment else { return }
            var image: NSImage?
            if let data = attachment.fileWrapper?.regularFileContents { image = NSImage(data: data) }
            if image == nil { image = attachment.image }
            guard let image, let png = pictureData(from: image), let file = store.saveImage(png) else { return }
            let token = "PEELIMG\(tokens.count)X"
            tokens[token] = file
            copy.replaceCharacters(in: range, with: "\n\(token)\n")
        }
        guard let data = try? copy.data(from: NSRange(location: 0, length: copy.length),
                                        documentAttributes: [.documentType: NSAttributedString.DocumentType.html]),
              let html = String(data: data, encoding: .utf8) else {
            return fromText(copy.string)
        }
        var result = fromHTML(html, store: store)
        for (token, file) in tokens {
            result.text = result.text.replacingOccurrences(of: token, with: InlineImage.markup(file, width: 0))
        }
        return result
    }

    // MARK: HTML

    static func fromHTML(_ html: String, store: Store) -> Result {
        let wrapped = html.lowercased().contains("<meta charset") ? html : "<meta charset=\"utf-8\">" + html
        // From a string, not bytes: bytes get read as Latin-1, turning − and 😊 into "âˆ’" and "ðŸ˜Š".
        guard let document = try? XMLDocument(xmlString: wrapped, options: [.documentTidyHTML]),
              let root = document.rootElement() else {
            return fromText(NSAttributedString(html: Data(html.utf8), documentAttributes: nil)?.string ?? html)
        }
        let body = (try? root.nodes(forXPath: "//body").first) ?? root
        let builder = HTMLBuilder(store: store)
        builder.block(body)
        builder.flush()
        var lines = builder.lines
        // Drop empty lines at the ends and runs of empty lines.
        while lines.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeFirst() }
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        var tidy: [String] = []
        for line in lines where !(line.isEmpty && tidy.last?.isEmpty == true) { tidy.append(line) }
        return Result(text: tidy.joined(separator: "\n"), pending: builder.pending, rich: true)
    }

    private final class HTMLBuilder {
        let store: Store
        var lines: [String] = []
        var current = ""
        var pending: [PendingImage] = []

        init(store: Store) { self.store = store }

        static let blockTags: Set<String> = [
            "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "table", "blockquote", "pre", "hr",
            "section", "article", "header", "footer", "main", "figure", "figcaption", "body", "html", "dl", "dt", "dd",
            "tr", "td", "th", "tbody", "thead", "tfoot", "nav", "aside", "form", "details", "summary", "address",
        ]
        static let skipTags: Set<String> = ["script", "style", "head", "title", "meta", "link", "noscript", "template", "svg", "button", "input"]

        func flush(prefix: String = "") {
            let text = current.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { lines.append(prefix + text) }
            current = ""
        }

        private func name(_ node: XMLNode) -> String { (node.name ?? "").lowercased() }

        private func attribute(_ node: XMLNode, _ key: String) -> String {
            (node as? XMLElement)?.attribute(forName: key)?.stringValue ?? ""
        }

        private func style(_ node: XMLNode) -> String { attribute(node, "style").lowercased().replacingOccurrences(of: " ", with: "") }

        private func containsImage(_ node: XMLNode) -> Bool {
            name(node) == "img" || ((try? node.nodes(forXPath: ".//img"))?.isEmpty == false)
        }

        private func hasBlockChild(_ node: XMLNode) -> Bool {
            (node.children ?? []).contains { $0.kind == .element && (Self.blockTags.contains(name($0)) || containsImage($0)) }
        }

        // MARK: Blocks

        func block(_ node: XMLNode, quote: Bool = false) {
            for child in node.children ?? [] {
                if child.kind == .text {
                    current += inlineText(child)
                    continue
                }
                guard child.kind == .element else { continue }
                let tag = name(child)
                if Self.skipTags.contains(tag) {
                    if tag == "input", attribute(child, "type") == "checkbox" {
                        current += (attribute(child, "checked").isEmpty && child.xmlString.lowercased().contains("checked") == false) ? "☐ " : "☑ "
                    }
                    continue
                }
                if let tex = texSource(child) {
                    if isDisplayMath(child) {
                        flush(prefix: quote ? "> " : "")
                        lines.append(MathRender.line(tex))
                    } else {
                        current += " " + MathRender.plain(tex) + " "
                    }
                    continue
                }
                switch tag {
                case "br":
                    flush(prefix: quote ? "> " : "")
                case "hr":
                    flush(); lines.append("---")
                case "img":
                    if let emoji = emojiImage(child) { current += emoji; continue }
                    flush(prefix: quote ? "> " : "")
                    image(child)
                case "h1", "h2":
                    flush(); current = inline(child); flush(prefix: "# ")
                case "h3", "h4", "h5", "h6":
                    flush(); current = inline(child); flush(prefix: "## ")
                case "ul", "ol":
                    flush(); list(child, level: 0)
                case "table":
                    flush(); table(child)
                case "blockquote":
                    flush(); block(child, quote: true); flush(prefix: "> ")
                case "pre":
                    flush()
                    for line in (child.stringValue ?? "").components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
                        lines.append("`" + line.replacingOccurrences(of: "`", with: "'") + "`")
                    }
                default:
                    if Self.blockTags.contains(tag) {
                        flush(prefix: quote ? "> " : "")
                        if hasBlockChild(child) {
                            block(child, quote: quote)
                            flush(prefix: quote ? "> " : "")
                        } else {
                            current = inline(child)
                            flush(prefix: quote ? "> " : "")
                        }
                    } else if containsImage(child) {
                        block(child, quote: quote)   // keep pictures tucked inside spans and links
                    } else {
                        current += inline(child)
                    }
                }
            }
        }

        // MARK: Maths on web pages (KaTeX / MathML keep the original LaTeX)

        func texSource(_ node: XMLNode) -> String? {
            let tag = name(node)
            let classes = attribute(node, "class")
            guard tag == "math" || classes.contains("katex") || classes.contains("MathJax") else { return nil }
            let annotation = (try? node.nodes(forXPath: ".//*[local-name()='annotation'][@encoding='application/x-tex']"))?.first
            let tex = annotation?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            return tex?.isEmpty == false ? tex : nil
        }

        func isDisplayMath(_ node: XMLNode) -> Bool {
            attribute(node, "class").contains("katex-display") || attribute(node, "display") == "block"
                || ((try? node.nodes(forXPath: ".//*[@display='block']"))?.isEmpty == false)
        }

        // MARK: Lists (with checklists from Google Docs, Notion, GitHub…)

        private func checkState(_ item: XMLNode) -> Bool? {
            let xml = item.xmlString.lowercased()
            let role = attribute(item, "role").lowercased()
            let classes = attribute(item, "class").lowercased()
            if role == "checkbox" { return attribute(item, "aria-checked").lowercased() == "true" }
            if classes.contains("checked") || classes.contains("checkbox-on") || classes.contains("task-list-item-checked") { return true }
            if classes.contains("task-list-item") || classes.contains("checkbox-off") || classes.contains("to-do") { return false }
            if xml.contains("type=\"checkbox\"") { return xml.contains("checked") && !xml.contains("checked=\"false\"") }
            return nil
        }

        func list(_ node: XMLNode, level: Int) {
            let ordered = name(node) == "ol"
            var number = Int(attribute(node, "start")) ?? 1
            for item in node.children ?? [] where item.kind == .element {
                let tag = name(item)
                if tag == "ul" || tag == "ol" { list(item, level: level + 1); continue }
                guard tag == "li" else { continue }
                var words = ""
                var nested: [XMLNode] = []
                for part in item.children ?? [] {
                    let partTag = name(part)
                    if partTag == "ul" || partTag == "ol" { nested.append(part); continue }
                    if part.kind == .element, partTag == "input" { continue }
                    words += part.kind == .text ? inlineText(part) : (Self.blockTags.contains(partTag) ? " " + inline(part) + " " : inline(part))
                }
                words = words.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
                let tabs = String(repeating: "\t", count: min(level, 4))
                var marker: String
                if let checked = checkState(item) {
                    marker = checked ? "☑ " : "☐ "
                } else if words.hasPrefix("☐") || words.hasPrefix("☑") || words.hasPrefix("[ ]") || words.lowercased().hasPrefix("[x]") {
                    let done = words.hasPrefix("☑") || words.lowercased().hasPrefix("[x]")
                    words = String(words.drop { "☐☑[ ]xX".contains($0) }).trimmingCharacters(in: .whitespaces)
                    marker = done ? "☑ " : "☐ "
                } else {
                    marker = ordered ? "\(number). " : "• "
                }
                if ordered { number += 1 }
                if !words.isEmpty || nested.isEmpty { lines.append(tabs + marker + words) }
                for sub in nested { list(sub, level: level + 1) }
            }
        }

        // MARK: Tables

        func table(_ node: XMLNode) {
            var rows: [[String]] = []
            func collect(_ parent: XMLNode) {
                for child in parent.children ?? [] where child.kind == .element {
                    switch name(child) {
                    case "tr":
                        let cells = (child.children ?? []).filter { ["td", "th"].contains(name($0)) }.map { cell -> String in
                            inline(cell).replacingOccurrences(of: "|", with: "/")
                                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                                .trimmingCharacters(in: .whitespaces)
                        }
                        if !cells.isEmpty { rows.append(cells) }
                    case "thead", "tbody", "tfoot":
                        collect(child)
                    default:
                        break
                    }
                }
            }
            collect(node)
            lines.append(contentsOf: PasteConverter.pipeTable(rows))
        }

        // MARK: Pictures

        func image(_ node: XMLNode) {
            let source = attribute(node, "src")
            if source.hasPrefix("data:image"), let comma = source.firstIndex(of: ","),
               let data = Data(base64Encoded: String(source[source.index(after: comma)...])),
               let png = pictureData(downloaded: data), let file = store.saveImage(png) {
                lines.append(InlineImage.markup(file, width: 0))
            } else if let url = URL(string: source), url.isFileURL, let picture = NSImage(contentsOf: url),
                      let png = pictureData(from: picture), let file = store.saveImage(png) {
                lines.append(InlineImage.markup(file, width: 0))
            } else if let url = URL(string: source), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                let token = "PEELWAIT\(UUID().uuidString.prefix(8))"
                pending.append(PendingImage(token: token, url: url))
                lines.append(token)
            }
        }

        // MARK: Inline

        func inlineText(_ node: XMLNode) -> String {
            (node.stringValue ?? "").replacingOccurrences(of: "\u{00A0}", with: " ")
                .replacingOccurrences(of: #"[\r\n\t ]+"#, with: " ", options: .regularExpression)
        }

        private func wrap(_ text: String, _ marker: String, strip style: InlineStyle) -> String {
            let inner = style.strip(text)
            let core = inner.trimmingCharacters(in: .whitespaces)
            guard !core.isEmpty else { return text }
            let lead = inner.prefix { $0 == " " }, trail = String(inner.reversed().prefix { $0 == " " })
            return lead + marker + core + marker + trail
        }

        /// Nearest highlighter pen to a background colour.
        private func pen(for css: String) -> HighlightColor? {
            guard let range = css.range(of: #"background(-color)?:([^;]+)"#, options: .regularExpression) else { return nil }
            let value = css[range].split(separator: ":").last.map(String.init) ?? ""
            if value.contains("transparent") || value.contains("inherit") || value.contains("#fff") && !value.contains("#fff0")
                || value.contains("white") || value.contains("rgb(255,255,255)") { return nil }
            var rgb: (Double, Double, Double)?
            if let hex = value.range(of: #"#[0-9a-f]{6}"#, options: .regularExpression) {
                let digits = value[hex].dropFirst()
                if let n = UInt32(digits, radix: 16) {
                    rgb = (Double((n >> 16) & 255) / 255, Double((n >> 8) & 255) / 255, Double(n & 255) / 255)
                }
            } else if let match = value.range(of: #"rgba?\(\d+,\d+,\d+"#, options: .regularExpression) {
                let numbers = value[match].components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Double.init)
                if numbers.count >= 3 { rgb = (numbers[0] / 255, numbers[1] / 255, numbers[2] / 255) }
            } else if value.contains("yellow") { return .yellow }
            guard let (r, g, b) = rgb else { return .yellow }
            return HighlightColor.allCases.min { a, b2 in
                func distance(_ pen: HighlightColor) -> Double {
                    let c = pen.ink.usingColorSpace(.sRGB) ?? pen.ink
                    return pow(c.redComponent - r, 2) + pow(c.greenComponent - g, 2) + pow(c.blueComponent - b, 2)
                }
                return distance(a) < distance(b2)
            }
        }

        /// Sites like Twitter, Gmail and Notion draw emoji as little pictures; keep the emoji itself (from alt).
        func emojiImage(_ node: XMLNode) -> String? {
            let alt = attribute(node, "alt").trimmingCharacters(in: .whitespaces)
            guard !alt.isEmpty, alt.count <= 3 else { return nil }
            let isEmoji = alt.unicodeScalars.contains { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2000) }
            return isEmoji ? alt : nil
        }

        func inline(_ node: XMLNode) -> String {
            if node.kind == .text { return inlineText(node) }
            guard node.kind == .element else { return "" }
            let tag = name(node)
            if Self.skipTags.contains(tag) {
                if tag == "input", attribute(node, "type") == "checkbox" { return node.xmlString.lowercased().contains("checked") ? "☑ " : "☐ " }
                return ""
            }
            if tag == "br" { return " " }
            if tag == "img" { return emojiImage(node) ?? "" }
            if let tex = texSource(node) { return MathRender.plain(tex) }
            var text = (node.children ?? []).map(inline).joined()
            let css = style(node)
            let bold = (tag == "b" || tag == "strong" || css.contains("font-weight:bold") || css.contains("font-weight:700")
                        || css.contains("font-weight:600") || css.contains("font-weight:800"))
                && !css.contains("font-weight:normal") && !css.contains("font-weight:400")
            if bold { text = wrap(text, "**", strip: .bold) }
            if tag == "i" || tag == "em" || css.contains("font-style:italic") { text = wrap(text, "*", strip: .italic) }
            if tag == "u" || (css.contains("text-decoration:underline") && tag != "a") { text = wrap(text, "__", strip: .underline) }
            if tag == "s" || tag == "del" || tag == "strike" || css.contains("line-through") { text = wrap(text, "~~", strip: .strike) }
            if tag == "code" || tag == "kbd" { text = wrap(text, "`", strip: .code) }
            if tag == "mark" {
                text = wrap(text, "==", strip: .highlight)
            } else if let pen = pen(for: css) {
                text = wrap(text, pen.marker, strip: .highlight)
            }
            if tag == "a", let url = URL(string: attribute(node, "href")), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                let words = text.trimmingCharacters(in: .whitespaces)
                // Bare links stay clickable; named links keep their name (the address follows in brackets only if short).
                if words.isEmpty || words == url.absoluteString { return url.absoluteString }
            }
            return text
        }
    }

    // MARK: Tables from rows

    static func pipeTable(_ rows: [[String]]) -> [String] {
        let rows = rows.filter { !$0.allSatisfy { $0.isEmpty } }
        guard let width = rows.map(\.count).max(), width >= 1, !rows.isEmpty else { return [] }
        // A one-column "table" is really a list.
        if width == 1 { return rows.map { "• " + $0[0] } }
        let padded = rows.map { $0 + Array(repeating: "", count: width - $0.count) }
        func line(_ cells: [String]) -> String { "| " + cells.map { $0.isEmpty ? " " : $0 }.joined(separator: " | ") + " |" }
        var out = [line(padded[0]), "|" + Array(repeating: "---|", count: width).joined()]
        out += padded.dropFirst().map(line)
        if padded.count == 1 { out.append("|" + Array(repeating: "  |", count: width).joined()) }
        return out
    }

    // MARK: Plain text

    static func fromText(_ raw: String) -> Result {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        // Documents from editors that write \math-container{…}, \table{…}, \page-break{}…
        let editor = EditorMarkup.convert(text)
        if let editor { text = editor }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if let table = latexTable(trimmed) { return Result(text: table.joined(separator: "\n"), rich: true) }

        // Formulas (\[ … \], $$ … $$, \frac…) become typeset maths lines.
        let maths = MathRender.convertPasted(trimmed)
        let lines = maths.text.components(separatedBy: "\n")
        if let table = delimitedTable(lines) { return Result(text: table.joined(separator: "\n"), rich: true) }

        var changed = false
        var out: [String] = []
        for (index, line) in lines.enumerated() {
            let converted = markdownLine(line)
            if converted != line { changed = true }
            out.append(converted)
            // A pipe table without its |---| line gets one.
            if index == 0 || !Tables.isRow(line) { continue }
        }
        out = addMissingTableSeparators(out, changed: &changed)
        return Result(text: out.joined(separator: "\n"), rich: changed || maths.found || editor != nil)
    }

    /// "- [ ] x" → checkbox, "* x" → bullet, "### x" → heading, indents → tabs…
    static func markdownLine(_ line: String) -> String {
        let indent = line.prefix { $0 == " " || $0 == "\t" }
        // Two spaces (or one tab) per level, like most Markdown.
        let level = min(4, indent.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2)
        let tabs = String(repeating: "\t", count: level)
        var body = String(line.dropFirst(indent.count))
        let rules: [(String, String)] = [
            (#"^[-*+•]\s+\[\s\]\s+"#, "☐ "), (#"^[-*+•]\s+\[[xX✓✔]\]\s+"#, "☑ "),
            (#"^\[\s\]\s+"#, "☐ "), (#"^\[[xX]\]\s+"#, "☑ "),
            (#"^[□☐◻︎◯○]\s*"#, "☐ "), (#"^[■☑✅✓✔︎✔]\s*"#, "☑ "),
            (#"^[-*+•◦▪︎▪‣–]\s+"#, "• "),
            (#"^(\d{1,3})[.)]\s+"#, "$1. "),
        ]
        for (pattern, template) in rules {
            if let range = body.range(of: pattern, options: .regularExpression) {
                let head = body[range].replacingOccurrences(of: pattern, with: template, options: .regularExpression)
                body = head + body[range.upperBound...]
                return tabs + body
            }
        }
        if let range = body.range(of: #"^#{3,6}\s+"#, options: .regularExpression) { return "## " + body[range.upperBound...] }
        if let range = body.range(of: #"^\*\*\*+$|^___+$"#, options: .regularExpression), range.lowerBound == body.startIndex { return "---" }
        return line
    }

    private static func addMissingTableSeparators(_ lines: [String], changed: inout Bool) -> [String] {
        var out: [String] = []
        var index = 0
        while index < lines.count {
            out.append(lines[index])
            if Tables.isRow(lines[index]), index + 1 < lines.count, Tables.isRow(lines[index + 1]), !Tables.isSeparator(lines[index + 1]),
               index == 0 || !Tables.isRow(lines[index - 1]) {
                let columns = max(1, Tables.cells(lines[index]).count)
                out.append("|" + Array(repeating: "---|", count: columns).joined())
                changed = true
            }
            index += 1
        }
        return out
    }

    /// Spreadsheet rows (tabs) or CSV become a table.
    static func delimitedTable(_ lines: [String]) -> [String]? {
        let rows = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard rows.count >= 2 else { return nil }
        if rows.allSatisfy({ $0.contains("\t") }) {
            let split = rows.map { $0.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) } }
            let counts = Set(split.map(\.count))
            if counts.count == 1, split[0].count >= 2 { return pipeTable(split) }
        }
        // CSV: same number of commas on every line, short cells, no prose.
        if rows.count >= 2, rows.allSatisfy({ $0.count < 160 }) {
            let split = rows.map(csvCells)
            let counts = Set(split.map(\.count))
            if counts.count == 1, let n = counts.first, n >= 2,
               split.joined().allSatisfy({ $0.count <= 40 }),
               !rows.contains(where: { $0.hasSuffix(".") && $0.split(separator: " ").count > 6 }) {
                return pipeTable(split)
            }
        }
        return nil
    }

    private static func csvCells(_ line: String) -> [String] {
        var cells: [String] = []
        var cell = ""
        var quoted = false
        for character in line {
            if character == "\"" { quoted.toggle(); continue }
            if character == ",", !quoted { cells.append(cell.trimmingCharacters(in: .whitespaces)); cell = ""; continue }
            cell.append(character)
        }
        cells.append(cell.trimmingCharacters(in: .whitespaces))
        return cells
    }

    // MARK: LaTeX-ish tables

    /// `\table{A|B|C|1|2|3}` (columns worked out from the cells), `\table{A|B\\1|2}` (rows given),
    /// or `\begin{tabular}…\end{tabular}`.
    static func latexTable(_ text: String) -> [String]? {
        if let open = text.range(of: #"\\table\s*\{"#, options: .regularExpression), text.hasSuffix("}") {
            let inner = String(text[open.upperBound..<text.index(before: text.endIndex)])
            let rowParts = inner.components(separatedBy: #"\\"#).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if rowParts.count >= 2 {
                return pipeTable(rowParts.map { $0.components(separatedBy: "|").map(cleanLatex) })
            }
            let cells = inner.components(separatedBy: "|").map(cleanLatex)
            guard cells.count >= 2 else { return nil }
            let columns = guessColumns(cells)
            return pipeTable(stride(from: 0, to: cells.count, by: columns).map { Array(cells[$0..<min($0 + columns, cells.count)]) })
        }
        if text.contains(#"\begin{tabular}"#) {
            var body = text
            if let start = body.range(of: #"\\begin\{tabular\}\{[^}]*\}"#, options: .regularExpression) { body = String(body[start.upperBound...]) }
            if let end = body.range(of: #"\end{tabular}"#) { body = String(body[..<end.lowerBound]) }
            body = body.replacingOccurrences(of: #"\\hline|\\toprule|\\midrule|\\bottomrule"#, with: "", options: .regularExpression)
            let rows = body.components(separatedBy: #"\\"#).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard !rows.isEmpty else { return nil }
            return pipeTable(rows.map { $0.components(separatedBy: "&").map(cleanLatex) })
        }
        return nil
    }

    private static func cleanLatex(_ cell: String) -> String {
        var out = cell.trimmingCharacters(in: .whitespacesAndNewlines)
        out = out.replacingOccurrences(of: #"\\textbf\{([^}]*)\}"#, with: "**$1**", options: .regularExpression)
        out = out.replacingOccurrences(of: #"\\(textit|emph)\{([^}]*)\}"#, with: "*$2*", options: .regularExpression)
        out = out.replacingOccurrences(of: #"\\[a-zA-Z]+\{([^}]*)\}"#, with: "$1", options: .regularExpression)
        out = out.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return out.replacingOccurrences(of: "|", with: "/")
    }

    /// How many columns a flat list of cells most likely has.
    /// Tables usually have a header row without numbers, a first column of names,
    /// and columns whose cells are alike (all numbers, or all words).
    static func guessColumns(_ cells: [String]) -> Int {
        let n = cells.count
        func hasDigit(_ s: String) -> Bool { s.rangeOfCharacter(from: .decimalDigits) != nil }
        var best = (columns: 2, score: -Double.infinity)
        for columns in 2...max(2, min(8, n / 2)) {
            let rows = Int(ceil(Double(n) / Double(columns)))
            guard rows >= 2 else { continue }
            var score = 0.0
            if n % columns != 0 { score -= 3 }
            // A header row without numbers.
            let header = Array(cells.prefix(columns))
            score += Double(header.filter { !hasDigit($0) && $0.count <= 30 }.count) / Double(columns) * 3
            // Columns whose cells are alike (all with numbers, or all without). A column with a
            // single cell proves little, so it only counts half. Scored as a share, so more columns
            // don't win just by being more.
            var alike = 0.0
            for column in 0..<columns {
                let values = stride(from: columns + column, to: n, by: columns).map { cells[$0] }
                guard !values.isEmpty else { continue }
                let numeric = values.filter(hasDigit).count
                let same = numeric == 0 || numeric == values.count
                alike += same ? (values.count >= 2 ? 1 : 0.5) : 0
                // First column of names (no numbers) is very typical.
                if column == 0, numeric == 0, values.count >= 2 { score += 1 }
            }
            score += alike / Double(columns) * 4
            if score > best.score { best = (columns, score) }
        }
        return best.columns
    }

    // MARK: Downloading pictures from the web

    static func download(_ pending: [PendingImage], store: Store, completion: @escaping (String, String?) -> Void) {
        for item in pending {
            URLSession.shared.dataTask(with: item.url) { data, _, _ in
                var file: String?
                if let data, let png = pictureData(downloaded: data) {
                    DispatchQueue.main.sync { file = store.saveImage(png) }
                }
                DispatchQueue.main.async { completion(item.token, file) }
            }.resume()
        }
    }
}


/// Some writing apps copy documents as `\math-container{…}`, `\table{a|b|c|…}`, `\index{2}`, `\power{2}`,
/// `\page-break{}`, `\image-container{}`… This turns that into Peel notes: maths typeset (inside sentences
/// or on their own line), real tables, dividers for page breaks, and placeholders dropped.
enum EditorMarkup {
    private static let commands = ["math-container", "table", "page-break", "image-container", "diagram", "table-of-content"]

    static func convert(_ text: String) -> String? {
        guard commands.contains(where: { text.contains("\\" + $0 + "{") }) else { return nil }
        let out = rewrite(Array(text), inTable: false)
        // Tidy: no runs of blank lines, no blank lines right around dividers.
        var lines: [String] = []
        for line in out.components(separatedBy: "\n") {
            let blank = line.trimmingCharacters(in: .whitespaces).isEmpty
            if blank && (lines.last?.trimmingCharacters(in: .whitespaces).isEmpty ?? true) { continue }
            if line == "---", lines.last == "---" { continue }
            lines.append(line.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression))
        }
        while lines.first == "---" || lines.first?.isEmpty == true { lines.removeFirst() }
        while lines.last == "---" || lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// The text inside balanced {…} starting at `index` (which must point at "{").
    private static func argument(_ chars: [Character], _ index: inout Int) -> String {
        var depth = 0
        var out = ""
        while index < chars.count {
            let c = chars[index]
            index += 1
            if c == "{" { depth += 1; if depth == 1 { continue } }
            if c == "}" { depth -= 1; if depth == 0 { break } }
            out.append(c)
        }
        return out
    }

    private static func rewrite(_ chars: [Character], inTable: Bool) -> String {
        var out = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            guard c == "\\" else { out.append(c); i += 1; continue }
            var j = i + 1
            var name = ""
            while j < chars.count, chars[j].isLetter || chars[j] == "-" { name.append(chars[j]); j += 1 }
            guard commands.contains(name), j < chars.count, chars[j] == "{" else { out.append(c); i += 1; continue }
            var k = j
            let arg = argument(chars, &k)
            switch name {
            case "math-container":
                let latex = MathRender.normalize(arg).trimmingCharacters(in: .whitespacesAndNewlines)
                // On a line of its own → a display formula; inside a sentence → maths in the line.
                let before = out.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
                var after = ""
                var m = k
                while m < chars.count, chars[m] != "\n" { after.append(chars[m]); m += 1 }
                let alone = !inTable && before.trimmingCharacters(in: .whitespaces).isEmpty && after.trimmingCharacters(in: .whitespaces).isEmpty
                if latex.isEmpty {
                    break
                } else if alone {
                    let rows = latex.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    out += rows.map(MathRender.line).joined(separator: "\n")
                } else {
                    out += MathRender.inline(latex.replacingOccurrences(of: "\n", with: " "))
                }
            case "table":
                let inner = rewrite(Array(arg), inTable: true)
                let cells = splitCells(inner).map {
                    $0.replacingOccurrences(of: "\n", with: " ")
                        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                        .trimmingCharacters(in: .whitespaces)
                }
                let filled = cells.filter { !$0.isEmpty }
                if !out.isEmpty, !out.hasSuffix("\n") { out += "\n" }
                if filled.count <= 2 && cells.count <= 3 {
                    // A layout table (a picture beside some words): just the words.
                    out += filled.joined(separator: "\n")
                } else {
                    let columns = PasteConverter.guessColumns(cells)
                    let rows = stride(from: 0, to: cells.count, by: columns).map { Array(cells[$0..<min($0 + columns, cells.count)]) }
                    out += PasteConverter.pipeTable(rows).joined(separator: "\n")
                }
                out += "\n"
                // Skip the line break that followed the table in the original.
                if k < chars.count, chars[k] == "\n" { k += 1 }
            case "page-break":
                if !out.isEmpty, !out.hasSuffix("\n") { out += "\n" }
                out += "---\n"
                if k < chars.count, chars[k] == "\n" { k += 1 }
            default:
                break   // pictures and diagrams that didn't come along, tables of contents
            }
            i = k
        }
        return out
    }

    /// Splits table text on | — but not inside maths.
    private static func splitCells(_ text: String) -> [String] {
        var cells: [String] = []
        var cell = ""
        var inMath = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\\", i + 1 < chars.count, chars[i + 1] == "(" || chars[i + 1] == ")" {
                inMath = chars[i + 1] == "("
                cell.append(c); cell.append(chars[i + 1]); i += 2
                continue
            }
            if c == "|", !inMath { cells.append(cell); cell = ""; i += 1; continue }
            cell.append(c)
            i += 1
        }
        cells.append(cell)
        return cells
    }
}
