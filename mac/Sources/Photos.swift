import AppKit
import ImageIO
import UniformTypeIdentifiers

// Notes with several pictures: reading them from a drag or the clipboard, and showing them all at the top of the note.

/// A picture that was dropped or pasted, ready to store (see `pictureData(from:)`).
struct IncomingPicture {
    var data: Data
    var isScreenshot = false
}

/// Every picture in a drag or on the clipboard, in order. Only call this on drop or paste (it decodes them).
func pictures(from pasteboard: NSPasteboard) -> [IncomingPicture] {
    guard hasPicture(pasteboard) else { return [] }
    let files = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).filter(isPictureFile)
    let fromFiles = files.compactMap { file -> IncomingPicture? in
        guard let type = UTType(filenameExtension: file.pathExtension), let image = NSImage(contentsOf: file) else { return nil }
        // SVG drawings: drawn sharp at a good size (they're tiny at their own size).
        if type.conforms(to: .svg) { return SVG.rasterize(image).map { IncomingPicture(data: $0) } }
        return pictureData(from: image, keepPNG: type.conforms(to: .png) || type.conforms(to: .gif))
            .map { IncomingPicture(data: $0, isScreenshot: Screenshots.isScreenshot(file)) }
    }
    if !fromFiles.isEmpty { return fromFiles }

    // Copied pictures: one per item when several were copied together.
    let items = (pasteboard.pasteboardItems ?? []).compactMap { $0.data(forType: .png) ?? $0.data(forType: .tiff) }
    let keepPNG = pasteboard.types?.contains(.png) == true
    if items.count > 1 {
        return items.compactMap { raw in
            NSImage(data: raw).flatMap { pictureData(from: $0, keepPNG: keepPNG) }
                .map { IncomingPicture(data: $0, isScreenshot: Screenshots.isScreenshot(raw)) }
        }
    }
    guard let image = NSImage(pasteboard: pasteboard), let data = pictureData(from: image, keepPNG: keepPNG) else { return [] }
    return [IncomingPicture(data: data, isScreenshot: items.first.map { Screenshots.isScreenshot($0) } ?? false)]
}

func isPictureFile(_ file: URL) -> Bool {
    UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true
}

/// Telling screenshots from other pictures.
enum Screenshots {
    static func isScreenshot(_ file: URL) -> Bool {
        // The little thumbnail that floats in the corner after ⇧⌘4 is dragged from a folder of its own.
        if file.path.contains("screencaptureui") { return true }
        // macOS marks the screenshots it saves, whatever they're called and in any language.
        if getxattr(file.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0 { return true }
        let name = file.lastPathComponent.lowercased()
        if ["screenshot", "screen shot", "cleanshot"].contains(where: name.hasPrefix) { return true }
        return CGImageSourceCreateWithURL(file as CFURL, nil).map(isMarked) ?? false
    }

    static func isScreenshot(_ data: Data) -> Bool {
        CGImageSourceCreateWithData(data as CFData, nil).map(isMarked) ?? false
    }

    /// macOS also writes "Screenshot" into the picture itself.
    private static func isMarked(_ source: CGImageSource) -> Bool {
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let exif = props?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        return exif?[kCGImagePropertyExifUserComment] as? String == "Screenshot"
    }
}

extension Note {
    /// The pictures at the top of the note, first one first. The first is `image`; the rest are kept in
    /// `embed.images`, where posts already keep theirs, so the phone and the clean-up know about them.
    var photos: [String] {
        get {
            var seen = Set<String>()
            return ((image.map { [$0] } ?? []) + (embed?.images ?? [])).filter { seen.insert($0).inserted }
        }
        set {
            image = newValue.first
            if image == nil { isScreenshot = false }
            let rest = Array(newValue.dropFirst())
            if var post = embed {
                post.images = rest
                embed = post.kind == Embed.photos && rest.isEmpty ? nil : post
            } else if !rest.isEmpty {
                embed = Embed(kind: Embed.photos, images: rest)
            }
        }
    }

    /// A picture note (not an essay, recipe, film or video that happens to have a picture):
    /// more pictures join the first one instead of going into the caption.
    var takesMorePhotos: Bool {
        guard image != nil, media == nil, !playsVideo, case .picture = cardLook else { return false }
        return true
    }

    /// Whether the sticky shows its pictures side by side.
    var showsPhotoGrid: Bool { media == nil && !playsVideo && embed?.kind != "substack" && photos.count > 1 }
}

/// Lays pictures out in rows, each at its own shape, nothing cropped. `aspects` are width ÷ height.
enum PhotoGrid {
    static let gap: CGFloat = 4

