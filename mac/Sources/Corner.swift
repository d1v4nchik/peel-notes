import AppKit

/// The little pad of paper tucked into a screen corner.
/// Idle it's a tiny tab; under the pointer it grows into a sticky you can click or pull out,
/// with a heart bubble beside it for saved notes.
final class PeelView: NSView {
    enum Target { case peel, saved }

    static let idleSide: CGFloat = 20
    static let fullSide: CGFloat = 76
    static let idleSize = NSSize(width: 28, height: 28)
    static let fullSize = NSSize(width: 134, height: 92)

    var corner: ScreenCorner = .bottomRight { didSet { needsDisplay = true } }
    var color: NoteColor = .butter { didSet { needsDisplay = true } }
    var progress: CGFloat = 0 { didSet { needsDisplay = true } }
    var padOpen = false { didSet { needsDisplay = true } }

    var onClickNew: (() -> Void)?
    var onClickSaved: (() -> Void)?
    var onPullBegan: ((NSPoint) -> Void)?
    var onPullMoved: ((NSPoint) -> Void)?
    var onPullEnded: ((NSPoint) -> Void)?
    var onMenu: ((NSEvent) -> Void)?
    var onDragEntered: (() -> Void)?
    var onDrop: ((NSPasteboard) -> Bool)?
    private var dropTargeted = false { didSet { needsDisplay = true } }

