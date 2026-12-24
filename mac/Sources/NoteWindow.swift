import AppKit
import QuartzCore
import UniformTypeIdentifiers
import WebKit
import AVKit
import SwiftUI

// MARK: - Small shared pieces

func symbol(_ name: String, size: CGFloat = 12, weight: NSFont.Weight = .semibold, color: NSColor? = nil) -> NSImage? {
    var config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
    if let color { config = config.applying(NSImage.SymbolConfiguration(paletteColors: [color])) }
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
}

func swatch(_ color: NoteColor, size: CGFloat = 14) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3.5, yRadius: 3.5)
        let palette = Palette(color: color)
        palette.swatchFill.setFill()
        path.fill()
        (palette.isDark ? palette.swatchEdge : (color.edge.blended(withFraction: 0.3, of: .black) ?? color.edge)).setStroke()
        path.lineWidth = 1
        path.stroke()
        return true
    }
}

/// A little coloured dot for tag menus.
func tagDot(_ tag: String) -> NSImage {
    NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
        Tags.hue(tag).text.withAlphaComponent(0.85).setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2)).fill()
        return true
    }
}

/// A picture in a drag or on the clipboard (an image, an image file, or a picture dragged off a web page).
/// Text that merely comes with a picture flavour (e.g. from Word) stays text.
/// Quick: only looks at what's on offer, without decoding anything (used while a drag hovers).
func hasPicture(_ pasteboard: NSPasteboard) -> Bool {
    let types = pasteboard.types ?? []
    var isPicture = types.contains(.tiff) || types.contains(.png)
    if let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
        guard files.contains(where: isPictureFile) else { return false }
        isPicture = true
    }
    guard isPicture else { return false }
    if let text = pasteboard.string(forType: .string), !types.contains(.fileURL), Clipper.webURL(in: text) == nil { return false }
    return true
}

/// A view that only paints: clicks and drags go to whatever is underneath.
final class PassThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The turned-up bottom corner of a Cute note.
final class FoldView: NSView {
    var paper: NSColor = .systemYellow
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let r = bounds
        // The shadow under the flap.
        let under = NSBezierPath()
        under.move(to: NSPoint(x: r.minX, y: r.minY)); under.line(to: NSPoint(x: r.maxX, y: r.minY)); under.line(to: NSPoint(x: r.maxX, y: r.maxY)); under.close()
        NSColor.black.withAlphaComponent(0.10).setFill(); under.fill()
        // The flap itself, folded over toward the note.
        let flap = NSBezierPath()
        flap.move(to: NSPoint(x: r.minX, y: r.minY)); flap.line(to: NSPoint(x: r.maxX, y: r.maxY)); flap.line(to: NSPoint(x: r.minX, y: r.maxY)); flap.close()
        (paper.blended(withFraction: 0.12, of: .white) ?? paper).setFill(); flap.fill()
    }
}

/// SVG drawings (pasted as code, or as .svg files) become pictures.
enum SVG {
    /// The SVG in a pasted string, if the whole thing is one drawing.
    static func source(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: #"^(<\?xml[^>]*>\s*)?(<!--.*?-->\s*)*(<!DOCTYPE[^>]*>\s*)?<svg[\s>]"#, options: [.regularExpression, .caseInsensitive]) != nil,
              trimmed.lowercased().hasSuffix("</svg>") else { return nil }
        return trimmed
    }

    static func picture(from source: String) -> Data? {
        NSImage(data: Data(source.utf8)).flatMap(rasterize)
    }

    /// Draws a vector picture at about 900 pixels on its long side, so it stays crisp in a note.
    static func rasterize(_ image: NSImage) -> Data? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = max(1, 900 / max(image.size.width, image.size.height))
        let size = NSSize(width: round(image.size.width * scale), height: round(image.size.height * scale))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// The code kept under the picture as its caption (one code line per line of SVG).
    static func caption(_ source: String) -> String {
        source.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { "`" + $0.replacingOccurrences(of: "`", with: "'") + "`" }
            .joined(separator: "\n")
    }

    /// A picture note's caption: a little title, then the code.
    static func noteCaption(_ source: String) -> String { "SVG drawing\n" + caption(source)
    }
}

func pngData(from image: NSImage) -> Data? {
    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
    return bitmap.representation(using: .png, properties: [:])
}

/// A gentle cross-fade for whatever changes in a view next.
func crossfade(_ view: NSView, duration: CFTimeInterval = 0.18) {
    guard !Stealth else { return }
    view.wantsLayer = true
    let fade = CATransition()
    fade.type = .fade
    fade.duration = duration
    fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    view.layer?.add(fade, forKey: "crossfade")
}

final class ActionItem: NSMenuItem {
    private var handler: (() -> Void)?

    convenience init(_ title: String, checked: Bool = false, enabled: Bool = true, image: NSImage? = nil,
                     _ handler: @escaping () -> Void) {
        self.init(title: title, action: #selector(fire), keyEquivalent: "")
        self.target = self
        self.handler = handler
        self.state = checked ? .on : .off
        self.isEnabled = enabled
        self.image = image
    }

    @objc private func fire() { handler?() }
}

/// A panel that can take typing without pulling the whole app in front of what you're doing,
/// and that still understands the usual editing shortcuts (there's no menu bar to provide them).
class KeyPanel: NSPanel {
    var onShortcut: ((String, NSEvent.ModifierFlags) -> Bool)?
    private var acceptsKey = true

    /// Never during the self test, and not while a note is merely being shown (see `orderFrontQuietly`).
    override var canBecomeKey: Bool { acceptsKey && !Stealth }
    override var canBecomeMain: Bool { false }

    /// Bring the window forward without taking the keyboard away from whatever you're typing in.
    func orderFrontQuietly() {
        guard !isKeyWindow else { orderFrontRegardless(); return }
        acceptsKey = false
        orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.acceptsKey = true }
    }

    func allowKeyNow() { acceptsKey = true }

