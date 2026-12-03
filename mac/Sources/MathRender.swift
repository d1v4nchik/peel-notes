import AppKit

/// A small maths typesetter: turns LaTeX-ish formulas into a picture with stacked fractions,
/// powers, roots, Greek letters and proper symbols.
/// Understands `\frac{a}{b}` and the shorthand `\frac{a|b}`, `x^{2}` and `\power{2}`, `\sqrt{x}`,
/// `_{i}`, `\approx`, `\times`, `\qquad`, `\left( … \right)` and friends.
enum MathRender {
    // MARK: Formula lines in notes: `$$ … $$` on a line of its own

    static func formula(in line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > 4, trimmed.hasPrefix("$$"), trimmed.hasSuffix("$$") else { return nil }
        let inner = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
        return inner.isEmpty ? nil : inner
    }

    static func line(_ latex: String) -> String { "$$" + latex + "$$" }

    // MARK: Maths inside a sentence: \( … \)

    static let inlinePattern = try! NSRegularExpression(pattern: #"\\\((.+?)\\\)"#)

    static func inline(_ latex: String) -> String { "\\(" + latex + "\\)" }

    /// Replaces each \( … \) in a line with something else (plain text for previews, etc.).
    static func replacingInline(in text: String, with transform: (String) -> String) -> String {
        let ns = text as NSString
        var out = text
        for match in inlinePattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            out = (out as NSString).replacingCharacters(in: match.range, with: transform(ns.substring(with: match.range(at: 1))))
        }
        return out
    }

    // MARK: Tidying other editors' maths into standard LaTeX

    /// `\frac{a|b}` → `\frac{a}{b}`, `\index{2}` → `_{2}`, `\power{2}` / `\power-index{2}` → `^{2}`, `\cos{}` → `\cos`.
    static func normalize(_ latex: String) -> String {
        let chars = Array(latex)
        var i = 0
        var out = ""
        func argument() -> String? {
            guard i < chars.count, chars[i] == "{" else { return nil }
            var depth = 0
            var arg = ""
            while i < chars.count {
                let c = chars[i]
                i += 1
                if c == "{" { depth += 1; if depth == 1 { continue } }
                if c == "}" { depth -= 1; if depth == 0 { break } }
                arg.append(c)
            }
            return arg
        }
        while i < chars.count {
            let c = chars[i]
            guard c == "\\" else { out.append(c); i += 1; continue }
            var j = i + 1
            var name = ""
            while j < chars.count, chars[j].isLetter || chars[j] == "-" { name.append(chars[j]); j += 1 }
            guard !name.isEmpty else { out.append(c); i += 1; continue }
            i = j
            switch name {
            case "frac", "dfrac", "tfrac":
                guard let top = argument() else { out += "\\" + name; continue }
                if i < chars.count, chars[i] == "{", let bottom = argument() {
                    out += "\\frac{\(normalize(top))}{\(normalize(bottom))}"
                } else if let bar = topLevelBar(in: top) {
                    out += "\\frac{\(normalize(String(top[..<bar])))}{\(normalize(String(top[top.index(after: bar)...])))}"
                } else {
                    out += "\\frac{\(normalize(top))}{}"
                }
            case "index":
                out += "_{" + normalize(argument() ?? "") + "}"
            case "power", "power-index":
                out += "^{" + normalize(argument() ?? "") + "}"
            default:
                if i + 1 < chars.count, chars[i] == "{", chars[i + 1] == "}" {
                    i += 2
                    out += "\\" + name + " "
                } else {
                    out += "\\" + name
                }
            }
        }
        return out
    }

    // MARK: Spotting maths in pasted text

    private static let mathCommands = [
        "frac", "dfrac", "tfrac", "sqrt", "power", "approx", "times", "cdot", "div", "pm", "leq", "geq", "neq", "le", "ge",
        "infty", "sum", "int", "prod", "lim", "alpha", "beta", "gamma", "delta", "theta", "lambda", "mu", "pi", "sigma", "omega",
        "Delta", "Sigma", "Omega", "qquad", "quad", "left", "right", "sin", "cos", "tan", "log", "ln", "rightarrow", "to", "partial",
    ]