    /// Drop links, text or pictures on the pad to clip them.
    func acceptDrops() {
        registerForDraggedTypes([.URL, .string, .tiff, .png, .fileURL])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dropTargeted = true
        onDragEntered?()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { dropTargeted = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { dropTargeted = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropTargeted = false
        return onDrop?(sender.draggingPasteboard) ?? false
    }

    private var downTarget: Target?
    private var downPoint = NSPoint.zero
    private var pulling = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // Everything is laid out as if the corner were the origin, then mirrored into place.
    private var side: CGFloat { Self.idleSide + (Self.fullSide - Self.idleSide) * progress }
    private var bubbleCenter: NSPoint { NSPoint(x: side + 10 + 17, y: 24) }

    private func place(_ p: NSPoint) -> NSPoint {
        NSPoint(x: corner.isRight ? bounds.width - p.x : p.x, y: corner.isTop ? bounds.height - p.y : p.y)
    }

    private func place(_ r: NSRect) -> NSRect {
        NSRect(x: corner.isRight ? bounds.width - r.maxX : r.minX,
               y: corner.isTop ? bounds.height - r.maxY : r.minY,
               width: r.width, height: r.height)
    }

    private func target(at viewPoint: NSPoint) -> Target? {
        let p = place(viewPoint)   // mirroring is its own inverse
        if p.x <= side + 3 && p.y <= side + 3 { return .peel }
        if progress > 0.5 && hypot(p.x - bubbleCenter.x, p.y - bubbleCenter.y) <= 20 { return .saved }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = progress
        let s = side

        // The sticky, hanging off the corner.
        let radius = 7 + 11 * p
        let sheet = NSBezierPath(roundedRect: place(NSRect(x: -18, y: -18, width: s + 18, height: s + 18)),
                                 xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
        shadow.shadowBlurRadius = 3 + 7 * p
        shadow.shadowOffset = .zero
        shadow.set()
        let palette = Palette(color: color)
        let fill: NSColor = palette.theme == .glass ? color.paper.withAlphaComponent(0.82) : palette.swatchFill
        fill.setFill()
        sheet.fill()
        NSGraphicsContext.restoreGraphicsState()
        (dropTargeted ? NoteColor.heart : palette.swatchEdge).setStroke()
        sheet.lineWidth = dropTargeted ? 3 : 1.5
        sheet.stroke()

        // Plus sign.
        let c = place(NSPoint(x: s * 0.44, y: s * 0.44))
        let arm = 4 + 5.5 * p
        let plus = NSBezierPath()
        plus.move(to: NSPoint(x: c.x - arm, y: c.y))
        plus.line(to: NSPoint(x: c.x + arm, y: c.y))
        plus.move(to: NSPoint(x: c.x, y: c.y - arm))
        plus.line(to: NSPoint(x: c.x, y: c.y + arm))
        plus.lineWidth = 2 + 0.7 * p
        plus.lineCapStyle = .round
        (palette.isDark ? palette.swatchEdge : NoteColor.ink).withAlphaComponent(0.45 + 0.4 * p).setStroke()
        plus.stroke()

        // Saved-notes bubble.
        guard p > 0.02 else { return }
        let center = place(bubbleCenter)
        let r = 17 * (0.6 + 0.4 * p)
        let bubble = NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        NSGraphicsContext.saveGraphicsState()
        let bubbleShadow = NSShadow()
        bubbleShadow.shadowColor = NSColor.black.withAlphaComponent(0.22 * p)
        bubbleShadow.shadowBlurRadius = 5
        bubbleShadow.shadowOffset = NSSize(width: 0, height: -1)
        bubbleShadow.set()
        (padOpen ? NoteColor.heart : NSColor.white).withAlphaComponent(p).setFill()
        bubble.fill()
        NSGraphicsContext.restoreGraphicsState()

        if let heart = symbol("heart.fill", size: 14, weight: .bold, color: padOpen ? .white : NoteColor.heart) {
            let size = heart.size
            heart.draw(in: NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2 - 0.5,
                                  width: size.width, height: size.height),
                       from: .zero, operation: .sourceOver, fraction: p)
        }
    }

    override func mouseDown(with event: NSEvent) {
        downTarget = target(at: convert(event.locationInWindow, from: nil))
        downPoint = NSEvent.mouseLocation
        pulling = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard downTarget == .peel else { return }
        let mouse = NSEvent.mouseLocation
        if !pulling, hypot(mouse.x - downPoint.x, mouse.y - downPoint.y) > 8 {
            pulling = true
            onPullBegan?(mouse)
        }
        if pulling { onPullMoved?(mouse) }
    }

    override func mouseUp(with event: NSEvent) {
        let upTarget = target(at: convert(event.locationInWindow, from: nil))
        if pulling {
            onPullEnded?(NSEvent.mouseLocation)
        } else if downTarget == .peel, upTarget == .peel {
            onClickNew?()
        } else if downTarget == .saved, upTarget == .saved {
            onClickSaved?()
        }
        downTarget = nil
        pulling = false
    }

    override func rightMouseDown(with event: NSEvent) { onMenu?(event) }
}

final class CornerController {
    let panel: NSPanel
    let view = PeelView()

    private unowned let app: AppDelegate
    private var screen: NSScreen
    private var watch: Timer?
    private var animation: Timer?
    private var target: CGFloat = 0
    private(set) var expanded = false
    private var pulled: NoteController?

    init(app: AppDelegate) {
        self.app = app
        screen = NSScreen.main ?? NSScreen.screens[0]
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: PeelView.idleSize),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = view
        if Stealth { panel.alphaValue = 0 }

        view.onClickNew = { [unowned self] in
            self.app.newNote()
            self.collapse()
        }
        view.onClickSaved = { [unowned self] in self.app.togglePad() }
        view.acceptDrops()
        view.onDragEntered = { [unowned self] in self.expand() }
        view.onDrop = { [unowned self] pasteboard in
            let handled = self.app.clipper.handleDrop(pasteboard)
            self.collapse()
            return handled
        }
        view.onMenu = { [unowned self] event in
            NSMenu.popUpContextMenu(self.app.buildMenu(), with: event, for: self.view)
        }
        view.onPullBegan = { [unowned self] mouse in
            self.pulled = self.app.newNote(at: self.pullOrigin(mouse), focus: false, animated: false)
        }
        // (the pad shows the colour of the *next* note, which newNote may just have changed)
        view.onPullMoved = { [unowned self] mouse in
            self.pulled?.panel.setFrameOrigin(self.pullOrigin(mouse))
        }
        view.onPullEnded = { [unowned self] _ in
            self.pulled?.settle()
            self.pulled?.focus()
            self.pulled = nil
            self.collapse()
        }

        NotificationCenter.default.addObserver(forName: Settings.changed, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }

        refresh()
        if !Stealth {
            let timer = Timer(timeInterval: 1.0 / 15, repeats: true) { [weak self] _ in self?.tick() }
            timer.tolerance = 0.02
            RunLoop.main.add(timer, forMode: .common)
            watch = timer
        }
    }

    /// While you drag, the new note hangs from the pointer by its top edge.
    private func pullOrigin(_ mouse: NSPoint) -> NSPoint {
        let size = NoteController.defaultSize
        return NSPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height + 15)
    }