    /// Gives the keyboard back to whatever you clicked outside Peel.
    /// (A panel that takes typing without activating Peel can otherwise keep the keyboard
    /// even after you click into another app's window, like a password prompt.)
    func releaseKeyboard() {
        guard isKeyWindow else { return }
        acceptsKey = false
        // Leaving the screen for an instant is what makes macOS move the keyboard on.
        let wasVisible = isVisible
        orderOut(nil)
        if wasVisible { orderFrontRegardless() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.acceptsKey = true }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = (event.charactersIgnoringModifiers ?? "").lowercased()
        if let onShortcut, onShortcut(key, flags) { return true }

        let responder: NSResponder = firstResponder ?? self
        if flags == .command {
            switch key {
            case "x": return responder.tryToPerform(#selector(NSText.cut(_:)), with: self)
            case "c": return responder.tryToPerform(#selector(NSText.copy(_:)), with: self)
            case "v": return responder.tryToPerform(#selector(NSText.paste(_:)), with: self)
            case "a": return responder.tryToPerform(#selector(NSResponder.selectAll(_:)), with: self)
            case "z": responder.undoManager?.undo(); return true
            default: break
            }
        } else if flags == [.command, .shift], key == "z" {
            responder.undoManager?.redo()
            return true
        } else if flags == [.command, .control], key == " " {
            NSApp.orderFrontCharacterPalette(self)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class IconButton: NSButton {
    /// Lit up when the text under the cursor already has this format.
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            layer?.cornerRadius = 6
            layer?.backgroundColor = isActive ? activeFill.cgColor : nil
        }
    }
    var activeFill = NoteColor.ink.withAlphaComponent(0.12) {
        didSet { if isActive { layer?.backgroundColor = activeFill.cgColor } }
    }

    convenience init(symbolName: String, tip: String, width: CGFloat = 24, target: AnyObject?, action: Selector) {
        self.init(frame: .zero)
        isBordered = false
        setButtonType(.momentaryChange)
        imagePosition = .imageOnly
        image = symbol(symbolName)
        contentTintColor = NoteColor.ink
        toolTip = tip
        refusesFirstResponder = true
        wantsLayer = true
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
        heightAnchor.constraint(equalToConstant: 24).isActive = true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

final class PillButton: NSButton {
    convenience init(title: String, tip: String, target: AnyObject?, action: Selector) {
        self.init(frame: .zero)
        self.title = title
        isBordered = false
        setButtonType(.momentaryChange)
        wantsLayer = true
        toolTip = tip
        refusesFirstResponder = true
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    func style(fill: NSColor, text: NSColor) {
        layer?.backgroundColor = fill.cgColor
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: Fonts.rounded(11.5, .semibold),
            .foregroundColor: text,
        ])
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        size.width += 18
        size.height = 22
        return size
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Plain coloured strip you can grab to move the note.
final class DragStrip: NSView {
    var onDoubleClick: (() -> Void)?
    override var mouseDownCanMoveWindow: Bool { onDoubleClick == nil }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let onDoubleClick {
            onDoubleClick()
            return
        }
        if onDoubleClick != nil { window?.performDrag(with: event); return }
        super.mouseDown(with: event)
    }
}

/// Edges and a corner grip for resizing. Notes usually aren't the active window, so macOS's own
/// resize cursor never shows on them; these always show the right cursor and resize on drag.
final class ResizeHandle: NSView {
    enum Edge { case left, right, bottom, bottomLeft, bottomRight }
    let edge: Edge
    private var area: NSTrackingArea?
    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }
    var tint = NoteColor.ink

    init(_ edge: Edge) {
        self.edge = edge
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var cursor: NSCursor {
        switch edge {
        case .left, .right: return .resizeLeftRight
        case .bottom: return .resizeUpDown
        case .bottomLeft, .bottomRight:
            if #available(macOS 15.0, *) {
                return .frameResize(position: edge == .bottomRight ? .bottomRight : .bottomLeft, directions: .all)
            }
            return .crosshair
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let next = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(next)
        area = next
    }

    override func cursorUpdate(with event: NSEvent) { cursor.set() }
    override func mouseEntered(with event: NSEvent) { hovering = true; cursor.set() }
    override func mouseMoved(with event: NSEvent) { cursor.set() }
    override func mouseExited(with event: NSEvent) { hovering = false; NSCursor.arrow.set() }

    override func draw(_ dirtyRect: NSRect) {
        // A soft grip in the bottom-right corner, stronger on hover.
        guard edge == .bottomRight else { return }
        tint.withAlphaComponent(hovering ? 0.45 : 0.18).setStroke()
        for offset in [4.0, 8.0] {
            let line = NSBezierPath()
            line.move(to: NSPoint(x: bounds.maxX - 3, y: offset + 1))
            line.line(to: NSPoint(x: bounds.maxX - offset - 1, y: 3))
            line.lineWidth = 1.3
            line.lineCapStyle = .round
            line.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let start = NSEvent.mouseLocation
        let frame = window.frame
        let minimum = window.minSize, maximum = window.maxSize
        (window.delegate as? NoteController)?.resizeBegan()
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let mouse = NSEvent.mouseLocation
            let dx = mouse.x - start.x, dy = mouse.y - start.y
            var f = frame
            if edge == .right || edge == .bottomRight {
                f.size.width = min(maximum.width, max(minimum.width, frame.width + dx))
            }
            if edge == .left || edge == .bottomLeft {
                let width = min(maximum.width, max(minimum.width, frame.width - dx))
                f.origin.x = frame.maxX - width
                f.size.width = width
            }
            if edge == .bottom || edge == .bottomLeft || edge == .bottomRight {
                let height = min(maximum.height, max(minimum.height, frame.height - dy))
                f.origin.y = frame.maxY - height
                f.size.height = height
            }
            window.setFrame(f, display: true)
            if next.type == .leftMouseUp { break }
        }
        (window.delegate as? NoteController)?.resizeEnded()
    }
}

/// A picture on a note; grab it to drag the whole note around.
final class NoteImageView: NSImageView {
    var menuProvider: (() -> NSMenu?)?
    override var mouseDownCanMoveWindow: Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }
}

/// The 🌐 site link in a clipped note's top strip; right-click to copy the address.
final class LinkButton: NSButton {
    var menuProvider: (() -> NSMenu?)?
    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Faint dots or squares behind the writing, like the paper styles in Notes.
final class PatternView: NSView {
    var ink: NSColor = NoteColor.ink { didSet { needsDisplay = true } }

    override var mouseDownCanMoveWindow: Bool { true }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let pattern = Settings.shared.paperPattern
        guard pattern != .plain else { return }
        let step: CGFloat = 18
        switch pattern {
        case .dots:
            ink.withAlphaComponent(0.16).setFill()
            var y: CGFloat = 12
            while y < bounds.height {
                var x: CGFloat = 13
                while x < bounds.width {
                    NSBezierPath(ovalIn: NSRect(x: x - 1, y: y - 1, width: 2, height: 2)).fill()
                    x += step
                }
                y += step
            }
        case .grid:
            ink.withAlphaComponent(0.07).setFill()
            var y: CGFloat = 12
            while y < bounds.height { NSRect(x: 0, y: y, width: bounds.width, height: 1).fill(); y += step }
            var x: CGFloat = 13
            while x < bounds.width { NSRect(x: x, y: 0, width: 1, height: bounds.height).fill(); x += step }
        case .plain:
            break
        }
    }
}

final class HoverView: NSView {
    /// Right-click anywhere on a note that isn't its writing or its picture.
    var menuProvider: (() -> NSMenu?)?
    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    var onHover: ((Bool) -> Void)?
    var onPictureDrop: (([IncomingPicture]) -> Void)?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        hasPicture(sender.draggingPasteboard) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let found = pictures(from: sender.draggingPasteboard)
        guard !found.isEmpty else { return false }
        onPictureDrop?(found)
        return true
    }
    private var area: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let next = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(next)
        area = next
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

// MARK: - Tag chips

/// A row of coloured tag chips under the note's top strip.
final class TagStrip: NSView {
    static let height: CGFloat = 26

    var tags: [String] = [] { didSet { if tags != oldValue { needsDisplay = true; window?.invalidateCursorRects(for: self) } } }
    var palette = Palette(color: .butter) { didSet { needsDisplay = true } }
    var onTag: ((String, NSRect) -> Void)?
    var onAdd: ((NSRect) -> Void)?

    private var hits: [(NSRect, String?)] = []

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func colors(_ tag: String?) -> (NSColor, NSColor) {
        guard let tag else { return (palette.ink.withAlphaComponent(0.07), palette.ink.withAlphaComponent(0.55)) }
        let hue = Tags.hue(tag)
        switch palette.theme {
        case .sticky: return (hue.background, hue.text)
        case .glass: return (hue.background.withAlphaComponent(0.75), hue.text)
        case .midnight: return (hue.background.withAlphaComponent(0.18), hue.background)
        case .serious: return palette.isDark ? (hue.background.withAlphaComponent(0.14), hue.background)
            : (hue.background.withAlphaComponent(0.6), hue.text)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        hits = []
        let font = Fonts.rounded(10.5, .semibold)
        var x: CGFloat = 10
        let height: CGFloat = 18
        let y: CGFloat = floor((bounds.height - height) / 2)
        let plusWidth: CGFloat = 0

        func pill(_ text: String, tag: String?, width fixed: CGFloat? = nil) {
            let (fill, ink) = colors(tag)
            let label = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink])
            let width = fixed ?? ceil(label.size().width) + 16
            let rect = NSRect(x: x, y: y, width: width, height: height)
            fill.setFill()
            NSBezierPath(roundedRect: rect, xRadius: height / 2, yRadius: height / 2).fill()
            let size = label.size()
            label.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            hits.append((rect, tag))
            x += width + 5
        }

        for (index, tag) in tags.enumerated() {
            let width = ceil(NSAttributedString(string: Tags.label(tag), attributes: [.font: font]).size().width) + 16
            let left = tags.count - index
            if x + width > bounds.width - plusWidth - 10 - (left > 1 ? 34 : 0) {
                guard index > 0 else { pill(Tags.label(tag), tag: tag); break }
                pill("+\(left)", tag: nil)
                hits[hits.count - 1].1 = "…"
                break
            }
            pill(Tags.label(tag), tag: tag)
        }
    }

    override func resetCursorRects() {
        for (rect, _) in hits { addCursorRect(rect, cursor: .pointingHand) }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let hit = hits.first(where: { $0.0.contains(point) }) else { return }
        if let tag = hit.1, tag != "…" { onTag?(tag, hit.0) } else { onAdd?(hit.0) }
        _ = event
    }
}

// MARK: - Text view

final class NoteTextView: NSTextView {
    static let unchecked = "☐"
    static let checked = "☑"

    var onPictureDrop: (([IncomingPicture], Int?) -> Void)?
    var menuProvider: ((NSMenu?, NSEvent) -> NSMenu?)?
    var onOpenImage: ((String) -> Void)?
    var onEditFormula: ((NSRange, String, Bool) -> Void)?
    /// Copies the selection (or the picture being pointed at) with its formatting; false = do the usual copy.
    var onCopy: ((NSRange) -> Bool)?

    /// The picture or formula line the pointer is on, if any.
    var activeImageLine: Int? { noteLayout?.activeImage }

    override func copy(_ sender: Any?) {
        if let onCopy, onCopy(selectedRange()) { return }
        super.copy(sender)
    }

    override func cut(_ sender: Any?) {
        let selection = selectedRange()
        guard selection.length > 0, let onCopy, onCopy(selection) else { super.cut(sender); return }
        insertText("", replacementRange: selection)
    }

    /// The \( … \) run (whole range and its LaTeX) that contains or touches a position.
    func inlineMathRun(at location: Int, touching: Bool = true) -> (range: NSRange, latex: String)? {
        let text = string as NSString
        guard text.length > 0 else { return nil }
        let line = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        for match in MathRender.inlinePattern.matches(in: string, range: line) {
            let inside = touching ? (location >= match.range.location && location <= NSMaxRange(match.range))
                                  : (location > match.range.location && location < NSMaxRange(match.range))
            if inside { return (match.range, text.substring(with: match.range(at: 1))) }
        }
        return nil
    }

    /// The last line is a table row, picture or formula — nowhere to click to keep writing.
    var endsInBlock: Bool {
        let text = string as NSString
        guard text.length > 0, !string.hasSuffix("\n") else { return false }
        let last = text.substring(with: text.lineRange(for: NSRange(location: text.length - 1, length: 0)))
            .trimmingCharacters(in: .whitespaces)
        return Tables.isRow(last) || InlineImage.parse(last) != nil || MathRender.formula(in: last) != nil
    }

    /// Adds an empty line at the end and puts the cursor there.
    func openLineAtEnd() {
        let length = (string as NSString).length
        insertText("\n", replacementRange: NSRange(location: length, length: 0))
        setSelectedRange(NSRange(location: length + 1, length: 0))
    }

    override func moveDown(_ sender: Any?) {
        let text = string as NSString
        let caret = selectedRange().location
        // ↓ out of a table / picture / formula at the very end: a fresh line to write on.
        if endsInBlock, text.lineRange(for: NSRange(location: min(caret, text.length), length: 0)).location
            == text.lineRange(for: NSRange(location: max(0, text.length - 1), length: 0)).location {
            openLineAtEnd()
            return
        }
        super.moveDown(sender)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let standard = super.menu(for: event)
        return menuProvider?(standard, event) ?? standard
    }

    // MARK: Pictures between the lines

    private var noteLayout: NoteLayoutManager? { layoutManager as? NoteLayoutManager }
    private var hoverArea: NSTrackingArea?

    /// The picture under a point: its info, where it's drawn, and its line (without the newline).
    func imageHit(at point: NSPoint) -> (info: ImageInfo, rect: NSRect, line: NSRange)? {
        guard let storage = textStorage, let noteLayout, storage.length > 0 else { return nil }
        var found: (ImageInfo, NSRect, NSRange)?
        storage.enumerateAttribute(.peelImage, in: NSRange(location: 0, length: storage.length), options: []) { value, range, stop in
            guard let info = value as? ImageInfo, var rect = noteLayout.imageRect(info, at: range.location) else { return }
            rect.origin.x += textContainerOrigin.x
            rect.origin.y += textContainerOrigin.y
            guard rect.insetBy(dx: -5, dy: -5).contains(point) else { return }
            var line = (string as NSString).lineRange(for: NSRange(location: range.location, length: 0))
            if line.length > 0, (string as NSString).character(at: NSMaxRange(line) - 1) == 10 { line.length -= 1 }
            found = (info, rect, line)
            stop.pointee = true
        }
        return found
    }

    func setActiveImage(_ index: Int?) {
        guard noteLayout?.activeImage != index else { return }
        noteLayout?.activeImage = index
        needsDisplay = true
    }

    private func handleRect(_ rect: NSRect) -> NSRect { NSRect(x: rect.maxX - 18, y: rect.maxY - 18, width: 26, height: 26) }

    /// Writes a picture's new width into the note (0 = as wide as the note).
    func setImageWidth(line: NSRange, file: String, width: Int) {
        let markup = InlineImage.markup(file, width: width)
        guard line.location + line.length <= (string as NSString).length,
              (string as NSString).substring(with: line) != markup,
              shouldChangeText(in: line, replacementString: markup) else { return }
        textStorage?.replaceCharacters(in: line, with: markup)
        didChangeText()
    }

    /// Drag the round handle to make a picture bigger or smaller.
    private func trackResize(_ hit: (info: ImageInfo, rect: NSRect, line: NSRange), from event: NSEvent) {
        guard let window, let container = textContainer else { return }
        let widest = container.size.width - container.lineFragmentPadding * 2
        let startX = convert(event.locationInWindow, from: nil).x
        var line = hit.line
        undoManager?.beginUndoGrouping()
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let x = convert(next.locationInWindow, from: nil).x
            let width = max(48, min(widest, hit.rect.width + (x - startX)))
            let value = width >= widest - 3 ? 0 : Int(width.rounded())
            setImageWidth(line: line, file: hit.info.file, width: value)
            line.length = (InlineImage.markup(hit.info.file, width: value) as NSString).length
            setActiveImage(line.location)
            displayIfNeeded()
            if next.type == .leftMouseUp { break }
        }
        undoManager?.endUndoGrouping()
        undoManager?.setActionName("Resize Picture")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        if let hit = imageHit(at: point) {
            setActiveImage(hit.line.location)
            (hit.info.latex == nil && handleRect(hit.rect).contains(point) ? NSCursor.crosshair : NSCursor.arrow).set()
        } else {
            setActiveImage(nil)
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        setActiveImage(nil)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        hasPicture(sender.draggingPasteboard) ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        hasPicture(sender.draggingPasteboard) ? .copy : super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let found = pictures(from: sender.draggingPasteboard)
        if !found.isEmpty, let onPictureDrop {
            let point = convert(sender.draggingLocation, from: nil)
            onPictureDrop(found, characterIndexForInsertion(at: point))
            return true
        }
        return super.performDragOperation(sender)
    }

    var placeholderText = "write something cute…"
    var placeholderColor = NoteColor.ink.withAlphaComponent(0.28)

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty {
            let origin = textContainerOrigin
            let padding = textContainer?.lineFragmentPadding ?? 5
            NSAttributedString(string: placeholderText, attributes: [
                .font: Fonts.title,
                .foregroundColor: placeholderColor,
            ]).draw(at: NSPoint(x: origin.x + padding, y: origin.y))
        }
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    /// Clicking a checkbox at the start of a line ticks or unticks it; pictures can be picked and resized.
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        // Clicking under a table / picture / formula that ends the note: start a new line there.
        if let layoutManager, let textContainer, endsInBlock {
            let used = layoutManager.usedRect(for: textContainer)
            if point.y > used.maxY + textContainerOrigin.y - 2 {
                window?.makeFirstResponder(self)
                openLineAtEnd()
                return
            }
        }
        // Double-click maths inside a sentence to edit it.
        if event.clickCount >= 2, let run = inlineMathRun(at: characterIndexForInsertion(at: point)) {
            onEditFormula?(run.range, run.latex, true)
            return
        }
        if let hit = imageHit(at: point) {
            setActiveImage(hit.line.location)
            if let latex = hit.info.latex {
                if event.clickCount >= 2 { onEditFormula?(hit.line, latex, false); return }
                window?.makeFirstResponder(self)
                setSelectedRange(NSRange(location: NSMaxRange(hit.line), length: 0))
                return
            }
            if handleRect(hit.rect).contains(point) {
                trackResize(hit, from: event)
                return
            }
            if event.clickCount >= 2 {
                onOpenImage?(hit.info.file)
                return
            }
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: NSMaxRange(hit.line), length: 0))
            return
        }
        if let index = checkboxIndex(at: convert(event.locationInWindow, from: nil)) {
            flipCheckbox(at: index)
            if !Stealth { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
            return
        }
        super.mouseDown(with: event)
    }

    func checkboxIndex(at point: NSPoint) -> Int? {
        guard let layoutManager, let textContainer, let storage = textStorage else { return nil }
        let text = string as NSString
        guard text.length > 0 else { return nil }
        let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        var fraction: CGFloat = 0
        let glyph = layoutManager.glyphIndex(for: local, in: textContainer, fractionOfDistanceThroughGlyph: &fraction)
        let lineStart = text.lineRange(for: NSRange(location: layoutManager.characterIndexForGlyph(at: glyph), length: 0)).location
        // The box comes after any indent tabs.
        var boxIndex = lineStart
        while boxIndex < text.length, text.character(at: boxIndex) == 9 { boxIndex += 1 }
        guard boxIndex < text.length,
              storage.attribute(.peelCheckbox, at: boxIndex, effectiveRange: nil) != nil else { return nil }
        let boxGlyph = layoutManager.glyphIndexForCharacter(at: boxIndex)
        let line = layoutManager.lineFragmentRect(forGlyphAt: boxGlyph, effectiveRange: nil)
        let x = line.minX + layoutManager.location(forGlyphAt: boxGlyph).x
        let size = (lineStart == 0 ? Fonts.title : Fonts.body).pointSize
        let hit = NSRect(x: x - 6, y: line.minY, width: size * 1.55 + 6, height: line.height)
        return hit.contains(local) ? boxIndex : nil
    }

    /// Bucket lists stamp the day an item is ticked (" · done 18 Nov 2026"), like the phone.
    var stampsTicks = false

    func flipCheckbox(at index: Int) {
        if stampsTicks {
            let text = string as NSString
            let lineRange = text.lineRange(for: NSRange(location: index, length: 0))
            var line = text.substring(with: lineRange)
            let newline = line.hasSuffix("\n")
            if newline { line.removeLast() }
            let next = Kinds.bucketToggled(line)
            let target = NSRange(location: lineRange.location, length: (line as NSString).length)
            if next != line, shouldChangeText(in: target, replacementString: next) {
                textStorage?.replaceCharacters(in: target, with: next)
                didChangeText()
                return
            }
        }
        let range = NSRange(location: index, length: 1)
        let current = (string as NSString).substring(with: range)
        let next = current == Self.unchecked ? Self.checked : Self.unchecked
        if shouldChangeText(in: range, replacementString: next) {
            textStorage?.replaceCharacters(in: range, with: next)
            didChangeText()
        }
    }

    // MARK: Formatting commands

    /// Wraps the selection in a marker like ** or ==, or unwraps it if it already is.
    func toggleInline(_ marker: String) {
        let text = string as NSString
        let selection = selectedRange()
        let m = (marker as NSString).length
        let style = InlineStyle.forMarker(marker)

        // Already bold (or highlighted…) here → take it off.
        if let style, let run = style.run(in: string, around: selection) {
            let inner = text.substring(with: run.inner)
            let open = (run.marker as NSString).length
            insertText(inner, replacementRange: run.whole)
            if selection.length == 0 {
                setSelectedRange(NSRange(location: min(max(run.whole.location, selection.location - open),
                                                        run.whole.location + (inner as NSString).length), length: 0))
            } else {
                setSelectedRange(NSRange(location: run.whole.location, length: (inner as NSString).length))
            }
            return
        }

        if selection.length == 0 {
            // No selection: format the word the cursor is in, like Notes does.
            let word = selectionRange(forProposedRange: NSRange(location: selection.location, length: 0), granularity: .selectByWord)
            let wordText = word.length > 0 && NSMaxRange(word) <= text.length ? text.substring(with: word) : ""
            if word.length > 0, wordText.rangeOfCharacter(from: .alphanumerics) != nil,
               selection.location > word.location, selection.location < NSMaxRange(word) || selection.location == NSMaxRange(word) {
                insertText(marker + wordText + marker, replacementRange: word)
                setSelectedRange(NSRange(location: selection.location + m, length: 0))
                return
            }
            insertText(marker + marker, replacementRange: selection)
            setSelectedRange(NSRange(location: selection.location + m, length: 0))
            return
        }

        // Markers sitting just outside the selection → take them off.
        if selection.location >= m, NSMaxRange(selection) + m <= text.length,
           text.substring(with: NSRange(location: selection.location - m, length: m)) == marker,
           text.substring(with: NSRange(location: NSMaxRange(selection), length: m)) == marker {
            let inner = text.substring(with: selection)
            insertText(inner, replacementRange: NSRange(location: selection.location - m, length: selection.length + 2 * m))
            setSelectedRange(NSRange(location: selection.location - m, length: selection.length))
            return
        }

        // Otherwise wrap each selected line on its own (markup doesn't span lines).
        var pieces: [NSRange] = []
        text.enumerateSubstrings(in: text.lineRange(for: selection), options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            var piece = NSIntersectionRange(line, selection)
            if let prefix = Markup.blockPrefix(of: text.substring(with: line)) {
                let contentStart = line.location + (prefix as NSString).length
                if piece.location < contentStart {
                    let cut = min(contentStart - piece.location, piece.length)
                    piece = NSRange(location: piece.location + cut, length: piece.length - cut)
                }
            }
            while piece.length > 0, text.substring(with: NSRange(location: piece.location, length: 1)) == " " {
                piece = NSRange(location: piece.location + 1, length: piece.length - 1)
            }
            while piece.length > 0, text.substring(with: NSRange(location: NSMaxRange(piece) - 1, length: 1)) == " " {
                piece.length -= 1
            }
            if piece.length > 0 { pieces.append(piece) }
        }
        guard !pieces.isEmpty else { return }

        let allWrapped = pieces.allSatisfy { piece in
            let s = text.substring(with: piece)
            return piece.length >= 2 * m + 1 && s.hasPrefix(marker) && s.hasSuffix(marker)
        }
        var delta = 0
        for piece in pieces.reversed() {
            let s = text.substring(with: piece)
            let replacement: String
            if allWrapped {
                replacement = String(s.dropFirst(marker.count).dropLast(marker.count))
            } else {
                // Bolding a line that already has some bold in it: tidy that away first, so the
                // markers never nest (nested markers were showing up as stray ** symbols).
                replacement = marker + (style?.strip(s) ?? s) + marker
            }
            insertText(replacement, replacementRange: piece)
            delta += (replacement as NSString).length - piece.length
        }
        if let first = pieces.first, let last = pieces.last {
            setSelectedRange(NSRange(location: first.location, length: NSMaxRange(last) - first.location + delta))
        }
    }

    /// Turns the selected lines into a heading / quote / list, or back into plain lines if they all already are.
    func setBlock(_ block: Block) {
        let text = string as NSString
        let area = text.lineRange(for: selectedRange())
        var lines: [NSRange] = []
        text.enumerateSubstrings(in: area, options: [.byLines, .substringNotRequired]) { _, range, _, _ in
            lines.append(range)
        }
        if lines.count > 1 { lines.removeAll { $0.length == 0 } }
        if lines.isEmpty { lines = [NSRange(location: area.location, length: 0)] }

        let prefixes = lines.map { Markup.blockPrefix(of: text.substring(with: $0)) ?? "" }
        let allAlready = prefixes.allSatisfy { Block.kind(ofPrefix: $0) == block }

        for index in lines.indices.reversed() {
            let existing = prefixes[index]
            let replacement: String
            if allAlready {
                replacement = ""
            } else {
                // Lists keep their indent; headings and quotes can't be indented.
                let tabs = [.bullet, .number, .check].contains(block) ? String(repeating: "\t", count: Block.level(ofPrefix: existing)) : ""
                if block == .number {
                    replacement = tabs + "\(index + 1). "
                } else if Block.kind(ofPrefix: existing) == block {
                    replacement = existing
                } else {
                    replacement = tabs + block.prefix
                }
            }
            if replacement != existing {
                insertText(replacement, replacementRange: NSRange(location: lines[index].location, length: (existing as NSString).length))
            }
        }
    }

    func toggleChecklist() { setBlock(.check) }

    /// Highlights the word you're in (or the selection) with a pen colour; nil removes the highlight.
    /// On words that are already highlighted, it switches their colour.
    func applyHighlight(_ pen: HighlightColor?) {
        let text = string as NSString
        let selection = selectedRange()
        if let run = InlineStyle.highlight.run(in: string, around: selection) {
            let inner = text.substring(with: run.inner)
            let replacement = pen.map { $0.marker + inner + $0.marker } ?? inner
            insertText(replacement, replacementRange: run.whole)
            let shift = pen.map { ($0.marker as NSString).length } ?? 0
            if selection.length == 0 {
                let offset = selection.location - run.inner.location
                setSelectedRange(NSRange(location: run.whole.location + shift + max(0, offset), length: 0))
            } else {
                setSelectedRange(NSRange(location: run.whole.location + shift, length: (inner as NSString).length))
            }
            return
        }
        if let pen { toggleInline(pen.marker) }
    }

    /// Back to plain body text (no heading / list / quote).
    func clearBlock() {
        let text = string as NSString
        let area = text.lineRange(for: selectedRange())
        var lines: [NSRange] = []
        text.enumerateSubstrings(in: area, options: [.byLines, .substringNotRequired]) { _, range, _, _ in lines.append(range) }
        for line in lines.reversed() {
            if let prefix = Markup.blockPrefix(of: text.substring(with: line)) {
                insertText("", replacementRange: NSRange(location: line.location, length: (prefix as NSString).length))
            }
        }
    }

    /// Removes bold, italics, highlights… from the selection (or the current line).
    func clearFormatting() {
        let text = string as NSString
        let selection = selectedRange()
        let area = selection.length > 0 ? selection : text.lineRange(for: selection)
        var cleaned = text.substring(with: area)
        for style in InlineStyle.allCases {
            cleaned = style.strip(cleaned)
        }
        guard cleaned != text.substring(with: area) else { return }
        insertText(cleaned, replacementRange: area)
        setSelectedRange(NSRange(location: area.location, length: selection.length > 0 ? (cleaned as NSString).length : 0))
    }

    /// Drops a block of text onto its own lines at the cursor, and selects `select` inside it.
    func insertBlock(_ block: String, select: String? = nil) {
        let text = string as NSString
        let caret = selectedRange()
        let line = text.lineRange(for: NSRange(location: caret.location, length: 0))
        let lineText = text.substring(with: line).trimmingCharacters(in: .newlines)
        var insertion = block
        var at = caret.location
        if !lineText.isEmpty {
            at = NSMaxRange(line) - (text.substring(with: line).hasSuffix("\n") ? 1 : 0)
            insertion = "\n" + insertion
        }
        insertion += "\n"
        insertText(insertion, replacementRange: NSRange(location: at, length: 0))
        if let select, let found = (string as NSString).range(of: select, options: [], range: NSRange(location: at, length: (insertion as NSString).length)).toOptional {
            setSelectedRange(found)
        }
    }

    func insertTable() { insertBlock(Tables.template(), select: "Column 1") }
    func insertDivider() { insertBlock("---") }

    // MARK: Tables

    /// The table row the cursor is in, and that table's rows.
    private func tableContext() -> (row: Int, rows: [NSRange])? {
        let text = string as NSString
        let caret = selectedRange().location
        for table in Tables.blocks(in: text) {
            for (index, row) in table.rows.enumerated() where caret >= row.location && caret <= NSMaxRange(row) {
                return (index, table.rows)
            }
        }
        return nil
    }

    private func cellStarts(_ row: NSRange) -> [Int] {
        let text = string as NSString
        let pipes = Tables.pipes(in: text, line: row)
        return pipes.dropLast().map { pipe in
            var start = pipe + 1
            if start < NSMaxRange(row), text.character(at: start) == 32 { start += 1 }
            return start
        }
    }

    /// Tab / ⇧Tab move between cells; Tab in the last cell adds a row.
    func moveCell(by step: Int) -> Bool {
        guard let (rowIndex, rows) = tableContext(), rowIndex != 1 else { return false }
        let caret = selectedRange().location
        let starts = cellStarts(rows[rowIndex])
        guard !starts.isEmpty else { return false }
        let current = starts.lastIndex { $0 <= caret } ?? 0
        let next = current + step
        if next >= 0 && next < starts.count {
            setSelectedRange(cellContent(rows[rowIndex], cell: next))
            return true
        }
        var targetRow = rowIndex + (step > 0 ? 1 : -1)
        if targetRow == 1 { targetRow += step > 0 ? 1 : -1 }
        if targetRow >= 0 && targetRow < rows.count {
            setSelectedRange(cellContent(rows[targetRow], cell: step > 0 ? 0 : max(0, cellStarts(rows[targetRow]).count - 1)))
            return true
        }
        if step > 0 { addRow(after: rows[rowIndex], columns: starts.count) }
        return true
    }

    /// Selects a cell's words (or puts the cursor in an empty cell).
    private func cellContent(_ row: NSRange, cell: Int) -> NSRange {
        let text = string as NSString
        let pipes = Tables.pipes(in: text, line: row)
        guard cell + 1 < pipes.count else { return NSRange(location: NSMaxRange(row), length: 0) }
        var start = pipes[cell] + 1, end = pipes[cell + 1]
        while start < end, text.character(at: start) == 32 { start += 1 }
        while end > start, text.character(at: end - 1) == 32 { end -= 1 }
        if start == end { return NSRange(location: min(pipes[cell] + 2, pipes[cell + 1]), length: 0) }
        return NSRange(location: start, length: end - start)
    }

    func addRow(after row: NSRange, columns: Int) {
        let newRow = "|" + Array(repeating: "  |", count: columns).joined()
        insertText("\n" + newRow, replacementRange: NSRange(location: NSMaxRange(row), length: 0))
        setSelectedRange(NSRange(location: NSMaxRange(row) + 3, length: 0))
    }

    /// Return in a table adds a row; Return on an empty last row leaves the table.
    func tableNewline() -> Bool {
        guard let (rowIndex, rows) = tableContext(), rowIndex != 1 else { return false }
        let text = string as NSString
        let row = rows[rowIndex]
        let empty = Tables.cells(text.substring(with: row)).allSatisfy(\.isEmpty)
        if empty, rowIndex == rows.count - 1, rowIndex > 2 {
            let lineRange = text.lineRange(for: row)
            insertText("", replacementRange: NSRange(location: lineRange.location - 1, length: lineRange.length))
            insertText("\n", replacementRange: NSRange(location: lineRange.location - 1, length: 0))
            return true
        }
        // New rows always go under the header (never between it and its |---| line).
        addRow(after: rowIndex == 0 ? rows[1] : row, columns: max(1, cellStarts(row).count))
        return true
    }

    /// Tab / ⇧Tab on list lines. Returns false when the lines aren't lists (so Tab types a tab).
    func indentLists(by step: Int) -> Bool {
        let text = string as NSString
        var lines: [(NSRange, String)] = []
        text.enumerateSubstrings(in: text.lineRange(for: selectedRange()), options: .byLines) { line, range, _, _ in
            lines.append((range, line ?? ""))
        }
        let lists = lines.compactMap { range, line -> (NSRange, Int)? in
            guard let prefix = Markup.blockPrefix(of: line), let kind = Block.kind(ofPrefix: prefix),
                  [.bullet, .number, .check].contains(kind) else { return nil }
            return (range, Block.level(ofPrefix: prefix))
        }
        guard !lists.isEmpty else { return false }
        for (range, level) in lists.reversed() {
            if step > 0, level < 4 {
                insertText("\t", replacementRange: NSRange(location: range.location, length: 0))
            } else if step < 0, level > 0 {
                insertText("", replacementRange: NSRange(location: range.location, length: 1))
            }
        }
        return true
    }

    /// Body → heading → small heading → body.
    func cycleHeading() {
        let text = string as NSString
        let line = text.substring(with: text.lineRange(for: NSRange(location: selectedRange().location, length: 0)))
        switch Markup.blockPrefix(of: line).flatMap(Block.kind(ofPrefix:)) {
        case .heading: setBlock(.subheading)
        case .subheading: setBlock(.subheading)
        default: setBlock(.heading)
        }
    }
}

// MARK: - One sticky note on screen

final class NoteController: NSObject, NSWindowDelegate, NSTextViewDelegate, NSTextStorageDelegate {
    static var defaultSize: NSSize { Settings.shared.noteSize.size }
    static let headerHeight: CGFloat = 30
    static let footerHeight: CGFloat = 36
    static let barHeight: CGFloat = 30
    static let cornerRadius: CGFloat = 18

    let id: UUID
    let panel: KeyPanel
    let textView: NoteTextView
    let imageView = NoteImageView()
    let tagStrip = TagStrip()

    private unowned let app: AppDelegate
    private var store: Store { app.store }
    private let storage = NSTextStorage()
    private let layout = NoteLayoutManager()
    private let root = HoverView()
    private let header = DragStrip()
    private let footer = DragStrip()
    private let bar = DragStrip()
    private let barStack = NSStackView()
    private let scroll = NSScrollView()
    private let pattern = PatternView()
    /// Cute: a strip of washi tape at the top and a folded corner. Serious: a thin line of colour down the side.
    private let washi = NSView()
    private let fold = FoldView()
    private let sideLine = NSView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let dateLabel = NSTextField(labelWithString: "")
    private(set) var backdrop: NSView?
    private var imageHeight: NSLayoutConstraint!
    private var barHeightConstraint: NSLayoutConstraint!
    private var stripHeight: NSLayoutConstraint!
    private var hovering = false
    private var shownPhotos: [String]?
    private var shownSaved: Bool?
    private var shownPinned: Bool?
    private var settled = false
    private(set) var palette: Palette

    private(set) var closeButton: IconButton!
    private(set) var pinButton: IconButton!
    private(set) var moreButton: IconButton!
    private(set) var layoutButton: IconButton!
    private var footerHeightConstraint: NSLayoutConstraint!
    private var resizeHandles: [ResizeHandle] = []
    /// Tiny round picture shown in the folded strip.
    private let foldThumb = NSImageView()
    private var captionButton: PillButton!
    /// Photo / video notes showing just the picture.
    private(set) var isCaptionHidden = false
    /// Folded up to just the top strip.
    private(set) var isCollapsed = false
    private(set) var solidButton: IconButton!
    private(set) var collapseButton: IconButton!
    private let leftButtons = NSStackView()
    private let rightButtons = NSStackView()
    private(set) var tagButton: IconButton!
    private(set) var shareButton: IconButton!
    private(set) var sourceButton: NSButton!
    private(set) var tossPill: PillButton!
    private(set) var savePill: PillButton!
    private(set) var barButtons: [IconButton] = []
    private var barButtonFor: [String: IconButton] = [:]
    /// Toss sits next to save, or at the edge once the note is saved.
    private var tossNextToSave: NSLayoutConstraint!
    private var tossAtEdge: NSLayoutConstraint!

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("dMMMjmm")
        return formatter
    }()

    init(note: Note, app: AppDelegate) {
        self.id = note.id
        self.app = app
        self.palette = Palette(color: note.color)
        let frame = note.frame ?? NSRect(origin: .zero, size: Self.defaultSize)

        panel = KeyPanel(contentRect: frame,
                         styleMask: [.titled, .fullSizeContentView, .resizable, .nonactivatingPanel],
                         backing: .buffered, defer: false)

        // TextKit 1 stack, built by hand so checkboxes can be drawn and clicked.
        storage.addLayoutManager(layout)
        let container = WideTextContainer(size: NSSize(width: frame.width, height: .greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        textView = NoteTextView(frame: NSRect(origin: .zero, size: frame.size), textContainer: container)

        super.init()

        configurePanel(frame: frame)
        buildViews()

        storage.delegate = self
        textView.delegate = self
        layout.palette = palette
        textView.string = note.text
        restyle()
        textView.typingAttributes = Styler.titleAttributes(palette)
        apply(note)
        setChromeVisible(false, animated: false)
        updateOpacity(animated: false)
        if note.captionHidden, note.image != nil || note.hasPlayer {
            isCaptionHidden = true
            tuckCaption(true)
            panel.minSize = NSSize(width: 160, height: 90)
        }
        if note.collapsed { setCollapsed(true, animated: false) }
        settled = true
        pictureObserver = NotificationCenter.default.addObserver(forName: Store.pictureReady, object: nil, queue: .main) { [weak self] notification in
            guard let name = notification.object as? String else { return }
            self?.pictureReady(name)
        }
    }

    private var pictureObserver: NSObjectProtocol?

    deinit {
        if let pictureObserver { NotificationCenter.default.removeObserver(pictureObserver) }
    }

    /// A picture finished loading or arrived late (e.g. from the phone): show it at its real size.
    private func pictureReady(_ name: String) {
        guard let note = store.note(id) else { return }
        if note.photos.contains(name) {
            shownPhotos = nil
            grid?.needsDisplay = true
            apply(note)
        }
        guard textView.string.contains(name) else { return }
        // Laid out with a guessed height (the file wasn't here yet)? Then lay out again; otherwise just draw it.
        var stale = false
        let wanted = store.pictureSize(name)
        storage.enumerateAttribute(.peelImage, in: NSRange(location: 0, length: storage.length), options: []) { value, _, stop in
            guard let info = value as? ImageInfo, info.file == name, info.latex == nil else { return }
            if let wanted, wanted.width > 0, abs(info.size.height - round(info.size.width * wanted.height / wanted.width)) > 1 {
                stale = true; stop.pointee = true
            }
        }
        if stale { restyle() } else { textView.needsDisplay = true }
    }

    // MARK: Setup

    private func configurePanel(frame: NSRect) {
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        hideSystemButtons()
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none   // we animate ourselves
        panel.minSize = NSSize(width: 250, height: 170)
        panel.delegate = self
        panel.setFrame(frame, display: false)
        if Stealth { panel.alphaValue = 0 }

        panel.onShortcut = { [weak self] key, flags in
            guard let self else { return false }
            switch (flags, key) {
            case (.command, "w"): self.closeNote(); return true
            case (.command, "f"), (.control, "f"): self.find(.showFindInterface); return true
            case ([.command, .option], "f"): self.find(.showReplaceInterface); return true
            case (.command, "g"): self.find(.nextMatch); return true
            case ([.command, .shift], "g"): self.find(.previousMatch); return true
            case (.command, "e"): self.find(.setSearchString); return true
            case (.command, "p"): self.textView.printView(nil); return true
            case (.command, "m"): self.toggleCollapsed(); return true
            case (.command, ","): self.app.showSettings(); return true
            case (.command, "="), (.command, "+"): self.app.settings.textSize = self.app.settings.textSize.bigger; return true
            case (.command, "-"): self.app.settings.textSize = self.app.settings.textSize.smaller; return true
            case (.command, "s"): self.saveNote(); return true
            case (.command, "n"): self.app.newNote(); return true
            case (.command, "b"): self.textView.toggleInline("**"); return true
            case (.command, "i"): self.textView.toggleInline("*"); return true
            case (.command, "u"): self.textView.toggleInline("__"); return true
            case (.command, "v"): return self.smartPaste()
            case ([.command, .shift, .option], "v"): self.pastePlain(); return true
            case ([.command, .shift], "c"): self.copyForDocs(); return true
            case ([.command, .shift], "x"): self.textView.toggleInline("~~"); return true
            case ([.command, .shift], "h"): self.textView.toggleInline("=="); return true
            case ([.command, .shift], "l"): self.textView.toggleChecklist(); return true
            case ([.command, .shift], "p"): self.togglePin(); return true
            default: return false
            }
        }
    }

    private func buildViews() {
        root.wantsLayer = true
        header.wantsLayer = true
        header.onDoubleClick = { [weak self] in self?.toggleCollapsed() }
        bar.wantsLayer = true
        footer.wantsLayer = true
        for view in [pattern, header, tagStrip, imageView, scroll, bar, footer] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        for view in [washi, fold, sideLine] {
            view.wantsLayer = true
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view, positioned: .above, relativeTo: nil)
        }
        washi.layer?.cornerRadius = 1.5
        washi.layer?.setAffineTransform(CGAffineTransform(rotationAngle: 0.04))
        NSLayoutConstraint.activate([
            washi.topAnchor.constraint(equalTo: root.topAnchor, constant: -3),
            washi.centerXAnchor.constraint(equalTo: root.centerXAnchor, constant: -38),
            washi.widthAnchor.constraint(equalToConstant: 54),
            washi.heightAnchor.constraint(equalToConstant: 15),
            fold.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            fold.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            fold.widthAnchor.constraint(equalToConstant: 18),
            fold.heightAnchor.constraint(equalToConstant: 18),
            sideLine.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sideLine.topAnchor.constraint(equalTo: root.topAnchor),
            sideLine.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sideLine.widthAnchor.constraint(equalToConstant: 3.5),
        ])

        // Header: close · date or web source · tags · share · colour · pin
        closeButton = IconButton(symbolName: "xmark", tip: "", target: self, action: #selector(closeNote))
        tagButton = IconButton(symbolName: "tag", tip: "Tags", target: self, action: #selector(showTagEditor(_:)))
        shareButton = IconButton(symbolName: "square.and.arrow.up", tip: "Copy to Google Docs, Pages, Word… (⇧⌘C copies)",
                                 target: self, action: #selector(showShare(_:)))
        moreButton = IconButton(symbolName: "paintpalette", tip: "Colour", target: self, action: #selector(showMore(_:)))
        layoutButton = IconButton(symbolName: "text.alignleft", tip: "Layout: standard, poem or essay", width: 22, target: self,
                                  action: #selector(showLayouts(_:)))
        solidButton = IconButton(symbolName: "circle.lefthalf.filled", tip: "", target: self, action: #selector(toggleSolid))
        collapseButton = IconButton(symbolName: "chevron.up", tip: "Collapse to the top strip (or double-click it)",
                                    target: self, action: #selector(toggleCollapsed))
        pinButton = IconButton(symbolName: "pin.fill", tip: "", target: self, action: #selector(togglePin))

        dateLabel.font = Fonts.rounded(10.5, .medium)
        dateLabel.alignment = .center
        dateLabel.lineBreakMode = .byTruncatingTail

        let link = LinkButton(title: "", target: self, action: #selector(openSource))
        link.menuProvider = { [weak self] in self?.linkMenu() }
        sourceButton = link
        sourceButton.isBordered = false
        sourceButton.refusesFirstResponder = true
        sourceButton.toolTip = "Open the page this was clipped from"
        sourceButton.lineBreakMode = .byTruncatingMiddle

        // Buttons sit in rows, so one that's hidden (keep solid, when see-through is off) leaves no gap.
        foldThumb.imageScaling = .scaleProportionallyUpOrDown
        foldThumb.wantsLayer = true
        foldThumb.layer?.cornerRadius = 9
        foldThumb.layer?.masksToBounds = true
        foldThumb.translatesAutoresizingMaskIntoConstraints = false
        foldThumb.widthAnchor.constraint(equalToConstant: 18).isActive = true
        foldThumb.heightAnchor.constraint(equalToConstant: 18).isActive = true
        foldThumb.isHidden = true
        for (stack, buttons) in [(leftButtons, [closeButton!, collapseButton!, foldThumb]),
                                 (rightButtons, [tagButton!, shareButton!, moreButton!, solidButton!, pinButton!])] {
            stack.orientation = .horizontal
            stack.spacing = 0
            stack.translatesAutoresizingMaskIntoConstraints = false
            buttons.forEach { stack.addArrangedSubview($0) }
            header.addSubview(stack)
        }
        for view in [dateLabel, sourceButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(view)
        }
        imageView.menuProvider = { [weak self] in self?.coverMenu() }
        captionButton = PillButton(title: "hide caption", tip: "Show just the picture, or bring the words back", target: self,
                                   action: #selector(toggleCaption))
        captionButton.translatesAutoresizingMaskIntoConstraints = false
        captionButton.isHidden = true
        root.addSubview(captionButton)
        for view in [dateLabel, sourceButton] as [NSView] {
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }

        tagStrip.onTag = { [weak self] tag, rect in
            guard let self else { return }
            TagPopover.show(for: self.id, editing: tag, app: self.app, relativeTo: rect, of: self.tagStrip, appearance: self.palette.appearance)
        }
        tagStrip.onAdd = { [weak self] rect in
            guard let self else { return }
            TagPopover.show(for: self.id, app: self.app, relativeTo: rect, of: self.tagStrip, appearance: self.palette.appearance)
        }

        // Picture
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.wantsLayer = true
        // A picture's natural size must never hold the note open: it scales down with the note.
        for view in [imageView, foldThumb] as [NSView] {
            for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
                view.setContentCompressionResistancePriority(.init(1), for: axis)
                view.setContentHuggingPriority(.init(1), for: axis)
            }
        }

        // Text
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 9, height: 8)
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = true
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true

        scroll.documentView = textView
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false

        // Format bar
        let items: [(String, String, String, Selector)] = [
            ("bold", "bold", "Bold (⌘B) — works on the word you're in, or what you select", #selector(formatBold)),
            ("italic", "italic", "Italic (⌘I)", #selector(formatItalic)),
            ("underline", "underline", "Underline (⌘U)", #selector(formatUnderline)),
            ("strike", "strikethrough", "Strikethrough (⇧⌘X)", #selector(formatStrike)),
            ("highlight", "highlighter", "Highlight in a colour — on the word you're in, or what you select (⇧⌘H)", #selector(showHighlightMenu(_:))),
            ("heading", "textformat.size", "Heading — click again for a smaller one, again for none", #selector(formatHeading)),
            ("bullet", "list.bullet", "Bullet list — or type - and a space", #selector(formatBullets)),
            ("number", "list.number", "Numbered list", #selector(formatNumbers)),
            ("check", "checklist", "Checklist (⇧⌘L) — or type [] and a space", #selector(toggleChecklist)),
            ("more", "ellipsis.circle", "Table, divider, quote, code, picture…", #selector(showInsertMenu(_:))),
        ]
        barButtons = items.map { IconButton(symbolName: $0.1, tip: $0.2, width: 22, target: self, action: $0.3) }
        for (item, button) in zip(items, barButtons) { barButtonFor[item.0] = button }
        // Layout sits in the format bar too, at the end.
        barButtons.insert(layoutButton, at: max(0, barButtons.count - 1))
        barStack.orientation = .horizontal
        barStack.spacing = 1
        barStack.translatesAutoresizingMaskIntoConstraints = false
        barButtons.forEach { barStack.addArrangedSubview($0) }
        bar.addSubview(barStack)

        // Footer: format toggle · status · toss / save
        tossPill = PillButton(title: "toss", tip: "Throw this note away", target: self, action: #selector(tossNote))
        savePill = PillButton(title: "save ♡", tip: "Keep this note in your saved notes (⌘S)", target: self, action: #selector(saveNote))
        statusLabel.font = Fonts.rounded(11, .medium)
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [statusLabel, tossPill, savePill] as [NSView] { footer.addSubview(view) }

        tossNextToSave = tossPill.trailingAnchor.constraint(equalTo: savePill.leadingAnchor, constant: -6)
        tossAtEdge = tossPill.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -10)
        tossNextToSave.isActive = true
        footerHeightConstraint = footer.heightAnchor.constraint(equalToConstant: Self.footerHeight)
        imageHeight = imageView.heightAnchor.constraint(equalToConstant: 0)
        barHeightConstraint = bar.heightAnchor.constraint(equalToConstant: Self.barHeight)
        stripHeight = tagStrip.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),

            tagStrip.topAnchor.constraint(equalTo: header.bottomAnchor),
            tagStrip.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            tagStrip.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stripHeight,

            imageView.topAnchor.constraint(equalTo: tagStrip.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            imageHeight,

            scroll.topAnchor.constraint(equalTo: imageView.bottomAnchor),
            scroll.bottomAnchor.constraint(equalTo: bar.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: footer.topAnchor),
            barHeightConstraint,
            barStack.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 8),
            barStack.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerHeightConstraint,

            pattern.topAnchor.constraint(equalTo: header.bottomAnchor),
            pattern.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            pattern.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            pattern.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            captionButton.centerXAnchor.constraint(equalTo: imageView.centerXAnchor),
            captionButton.bottomAnchor.constraint(equalTo: imageView.bottomAnchor, constant: -8),
            leftButtons.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 5),
            leftButtons.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            rightButtons.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -5),
            rightButtons.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            dateLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            dateLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leftButtons.trailingAnchor, constant: 2),
            dateLabel.trailingAnchor.constraint(lessThanOrEqualTo: rightButtons.leadingAnchor, constant: -2),
            sourceButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            sourceButton.leadingAnchor.constraint(greaterThanOrEqualTo: leftButtons.trailingAnchor, constant: 2),
            sourceButton.trailingAnchor.constraint(lessThanOrEqualTo: rightButtons.leadingAnchor, constant: -2),

            statusLabel.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 14),
            statusLabel.centerYAnchor.constraint(equalTo: footer.centerYAnchor, constant: 1),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: tossPill.leadingAnchor, constant: -6),
            savePill.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -10),
            savePill.centerYAnchor.constraint(equalTo: footer.centerYAnchor, constant: 1),

            tossPill.centerYAnchor.constraint(equalTo: footer.centerYAnchor, constant: 1),
        ])

        // Centre the date / source when there's room, but let the buttons win.
        for view in [dateLabel, sourceButton] as [NSView] {
            let centre = view.centerXAnchor.constraint(equalTo: header.centerXAnchor)
            centre.priority = .defaultLow
            centre.isActive = true
        }

        textView.registerForDraggedTypes([.tiff, .png, .fileURL])
        root.registerForDraggedTypes([.tiff, .png, .fileURL])
        textView.onPictureDrop = { [weak self] pictures, index in self?.placePictures(pictures, at: index) }
        root.menuProvider = { [weak self] in self?.noteMenu() }
        root.onPictureDrop = { [weak self] pictures in self?.placePictures(pictures, at: nil) }
        textView.menuProvider = { [weak self] standard, event in self?.contextMenu(standard, event: event) }
        textView.onCopy = { [weak self] range in self?.copySelection(range, to: .general) ?? false }
        textView.onEditFormula = { [weak self] range, latex, inline in self?.editFormula(line: range, latex: latex, inline: inline) }
        textView.onOpenImage = { [weak self] file in
            guard let self else { return }
            NSWorkspace.shared.open(self.store.imageURL(file))
        }

        // Resize edges and corner grip, on top of everything.
        for edge in [ResizeHandle.Edge.left, .right, .bottom, .bottomLeft, .bottomRight] {
            let handle = ResizeHandle(edge)
            root.addSubview(handle, positioned: .above, relativeTo: nil)
            let thick: CGFloat = 5, corner: CGFloat = 14
            switch edge {
            case .left:
                NSLayoutConstraint.activate([handle.leadingAnchor.constraint(equalTo: root.leadingAnchor), handle.widthAnchor.constraint(equalToConstant: thick),
                                             handle.topAnchor.constraint(equalTo: header.bottomAnchor), handle.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -corner)])
            case .right:
                NSLayoutConstraint.activate([handle.trailingAnchor.constraint(equalTo: root.trailingAnchor), handle.widthAnchor.constraint(equalToConstant: thick),
                                             handle.topAnchor.constraint(equalTo: header.bottomAnchor), handle.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -corner)])
            case .bottom:
                NSLayoutConstraint.activate([handle.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: corner),
                                             handle.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -corner),
                                             handle.bottomAnchor.constraint(equalTo: root.bottomAnchor), handle.heightAnchor.constraint(equalToConstant: thick)])
            case .bottomLeft:
                NSLayoutConstraint.activate([handle.leadingAnchor.constraint(equalTo: root.leadingAnchor), handle.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                                             handle.widthAnchor.constraint(equalToConstant: corner), handle.heightAnchor.constraint(equalToConstant: corner)])
            case .bottomRight:
                NSLayoutConstraint.activate([handle.trailingAnchor.constraint(equalTo: root.trailingAnchor), handle.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                                             handle.widthAnchor.constraint(equalToConstant: corner), handle.heightAnchor.constraint(equalToConstant: corner)])
            }
            // Handles never hold the note open (a folded note is just its 30pt strip).
            for constraint in root.constraints where constraint.firstItem === handle || constraint.secondItem === handle {
                if constraint.firstAttribute == .bottom || constraint.firstAttribute == .top { constraint.priority = NSLayoutConstraint.Priority(240) }
            }
            resizeHandles.append(handle)
        }

        root.onHover = { [weak self] inside in
            self?.hovering = inside
            self?.setChromeVisible(inside, animated: true)
            self?.updateOpacity()
        }
        panel.contentView = root
    }

    private var chromeButtons: [NSView] {
        [closeButton, collapseButton, pinButton, moreButton, layoutButton, solidButton, tagButton, shareButton, captionButton] + barButtons
    }

    /// The little buttons stay faint until the pointer is over the note.
    private func setChromeVisible(_ visible: Bool, animated: Bool) {
        let alpha: CGFloat = visible ? 1 : 0.45
        let pillAlpha: CGFloat = visible ? 1 : 0
        if animated && !Stealth {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                captionButton.animator().alphaValue = pillAlpha
            }
        } else {
            captionButton.alphaValue = pillAlpha
        }
        if animated && !Stealth {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                chromeButtons.forEach { $0.animator().alphaValue = alpha }
            }
        } else {
            chromeButtons.forEach { $0.alphaValue = alpha }
        }
    }

    private var restingAlpha: CGFloat {
        if hovering || panel.isKeyWindow || store.note(id)?.solid == true { return 1 }
        return CGFloat(app.settings.restingOpacity)
    }

    /// Notes can rest see-through and turn solid when you point at them or type in them.
    private func updateOpacity(animated: Bool = true) {
        guard !Stealth else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                panel.animator().alphaValue = restingAlpha
            }
        } else {
            panel.alphaValue = restingAlpha
        }
    }

    // MARK: Appearing and disappearing

    /// Floats up into place.
    func animateIn() {
        guard !Stealth else { return }
        let final = panel.frame
        panel.alphaValue = 0
        panel.setFrameOrigin(NSPoint(x: final.minX, y: final.minY - 12))
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.25, 1)
            panel.animator().setFrameOrigin(final.origin)
            panel.animator().alphaValue = restingAlpha
        }
    }

    /// Sinks and fades away, then leaves the screen.
    func animateOut() {
        guard !Stealth else { panel.orderOut(nil); return }
        let origin = panel.frame.origin
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrameOrigin(NSPoint(x: origin.x, y: origin.y - 8))
        }, completionHandler: { [panel] in
            panel.orderOut(nil)
        })
    }

    /// Smoothly changes the height of a part of the note (tag strip, picture, format bar).
    private func animateLayout(_ change: () -> Void) {
        guard settled, !Stealth else { change(); root.layoutSubtreeIfNeeded(); return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.allowsImplicitAnimation = true
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            change()
            root.layoutSubtreeIfNeeded()
        }
    }

    // MARK: Themes

    private var glassTintView: NSView?
    private var glassSheen: CAGradientLayer?

    private func installBackdrop() {
        backdrop?.removeFromSuperview()
        backdrop = nil
        glassTintView?.removeFromSuperview()
        glassTintView = nil
        glassSheen = nil
        panel.appearance = palette.appearance
        if palette.theme == .glass {
            panel.isOpaque = false
            panel.backgroundColor = .clear
            var view: NSView
            if #available(macOS 26.0, *) {
                let glass = NSGlassEffectView()
                glass.cornerRadius = Self.cornerRadius
                glass.tintColor = palette.glassTint
                view = glass
            } else {
                let blur = NSVisualEffectView()
                blur.material = .popover
                blur.blendingMode = .behindWindow
                blur.state = .active
                view = blur
            }
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view, positioned: .below, relativeTo: nil)
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: root.topAnchor),
                view.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            ])
            backdrop = view
            // The note's colour over the glass (so the whole note is coloured, not just the strip),
            // with a soft sheen along the top.
            let tint = PassThroughView()
            tint.wantsLayer = true
            tint.layer?.cornerRadius = Self.cornerRadius
            tint.layer?.masksToBounds = true
            let sheen = CAGradientLayer()
            sheen.colors = [NSColor.white.withAlphaComponent(0.16).cgColor, NSColor.white.withAlphaComponent(0).cgColor]
            sheen.startPoint = CGPoint(x: 0.5, y: 1)
            sheen.endPoint = CGPoint(x: 0.5, y: 0.62)
            sheen.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            tint.layer?.addSublayer(sheen)
            glassSheen = sheen
            tint.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(tint, positioned: .above, relativeTo: view)
            NSLayoutConstraint.activate([
                tint.topAnchor.constraint(equalTo: root.topAnchor),
                tint.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                tint.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                tint.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            ])
            glassTintView = tint
        } else {
            panel.isOpaque = true
        }
        panel.invalidateShadow()
    }

    /// How wide the writing area is (pictures fit inside it).
    private var writingWidth: CGFloat {
        guard let container = textView.textContainer else { return 230 }
        return max(80, visibleContainerWidth - container.lineFragmentPadding * 2)
    }

    /// The text container's width when it just fits the note (no sideways scrolling).
    private var visibleContainerWidth: CGFloat {
        let shown = scroll.contentView.bounds.width > 0 ? scroll.contentView.bounds.width : textView.frame.width
        return max(40, shown - textView.textContainerInset.width * 2)
    }

    private func restyle() {
        palette.contentWidth = writingWidth
        layout.palette = palette
        storage.beginEditing()
        Styler.apply(to: storage, palette: palette)
        storage.endEditing()
        fitWideTables()
        textView.needsDisplay = true
    }

    /// A table wider than the note makes the writing area scroll sideways (only the table uses the extra room).
    func fitWideTables(widest: CGFloat = Styler.widestTable) {
        guard let container = textView.textContainer as? WideTextContainer else { return }
        let visible = visibleContainerWidth
        let needed = widest + container.lineFragmentPadding * 2
        let wide = needed > visible + 1
        // Nothing to change? Then don't redo the layout (this runs on every keystroke).
        if wide, container.visibleWidth == visible, abs(container.size.width - needed) < 1 { return }
        if !wide, container.visibleWidth == nil { return }
        if wide {
            container.widthTracksTextView = false
            container.visibleWidth = visible
            container.size = NSSize(width: needed, height: .greatestFiniteMagnitude)
            textView.isHorizontallyResizable = true
            textView.autoresizingMask = []
            textView.setFrameSize(NSSize(width: needed + textView.textContainerInset.width * 2, height: textView.frame.height))
            scroll.hasHorizontalScroller = true
        } else if container.visibleWidth != nil {
            container.visibleWidth = nil
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            textView.setFrameSize(NSSize(width: scroll.contentView.bounds.width, height: textView.frame.height))
            container.widthTracksTextView = true
            scroll.hasHorizontalScroller = false
            scroll.contentView.scroll(to: NSPoint(x: 0, y: scroll.contentView.bounds.minY))
        }
        layout.invalidateLayout(forCharacterRange: NSRange(location: 0, length: storage.length), actualCharacterRange: nil)
    }

    /// Fonts, sizes, theme, paper or the format bar changed in settings.
    func settingsChanged() {
        refresh(force: true)
        updateTypingAttributes()
        pattern.needsDisplay = true
        updateOpacity()
    }

    private func updateBar() {
        guard !isCollapsed, !isCaptionHidden else { return }
        let mode = app.settings.formatBar
        let show = mode == .always || (mode == .editing && panel.isKeyWindow)
        guard barHeightConstraint.constant != (show ? Self.barHeight : 0) || bar.isHidden == show else { return }
        animateLayout {
            bar.isHidden = !show
            barHeightConstraint.constant = show ? Self.barHeight : 0
            updateImageHeight()
        }
    }

    // MARK: Books and films

    private var hero: NSHostingView<MediaHero>?

    /// Book and film notes: the cover and details at the top of the note (same as the library).
    private func updateHero(_ note: Note) {
        guard let media = note.media else {
            if hero != nil { hero?.removeFromSuperview(); hero = nil; updateImageHeight() }
            return
        }
        let view = MediaHero(note: note, media: media, store: store, compact: true)
        if let hero {
            hero.rootView = view
        } else {
            let host = NSHostingView(rootView: view)
            host.frame = imageView.bounds
            host.autoresizingMask = [.width, .height]
            imageView.addSubview(host)
            hero = host
            imageView.isHidden = false
            updateImageHeight()
        }
    }

    // MARK: Several pictures

    private var grid: PhotoGridView?

    /// Picture notes with more than one picture show them all, side by side.
    private func updateGrid(_ note: Note) {
        guard note.showsPhotoGrid else {
            grid?.removeFromSuperview()
            grid = nil
            return
        }
        if let grid { grid.files = note.photos; return }
        let view = PhotoGridView(store: store, files: note.photos)
        view.menuProvider = { [weak self] file in self?.coverMenu(for: file) }
        view.frame = imageView.bounds
        view.autoresizingMask = [.width, .height]
        imageView.addSubview(view)
        grid = view
    }

    /// Height ÷ width of what's at the top of the note (nil with nothing there).
    private var pictureShape: CGFloat? {
        if let grid { let width = max(panel.frame.width, 1); return grid.wantedHeight(width: width) / width }
        guard let image = imageView.image, image.size.width > 0 else { return nil }
        return image.size.height / image.size.width
    }

    /// Picture and video notes can be made small (the picture scales down); others keep room to write.
    private var normalMinSize: NSSize {
        guard let note = store.note(id), note.image != nil || note.hasPlayer else { return NSSize(width: 250, height: 170) }
        return NSSize(width: 160, height: 150)
    }

    /// The picture takes the note's width, but always leaves room to write underneath.
    private func updateImageHeight() {
        if isCollapsed { imageHeight.constant = 0; return }
        if hero != nil {
            let chrome = Self.headerHeight + Self.footerHeight + barHeightConstraint.constant + stripHeight.constant
            imageHeight.constant = max(80, min(196, panel.frame.height - chrome - 40))
            imageView.isHidden = false
            return
        }
        if isCaptionHidden {
            imageHeight.constant = max(40, panel.frame.height - Self.headerHeight - stripHeight.constant)
            return
        }
        if let shown = store.note(id), shown.playsVideo, imageView.image == nil || player != nil {
            // Videos are wide; posts (Instagram, TikTok, Pinterest, X) are tall.
            let tall = shown.video == nil && shown.embed?.kind != "video"
            let chrome = Self.headerHeight + Self.footerHeight + barHeightConstraint.constant + stripHeight.constant
            let wanted = round(panel.frame.width * (tall ? 1.35 : 9 / 16))
            let room = max(60, panel.frame.height - chrome - 30)
            imageHeight.constant = player != nil && tall ? max(min(120, room), min(wanted, room)) : min(wanted, room)
            imageView.isHidden = false
            return
        }
        guard let shape = pictureShape else {
            imageHeight.constant = 0
            return
        }
        let width = panel.frame.width
        let chrome = Self.headerHeight + Self.footerHeight + barHeightConstraint.constant + stripHeight.constant
        let room = panel.frame.height - chrome - 44
        imageHeight.constant = max(0, min(width * shape, room))
    }

    // MARK: Reflecting the note

    func apply(_ note: Note, force: Bool = false) {
        var next = Palette(color: note.color)
        next.layout = note.layout
        next.chordSheet = note.kind == "chords"
        next.contentWidth = writingWidth
        // Drawing never waits for a picture: it's decoded in the background (see `pictureReady`).
        next.image = { [weak store = app.store] file in store?.readyImage(file) }
        next.imageSize = { [weak store = app.store] file in store?.pictureSize(file) }
        let layoutChanged = next.layout != palette.layout || next.chordSheet != palette.chordSheet
        let themeChanged = next.theme != palette.theme || backdrop == nil && next.theme == .glass || !settled
        let colorChanged = next.color != palette.color
        let lookChanged = next.look != palette.look || next.isDark != palette.isDark
        // Switching style, light / dark or colour fades over instead of snapping.
        if settled, themeChanged || colorChanged || lookChanged { crossfade(root, duration: 0.3) }
        palette = next
        if themeChanged { installBackdrop() }
        if let glass = backdrop, #available(macOS 26.0, *), let view = glass as? NSGlassEffectView {
            view.tintColor = palette.glassTint
        }
        if let tint = glassTintView {
            tint.layer?.backgroundColor = palette.glassFill.cgColor
            glassSheen?.frame = tint.bounds
            glassSheen?.opacity = palette.isDark ? 0.7 : 1
        }

        if palette.theme != .glass { panel.backgroundColor = palette.background }
        textView.stampsTicks = note.kind == "bucket"
        washi.isHidden = !palette.isCute
        let tape = note.color == .paper ? NoteColor.butter.edge : note.color.edge
        washi.layer?.backgroundColor = (palette.isDark ? (note.color == .paper ? tape : note.color.paper).withAlphaComponent(0.6) : (tape.blended(withFraction: 0.12, of: .black) ?? tape).withAlphaComponent(0.8)).cgColor
        fold.isHidden = !palette.isCute
        fold.paper = palette.isDark ? palette.strip : note.color.edge
        fold.needsDisplay = true
        sideLine.isHidden = palette.theme != .serious || palette.isDark
        sideLine.layer?.backgroundColor = palette.line.cgColor
        root.layer?.backgroundColor = palette.background.cgColor
        header.layer?.backgroundColor = palette.strip.cgColor
        bar.layer?.backgroundColor = palette.shelf.cgColor
        footer.layer?.backgroundColor = NSColor.clear.cgColor
        imageView.layer?.backgroundColor = (palette.theme == .glass ? palette.ink.withAlphaComponent(0.05) : palette.background).cgColor
        pattern.ink = palette.ink
        textView.selectedTextAttributes = [.backgroundColor: palette.selection]
        textView.insertionPointColor = palette.theme == .sticky ? note.color.accent : palette.pop
        textView.linkTextAttributes = [
            .foregroundColor: palette.link,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
        textView.placeholderColor = palette.ink.withAlphaComponent(0.3)
        for case let button as IconButton in chromeButtons { button.contentTintColor = palette.accent }
        resizeHandles.forEach { $0.tint = palette.ink; $0.needsDisplay = true }
        updateActiveFormats()
        dateLabel.textColor = palette.ink.withAlphaComponent(0.5)
        statusLabel.textColor = palette.ink.withAlphaComponent(0.5)

        // Tags (only the ones you chose; automatic ones live in the pad's filters)
        let tags = note.tags
        tagStrip.palette = palette
        tagStrip.tags = tags
        tagButton.image = symbol(tags.isEmpty ? "tag" : "tag.fill")
        tagButton.toolTip = tags.isEmpty ? "Add tags" : "Tags: " + tags.map(Tags.label).joined(separator: ", ")
        let wantStrip: CGFloat = tags.isEmpty ? 0 : TagStrip.height
        if stripHeight.constant != wantStrip {
            animateLayout {
                stripHeight.constant = wantStrip
                tagStrip.isHidden = tags.isEmpty
                updateImageHeight()
            }
        } else {
            tagStrip.isHidden = tags.isEmpty
        }

        dateLabel.stringValue = Self.dateFormatter.string(from: note.updatedAt)
        if let host = note.sourceHost {
            sourceButton.attributedTitle = NSAttributedString(string: "🌐 \(host) ↗", attributes: [
                .font: Fonts.rounded(10.5, .semibold),
                .foregroundColor: palette.ink.withAlphaComponent(0.7),
            ])
        }
        sourceButton.isHidden = note.sourceHost == nil || isCollapsed
        dateLabel.isHidden = note.sourceHost != nil && !isCollapsed
        if isCollapsed {
            // Folded notes show their tag emoji and title instead of the date.
            let emoji = note.tags.first.map(Tags.emoji).flatMap { $0 == "#" ? nil : $0 }
            dateLabel.stringValue = (emoji.map { $0 + "  " } ?? "") + note.title
            dateLabel.font = Fonts.rounded(12, .bold)
            dateLabel.textColor = palette.ink.withAlphaComponent(0.85)
            dateLabel.alignment = .left
        } else {
            dateLabel.font = Fonts.rounded(10.5, .medium)
            dateLabel.alignment = .center
        }
        foldThumb.image = isCollapsed ? note.image.flatMap { store.thumbnail($0) } : nil
        foldThumb.isHidden = foldThumb.image == nil
        closeButton.isHidden = isCollapsed
        for button in [tagButton, shareButton, moreButton, layoutButton] as [NSView] { button.isHidden = isCollapsed }
        collapseButton.image = symbol(isCollapsed ? "chevron.down" : "chevron.up")
        collapseButton.toolTip = isCollapsed ? "Unfold (or double-click the strip)" : "Fold up to the top strip (or double-click it)"
        // Keep-solid only matters when notes go see-through at rest.
        solidButton.isHidden = (app.settings.restingOpacity > 0.99 && !note.solid) || isCollapsed
        solidButton.image = symbol(note.solid ? "circle.fill" : "circle.lefthalf.filled")
        solidButton.toolTip = note.solid ? "Kept solid — click to let it go see-through at rest" : "Keep this note solid (never see-through)"
        layoutButton.image = symbol(note.layout.icon)
        layoutButton.toolTip = "Layout: \(note.layout.label) — click to change"

        // Pinned notes float over everything on every desktop. Unpinned ones behave like ordinary
        // windows but still follow you to whichever desktop you're on when you ask for them.
        panel.level = note.pinned ? .floating : .normal
        panel.isFloatingPanel = note.pinned
        panel.collectionBehavior = note.pinned ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.moveToActiveSpace, .fullScreenAuxiliary]
        if shownPinned != nil, shownPinned != note.pinned { crossfade(pinButton) }
        shownPinned = note.pinned
        pinButton.image = symbol(note.pinned ? "pin.fill" : "pin")
        pinButton.toolTip = note.pinned
            ? "On top of everything — click to let other windows cover it (⇧⌘P)"
            : "Not on top — click to keep it above everything (⇧⌘P)"

        if shownSaved != nil, shownSaved != note.saved { crossfade(footer, duration: 0.25) }
        shownSaved = note.saved
        closeButton.toolTip = note.saved ? "Put away (it stays in your saved notes)" : "Toss this note"
        statusLabel.stringValue = note.saved ? "saved ♡" : ""
        // Toss is always there, saved or not; save only until it's saved.
        tossPill.isHidden = false
        tossNextToSave.isActive = !note.saved
        tossAtEdge.isActive = note.saved
        tossPill.toolTip = note.saved ? "Throw this note away (you can undo)" : "Throw this note away"
        savePill.isHidden = note.saved
        tossPill.style(fill: palette.ink.withAlphaComponent(0.08), text: palette.ink.withAlphaComponent(0.7))
        let saveFill = palette.theme == .sticky ? note.color.accent : palette.pop
        savePill.style(fill: saveFill, text: palette.isDark ? NSColor(hex: 0x1F1C23)
                       : (note.color == .paper || palette.theme == .glass ? .white : note.color.paper))

        if !isCollapsed && !isCaptionHidden { panel.minSize = normalMinSize }
        updateHero(note)
        if note.photos != shownPhotos {
            shownPhotos = note.photos
            updateGrid(note)
            // With several pictures the grid shows them all, the first one included.
            imageView.image = grid == nil ? note.image.flatMap { store.image($0) } : nil
            imageView.isHidden = imageView.image == nil && hero == nil && grid == nil
            animateLayout { updateImageHeight() }
        }
        textView.placeholderText = note.image == nil && !note.hasPlayer ? "write something cute…" : "add a caption…"
        updateVideo(note)
        updateBar()

        if themeChanged || colorChanged || layoutChanged || lookChanged || force { restyle() }
        // Caption pill: only on photo / video notes.
        let hasMedia = note.image != nil || note.hasPlayer
        captionButton.isHidden = !hasMedia || isCollapsed
        captionButton.title = isCaptionHidden ? "caption" : "hide caption"
        captionButton.style(fill: NSColor.white.withAlphaComponent(0.88), text: NoteColor.ink)
        if !hasMedia, isCaptionHidden { setCaptionHidden(false, animated: false) }
        if isCaptionHidden { tuckCaption(true) }
        if isCollapsed { foldViews(true) }
    }

    private func refresh(force: Bool = false) {
        if let note = store.note(id) { apply(note, force: force) }
    }

    func focus() {
        panel.allowKeyNow()
        // An unpinned note is an ordinary window, so the app has to come forward for it to show up.
        if !Stealth, store.note(id)?.pinned == false { NSApp.activate(ignoringOtherApps: true) }
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(textView)
    }

    /// Keeps the note reachable (never fully off-screen) and remembers where it is.
    func settle() {
        var frame = panel.frame
        let screen = NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            frame.origin.x = min(max(frame.origin.x, visible.minX + 4), max(visible.minX + 4, visible.maxX - frame.width - 4))
            frame.origin.y = min(max(frame.origin.y, visible.minY + 4), max(visible.minY + 4, visible.maxY - frame.height - 4))
            if frame != panel.frame {
                if Stealth { panel.setFrame(frame, display: true) } else { panel.animator().setFrame(frame, display: true) }
            }
        }
        store.update(id) { $0.frame = frame }
    }

    // MARK: Actions

    @objc func closeNote() {
        if player != nil { stopVideo() }
        guard let note = store.note(id) else { return }
        if note.saved {
            app.putAway(id)
        } else {
            app.tossNote(id)
        }
    }

    @objc func tossNote() { app.tossNote(id) }

    // MARK: Undo for everything (not just typing)

    /// Runs a change to the note so ⌘Z puts it back and ⇧⌘Z does it again.
    func undoable(_ name: String, _ change: () -> Void) {
        guard let before = store.note(id) else { change(); return }
        change()
        guard let after = store.note(id), after != before else { return }
        registerUndo(back: before, forward: after, name: name)
    }

    private func registerUndo(back: Note, forward: Note, name: String) {
        guard let undo = panel.undoManager ?? textView.undoManager else { return }
        undo.registerUndo(withTarget: self) { target in
            target.restore(back)
            target.registerUndo(back: forward, forward: back, name: name)
        }
        undo.setActionName(name)
    }

    /// Puts a whole earlier version of the note back (keeping where it sits on screen).
    private func restore(_ version: Note) {
        var note = version
        note.frame = store.note(id)?.frame ?? panel.frame
        let fold = note.collapsed, caption = note.captionHidden
        store.upsert(note)
        if fold != isCollapsed { setCollapsed(fold, animated: true) }
        if caption != isCaptionHidden { setCaptionHidden(caption, animated: true) }
        reloadFromStore()
        updateOpacity()
    }

    @objc func saveNote() {
        undoable("Save") { store.update(id) { $0.saved = true } }
        refresh()
    }

    @objc func togglePin() {
        undoable("Keep on Top") { store.update(id) { $0.pinned.toggle() } }
        refresh()
        panel.orderFrontQuietly()
    }

    func setPinned(_ pinned: Bool) {
        store.update(id) { $0.pinned = pinned }
        refresh()
    }


    @objc func formatBold() { edit { $0.toggleInline("**") } }
    @objc func formatItalic() { edit { $0.toggleInline("*") } }
    @objc func formatUnderline() { edit { $0.toggleInline("__") } }
    @objc func formatStrike() { edit { $0.toggleInline("~~") } }
    /// ⇧⌘H: highlight with your last pen, or take the highlight off if it's already there.
    @objc func formatHighlight() {
        edit { view in
            if InlineStyle.highlight.run(in: view.string, around: view.selectedRange()) != nil {
                view.applyHighlight(nil)
            } else {
                view.applyHighlight(app.settings.lastHighlight)
            }
        }
    }

    func highlight(_ pen: HighlightColor?) {
        if let pen { app.settings.lastHighlight = pen }
        edit { $0.applyHighlight(pen) }
    }

    /// The pens: one per colour, plus "no highlight".
    private func highlightItems() -> [NSMenuItem] {
        let current = InlineStyle.highlight.run(in: textView.string, around: textView.selectedRange()).map { HighlightColor(marker: $0.marker) }
        var items: [NSMenuItem] = HighlightColor.allCases.map { pen in
            ActionItem(pen.label, checked: pen == current, image: pen.swatch) { [weak self] in self?.highlight(pen) }
        }
        items.append(.separator())
        items.append(ActionItem("No Highlight", enabled: current != nil) { [weak self] in self?.highlight(nil) })
        return items
    }

    @objc func showHighlightMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        highlightItems().forEach { menu.addItem($0) }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }
    @objc func formatHeading() { edit { $0.cycleHeading() } }
    @objc func formatBullets() { edit { $0.setBlock(.bullet) } }
    @objc func formatNumbers() { edit { $0.setBlock(.number) } }
    @objc func formatQuote() { edit { $0.setBlock(.quote) } }
    @objc func toggleChecklist() { edit { $0.toggleChecklist() } }

    private func edit(_ change: (NoteTextView) -> Void) {
        panel.makeFirstResponder(textView)
        change(textView)
    }

    func setColor(_ color: NoteColor) {
        undoable("Colour") { store.update(id) { $0.color = color } }
        app.settings.lastColor = color
        crossfade(root, duration: 0.22)
        refresh()
    }

    func toggleTag(_ tag: String) {
        undoable("Tag") {
            store.update(id) { note in
                if let index = note.tags.firstIndex(of: tag) { note.tags.remove(at: index) } else { note.tags.append(tag) }
            }
        }
        refresh()
    }

    // MARK: Tags

    @objc private func showTagEditor(_ sender: NSButton) {
        TagPopover.show(for: id, app: app, relativeTo: sender.bounds, of: sender, appearance: palette.appearance)
    }

    // MARK: Share / export

    func copyForDocs() {
        guard let note = store.note(id), Exporter.copy([note], store: store) else { return }
        app.toast.show("copied ♡ paste into Google Docs, Pages, Word or Notion")
    }

    @objc private func showShare(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in Exporter.menu(for: { [weak self] in self.flatMap { $0.store.note($0.id) }.map { [$0] } ?? [] }, app: app) {
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem("Share…", image: symbol("square.and.arrow.up", size: 12, weight: .regular)) { [weak self] in
            guard let self, let note = self.store.note(self.id) else { return }
            Exporter.share(note, app: self.app, from: self.shareButton)
        })
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func showMore(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let note = store.note(id)
        for color in NoteColor.allCases {
            menu.addItem(ActionItem(color.label, checked: color == note?.color, image: swatch(color)) { [weak self] in
                self?.setColor(color)
            })
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    /// Peel draws its own close / fold buttons; macOS's traffic lights stay hidden, always.
    func hideSystemButtons() {
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(kind)?.isHidden = true
        }
    }

    /// The note changed somewhere else (the phone): show the new text without losing your place.
    func reloadFromStore() {
        guard let note = store.note(id) else { return }
        if textView.string != note.text {
            let selection = textView.selectedRange()
            textView.string = note.text
            let length = (note.text as NSString).length
            textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
            restyle()
        }
        apply(note, force: true)
    }

    // MARK: Folding

    @objc func toggleCollapsed() {
        let target = !isCollapsed
        undoable(target ? "Fold" : "Unfold") { setCollapsed(target, animated: true) }
    }

    /// Folds the note up to its top strip (it keeps its place on screen), or unfolds it again.
    func setCollapsed(_ collapse: Bool, animated: Bool) {
        if collapse, player != nil { stopVideo() }
        let already = store.note(id)?.collapsed == true
        guard collapse != isCollapsed || (collapse && !already) else { return }
        var frame = panel.frame
        let strip = Self.headerHeight
        if collapse {
            let tall = frame.height > strip + 4 ? Double(frame.height) : (store.note(id)?.expandedHeight ?? Double(Self.defaultSize.height))
            let wide = already ? (store.note(id)?.expandedWidth ?? Double(frame.width)) : Double(frame.width)
            isCollapsed = true
            store.update(id) { $0.collapsed = true; $0.expandedHeight = tall; $0.expandedWidth = wide }
            foldViews(true)
            refresh()
            // A slim strip, just wide enough for the title.
            let title = NSAttributedString(string: dateLabel.stringValue, attributes: [.font: Fonts.rounded(12, .bold)])
            let snug = ceil(title.size().width) + 96 + (foldThumb.isHidden ? 0 : 22)
            frame.size.width = min(CGFloat(wide), max(170, snug))
            frame.origin.y += frame.height - strip
            frame.size.height = strip
            // Folded strips keep their height (no toggling the window style: that brings back
            // macOS's own window buttons).
            panel.minSize = NSSize(width: 150, height: strip)
            panel.maxSize = NSSize(width: 4000, height: strip)
        } else {
            let tall = CGFloat(store.note(id)?.expandedHeight ?? Double(Self.defaultSize.height))
            let wide = CGFloat(store.note(id)?.expandedWidth ?? Double(max(frame.width, Self.defaultSize.width)))
            isCollapsed = false
            store.update(id) { $0.collapsed = false }
            frame.origin.y -= tall - frame.height
            frame.size.height = tall
            frame.size.width = wide
            panel.maxSize = NSSize(width: 4000, height: 4000)
            panel.minSize = normalMinSize
        }
        let finish = { [weak self] in
            guard let self else { return }
            self.hideSystemButtons()
            if !collapse { self.foldViews(false) }
            self.refresh(force: !collapse)
            self.settle()
        }
        if animated && !Stealth {
            if !collapse { foldViews(false) }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(frame, display: true)
            }, completionHandler: finish)
        } else {
            panel.setFrame(frame, display: true)
            finish()
        }
    }

    // MARK: Hiding the caption (photo / video notes)

    @objc func toggleCaption() {
        let target = !isCaptionHidden
        undoable(target ? "Hide Caption" : "Show Caption") { setCaptionHidden(target, animated: true) }
    }

    /// Shows just the picture (the note shrinks to fit it), or brings the words back.
    func setCaptionHidden(_ hide: Bool, animated: Bool) {
        guard hide != isCaptionHidden, let note = store.note(id) else { return }
        guard !hide || note.image != nil || note.hasPlayer else { return }
        var frame = panel.frame
        if hide {
            store.update(id) { $0.captionHidden = true; $0.expandedHeight = Double(frame.height) }
            isCaptionHidden = true
            let aspect = pictureShape ?? 9.0 / 16
            let picture = min(round(frame.width * aspect), 560)
            let tall = Self.headerHeight + stripHeight.constant + picture
            frame.origin.y += frame.height - tall
            frame.size.height = tall
            tuckCaption(true)
            panel.minSize = NSSize(width: 160, height: 90)
        } else {
            let tall = CGFloat(note.expandedHeight ?? Double(frame.height + 120))
            store.update(id) { $0.captionHidden = false }
            isCaptionHidden = false
            frame.origin.y -= tall - frame.height
            frame.size.height = max(tall, frame.height + 80)
            tuckCaption(false)
            panel.minSize = normalMinSize
        }
        let done = { [weak self] in
            guard let self else { return }
            self.refresh(force: true)
            self.updateImageHeight()
            self.root.layoutSubtreeIfNeeded()
            self.settle()
        }
        if animated && !Stealth {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.22
                context.allowsImplicitAnimation = true
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(frame, display: true)
                updateImageHeight()
                root.layoutSubtreeIfNeeded()
            }, completionHandler: done)
        } else {
            panel.setFrame(frame, display: true)
            done()
        }
    }

    private func tuckCaption(_ tuck: Bool) {
        for view in [scroll, bar, footer] as [NSView] { view.isHidden = tuck }
        footerHeightConstraint.constant = tuck ? 0 : Self.footerHeight
        if tuck { barHeightConstraint.constant = 0 } else { updateBar() }
        updateImageHeight()
    }

    /// Hides everything under the top strip while folded.
    private func foldViews(_ fold: Bool) {
        resizeHandles.forEach { $0.isHidden = fold }
        for view in [tagStrip, imageView, scroll, bar, footer, pattern] as [NSView] { view.isHidden = fold }
        if fold {
            stripHeight.constant = 0
            imageHeight.constant = 0
            barHeightConstraint.constant = 0
            footerHeightConstraint.constant = 0
        } else {
            footerHeightConstraint.constant = Self.footerHeight
            pattern.isHidden = false
            scroll.isHidden = false
            footer.isHidden = false
            imageView.isHidden = imageView.image == nil && hero == nil && grid == nil && player == nil
            if isCaptionHidden { tuckCaption(true) }
        }
    }

    /// Layout button: the three layouts.
    @objc private func showLayouts(_ sender: NSButton) {
        let current = store.note(id)?.layout ?? .standard
        let menu = NSMenu()
        menu.autoenablesItems = false
        for layout in NoteLayout.choices {
            menu.addItem(ActionItem(layout.label, checked: layout == current,
                                    image: symbol(layout.icon, size: 12, weight: .regular)) { [weak self] in self?.setLayout(layout) })
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    /// Keep-solid button: this note never goes see-through.
    @objc func toggleSolid() {
        undoable("Keep Solid") { store.update(id) { $0.solid.toggle() } }
        crossfade(solidButton)
        refresh()
        updateOpacity()
    }

    /// Right-click on the note's top picture (or video).
    /// `file`: which one was clicked, when there are several.
    private func coverMenu(for file: String? = nil) -> NSMenu? {
        guard let note = store.note(id), note.image != nil || note.hasPlayer else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        if note.hasPlayer {
            if note.playsVideo {
                menu.addItem(ActionItem(player == nil ? "Play Here" : "Stop") { [weak self] in
                    guard let self else { return }
                    if self.player == nil { self.playVideo() } else { self.stopVideo() }
                })
            }
            let link = note.video.map { "https://www.youtube.com/watch?v=\($0)" } ?? note.embed?.url
            if let link, let url = URL(string: link) {
                menu.addItem(ActionItem("Open in \(note.video != nil ? "YouTube" : note.embed?.siteName ?? "Browser")") { NSWorkspace.shared.open(url) })
            }
            menu.addItem(.separator())
        }
        menu.addItem(ActionItem("Copy Picture") { [weak self] in self?.copyPicture(file) })
        menu.addItem(ActionItem("Open in Preview") { [weak self] in self?.openPicture(file) })
        menu.addItem(ActionItem("Grab Text from Picture") { [weak self] in
            guard let self else { return }
            self.app.clipper.grabText(from: self.id, picture: file)
        })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Remove Picture") { [weak self] in self?.removePicture(file) })
        return menu
    }

    /// Right-click on the 🌐 site link.
    private func linkMenu() -> NSMenu? {
        guard store.note(id)?.source != nil else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ActionItem("Open Web Page") { [weak self] in self?.openSource() })
        menu.addItem(ActionItem("Copy Link") { [weak self] in
            guard let self, let source = self.store.note(self.id)?.source else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(source, forType: .string)
        })
        return menu
    }

    @objc func openSource() {
        guard let source = store.note(id)?.source, let url = URL(string: source) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: Pictures

    /// Adds (or replaces) the note's picture and makes the note tall enough to show it.
    func attachPicture(_ png: Data, screenshot: Bool = false) {
        guard let name = store.saveImage(png) else { return }
        store.update(id, touch: true) { $0.image = name; $0.isScreenshot = screenshot }
        refresh()
        growForPictures()
    }

    /// Grows (smoothly, downwards) to the same size a new picture note would have — never shrinks.
    private func growForPictures() {
        guard !isCollapsed, let shape = pictureShape else { return }
        guard !isCaptionHidden else { fitToPicture(); settle(); return }
        var frame = panel.frame
        let grow = max(0, Clipper.height(forPicture: frame.width * shape) - frame.height)
        guard grow > 0 else { return }
        frame.size.height += grow
        frame.origin.y -= grow
        if let visible = panel.screen?.visibleFrame, frame.minY < visible.minY {
            frame.size.height -= visible.minY - frame.minY
            frame.origin.y = visible.minY
        }
        guard !Stealth else { panel.setFrame(frame, display: true); settle(); updateImageHeight(); return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(frame, display: true)
        }, completionHandler: { [weak self] in
            self?.settle()
            self?.updateImageHeight()
        })
    }

    /// Pictures go on top of an empty note (a picture note), join the ones a picture note already has,
    /// or go between the lines of a note you've written in.
    func placePictures(_ pictures: [IncomingPicture], at index: Int?) {
        guard let first = pictures.first, let note = store.note(id) else { return }
        let empty = textView.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if empty && note.image == nil && !note.hasPlayer && note.media == nil {
            attachPicture(first.data, screenshot: pictures.allSatisfy(\.isScreenshot))
            addPhotos(pictures.dropFirst().map(\.data))
        } else if note.takesMorePhotos {
            addPhotos(pictures.map(\.data))
        } else {
            // One after another from where they were dropped.
            for (offset, picture) in pictures.enumerated() { insertInlinePicture(picture.data, at: offset == 0 ? index : nil) }
        }
    }

    func placePicture(_ png: Data, at index: Int?) { placePictures([IncomingPicture(data: png)], at: index) }

    /// More pictures next to the one(s) at the top of a picture note.
    private func addPhotos(_ pictures: [Data]) {
        let names = pictures.compactMap { store.saveImage($0) }
        guard !names.isEmpty else { return }
        undoable(names.count == 1 ? "Add Picture" : "Add Pictures") {
            store.update(id, touch: true) { $0.photos += names }
        }
        refresh()
        growForPictures()
    }

    func insertInlinePicture(_ png: Data, at index: Int? = nil) {
        guard let file = store.saveImage(png) else { return }
        panel.makeFirstResponder(textView)
        if let index { textView.setSelectedRange(NSRange(location: min(index, (textView.string as NSString).length), length: 0)) }
        textView.insertBlock(InlineImage.markup(file, width: defaultWidth(for: file)))
    }

    /// Not too tall: pictures start at most about 220pt high, and never wider than the note.
    private func defaultWidth(for file: String) -> Int {
        guard let size = store.pictureSize(file), size.width > 0, size.height > 0 else { return 0 }
        let widest = writingWidth
        let width = min(widest, size.width, 220 * size.width / size.height)
        return width >= widest - 3 ? 0 : Int(width.rounded())
    }

    /// ⌘V that keeps tables as tables, lists as lists, bold as bold and pictures as pictures.
    func smartPaste() -> Bool { paste(from: .general) }

    @discardableResult
    func paste(from pasteboard: NSPasteboard) -> Bool {
        if let exact = pasteboard.string(forType: Exporter.peelType), !exact.isEmpty {
            insertPasted(PasteConverter.Result(text: exact, rich: true))
            return true
        }
        let found = pictures(from: pasteboard)
        if !found.isEmpty {
            placePictures(found, at: nil)
            return true
        }
        // SVG code: the drawing, with its code underneath as the caption.
        if let text = pasteboard.string(forType: .string), let source = SVG.source(in: text),
           let png = SVG.picture(from: source), let file = store.saveImage(png) {
            let width = defaultWidth(for: file)
            insertPasted(PasteConverter.Result(text: InlineImage.markup(file, width: width) + "\n" + SVG.caption(source), rich: true))
            return true
        }
        guard let result = PasteConverter.convert(pasteboard, store: store), result.rich,
              !result.text.isEmpty else { return false }   // plain words: the normal paste is fine
        insertPasted(result)
        return true
    }

    /// ⌘F / ⌃F and friends: the find bar along the top of the writing.
    func find(_ action: NSTextFinder.Action) {
        panel.makeFirstResponder(textView)
        let item = NSMenuItem()
        item.tag = action.rawValue
        textView.performFindPanelAction(item)
    }

    /// Paste as Plain Text: just the words.
    func pastePlain() {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        panel.makeFirstResponder(textView)
        textView.insertText(text, replacementRange: textView.selectedRange())
    }

    private func insertPasted(_ result: PasteConverter.Result) {
        panel.makeFirstResponder(textView)
        var text = result.text
        let ns = textView.string as NSString
        let selection = textView.selectedRange()
        let line = ns.lineRange(for: NSRange(location: selection.location, length: 0))
        let before = ns.substring(with: NSRange(location: line.location, length: selection.location - line.location))
        let structured = text.contains("\n") || text.hasPrefix("|") || text.hasPrefix("![](")
        if structured, !before.trimmingCharacters(in: .whitespaces).isEmpty { text = "\n" + text }
        let afterStart = NSMaxRange(selection)
        let lineEnd = NSMaxRange(line) - (ns.substring(with: line).hasSuffix("\n") ? 1 : 0)
        if structured, afterStart < lineEnd { text += "\n" }
        // An empty note: a pasted heading becomes the title.
        if ns.length == 0, text.hasPrefix("# ") { text.removeFirst(2) }
        textView.insertText(text, replacementRange: selection)
        widenForTables()
        guard !result.pending.isEmpty else { return }
        PasteConverter.download(result.pending, store: store) { [weak self] token, file in
            guard let self else { return }
            let current = self.textView.string as NSString
            let range = current.range(of: token)
            guard range.location != NSNotFound else { return }
            if file == nil { self.app.toast.show("couldn't download a picture from that page") }
            let replacement = file.map { InlineImage.markup($0, width: self.defaultWidth(for: $0)) } ?? ""
            var target = range
            if file == nil, NSMaxRange(range) < current.length, current.character(at: NSMaxRange(range)) == 10 { target.length += 1 }
            if self.textView.shouldChangeText(in: target, replacementString: replacement) {
                self.textView.textStorage?.replaceCharacters(in: target, with: replacement)
                self.textView.didChangeText()
            }
        }
    }

    func pastePictureIfAny() -> Bool { smartPaste() }

    /// ⌘C: selected text keeps its formatting and pictures (for Docs, Pages, Notes, Mail… and other
    /// Peel notes); with nothing selected, the picture or formula under the pointer is copied as a picture.
    @discardableResult
    func copySelection(_ range: NSRange, to pasteboard: NSPasteboard) -> Bool {
        let text = textView.string as NSString
        if range.length == 0 {
            guard let line = textView.activeImageLine, line < text.length,
                  let info = textView.textStorage?.attribute(.peelImage, at: line, effectiveRange: nil) as? ImageInfo else { return false }
            let picture = info.latex.map { MathRender.image($0, size: 40, color: .black) } ?? store.cachedImage(info.file)
            guard let picture else { return false }
            pasteboard.clearContents()
            pasteboard.writeObjects([picture])
            return true
        }
        guard NSMaxRange(range) <= text.length, let note = store.note(id) else { return false }
        // Whole lines for pictures, formulas and tables, so they come across complete.
        var piece = text.substring(with: range)
        let wholeLines = text.lineRange(for: range)
        let firstLine = text.substring(with: text.lineRange(for: NSRange(location: range.location, length: 0)))
        let oneLine = NSMaxRange(range) <= NSMaxRange(text.lineRange(for: NSRange(location: range.location, length: 0)))
        let rowText = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if Tables.isRow(firstLine) && oneLine && piece.trimmingCharacters(in: .whitespacesAndNewlines) != rowText {
            // Part of one table row: just the cell (or the cells, tab-separated, so they paste into a spreadsheet row).
            let cells = piece.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let plain = cells.map { Note.plain(Substring($0)) }.joined(separator: "\t")
            pasteboard.clearContents()
            pasteboard.setString(plain, forType: .string)
            return true
        }
        if InlineImage.parse(firstLine.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
            || MathRender.formula(in: firstLine.trimmingCharacters(in: .newlines)) != nil
            || Tables.isRow(firstLine) {
            piece = text.substring(with: wholeLines).trimmingCharacters(in: .newlines)
        }
        var fragment = note
        fragment.text = piece
        fragment.tags = []
        fragment.source = nil
        fragment.image = nil
        fragment.embed = nil
        fragment.video = nil
        Exporter.copy([fragment], store: store, to: pasteboard, fragment: range.location != 0)
        // Just one picture selected? The picture itself goes on the clipboard too (Messages, Preview…).
        if let picture = InlineImage.parse(piece.trimmingCharacters(in: .whitespacesAndNewlines)), let image = store.cachedImage(picture.file),
           let tiff = image.tiffRepresentation {
            pasteboard.addTypes([.tiff], owner: nil)
            pasteboard.setData(tiff, forType: .tiff)
        }
        return true
    }

    /// A pasted table wider than the note: the note grows (up to about half the screen) so it reads well.
    func widenForTables() {
        let text = textView.string as NSString
        let font = Fonts.font(Fonts.body.pointSize * 0.93)
        var widest: CGFloat = 0
        for table in Tables.blocks(in: text) {
            var columns: [CGFloat] = []
            for (index, row) in table.rows.enumerated() where index != 1 {
                for (column, cell) in Tables.cells(text.substring(with: row)).enumerated() {
                    let shown = MathRender.replacingInline(in: Note.plain(Substring(cell)), with: MathRender.plain)
                    let width = (shown as NSString).size(withAttributes: [.font: font]).width + 16
                    if columns.count <= column { columns.append(0) }
                    columns[column] = max(columns[column], width)
                }
            }
            widest = max(widest, columns.reduce(0, +))
        }
        guard widest > writingWidth + 4, let screen = panel.screen ?? NSScreen.main else { return }
        let target = min(widest + 40, screen.visibleFrame.width * 0.55)
        guard target > panel.frame.width else { return }
        var frame = panel.frame
        frame.size.width = target
        if Stealth { panel.setFrame(frame, display: true) } else { panel.animator().setFrame(frame, display: true) }
        settle()
    }

    private func copyPicture(_ file: String? = nil) {
        guard let image = file.flatMap({ store.image($0) }) ?? imageView.image else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    private func openPicture(_ file: String? = nil) {
        guard let name = file ?? store.note(id)?.image else { return }
        NSWorkspace.shared.open(store.imageURL(name))
    }

    func removePicture(_ file: String? = nil) {
        undoable("Remove Picture") {
            store.update(id, touch: true) { note in
                if let file { note.photos.removeAll { $0 == file } } else { note.image = nil; note.isScreenshot = false }
            }
        }
        refresh()
        if store.note(id)?.image != nil { fitToPicture() }
    }

    // MARK: YouTube

    private var playButton: NSButton?
    private var player: NSView?

    /// The video's still arrived: show it with a ▶ on top.
    func setVideoThumbnail(_ png: Data) {
        guard let name = store.saveImage(png) else { return }
        store.update(id) { $0.image = name }
        refresh()
    }

    private func updateVideo(_ note: Note) {
        guard note.hasPlayer else {
            playButton?.removeFromSuperview(); playButton = nil
            player?.removeFromSuperview(); player = nil
            return
        }
        // Only real videos get a ▶ (photo posts just show their picture).
        guard note.playsVideo else { playButton?.removeFromSuperview(); playButton = nil; return }
        guard playButton == nil, player == nil else { return }
        // A ▶ that answers the first click: notes are non-activating panels, so a plain button
        // swallowed the click that only focused the note, and nothing played.
        let button = PlayButton(title: "", target: self, action: #selector(playVideo))
        button.isBordered = false
        button.image = symbol("play.circle.fill", size: 44, weight: .regular, color: .white)
        button.wantsLayer = true
        button.layer?.shadowOpacity = 0.35
        button.layer?.shadowRadius = 6
        button.layer?.shadowOffset = .zero
        button.toolTip = "Play here"
        button.translatesAutoresizingMaskIntoConstraints = false
        imageView.addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: imageView.centerXAnchor),
            button.centerYAnchor.constraint(equalTo: imageView.centerYAnchor),
        ])
        playButton = button
    }

    /// Plays the video right inside the note.
    @objc func playVideo() {
        guard let note = store.note(id), note.playsVideo, player == nil else { return }
        var missing = false
        guard let view = VideoPlayer.makeView(for: note, store: store, missingFile: &missing) else {
            if missing { app.toast.show("the video hasn't arrived from the phone yet") }
            else if let link = VideoPlayer.link(for: note) { NSWorkspace.shared.open(link) }
            return
        }
        // The player takes the picture's place, at the same rounded size.
        view.frame = imageView.bounds
        view.autoresizingMask = [.width, .height]
        imageView.addSubview(view)
        playButton?.isHidden = true
        player = view
        updateImageHeight()
    }

    func stopVideo() {
        VideoPlayer.tearDown(player)
        player = nil
        playButton?.isHidden = false
        updateImageHeight()
    }

    /// A picture that finished downloading after a paste takes the place of its placeholder.
    func replaceToken(_ token: String, withPicture file: String?) {
        let current = textView.string as NSString
        let range = current.range(of: token)
        guard range.location != NSNotFound else { return }
        var target = range
        if file == nil { app.toast.show("couldn't download a picture from that page") }
        let replacement = file.map { InlineImage.markup($0, width: defaultWidth(for: $0)) } ?? ""
        if file == nil, NSMaxRange(range) < current.length, current.character(at: NSMaxRange(range)) == 10 { target.length += 1 }
        if textView.shouldChangeText(in: target, replacementString: replacement) {
            textView.textStorage?.replaceCharacters(in: target, with: replacement)
            textView.didChangeText()
        }
    }

    /// Adds text at the end of the note (used by "Grab Text from Picture").
    func append(_ addition: String) {
        let length = (textView.string as NSString).length
        let separator = textView.string.isEmpty || textView.string.hasSuffix("\n") ? "" : "\n"
        textView.insertText(separator + addition, replacementRange: NSRange(location: length, length: 0))
    }

    // MARK: Window delegate

    func windowDidMove(_ notification: Notification) {
        store.update(id) { $0.frame = panel.frame }
    }

    /// True while you drag an edge or corner (macOS's own live resize, or Peel's grips).
    var isResizing = false
    func resizeBegan() { isResizing = true }
    func windowWillStartLiveResize(_ notification: Notification) { isResizing = true }

    func windowDidResize(_ notification: Notification) {
        // While resizing, only the picture's frame changes (the decoded picture is just drawn smaller or bigger);
        // pictures between the lines, tables and maths are laid out again once you let go.
        updateImageHeight()
        hideSystemButtons()
        guard !isResizing && !panel.inLiveResize else { return }
        relayoutForWidth()
        store.update(id) { $0.frame = panel.frame }
    }

    /// Pictures between the lines, tables and maths follow the note's width.
    private func relayoutForWidth() {
        let text = textView.string
        if text.contains("![](") || text.contains("|") || text.contains("\\(") || text.contains("$$") { restyle() }
    }

    func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool { false }
    func windowDidEndLiveResize(_ notification: Notification) { resizeEnded() }

    /// After resizing a picture-only note, it snaps to the picture's shape (no empty bands).
    func resizeEnded() {
        let wasResizing = isResizing
        isResizing = false
        if wasResizing {
            relayoutForWidth()
            store.update(id) { $0.frame = panel.frame }
        }
        fitToPicture()
    }

    /// A note showing only its picture takes the picture's shape.
    private func fitToPicture() {
        guard isCaptionHidden, !isCollapsed else { return }
        let aspect = pictureShape ?? 9.0 / 16
        var frame = panel.frame
        let tall = Self.headerHeight + stripHeight.constant + round(frame.width * aspect)
        guard abs(frame.height - tall) > 1 else { return }
        frame.origin.y += frame.height - tall
        frame.size.height = tall
        if Stealth { panel.setFrame(frame, display: true) } else { panel.animator().setFrame(frame, display: true) }
        updateImageHeight()
    }
    func windowDidBecomeKey(_ notification: Notification) {
        updateOpacity()
        updateBar()
    }

    func windowDidResignKey(_ notification: Notification) {
        updateOpacity()
        // Give a click on the format bar itself time to land before it slides away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.updateBar() }
    }

    // MARK: Text

    func textDidChange(_ notification: Notification) {
        let before = store.note(id)?.allTags
        store.update(id, touch: true) { $0.text = textView.string }
        updateActiveFormats()
        guard let note = store.note(id) else { return }
        dateLabel.stringValue = Self.dateFormatter.string(from: note.updatedAt)
        // ✅ appears with the first checkbox.
        if note.allTags != before { apply(note) }
    }

    private func updateTypingAttributes() {
        let text = textView.string as NSString
        let caret = min(textView.selectedRange().location, text.length)
        let inTitle = !text.substring(to: caret).contains("\n")
        textView.typingAttributes = inTitle ? Styler.titleAttributes(palette) : Styler.bodyAttributes(palette)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        updateTypingAttributes()
        updateActiveFormats()
    }

    /// Where the words start on a line (after any hidden heading / list / quote marker).
    private func contentStart(of line: NSRange, in text: NSString) -> Int {
        let lineText = text.substring(with: line)
        guard let prefix = Markup.blockPrefix(of: lineText) else { return line.location }
        return line.location + (prefix as NSString).length
    }

    /// Keeps the cursor out of the hidden marker at the start of a heading, list item or quote,
    /// so typing can never land inside it (that's what turned checkboxes into squares).
    func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange old: NSRange,
                  toCharacterRange new: NSRange) -> NSRange {
        guard new.length == 0 else { return new }
        let text = textView.string as NSString
        guard new.location <= text.length else { return new }
        let line = text.lineRange(for: NSRange(location: new.location, length: 0))
        // Maths inside a sentence: the cursor goes before or after it, never inside its hidden source.
        if let run = self.textView.inlineMathRun(at: new.location, touching: false) {
            let start = run.range.location, end = NSMaxRange(run.range)
            if old.length == 0, old.location == end { return NSRange(location: start, length: 0) }
            return NSRange(location: old.location == start ? end : (new.location - start < end - new.location ? start : end), length: 0)
        }
        // On a picture line the cursor only sits before or after the picture.
        if let picture = pictureLine(containing: new.location, in: text) {
            if new.location == picture.location || new.location == NSMaxRange(picture) { return new }
            if old.length == 0, old.location == NSMaxRange(picture) { return NSRange(location: picture.location, length: 0) }
            return NSRange(location: NSMaxRange(picture), length: 0)
        }
        let start = contentStart(of: line, in: text)
        guard new.location < start, new.location >= line.location else { return new }
        // Moving left from the start of the words → hop to the end of the line above.
        if old.length == 0, old.location == start, line.location > 0 {
            return NSRange(location: line.location - 1, length: 0)
        }
        return NSRange(location: start, length: 0)
    }

    /// Lights up B, I, highlight, list… when the text under the cursor already has that format.
    func updateActiveFormats() {
        let text = textView.string
        let selection = textView.selectedRange()
        var active = Set<String>()
        let names: [InlineStyle: String] = [.bold: "bold", .italic: "italic", .underline: "underline", .strike: "strike", .highlight: "highlight"]
        for (style, name) in names where style.match(in: text, around: selection) != nil { active.insert(name) }
        let ns = text as NSString
        if selection.location <= ns.length {
            let line = ns.substring(with: ns.lineRange(for: NSRange(location: selection.location, length: 0)))
            switch Markup.blockPrefix(of: line).flatMap(Block.kind(ofPrefix:)) {
            case .heading?, .subheading?: active.insert("heading")
            case .bullet?: active.insert("bullet")
            case .number?: active.insert("number")
            case .check?: active.insert("check")
            default: break
            }
        }
        for (name, button) in barButtonFor {
            button.activeFill = palette.pop.withAlphaComponent(palette.isDark ? 0.3 : 0.18)
            button.isActive = active.contains(name)
            button.contentTintColor = button.isActive ? palette.pop : palette.accent
        }
    }

    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                     range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters), !textView.hasMarkedText() else { return }
        Styler.apply(to: textStorage, palette: palette)
        let widest = Styler.widestTable
        DispatchQueue.main.async { [weak self] in self?.fitWideTables(widest: widest) }
    }

    /// Return on a list line starts the next item; Return on an empty item ends the list.
    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertTab(_:)) {
            return self.textView.moveCell(by: 1) || self.textView.indentLists(by: 1)
        }
        if selector == #selector(NSResponder.insertBacktab(_:)) {
            return self.textView.moveCell(by: -1) || self.textView.indentLists(by: -1)
        }
        if selector == #selector(NSResponder.deleteBackward(_:)) { return backspaceAtLineStart() }
        guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
        if self.textView.tableNewline() { return true }
        let text = textView.string as NSString
        let selection = textView.selectedRange()
        let lineRange = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let line = text.substring(with: lineRange).trimmingCharacters(in: .newlines)
        guard let prefix = Markup.blockPrefix(of: line), let kind = Block.kind(ofPrefix: prefix),
              [.bullet, .number, .check].contains(kind) else { return false }

        let level = Block.level(ofPrefix: prefix)
        if line == prefix {
            // Return on an empty item: step out one level, then out of the list.
            let remove = level > 0 ? NSRange(location: lineRange.location, length: 1)
                                   : NSRange(location: lineRange.location, length: (prefix as NSString).length)
            textView.insertText("", replacementRange: remove)
            return true
        }
        let tabs = String(repeating: "\t", count: level)
        let marker = Block.marker(ofPrefix: prefix)
        let next: String
        switch kind {
        case .number: next = tabs + "\((Int(marker.dropLast(2)) ?? 0) + 1). "
        case .check: next = tabs + NoteTextView.unchecked + " "
        default: next = tabs + marker
        }
        textView.insertText("\n" + next, replacementRange: selection)
        return true
    }

    /// The picture line (without its newline) at a position, if that line is a picture.
    private func pictureLine(containing location: Int, in text: NSString) -> NSRange? {
        guard text.length > 0 else { return nil }
        var line = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        if line.length > 0, text.character(at: NSMaxRange(line) - 1) == 10 { line.length -= 1 }
        let content = text.substring(with: line).trimmingCharacters(in: .whitespaces)
        guard line.length > 0, InlineImage.parse(content) != nil || MathRender.formula(in: content) != nil else { return nil }
        return line
    }

    /// Backspace right at the start of a list item's words: un-indent it, then turn it back into a
    /// plain line (instead of eating the hidden space and leaving a raw ☐ behind).
    /// Next to a picture: right after it removes the picture; never glues text onto it.
    private func backspaceAtLineStart() -> Bool {
        let text = textView.string as NSString
        let selection = textView.selectedRange()
        guard selection.length == 0, selection.location <= text.length else { return false }
        if let run = self.textView.inlineMathRun(at: selection.location), NSMaxRange(run.range) == selection.location {
            textView.insertText("", replacementRange: run.range)
            return true
        }
        if let picture = pictureLine(containing: selection.location, in: text) {
            if selection.location == NSMaxRange(picture) {
                textView.insertText("", replacementRange: picture)
                return true
            }
            if selection.location == picture.location, picture.location > 0 {
                let above = text.lineRange(for: NSRange(location: picture.location - 1, length: 0))
                if text.substring(with: above).trimmingCharacters(in: .newlines).isEmpty { return false }
                textView.setSelectedRange(NSRange(location: picture.location - 1, length: 0))
                return true
            }
        }
        let line = text.lineRange(for: NSRange(location: selection.location, length: 0))
        // Start of a line right under a picture: step up to the picture instead of joining the lines.
        if selection.location == line.location, line.location > 0,
           let above = pictureLine(containing: line.location - 1, in: text),
           !text.substring(with: line).trimmingCharacters(in: .newlines).isEmpty {
            textView.setSelectedRange(NSRange(location: NSMaxRange(above), length: 0))
            return true
        }
        guard let prefix = Markup.blockPrefix(of: text.substring(with: line)),
              selection.location == line.location + (prefix as NSString).length else { return false }
        if Block.level(ofPrefix: prefix) > 0 {
            textView.insertText("", replacementRange: NSRange(location: line.location, length: 1))
        } else {
            textView.insertText("", replacementRange: NSRange(location: line.location, length: (prefix as NSString).length))
        }
        return true
    }

    // MARK: Menus

    @objc func showInsertMenu(_ sender: NSButton) {
        let menu = insertMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    /// ✨ Process: turns whatever recipe text is in the note into a tidy recipe (any language), tagged 🍳 recipe.
    func processRecipe() {
        undoable("Process Recipe") {
            guard let note = store.note(id) else { return }
            let lines = note.text.components(separatedBy: "\n")
            let title = Note.plain(Substring(lines.first ?? ""))
            let rest = lines.dropFirst().joined(separator: "\n")
            let recipe = Recipes.process(title: title, rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? note.text : rest)
            if settingsTagMissing(Recipes.tag) {
                app.settings.tagLibrary.append(TagInfo(name: Recipes.tag, hue: 1, emoji: "🍳"))
            }
            store.update(id, touch: true) { n in
                n.text = recipe
                if !n.tags.contains(Recipes.tag) { n.tags.append(Recipes.tag) }
            }
        }
        reloadFromStore()
        app.toast.show("✨ recipe ready")
    }

    private func settingsTagMissing(_ name: String) -> Bool { !app.settings.tagLibrary.contains { $0.name == name } }

    private func insertMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ActionItem("✨ Process as Recipe") { [weak self] in self?.processRecipe() })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Table", image: symbol("tablecells", size: 12, weight: .regular)) { [weak self] in
            self?.edit { $0.insertTable() }
        })
        menu.addItem(ActionItem("Divider", image: symbol("minus", size: 12, weight: .regular)) { [weak self] in
            self?.edit { $0.insertDivider() }
        })
        menu.addItem(ActionItem("Quote", image: symbol("text.quote", size: 12, weight: .regular)) { [weak self] in
            self?.edit { $0.setBlock(.quote) }
        })
        menu.addItem(ActionItem("Code", image: symbol("chevron.left.forwardslash.chevron.right", size: 12, weight: .regular)) { [weak self] in
            self?.edit { $0.toggleInline("`") }
        })
        menu.addItem(ActionItem("Picture…", image: symbol("photo", size: 12, weight: .regular)) { [weak self] in
            self?.choosePicture()
        })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Clear Formatting", image: symbol("eraser", size: 12, weight: .regular)) { [weak self] in
            self?.edit { $0.clearFormatting() }
        })
        return menu
    }

    private func keyed(_ item: NSMenuItem, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    /// A short, grouped right-click menu instead of the Mac's very long default one.
    /// Layouts: standard, poem, centred, essay, compact.
    func setLayout(_ layout: NoteLayout) {
        undoable("Layout") { store.update(id) { $0.layout = layout } }
        crossfade(textView, duration: 0.2)
        refresh()
    }

    private func layoutMenuItem() -> NSMenuItem {
        let current = store.note(id)?.layout ?? .standard
        let menu = NSMenu()
        menu.autoenablesItems = false
        for layout in NoteLayout.choices {
            let item = ActionItem(layout.label, checked: layout == current,
                                  image: symbol(layout.icon, size: 12, weight: .regular)) { [weak self] in self?.setLayout(layout) }
            item.toolTip = layout.detail
            menu.addItem(item)
        }
        let item = NSMenuItem(title: "Layout", action: nil, keyEquivalent: "")
        item.image = symbol("doc.richtext", size: 12, weight: .regular)
        item.submenu = menu
        return item
    }

    /// Change a formula's LaTeX.
    func editFormula(line: NSRange, latex: String, inline: Bool = false) {
        let alert = NSAlert()
        alert.messageText = "Edit formula"
        alert.informativeText = "LaTeX, e.g. \\frac{a}{b}, x^{2}, \\sqrt{x}, \\approx — or the shorthand \\frac{a|b} and \\power{2}."
        let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 340, height: 70))
        field.string = latex
        field.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        field.isRichText = false
        field.isAutomaticQuoteSubstitutionEnabled = false
        let frame = NSScrollView(frame: NSRect(x: 0, y: 0, width: 340, height: 70))
        frame.documentView = field
        frame.hasVerticalScroller = true
        frame.borderType = .bezelBorder
        alert.accessoryView = frame
        alert.addButton(withTitle: "Done")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.window.level = .modalPanel
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let updated = field.string.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        let replacement = updated.isEmpty ? "" : (inline ? MathRender.inline(updated) : MathRender.line(updated))
        guard NSMaxRange(line) <= (textView.string as NSString).length,
              textView.shouldChangeText(in: line, replacementString: replacement) else { return }
        textView.textStorage?.replaceCharacters(in: line, with: replacement)
        textView.didChangeText()
    }

    /// Right-click on a formula.
    private func formulaMenu(_ hit: (info: ImageInfo, rect: NSRect, line: NSRange), latex: String) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ActionItem("Edit Formula…") { [weak self] in self?.editFormula(line: hit.line, latex: latex) })
        menu.addItem(ActionItem("Copy LaTeX") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(latex, forType: .string)
        })
        menu.addItem(ActionItem("Copy as Picture") {
            let picture = MathRender.image(latex, size: 36, color: .black)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([picture])
        })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Remove Formula") { [weak self] in
            guard let self else { return }
            let whole = (self.textView.string as NSString).lineRange(for: hit.line)
            if self.textView.shouldChangeText(in: whole, replacementString: "") {
                self.textView.textStorage?.replaceCharacters(in: whole, with: "")
                self.textView.didChangeText()
            }
        })
        return menu
    }

    /// Right-click on a picture between the lines.
    private func pictureMenu(_ hit: (info: ImageInfo, rect: NSRect, line: NSRange)) -> NSMenu {
        if let latex = hit.info.latex { return formulaMenu(hit, latex: latex) }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let sizes: [(String, Int)] = [("Small", 120), ("Medium", 200), ("Large", 300), ("Fit Width", 0)]
        for (title, width) in sizes {
            menu.addItem(ActionItem(title, checked: hit.info.requested == width) { [weak self] in
                self?.textView.setImageWidth(line: hit.line, file: hit.info.file, width: width)
            })
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem("Copy Picture") { [weak self] in
            guard let self, let image = self.store.cachedImage(hit.info.file) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
        })
        menu.addItem(ActionItem("Open in Preview") { [weak self] in
            guard let self else { return }
            NSWorkspace.shared.open(self.store.imageURL(hit.info.file))
        })
        menu.addItem(ActionItem("Remove Picture") { [weak self] in
            guard let self else { return }
            let ns = self.textView.string as NSString
            let whole = ns.lineRange(for: hit.line)
            if self.textView.shouldChangeText(in: whole, replacementString: "") {
                self.textView.textStorage?.replaceCharacters(in: whole, with: "")
                self.textView.didChangeText()
            }
        })
        return menu
    }

    private func shareMenuItem() -> NSMenuItem {
        let share = NSMenu()
        share.autoenablesItems = false
        for item in Exporter.menu(for: { [weak self] in self.flatMap { $0.store.note($0.id) }.map { [$0] } ?? [] }, app: app) {
            share.addItem(item)
        }
        let item = NSMenuItem(title: "Share & Export", action: nil, keyEquivalent: "")
        item.image = symbol("square.and.arrow.up", size: 12, weight: .regular)
        item.submenu = share
        return item
    }

    private func colorMenuItem() -> NSMenuItem {
        let colors = NSMenu()
        for color in NoteColor.allCases {
            colors.addItem(ActionItem(color.label, checked: color == store.note(id)?.color, image: swatch(color)) { [weak self] in
                self?.setColor(color)
            })
        }
        let item = NSMenuItem(title: "Colour", action: nil, keyEquivalent: "")
        item.image = symbol("paintpalette", size: 12, weight: .regular)
        item.submenu = colors
        return item
    }

    /// Right-click on the note itself (its top strip, bottom strip or edges): things you do to a whole note.
    private func noteMenu() -> NSMenu? {
        guard let note = store.note(id) else { return nil }
        func icon(_ name: String) -> NSImage? { symbol(name, size: 12, weight: .regular) }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ActionItem("Keep on Top", checked: note.pinned, image: icon("pin")) { [weak self] in self?.togglePin() })
        menu.addItem(ActionItem(isCollapsed ? "Unfold" : "Fold", image: icon(isCollapsed ? "chevron.down" : "chevron.up")) { [weak self] in self?.toggleCollapsed() })
        if !note.saved { menu.addItem(ActionItem("Save", image: icon("heart")) { [weak self] in self?.saveNote() }) }
        menu.addItem(.separator())
        menu.addItem(colorMenuItem())
        menu.addItem(ActionItem("Tags…", image: icon("tag")) { [weak self] in
            guard let self else { return }
            TagPopover.show(for: self.id, app: self.app, relativeTo: self.tagButton.bounds, of: self.tagButton, appearance: self.palette.appearance)
        })
        menu.addItem(shareMenuItem())
        menu.addItem(.separator())
        // Closing an unsaved note tosses it, so only saved ones can be put away.
        if note.saved { menu.addItem(ActionItem("Put Away", image: icon("tray.and.arrow.down")) { [weak self] in self?.closeNote() }) }
        menu.addItem(ActionItem("Delete", image: icon("trash")) { [weak self] in self?.tossNote() })
        return menu
    }

    private func contextMenu(_ standard: NSMenu?, event: NSEvent) -> NSMenu {
        if let hit = textView.imageHit(at: textView.convert(event.locationInWindow, from: nil)) {
            textView.setActiveImage(hit.line.location)
            return pictureMenu(hit)
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let hasSelection = textView.selectedRange().length > 0
        // Only what applies: words picked out get Cut, Copy and Highlight; a bare cursor gets Insert and Layout.
        if hasSelection {
            menu.addItem(ActionItem("Cut") { [weak self] in self?.textView.cut(nil) })
            menu.addItem(ActionItem("Copy") { [weak self] in self?.textView.copy(nil) })
        }
        menu.addItem(ActionItem("Paste") { [weak self] in
            guard let self else { return }
            if !self.smartPaste() { self.textView.paste(nil) }
        })
        menu.addItem(keyed(ActionItem("Paste as Plain Text") { [weak self] in self?.pastePlain() }, "v", [.command, .shift, .option]))
        if let lookUp = standard?.items.first(where: { $0.title.hasPrefix("Look Up") }) {
            standard?.removeItem(lookUp)
            menu.addItem(lookUp)
        }
        menu.addItem(.separator())

        let format = NSMenu()
        format.addItem(keyed(ActionItem("Bold") { [weak self] in self?.formatBold() }, "b"))
        format.addItem(keyed(ActionItem("Italic") { [weak self] in self?.formatItalic() }, "i"))
        format.addItem(keyed(ActionItem("Underline") { [weak self] in self?.formatUnderline() }, "u"))
        format.addItem(keyed(ActionItem("Strikethrough") { [weak self] in self?.formatStrike() }, "x", [.command, .shift]))
        let pens = NSMenu()
        pens.autoenablesItems = false
        highlightItems().forEach { pens.addItem($0) }
        let pensItem = NSMenuItem(title: "Highlight", action: nil, keyEquivalent: "")
        pensItem.image = symbol("highlighter", size: 12, weight: .regular)
        pensItem.submenu = pens
        format.addItem(ActionItem("Code") { [weak self] in self?.edit { $0.toggleInline("`") } })
        format.addItem(.separator())
        format.addItem(ActionItem("Clear Formatting") { [weak self] in self?.edit { $0.clearFormatting() } })
        let formatItem = NSMenuItem(title: "Format", action: nil, keyEquivalent: "")
        formatItem.image = symbol("bold.italic.underline", size: 12, weight: .regular)
        formatItem.submenu = format
        menu.addItem(formatItem)
        // One level of submenus at most, so Highlight sits next to Format instead of inside it.
        if hasSelection || InlineStyle.highlight.run(in: textView.string, around: textView.selectedRange()) != nil { menu.addItem(pensItem) }

        let paragraph = NSMenu()
        paragraph.addItem(ActionItem("Heading") { [weak self] in self?.edit { $0.setBlock(.heading) } })
        paragraph.addItem(ActionItem("Small Heading") { [weak self] in self?.edit { $0.setBlock(.subheading) } })
        paragraph.addItem(ActionItem("Body Text") { [weak self] in self?.edit { $0.clearBlock() } })
        paragraph.addItem(.separator())
        paragraph.addItem(ActionItem("Bulleted List") { [weak self] in self?.formatBullets() })
        paragraph.addItem(ActionItem("Numbered List") { [weak self] in self?.formatNumbers() })
        paragraph.addItem(keyed(ActionItem("Checklist") { [weak self] in self?.toggleChecklist() }, "l", [.command, .shift]))
        paragraph.addItem(ActionItem("Quote") { [weak self] in self?.formatQuote() })
        let paragraphItem = NSMenuItem(title: "Paragraph", action: nil, keyEquivalent: "")
        paragraphItem.image = symbol("text.alignleft", size: 12, weight: .regular)
        paragraphItem.submenu = paragraph
        menu.addItem(paragraphItem)

        if !hasSelection {
            menu.addItem(layoutMenuItem())
            let insertItem = NSMenuItem(title: "Insert", action: nil, keyEquivalent: "")
            insertItem.image = symbol("plus.square", size: 12, weight: .regular)
            insertItem.submenu = insertMenu()
            menu.addItem(insertItem)
        }
        menu.addItem(.separator())

        menu.addItem(ActionItem("Tags…", image: symbol("tag", size: 12, weight: .regular)) { [weak self] in
            guard let self else { return }
            TagPopover.show(for: self.id, app: self.app, relativeTo: self.tagButton.bounds, of: self.tagButton,
                            appearance: self.palette.appearance)
        })
        menu.addItem(shareMenuItem())
        menu.addItem(colorMenuItem())

        if let spelling = standard?.items.first(where: { $0.title.hasPrefix("Spelling") }) {
            standard?.removeItem(spelling)
            menu.addItem(.separator())
            menu.addItem(spelling)
        }
        return menu
    }

    private func choosePicture() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.level = .modalPanel
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url,
              let image = NSImage(contentsOf: url), let png = pictureData(from: image, keepPNG: url.pathExtension.lowercased() == "png") else { return }
        placePicture(png, at: nil)
    }

    /// Shortcuts while typing at the start of a line: "[] " → checkbox, "- " or "* " → bullet.
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
        // Typing next to a picture goes onto its own line, so the picture never turns back into text.
        if range.length == 0, let typed = replacementString, !typed.isEmpty,
           let picture = pictureLine(containing: range.location, in: textView.string as NSString) {
            if range.location == NSMaxRange(picture), !typed.hasPrefix("\n") {
                DispatchQueue.main.async { textView.insertText("\n" + typed, replacementRange: NSRange(location: NSMaxRange(picture), length: 0)) }
                return false
            }
            if range.location == picture.location, !typed.hasSuffix("\n") {
                DispatchQueue.main.async {
                    textView.insertText(typed + "\n", replacementRange: NSRange(location: picture.location, length: 0))
                    textView.setSelectedRange(NSRange(location: picture.location + (typed as NSString).length, length: 0))
                }
                return false
            }
        }
        guard replacementString == " ", range.length == 0 else { return true }
        let text = textView.string as NSString
        let lineStart = text.lineRange(for: NSRange(location: range.location, length: 0)).location
        let typed = text.substring(with: NSRange(location: lineStart, length: range.location - lineStart))
        let tabs = String(typed.prefix { $0 == "\t" })
        let swaps = ["[]": NoteTextView.unchecked + " ", "-": "• ", "*": "• "]
        guard let replacement = swaps[String(typed.dropFirst(tabs.count))] else { return true }
        DispatchQueue.main.async {
            textView.insertText(tabs + replacement, replacementRange: NSRange(location: lineStart, length: (typed as NSString).length))
        }
        return false
    }
}