    /// Finds formulas in pasted text and turns each into a `$$…$$` line.
    /// Handles `\[ … \]`, `$$ … $$`, `\( … \)`, `\begin{equation} … \end{equation}`, and bare lines like `y=a\frac{x}{k}^{2}`.
    static func convertPasted(_ text: String) -> (text: String, found: Bool) {
        var out: [String] = []
        var found = false
        var buffer: [String]?
        var closer = ""
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if var collecting = buffer {
                if trimmed.hasSuffix(closer) || trimmed == closer {
                    collecting.append(String(trimmed.dropLast(closer.count)))
                    out.append(Self.line(clean(collecting.joined(separator: " "))))
                    buffer = nil
                    found = true
                } else {
                    collecting.append(trimmed)
                    buffer = collecting
                }
                continue
            }
            var handled = false
            for (open, close) in [("\\[", "\\]"), ("$$", "$$"), ("\\(", "\\)"), ("\\begin{equation*}", "\\end{equation*}"),
                                  ("\\begin{equation}", "\\end{equation}"), ("\\begin{align*}", "\\end{align*}"), ("\\begin{align}", "\\end{align}")]
            where trimmed.hasPrefix(open) {
                let rest = String(trimmed.dropFirst(open.count))
                if rest.hasSuffix(close), rest.count >= close.count {
                    out.append(Self.line(clean(String(rest.dropLast(close.count)))))
                    found = true
                } else {
                    buffer = [rest]
                    closer = close
                }
                handled = true
                break
            }
            if handled || buffer != nil { continue }
            if trimmed.isEmpty || formula(in: trimmed) != nil || trimmed.hasPrefix("\\table") || Tables.isRow(trimmed) {
                out.append(line); continue
            }
            if looksLikeMath(trimmed) {
                out.append(Self.line(clean(trimmed)))
                found = true
            } else {
                out.append(line)
            }
        }
        if let unfinished = buffer { out.append(Self.line(clean(unfinished.joined(separator: " ")))); found = true }
        return (out.joined(separator: "\n"), found)
    }

    /// A line that's mostly maths: LaTeX commands or ^{…}/_{…}, and not a sentence.
    static func looksLikeMath(_ line: String) -> Bool {
        if line.contains("\\(") { return false }   // already marked as maths inside a sentence
        let hasCommand = mathCommands.contains { line.contains("\\" + $0) } || line.contains("^{") || line.contains("_{")
        guard hasCommand else { return false }
        // Words of 4+ letters outside commands suggest prose around the maths.
        let stripped = line.replacingOccurrences(of: #"\\[a-zA-Z]+"#, with: " ", options: .regularExpression)
        let words = stripped.components(separatedBy: CharacterSet.letters.inverted).filter { $0.count >= 4 }
        return words.count <= 2
    }

    private static func clean(_ latex: String) -> String {
        latex.replacingOccurrences(of: "&", with: " ")
            .replacingOccurrences(of: #"\\label\{[^}]*\}"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: A readable plain version (for previews and plain-text copies)

    static func plain(_ latex: String) -> String {
        var s = latex
        for _ in 0..<4 {
            s = s.replacingOccurrences(of: #"\\[dt]?frac\{([^{}]*)\|([^{}]*)\}"#, with: "($1)/($2)", options: .regularExpression)
            s = s.replacingOccurrences(of: #"\\[dt]?frac\{([^{}]*)\}\{([^{}]*)\}"#, with: "($1)/($2)", options: .regularExpression)
            s = s.replacingOccurrences(of: #"\\sqrt\{([^{}]*)\}"#, with: "√($1)", options: .regularExpression)
            s = s.replacingOccurrences(of: #"\\power\{([^{}]*)\}"#, with: "^$1", options: .regularExpression)
        }
        // Wide gaps stay wide (em spaces survive the tidy-up below).
        for (name, width) in spaces.sorted(by: { $0.key.count > $1.key.count }) where name.count > 1 {
            s = s.replacingOccurrences(of: "\\" + name, with: width >= 2 ? "\u{2003}\u{2003}" : " ")
        }
        // Longer names first, so \leq isn't eaten by \le.
        for (name, symbol) in symbols.sorted(by: { $0.key.count > $1.key.count }) where name.first?.isLetter == true {
            let spaced = relations.contains(symbol) || binaries.contains(symbol) ? " \(symbol) " : symbol
            s = s.replacingOccurrences(of: "\\" + name, with: spaced)
        }
        s = s.replacingOccurrences(of: #"\\(left|right|text|mathrm|mathbf)"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        s = s.replacingOccurrences(of: #"(?<=\S)([=<>])(?=\S)"#, with: " $1 ", options: .regularExpression)
        return s.replacingOccurrences(of: #"[ \t\n]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    // MARK: Symbols

    static let symbols: [String: String] = [
        "approx": "≈", "times": "×", "cdot": "·", "div": "÷", "pm": "±", "mp": "∓", "leq": "≤", "le": "≤", "geq": "≥", "ge": "≥",
        "neq": "≠", "ne": "≠", "equiv": "≡", "sim": "∼", "propto": "∝", "infty": "∞", "partial": "∂", "nabla": "∇",
        "sum": "∑", "prod": "∏", "int": "∫", "oint": "∮", "rightarrow": "→", "to": "→", "leftarrow": "←", "Rightarrow": "⇒",
        "Leftrightarrow": "⇔", "in": "∈", "notin": "∉", "subset": "⊂", "cup": "∪", "cap": "∩", "forall": "∀", "exists": "∃",
        "degree": "°", "circ": "∘", "ldots": "…", "cdots": "⋯", "dots": "…", "angle": "∠", "perp": "⊥", "parallel": "∥",
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "varepsilon": "ε", "zeta": "ζ", "eta": "η",
        "theta": "θ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "rho": "ρ",
        "sigma": "σ", "tau": "τ", "upsilon": "υ", "phi": "φ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "{": "{", "}": "}", "%": "%", "$": "$", "#": "#", "&": "&", "|": "‖",
    ]
    private static let functionNames: Set<String> = ["sin", "cos", "tan", "cot", "sec", "csc", "log", "ln", "exp", "lim", "max", "min", "det", "arcsin", "arccos", "arctan"]
    private static let spaces: [String: CGFloat] = ["quad": 1, "qquad": 2, ",": 0.17, ":": 0.22, ";": 0.28, " ": 0.25, "!": -0.17]
    private static let relations: Set<String> = ["=", "≈", "≤", "≥", "≠", "<", ">", "≡", "∼", "∝", "→", "←", "⇒", "⇔", "∈", "∉", "⊂"]
    private static let binaries: Set<String> = ["+", "−", "×", "·", "÷", "±", "∓", "∪", "∩", "∘"]

    // MARK: Parsing

    indirect enum Node {
        case text(String, italic: Bool)
        case op(String)
        case function(String)
        case row([Node])
        case frac(Node, Node)
        case scripts(Node, sub: Node?, sup: Node?)
        case sqrt(Node)
        case space(CGFloat)
        case bold(Node)
    }

    private struct Parser {
        let chars: [Character]
        var i = 0
        init(_ s: String) { chars = Array(s) }

        var atEnd: Bool { i >= chars.count }
        mutating func skipSpaces() { while !atEnd, chars[i] == " " || chars[i] == "\n" || chars[i] == "\t" { i += 1 } }

        /// The raw text inside {…} (or the next single character / command).
        mutating func rawArgument() -> String {
            skipSpaces()
            guard !atEnd else { return "" }
            if chars[i] == "{" {
                var depth = 0
                var out = ""
                while !atEnd {
                    let c = chars[i]
                    i += 1
                    if c == "{" { depth += 1; if depth == 1 { continue } }
                    if c == "}" { depth -= 1; if depth == 0 { break } }
                    out.append(c)
                }
                return out
            }
            if chars[i] == "\\" {
                var out = "\\"
                i += 1
                while !atEnd, chars[i].isLetter { out.append(chars[i]); i += 1 }
                if out == "\\", !atEnd { out.append(chars[i]); i += 1 }
                return out
            }
            let c = chars[i]
            i += 1
            return String(c)
        }

        mutating func row(until close: Character? = nil) -> [Node] {
            var nodes: [Node] = []
            while !atEnd {
                let c = chars[i]
                if let close, c == close { i += 1; break }
                if c == " " || c == "\n" || c == "\t" { i += 1; continue }
                if c == "{" { i += 1; nodes.append(.row(row(until: "}"))); continue }
                if c == "}" { i += 1; continue }
                if c == "^" || c == "_" {
                    i += 1
                    let arg = MathRender.parse(rawArgument())
                    let base = nodes.popLast() ?? .text("", italic: false)
                    if case .scripts(let b, let sub, let sup) = base {
                        nodes.append(c == "^" ? .scripts(b, sub: sub, sup: arg) : .scripts(b, sub: arg, sup: sup))
                    } else {
                        nodes.append(c == "^" ? .scripts(base, sub: nil, sup: arg) : .scripts(base, sub: arg, sup: nil))
                    }
                    continue
                }
                if c == "\\" {
                    i += 1
                    var name = ""
                    while !atEnd, chars[i].isLetter { name.append(chars[i]); i += 1 }
                    if name.isEmpty, !atEnd { name = String(chars[i]); i += 1 }
                    nodes.append(contentsOf: command(name, previous: &nodes))
                    continue
                }
                i += 1
                if c.isLetter {
                    nodes.append(.text(String(c), italic: true))
                } else if c.isNumber || c == "." {
                    var number = String(c)
                    while !atEnd, chars[i].isNumber || chars[i] == "." { number.append(chars[i]); i += 1 }
                    nodes.append(.text(number, italic: false))
                } else if c == "-" {
                    nodes.append(.op("−"))
                } else if c == "*" {
                    nodes.append(.op("·"))
                } else if "+=<>".contains(c) {
                    nodes.append(.op(String(c)))
                } else {
                    nodes.append(.text(String(c), italic: false))
                }
            }
            return nodes
        }

        mutating func command(_ name: String, previous nodes: inout [Node]) -> [Node] {
            switch name {
            case "frac", "dfrac", "tfrac", "cfrac":
                let top = rawArgument()
                skipSpaces()
                if !atEnd, chars[i] == "{" {
                    return [.frac(MathRender.parse(top), MathRender.parse(rawArgument()))]
                }
                // Shorthand: \frac{top|bottom}
                if let bar = MathRender.topLevelBar(in: top) {
                    let a = String(top[..<bar]), b = String(top[top.index(after: bar)...])
                    return [.frac(MathRender.parse(a), MathRender.parse(b))]
                }
                return [.frac(MathRender.parse(top), .text("", italic: false))]
            case "power":
                let exponent = MathRender.parse(rawArgument())
                let base = nodes.popLast() ?? .text("", italic: false)
                return [.scripts(base, sub: nil, sup: exponent)]
            case "sqrt":
                skipSpaces()
                if !atEnd, chars[i] == "[" { while !atEnd, chars[i] != "]" { i += 1 }; i += 1 }
                return [.sqrt(MathRender.parse(rawArgument()))]
            case "text", "mathrm", "textrm", "operatorname", "mbox":
                return [.text(rawArgument(), italic: false)]
            case "mathbf", "textbf", "boldsymbol":
                return [.bold(MathRender.parse(rawArgument()))]
            case "left", "right", "big", "Big", "bigl", "bigr", "Bigl", "Bigr":
                skipSpaces()
                guard !atEnd else { return [] }
                var d = String(chars[i])
                i += 1
                if d == "\\", !atEnd { d = String(chars[i]); i += 1 }
                return d == "." ? [] : [.text(d, italic: false)]
            case "\\":
                return [.space(1.2)]
            case "(", ")", "[", "]":
                return []
            case "index":
                let sub = MathRender.parse(rawArgument())
                let base = nodes.popLast() ?? .text("", italic: false)
                return [.scripts(base, sub: sub, sup: nil)]
            default:
                if let width = MathRender.spaces[name] { return [.space(width)] }
                if MathRender.functionNames.contains(name) { return [.function(name)] }
                if let symbol = MathRender.symbols[name] {
                    if MathRender.relations.contains(symbol) || MathRender.binaries.contains(symbol) { return [.op(symbol)] }
                    let greek = name.first?.isLowercase == true && symbol.unicodeScalars.first.map { (0x3B1...0x3C9).contains($0.value) } == true
                    return [.text(symbol, italic: greek)]
                }
                return [.text(name, italic: false)]
            }
        }
    }

    static func topLevelBar(in s: String) -> String.Index? {
        var depth = 0
        var index = s.startIndex
        while index < s.endIndex {
            let c = s[index]
            if c == "{" { depth += 1 } else if c == "}" { depth -= 1 } else if c == "|", depth == 0 { return index }
            index = s.index(after: index)
        }
        return nil
    }

    static func parse(_ latex: String) -> Node {
        var parser = Parser(latex)
        return .row(parser.row())
    }

    // MARK: Layout

    private struct Box {
        var width: CGFloat
        var ascent: CGFloat
        var descent: CGFloat
        var draw: (NSPoint) -> Void   // baseline-left origin
    }

    private static func font(_ size: CGFloat, italic: Bool, bold: Bool = false) -> NSFont {
        let names: [String]
        switch (italic, bold) {
        case (true, true): names = ["STIXTwoText-BoldItalic", "TimesNewRomanPS-BoldItalicMT"]
        case (true, false): names = ["STIXTwoText-Italic", "TimesNewRomanPS-ItalicMT"]
        case (false, true): names = ["STIXTwoText-Bold", "TimesNewRomanPS-BoldMT"]
        case (false, false): names = ["STIXTwoText", "TimesNewRomanPSMT"]
        }
        for name in names { if let f = NSFont(name: name, size: size) { return f } }
        return NSFont.systemFont(ofSize: size)
    }

    private static func textBox(_ s: String, size: CGFloat, italic: Bool, bold: Bool = false, color: NSColor) -> Box {
        let f = font(size, italic: italic, bold: bold)
        let string = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: color])
        let width = ceil(string.size().width) + (italic ? size * 0.04 : 0)
        return Box(width: width, ascent: f.ascender, descent: -f.descender) { origin in
            string.draw(at: NSPoint(x: origin.x, y: origin.y + f.descender))
        }
    }

    private static func hbox(_ boxes: [Box]) -> Box {
        let width = boxes.reduce(0) { $0 + $1.width }
        let ascent = boxes.map(\.ascent).max() ?? 0
        let descent = boxes.map(\.descent).max() ?? 0
        return Box(width: width, ascent: ascent, descent: descent) { origin in
            var x = origin.x
            for box in boxes { box.draw(NSPoint(x: x, y: origin.y)); x += box.width }
        }
    }

    private static func layout(_ node: Node, size: CGFloat, color: NSColor, bold: Bool = false) -> Box {
        let axis = size * 0.26   // fraction bars and centred things sit here
        switch node {
        case .text(let s, let italic):
            return textBox(s, size: size, italic: italic && !bold ? true : italic, bold: bold, color: color)
        case .function(let name):
            // sin, cos, log… get a little room on each side: "r cos θ".
            let inner = textBox(name, size: size, italic: false, bold: bold, color: color)
            let gap = size * 0.14
            return Box(width: inner.width + gap * 2, ascent: inner.ascent, descent: inner.descent) { origin in
                inner.draw(NSPoint(x: origin.x + gap, y: origin.y))
            }
        case .op(let s):
            let gap = (relations.contains(s) ? 0.28 : 0.22) * size
            let inner = textBox(s, size: size, italic: false, color: color)
            return Box(width: inner.width + gap * 2, ascent: inner.ascent, descent: inner.descent) { origin in
                inner.draw(NSPoint(x: origin.x + gap, y: origin.y))
            }
        case .space(let em):
            return Box(width: em * size, ascent: 0, descent: 0) { _ in }
        case .bold(let inner):
            return layout(inner, size: size, color: color, bold: true)
        case .row(let nodes):
            return layoutRow(nodes, size: size, color: color, bold: bold)
        case .frac(let top, let bottom):
            let small = max(size * 0.82, 9)
            let num = layout(top, size: small, color: color, bold: bold)
            let den = layout(bottom, size: small, color: color, bold: bold)
            let pad = size * 0.12, gap = size * 0.14, rule = max(1, size * 0.055)
            let width = max(num.width, den.width) + pad * 2
            let ascent = axis + rule / 2 + gap + num.descent + num.ascent
            let descent = den.ascent + gap + rule / 2 - axis + den.descent
            return Box(width: width, ascent: ascent, descent: max(0, descent)) { origin in
                num.draw(NSPoint(x: origin.x + (width - num.width) / 2, y: origin.y + axis + rule / 2 + gap + num.descent))
                den.draw(NSPoint(x: origin.x + (width - den.width) / 2, y: origin.y + axis - rule / 2 - gap - den.ascent))
                color.setFill()
                NSRect(x: origin.x + pad * 0.4, y: origin.y + axis - rule / 2, width: width - pad * 0.8, height: rule).fill()
            }
        case .scripts(let baseNode, let subNode, let supNode):
            let base = layout(baseNode, size: size, color: color, bold: bold)
            let small = max(size * 0.68, 8)
            let sup = supNode.map { layout($0, size: small, color: color, bold: bold) }
            let sub = subNode.map { layout($0, size: small, color: color, bold: bold) }
            let raise = max(size * 0.38, base.ascent - (sup?.ascent ?? 0) * 0.55)
            let lower = max(size * 0.18, (sub?.ascent ?? 0) - size * 0.45)
            let scriptWidth = max(sup?.width ?? 0, sub?.width ?? 0)
            let ascent = max(base.ascent, sup.map { raise + $0.ascent } ?? 0)
            let descent = max(base.descent, sub.map { lower + $0.descent } ?? 0)
            return Box(width: base.width + scriptWidth + size * 0.04, ascent: ascent, descent: descent) { origin in
                base.draw(origin)
                sup?.draw(NSPoint(x: origin.x + base.width + size * 0.02, y: origin.y + raise))
                sub?.draw(NSPoint(x: origin.x + base.width + size * 0.02, y: origin.y - lower))
            }
        case .sqrt(let innerNode):
            let inner = layout(innerNode, size: size, color: color, bold: bold)
            let gap = size * 0.12, rule = max(1, size * 0.055), sign = size * 0.55
            let top = inner.ascent + gap + rule
            return Box(width: sign + inner.width + size * 0.08, ascent: top + rule, descent: inner.descent + size * 0.05) { origin in
                let path = NSBezierPath()
                let bottom = origin.y - inner.descent - size * 0.03
                path.move(to: NSPoint(x: origin.x + size * 0.04, y: origin.y + (top - inner.descent) * 0.35))
                path.line(to: NSPoint(x: origin.x + sign * 0.35, y: origin.y + (top - inner.descent) * 0.45))
                path.line(to: NSPoint(x: origin.x + sign * 0.62, y: bottom))
                path.line(to: NSPoint(x: origin.x + sign, y: origin.y + top))
                path.line(to: NSPoint(x: origin.x + sign + inner.width + size * 0.06, y: origin.y + top))
                path.lineWidth = rule
                path.lineJoinStyle = .round
                color.setStroke()
                path.stroke()
                inner.draw(NSPoint(x: origin.x + sign + size * 0.03, y: origin.y))
            }
        }
    }

    /// A row, with brackets that grow to fit tall things (fractions) between them.
    private static func layoutRow(_ nodes: [Node], size: CGFloat, color: NSColor, bold: Bool) -> Box {
        var boxes: [Box] = []
        var index = 0
        func isOpen(_ node: Node) -> String? { if case .text(let s, _) = node, ["(", "[", "{", "|"].contains(s) { return s }; return nil }
        func closer(for open: String) -> String { ["(": ")", "[": "]", "{": "}", "|": "|"][open] ?? ")" }
        while index < nodes.count {
            let node = nodes[index]
            if let open = isOpen(node) {
                // Find the matching closing bracket in this row.
                var depth = 0
                var match: Int?
                for j in (index + 1)..<max(index + 1, nodes.count) {
                    if case .text(let s, _) = nodes[j] {
                        if s == open, open != "|" { depth += 1 }
                        if s == closer(for: open) { if depth == 0 { match = j; break } else { depth -= 1 } }
                    }
                    if case .scripts(let b, _, _) = nodes[j], case .text(let s, _) = b, s == closer(for: open), depth == 0 { match = j; break }
                }
                if let match {
                    let inner = layoutRow(Array(nodes[(index + 1)..<match]), size: size, color: color, bold: bold)
                    let height = inner.ascent + inner.descent
                    let natural = font(size, italic: false)
                    let tall = height > (natural.ascender - natural.descender) * 1.15
                    let delimiterSize = tall ? size * height / ((natural.ascender - natural.descender) * 0.92) : size
                    let left = delimiter(open, size: delimiterSize, around: inner, axis: size * 0.26, color: color, scaled: tall)
                    var closing = nodes[match]
                    var right: Box
                    if case .scripts(_, let sub, let sup) = closing {
                        // ")^2": the power sits on the grown bracket.
                        let bracket = delimiter(closer(for: open), size: delimiterSize, around: inner, axis: size * 0.26, color: color, scaled: tall)
                        closing = .scripts(.text("", italic: false), sub: sub, sup: sup)
                        let scripts = layout(closing, size: size, color: color, bold: bold)
                        let small = max(size * 0.68, 8)
                        let sp = sup.map { layout($0, size: small, color: color, bold: bold) }
                        let raise = bracket.ascent - (sp?.ascent ?? 0) * 0.5
                        right = Box(width: bracket.width + scripts.width, ascent: max(bracket.ascent, raise + (sp?.ascent ?? 0)),
                                    descent: bracket.descent) { origin in
                            bracket.draw(origin)
                            sp?.draw(NSPoint(x: origin.x + bracket.width + size * 0.02, y: origin.y + raise))
                        }
                    } else {
                        right = delimiter(closer(for: open), size: delimiterSize, around: inner, axis: size * 0.26, color: color, scaled: tall)
                    }
                    boxes.append(hbox([left, inner, right]))
                    index = match + 1
                    continue
                }
            }
            // A sign at the start (or right after a bracket or another sign) is a negative, not a minus: no gaps.
            if case .op(let sign) = node, sign == "−" || sign == "+" || sign == "±" {
                var unary = index == 0
                if index > 0 {
                    switch nodes[index - 1] {
                    case .op: unary = true
                    case .text(let s, _): unary = ["(", "[", "{", "|", ","].contains(s)
                    default: break
                    }
                }
                if unary {
                    boxes.append(textBox(sign, size: size, italic: false, bold: bold, color: color))
                    index += 1
                    continue
                }
            }
            boxes.append(layout(node, size: size, color: color, bold: bold))
            index += 1
        }
        return hbox(boxes)
    }

    private static func delimiter(_ s: String, size: CGFloat, around inner: Box, axis: CGFloat, color: NSColor, scaled: Bool) -> Box {
        let f = font(size, italic: false)
        let string = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: color])
        let glyphHeight = f.ascender - f.descender
        // Centre the bracket on the maths axis when it has grown.
        let shift = scaled ? axis - (f.ascender + f.descender) / 2 : 0
        let width = ceil(string.size().width)
        return Box(width: width, ascent: scaled ? max(inner.ascent, glyphHeight / 2 + axis) : f.ascender,
                   descent: scaled ? max(inner.descent, glyphHeight / 2 - axis) : -f.descender) { origin in
            string.draw(at: NSPoint(x: origin.x, y: origin.y + f.descender + shift))
        }
    }

    // MARK: Drawing

    private static var cache: [String: (NSImage, CGFloat)] = [:]

    /// The formula as a picture, plus how far its baseline sits above the bottom edge.
    static func render(_ latex: String, size: CGFloat, color: NSColor, padding: CGFloat = 0.2) -> (image: NSImage, baseline: CGFloat) {
        let key = "\(latex)|\(size)|\(color.description)|\(padding)"
        if let cached = cache[key] { return cached }
        let box = layout(parse(latex), size: size, color: color)
        let pad = size * padding
        let canvas = NSSize(width: ceil(box.width + pad * 2), height: ceil(box.ascent + box.descent + pad * 2))
        let image = NSImage(size: canvas, flipped: false) { _ in
            box.draw(NSPoint(x: pad, y: pad + box.descent))
            return true
        }
        if cache.count > 400 { cache.removeAll() }
        cache[key] = (image, pad + box.descent)
        return (image, pad + box.descent)
    }

    /// The formula as a picture, ready to draw in a note or export.
    static func image(_ latex: String, size: CGFloat, color: NSColor) -> NSImage {
        render(latex, size: size, color: color).image
    }

    /// PNG for exports (drawn at twice the size so it stays crisp).
    static func png(_ latex: String, size: CGFloat, color: NSColor) -> (data: Data, width: Int)? {
        let picture = image(latex, size: size * 2, color: color)
        guard let data = pngData(from: picture) else { return nil }
        return (data, Int(picture.size.width / 2))
    }
}