    private func frame(_ size: NSSize) -> NSRect {
        let corner = app.settings.corner
        let anchor = corner.anchor(on: screen)
        return NSRect(x: corner.isRight ? anchor.x - size.width : anchor.x,
                      y: corner.isTop ? anchor.y - size.height : anchor.y,
                      width: size.width, height: size.height)
    }

    func refresh() {
        if !NSScreen.screens.contains(screen) { screen = NSScreen.main ?? NSScreen.screens[0] }
        view.corner = app.settings.corner
        view.color = app.settings.lastColor
        view.padOpen = app.pad?.isOpen ?? false
        if expanded {
            panel.setFrame(frame(PeelView.fullSize), display: true)
        } else {
            layoutIdle()
        }
    }

    private func layoutIdle() {
        panel.setFrame(frame(PeelView.idleSize), display: true)
        if app.settings.showTab {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    func expand() {
        guard !expanded else { return }
        expanded = true
        panel.setFrame(frame(PeelView.fullSize), display: true)
        panel.orderFrontRegardless()
        animate(to: 1)
    }

    func collapse() {
        guard expanded else { return }
        expanded = false
        animate(to: 0)
    }

    /// Jump straight to a state (used by the self test, where nothing animates).
    func setProgressImmediately(_ value: CGFloat) {
        animation?.invalidate()
        expanded = value > 0.5
        panel.setFrame(frame(expanded ? PeelView.fullSize : PeelView.idleSize), display: false)
        view.frame = NSRect(origin: .zero, size: panel.frame.size)
        view.progress = value
    }

    private func animate(to value: CGFloat) {
        target = value
        animation?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let next = self.view.progress + (self.target - self.view.progress) * 0.32
            if abs(self.target - next) < 0.01 {
                self.view.progress = self.target
                timer.invalidate()
                if self.target == 0 { self.layoutIdle() }
            } else {
                self.view.progress = next
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animation = timer
    }

    private var lastDragCount = NSPasteboard(name: .drag).changeCount

    private func tick() {
        guard pulled == nil else { return }
        let mouse = NSEvent.mouseLocation
        let corner = app.settings.corner

        // Something is being dragged (a picture, a link, text) when the drag clipboard changes during a press.
        let dragCount = NSPasteboard(name: .drag).changeCount
        if NSEvent.pressedMouseButtons == 0 { lastDragCount = dragCount }
        let dragging = NSEvent.pressedMouseButtons != 0 && dragCount != lastDragCount

        if !expanded {
            if dragging {
                // Open up as the drag gets near the corner, so it's easy to drop on.
                let anchor = corner.anchor(on: screen)
                if abs(mouse.x - anchor.x) <= 110 && abs(mouse.y - anchor.y) <= 110 { expand() }
                return
            }
            guard NSEvent.pressedMouseButtons == 0 else { return }
            if let here = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame.insetBy(dx: -1, dy: -1), false) }),
               here != screen {
                screen = here
                layoutIdle()
            }
            let anchor = corner.anchor(on: screen)
            let hot = corner.hotPoint(on: screen)
            let onTab = app.settings.showTab && abs(mouse.x - anchor.x) <= 22 && abs(mouse.y - anchor.y) <= 22
            let inCorner = abs(mouse.x - hot.x) <= 4 && abs(mouse.y - hot.y) <= 4
            if onTab || inCorner { expand() }
        } else {
            if app.pad.isOpen || NSEvent.pressedMouseButtons != 0 { return }
            let hot = corner.hotPoint(on: screen)
            let nearCorner = abs(mouse.x - hot.x) <= 44 && abs(mouse.y - hot.y) <= 44
            if !panel.frame.insetBy(dx: -30, dy: -30).contains(mouse) && !nearCorner { collapse() }
        }
    }

    var currentScreen: NSScreen { screen }
}