// MARK: - All the stickies on screen

final class NoteWindows {
    private unowned let app: AppDelegate
    private var controllers: [UUID: NoteController] = [:]

    init(app: AppDelegate) {
        self.app = app
        NotificationCenter.default.addObserver(forName: Settings.changed, object: nil, queue: .main) { [weak self] _ in
            self?.controllers.values.forEach { $0.settingsChanged() }
        }
    }

    func controller(for id: UUID) -> NoteController? { controllers[id] }

    @discardableResult
    func show(_ note: Note, focus: Bool, animated: Bool = true) -> NoteController {
        let controller: NoteController
        if let existing = controllers[note.id] {
            controller = existing
        } else {
            var note = note
            if !isReachable(note.frame) {
                let size = note.frame?.size ?? NoteController.defaultSize
                note.frame = NSRect(origin: defaultOrigin(for: size), size: size)
            }
            controller = NoteController(note: note, app: app)
            controllers[note.id] = controller
            app.store.update(note.id) { $0.isOpen = true; $0.frame = controller.panel.frame }
            if animated { controller.animateIn() }
        }
        if focus {
            controller.focus()
        } else {
            controller.panel.orderFrontQuietly()
        }
        return controller
    }

    func close(_ id: UUID) {
        guard let controller = controllers.removeValue(forKey: id) else { return }
        controller.panel.delegate = nil
        controller.animateOut()
    }