    private static func rows(_ aspects: [CGFloat], _ count: Int) -> [[CGFloat]] {
        // As even as possible, with the fuller rows last (so the first pictures are the bigger ones).
        let short = aspects.count / count, fuller = aspects.count % count
        var out: [[CGFloat]] = [], next = 0
        for row in 0..<count {
            let size = short + (row >= count - fuller ? 1 : 0)
            out.append(Array(aspects[next..<next + size]))
            next += size
        }
        return out
    }

    private static func height(_ row: [CGFloat], width: CGFloat) -> CGFloat {
        max(1, (width - gap * CGFloat(row.count - 1)) / row.reduce(0, +))
    }

    private static func height(_ rows: [[CGFloat]], width: CGFloat) -> CGFloat {
        rows.reduce(0) { $0 + height($1, width: width) } + gap * CGFloat(rows.count - 1)
    }

    /// How tall the pictures like to be at this width: the arrangement closest to a comfortable shape.
    static func height(for aspects: [CGFloat], width: CGFloat) -> CGFloat {
        guard !aspects.isEmpty else { return 0 }
        return (1...aspects.count).map { height(rows(aspects, $0), width: width) }
            .min { abs($0 - width * 0.85) < abs($1 - width * 0.85) } ?? 0
    }

    /// Where each picture goes inside `size` (top-left origin): the arrangement that shows them biggest.
    static func frames(for aspects: [CGFloat], in size: NSSize) -> [NSRect] {
        guard !aspects.isEmpty, size.width > 1, size.height > 1 else { return aspects.map { _ in .zero } }
        let choices = (1...aspects.count).map { count -> (rows: [[CGFloat]], tall: CGFloat, scale: CGFloat) in
            let arranged = rows(aspects, count), tall = height(arranged, width: size.width)
            return (arranged, tall, min(1, size.height / tall))
        }
        guard let best = choices.max(by: { $0.tall * $0.scale * $0.scale < $1.tall * $1.scale * $1.scale }) else { return [] }
        let left = (size.width - size.width * best.scale) / 2
        var y = (size.height - best.tall * best.scale) / 2
        var frames: [NSRect] = []
        for row in best.rows {
            let tall = height(row, width: size.width) * best.scale
            var x = left
            for aspect in row {
                frames.append(NSRect(x: x, y: y, width: tall * aspect, height: tall))
                x += tall * aspect + gap * best.scale
            }
            y += tall + gap * best.scale
        }
        return frames
    }
}

/// The pictures of a note with more than one, all in view at the top of the sticky.
final class PhotoGridView: NSView {
    private let store: Store
    var files: [String] { didSet { if files != oldValue { needsDisplay = true } } }
    /// Right-click on one of the pictures.
    var menuProvider: ((String) -> NSMenu?)?

    init(store: Store, files: [String]) {
        self.store = store
        self.files = files
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override var mouseDownCanMoveWindow: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    private var aspects: [CGFloat] {
        files.map { file in
            guard let size = store.pictureSize(file), size.width > 0, size.height > 0 else { return 1 }
            return min(max(size.width / size.height, 0.2), 5)
        }
    }

    func wantedHeight(width: CGFloat) -> CGFloat { PhotoGrid.height(for: aspects, width: width) }

    /// Where each picture is drawn (the grid counts from the top, this view from the bottom).
    private var places: [NSRect] {
        PhotoGrid.frames(for: aspects, in: bounds.size).map { NSRect(x: $0.minX, y: bounds.height - $0.maxY, width: $0.width, height: $0.height) }
    }

    func file(at point: NSPoint) -> String? {
        zip(files, places).first { $1.contains(point) }?.0
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        (file(at: convert(event.locationInWindow, from: nil)) ?? files.first).flatMap { menuProvider?($0) }
    }

    override func draw(_ dirtyRect: NSRect) {
        for (file, frame) in zip(files, places) where frame.width > 1 {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: frame, xRadius: 5, yRadius: 5).addClip()
            if let image = store.readyImage(file) {
                // Very long or wide pictures keep their shape inside their place.
                let scale = min(frame.width / image.size.width, frame.height / image.size.height)
                let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: NSRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                           hints: [.interpolation: NSImageInterpolation.high.rawValue])
            } else {
                NSColor.labelColor.withAlphaComponent(0.06).setFill()
                frame.fill()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}