    /// Something outside Peel was clicked: no note should keep the keyboard.
    func releaseKeyboard() {
        controllers.values.forEach { $0.panel.releaseKeyboard() }
    }

    /// Folds or unfolds every note on screen.
    func setAllCollapsed(_ collapse: Bool) {
        controllers.values.forEach { $0.setCollapsed(collapse, animated: true) }
    }

    var anyExpanded: Bool { controllers.values.contains { !$0.isCollapsed } }
    var anyCollapsed: Bool { controllers.values.contains { $0.isCollapsed } }

    func bringAllToFront() {
        if !Stealth { NSApp.activate(ignoringOtherApps: true) }
        controllers.values.forEach { $0.panel.orderFrontQuietly() }
    }

    private func isReachable(_ frame: CGRect?) -> Bool {
        guard let frame else { return false }
        return NSScreen.screens.contains {
            let overlap = $0.visibleFrame.intersection(frame)
            return overlap.width >= 60 && overlap.height >= 20
        }
    }

    /// New notes land near the corner they came from, fanned out so they don't stack exactly.
    func defaultOrigin(for size: NSSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let corner = app.settings.corner
        let fan = CGFloat(controllers.count % 6) * 28
        let x = corner.isRight ? visible.maxX - size.width - 96 - fan : visible.minX + 96 + fan
        let y = corner.isTop ? visible.maxY - size.height - 104 - fan : visible.minY + 104 + fan
        return NSPoint(x: max(visible.minX + 8, min(x, visible.maxX - size.width - 8)),
                       y: max(visible.minY + 8, min(y, visible.maxY - size.height - 8)))
    }
}
