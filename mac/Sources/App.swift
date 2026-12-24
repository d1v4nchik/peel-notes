import AppKit
import Carbon.HIToolbox
import ServiceManagement

// MARK: - Global shortcuts (⌃⌥ + a letter), no permissions needed

final class HotKeys {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var installed = false
    private var references: [EventHotKeyRef?] = []

    func register(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        if !HotKeys.installed {
            HotKeys.installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hotKey = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
                let id = hotKey.id
                DispatchQueue.main.async { HotKeys.handlers[id]?() }
                return noErr
            }, 1, &spec, nil, nil)
        }
        let id = UInt32(HotKeys.handlers.count + 1)
        HotKeys.handlers[id] = action
        var reference: EventHotKeyRef?
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: OSType(0x5045_454C), id: id),
                            GetApplicationEventTarget(), 0, &reference)
        references.append(reference)
    }
}

func statusIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        let r = NSRect(x: 3, y: 2.5, width: 12, height: 13)
        let fold: CGFloat = 4.5
        let rad: CGFloat = 2.5
        let sheet = NSBezierPath()
        sheet.move(to: NSPoint(x: r.minX + rad, y: r.maxY))
        sheet.line(to: NSPoint(x: r.maxX - rad, y: r.maxY))
        sheet.appendArc(withCenter: NSPoint(x: r.maxX - rad, y: r.maxY - rad), radius: rad, startAngle: 90, endAngle: 0, clockwise: true)
        sheet.line(to: NSPoint(x: r.maxX, y: r.minY + fold))
        sheet.line(to: NSPoint(x: r.maxX - fold, y: r.minY))
        sheet.line(to: NSPoint(x: r.minX + rad, y: r.minY))
        sheet.appendArc(withCenter: NSPoint(x: r.minX + rad, y: r.minY + rad), radius: rad, startAngle: 270, endAngle: 180, clockwise: true)
        sheet.line(to: NSPoint(x: r.minX, y: r.maxY - rad))
        sheet.appendArc(withCenter: NSPoint(x: r.minX + rad, y: r.maxY - rad), radius: rad, startAngle: 180, endAngle: 90, clockwise: true)
        sheet.close()
        sheet.lineWidth = 1.4
        sheet.lineJoinStyle = .round
        NSColor.black.setStroke()
        sheet.stroke()

        let curl = NSBezierPath()
        curl.move(to: NSPoint(x: r.maxX - fold, y: r.minY))
        curl.line(to: NSPoint(x: r.maxX - fold, y: r.minY + fold))
        curl.line(to: NSPoint(x: r.maxX, y: r.minY + fold))
        curl.lineWidth = 1.2
        curl.lineJoinStyle = .round
        curl.stroke()

        let lines = NSBezierPath()
        lines.move(to: NSPoint(x: r.minX + 3, y: r.maxY - 4))
        lines.line(to: NSPoint(x: r.maxX - 3, y: r.maxY - 4))
        lines.move(to: NSPoint(x: r.minX + 3, y: r.maxY - 7))
        lines.line(to: NSPoint(x: r.maxX - 5, y: r.maxY - 7))
        lines.lineWidth = 1.2
        lines.lineCapStyle = .round
        lines.stroke()
        return true
    }
    image.isTemplate = true
    return image
}

// MARK: - "Add to Peel" from any app (Services)

final class ServiceProvider: NSObject {
    private unowned let app: AppDelegate
    init(app: AppDelegate) { self.app = app }

    /// Called by macOS when you pick Services › Add to Peel on a selection, picture or image file.
    @objc func addToPeel(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        if !app.clipper.addFromService(pasteboard) {
            error.pointee = "Peel couldn't read that." as NSString
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let version = 3

    let store: Store
    let settings = Settings.shared
    let testDirectory: String?
    let toast = ToastController()

    private(set) var windows: NoteWindows!
    private(set) var corner: CornerController!
    private(set) var pad: PadController!
    private(set) var clipper: Clipper!
    private(set) lazy var settingsWindow = SettingsWindowController(app: self)
    private(set) lazy var library = LibraryWindowController(app: self)
    private(set) lazy var phoneSync = PhoneSync(app: self, defaults: settings.storage)
    var syncTestDirectory: String?
    private var statusItem: NSStatusItem?
    private let hotKeys = HotKeys()
    private var clickWatcher: Any?

    init(store: Store, testDirectory: String?) {
        self.store = store
        self.testDirectory = testDirectory
        super.init()
    }

    /// Closing or tossing the last note (or the library) never quits Peel; only Quit Peel does.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// peel://share — something picked from the Share menu (the extension leaves it on Peel's own pasteboard).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "peel" && url.host == "library" {
            library.show(shelf: Shelf(rawValue: url.lastPathComponent))
        }
        for url in urls where url.scheme == "peel" && url.host == "share" {
            let board = NSPasteboard(name: NSPasteboard.Name("local.peel.share"))
            // Several pictures shared at once: one note with all of them.
            if (board.pasteboardItems?.count ?? 0) > 1,
               let images = board.readObjects(forClasses: [NSImage.self]) as? [NSImage], images.count > 1 {
                clipper.addPictures(images.compactMap { pictureData(from: $0).map { IncomingPicture(data: $0) } })
                toast.show("added \(images.count) pictures to peel ♡")
            } else if !clipper.addFromService(board) { toast.show("Peel couldn't read that") }
            board.clearContents()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A stickies app often has no window showing: macOS must never close it for being "idle".
        ProcessInfo.processInfo.automaticTerminationSupportEnabled = false
        ProcessInfo.processInfo.disableAutomaticTermination("Peel keeps your notes on screen")
        ProcessInfo.processInfo.disableSuddenTermination()
        windows = NoteWindows(app: self)
        clipper = Clipper(app: self)
        corner = CornerController(app: self)
        pad = PadController(app: self)

        prepareTagLibrary()

        if let testDirectory {
            SelfTest(app: self, directory: testDirectory).run()
            return
        }
        if syncTestDirectory != nil {
            // Protocol test: just the sync server, saying Pair by itself.
            phoneSync.autoAccept = true
            phoneSync.onReady = { port in print("PEEL SYNC PORT \(port)"); fflush(stdout) }
            phoneSync.setEnabled(true)
            phoneSync.beginPairing()
            return
        }
        _ = phoneSync   // starts listening if phone sync is switched on

        store.sweepOrphanImages()
        // Book and film covers that went missing are fetched again in the background.
        CoverRepair.run(store)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = statusIcon()
        item.button?.toolTip = "Peel"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        let chord = controlKey | optionKey
        // "Add to Peel" in other apps' right-click › Services menu.
        NSApp.servicesProvider = ServiceProvider(app: self)
        NSUpdateDynamicServices()

        // Clicking anywhere outside Peel hands the keyboard back to what you clicked.
        clickWatcher = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.windows.releaseKeyboard()
            if NSApp.isActive, NSApp.keyWindow == nil || NSApp.keyWindow is KeyPanel { NSApp.deactivate() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.windows.releaseKeyboard()
        }

        hotKeys.register(keyCode: kVK_ANSI_N, modifiers: chord) { [weak self] in self?.newNote() }
        hotKeys.register(keyCode: kVK_ANSI_V, modifiers: chord) { [weak self] in self?.clipper.newFromClipboard() }
        hotKeys.register(keyCode: kVK_ANSI_C, modifiers: chord) { [weak self] in self?.clipper.clipPage() }
        hotKeys.register(keyCode: kVK_ANSI_S, modifiers: chord) { [weak self] in self?.clipper.screenshot() }

        for note in store.notes where note.isOpen {
            windows.show(note, focus: false)
        }

        let firstRun = store.notes.isEmpty && !settings.welcomed
        if firstRun {
            settings.welcomed = true
            settings.seenVersion = AppDelegate.version
            showGuide("""
            hi, i'm peel ♡
            ☐ poke the \(settings.corner.spoken) corner, then click or drag the little pad to pull out a note
            ☐ the ♡ bubble next to it opens your **saved notes**
            ☐ 📌 keeps a note on top of everything
            ☐ ⌃⌥C clips the web page you're on · ⌃⌥S snaps a screenshot
            ☐ ==save ♡== keeps a note, toss lets it go
            """)
        } else if settings.seenVersion < AppDelegate.version {
            settings.seenVersion = AppDelegate.version
            showGuide("""
            what's new in peel ✨
            ☑ round checkboxes that tick with a little ✓
            ☐ **themes**: Sticky, Liquid Glass or Midnight (🎨 on a note, or Customize Peel)
            ☐ **tags** are coloured chips you can rename, recolour or delete (tap a chip)
            ☐ lists line up neatly · Tab / ⇧Tab to indent
            ☐ the ⬆︎ button sends a note to ==Google Docs==, Pages, Word or PDF, looking just like this
            ☐ in the ♡ pad, pick a tag and ⬆︎ sends all those notes at once
            """)
        }
    }

    private func showGuide(_ text: String) {
        var note = Note(text: text, color: .blush, pinned: true)
        note.tags = []
        addNote(note, size: NSSize(width: 330, height: 330), focus: false)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if testDirectory == nil { store.saveNow() }
    }

    // MARK: Things you can do

    /// The colour the next note will be (and, with surprise colours on, lines up a different one after it).
    func nextColor() -> NoteColor {
        let color = settings.lastColor
        if settings.surpriseColors, let next = NoteColor.allCases.filter({ $0 != color }).randomElement() {
            settings.lastColor = next   // the corner pad shows what's coming next
        }
        return color
    }

    /// Puts a prepared note on screen.
    @discardableResult
    func addNote(_ draft: Note, size: NSSize? = nil, at origin: NSPoint? = nil, focus: Bool = true, animated: Bool = true) -> NoteController {
        var note = draft
        let size = size ?? NoteController.defaultSize
        note.frame = NSRect(origin: origin ?? windows.defaultOrigin(for: size), size: size)
        note.isOpen = true
        store.insert(note)
        return windows.show(note, focus: focus, animated: animated)
    }

    @discardableResult
    func newNote(color: NoteColor? = nil, at origin: NSPoint? = nil, focus: Bool = true, animated: Bool = true) -> NoteController {
        if let color { settings.lastColor = color }
        return addNote(Note(color: nextColor(), pinned: settings.pinNewNotes), at: origin, focus: focus, animated: animated)
    }

    func openNote(_ id: UUID) {
        guard let note = store.note(id) else { return }
        windows.show(note, focus: true)
    }

    /// From the saved list: open the note and flip whether it stays on top.
    func togglePinFromList(_ id: UUID) {
        guard let note = store.note(id) else { return }
        let pin = !(note.isOpen && note.pinned)
        store.update(id) { $0.pinned = pin }
        let controller = windows.show(store.note(id) ?? note, focus: false)
        controller.setPinned(pin)
        controller.focus()
    }

    /// Changes a note's colour, whether or not it's on screen.
    func setColour(_ id: UUID, _ colour: NoteColor) {
        if let controller = windows.controller(for: id) { controller.setColor(colour) } else { store.update(id, touch: true) { $0.color = colour } }
    }

    func pinAllOnTop() {
        for note in store.open where !note.pinned {
            windows.controller(for: note.id)?.setPinned(true)
        }
        windows.bringAllToFront()
    }

    /// Hide a saved note's sticky; the note itself stays in the saved list.
    func putAway(_ id: UUID) {
        windows.close(id)
        store.update(id) { $0.isOpen = false }
    }

    func tossNote(_ id: UUID) {
        guard let note = store.note(id) else { return }
        windows.close(id)
        store.toss(id)
        if !note.isBlank {
            toast.show("note tossed", actionTitle: "undo") { [weak self] in self?.undoToss() }
        }
    }

    func undoToss() {
        guard let note = store.restoreLastTossed() else { return }
        windows.show(note, focus: true)
    }

    func togglePad() { pad.toggle() }

    /// Opens the saved-notes pad filtered to one tag.
    func showPad(tag: String?) { pad.open(tag: tag) }

    func showSettings(tab: SettingsTab? = nil) {
        pad.close()
        settingsWindow.show(tab: tab)
    }

    /// The phone changed some notes: open stickies pick up the changes, new ones pop up, deleted ones go.
    func syncApplied(changed: Set<UUID>, removed: Set<UUID>) {
        for id in removed { windows.close(id) }
        for id in changed {
            guard let note = store.note(id) else { continue }
            if let controller = windows.controller(for: id) {
                controller.reloadFromStore()
            } else if note.isOpen, !Stealth {
                windows.show(note, focus: false)
            }
        }
    }

    // MARK: Tags

    /// Every tag you could pick: the suggestions, ones you made, and any already on a note.
    /// Makes sure every tag in use is in the library (and starts you off with a few nice ones).
    func prepareTagLibrary() {
        var library = settings.tagLibrary

        // Older tags kept their emoji inside the name ("⭐️ important"): move it to its own spot.
        for (index, info) in library.enumerated() where info.emoji == nil {
            let parts = Tags.split(info.name)
            guard let emoji = parts.emoji, !library.contains(where: { $0.name == parts.name }) else { continue }
            store.renameTag(info.name, to: parts.name)
            library[index] = TagInfo(name: parts.name, hue: info.hue, emoji: emoji)
        }

        var names = Set(library.map(\.name))
        var wanted: [(String?, String)] = []
        if !settings.tagsSeeded {
            settings.tagsSeeded = true
            wanted += Tags.suggested.map { ($0.0, $0.1) } + settings.customTags.map { let p = Tags.split($0); return (p.emoji, p.name) }
        }
        for tag in store.notes.flatMap(\.tags) where !AutoTag.all.contains(tag) {
            let parts = Tags.split(tag)
            if parts.emoji != nil, !names.contains(tag) { store.renameTag(tag, to: parts.name) }
            wanted.append((parts.emoji, parts.name))
        }
        for (emoji, name) in wanted where names.insert(name).inserted {
            library.append(TagInfo(name: name, hue: Tags.defaultHue(name), emoji: emoji))
        }
        if library != settings.tagLibrary { settings.tagLibrary = library }
    }

    @discardableResult
    func createTag(_ raw: String, emoji: String? = nil) -> String {
        let parts = Tags.split(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        let name = parts.name
        guard !name.isEmpty else { return name }
        if let existing = settings.tagLibrary.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return existing.name
        }
        let picked = emoji ?? parts.emoji ?? Tags.suggestedEmoji(for: name, limit: 1).first
        settings.tagLibrary.append(TagInfo(name: name, hue: Tags.defaultHue(name), emoji: picked))
        return name
    }

    func setTagEmoji(_ name: String, emoji: String?) {
        settings.tagLibrary = settings.tagLibrary.map { $0.name == name ? TagInfo(name: name, hue: $0.hue, emoji: emoji) : $0 }
    }

    func renameTag(_ old: String, to new: String) {
        // An emoji typed in front of the new name becomes the tag's emoji.
        let parts = Tags.split(new.trimmingCharacters(in: .whitespacesAndNewlines))
        if let emoji = parts.emoji { setTagEmoji(old, emoji: emoji) }
        let name = parts.name
        guard !name.isEmpty, name != old, settings.tagInfo(name) == nil else { return }
        store.renameTag(old, to: name)
        settings.tagLibrary = settings.tagLibrary.map { $0.name == old ? TagInfo(name: name, hue: $0.hue, emoji: $0.emoji) : $0 }
        if pad.model.tag == old { pad.model.tag = name }
    }

    func recolorTag(_ name: String, hue: Int) {
        settings.tagLibrary = settings.tagLibrary.map { $0.name == name ? TagInfo(name: name, hue: hue, emoji: $0.emoji) : $0 }
    }

    func deleteTag(_ name: String) {
        store.removeTag(name)
        settings.tagLibrary.removeAll { $0.name == name }
        if pad.model.tag == name { pad.model.tag = nil }
    }

    func tagActions(for noteID: UUID?) -> TagActions {
        TagActions(
            toggle: { [weak self] tag in
                guard let self, let noteID else { return }
                if let controller = self.windows.controller(for: noteID) {
                    controller.toggleTag(tag)
                } else {
                    self.store.update(noteID) { note in
                        if let i = note.tags.firstIndex(of: tag) { note.tags.remove(at: i) } else { note.tags.append(tag) }
                    }
                }
            },
            create: { [weak self] name in self?.createTag(name) ?? name },
            rename: { [weak self] old, new in self?.renameTag(old, to: new) },
            recolor: { [weak self] name, hue in self?.recolorTag(name, hue: hue) },
            setEmoji: { [weak self] name, emoji in self?.setTagEmoji(name, emoji: emoji) },
            delete: { [weak self] name in self?.deleteTag(name) }
        )
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for item in buildMenu().items {
            item.menu?.removeItem(item)
            menu.addItem(item)
        }
    }

    func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        // Shown the Mac's way, lined up on the right (the hot keys themselves work everywhere).
        func shortcut(_ key: String, _ item: NSMenuItem) -> NSMenuItem {
            item.keyEquivalent = key
            item.keyEquivalentModifierMask = [.control, .option]
            return item
        }

        menu.addItem(shortcut("n", ActionItem("New Note") { [weak self] in self?.newNote() }))
        let colors = NSMenuItem(title: "New Note In", action: nil, keyEquivalent: "")
        colors.submenu = NSMenu()
        for color in NoteColor.allCases {
            colors.submenu?.addItem(ActionItem(color.label, image: swatch(color)) { [weak self] in self?.newNote(color: color) })
        }
        menu.addItem(colors)
        menu.addItem(shortcut("v", ActionItem("New Note from Clipboard") { [weak self] in self?.clipper.newFromClipboard() }))
        menu.addItem(shortcut("c", ActionItem("Clip Web Page") { [weak self] in self?.clipper.clipPage() }))
        menu.addItem(shortcut("s", ActionItem("Screenshot onto a Note") { [weak self] in self?.clipper.screenshot() }))
        menu.addItem(.separator())
        menu.addItem(ActionItem("Open Peel Library…") { [weak self] in self?.library.show() })

        let saved = store.saved
        let savedItem = NSMenuItem(title: "Saved Notes", action: nil, keyEquivalent: "")
        savedItem.submenu = NSMenu()
        savedItem.submenu?.autoenablesItems = false
        if saved.isEmpty {
            savedItem.submenu?.addItem(ActionItem("Nothing saved yet", enabled: false) {})
        }
        for note in saved.prefix(20) {
            let title = note.title.count > 42 ? String(note.title.prefix(42)) + "…" : note.title
            savedItem.submenu?.addItem(ActionItem(title, image: swatch(note.color)) { [weak self] in self?.openNote(note.id) })
        }
        if saved.count > 20 {
            savedItem.submenu?.addItem(.separator())
            savedItem.submenu?.addItem(ActionItem("Show All \(saved.count)…") { [weak self] in self?.pad.open() })
        }
        menu.addItem(savedItem)
        menu.addItem(ActionItem("Show Saved Notes Pad") { [weak self] in self?.pad.open() })
        menu.addItem(ActionItem("Bring Notes to Front", enabled: !store.open.isEmpty) { [weak self] in
            self?.windows.bringAllToFront()
        })
        menu.addItem(ActionItem("Fold All Notes", enabled: windows.anyExpanded) { [weak self] in self?.windows.setAllCollapsed(true) })
        menu.addItem(ActionItem("Unfold All Notes", enabled: windows.anyCollapsed) { [weak self] in self?.windows.setAllCollapsed(false) })
        menu.addItem(ActionItem("Pin All Notes on Top", enabled: store.open.contains { !$0.pinned }) { [weak self] in
            self?.pinAllOnTop()
        })
        menu.addItem(ActionItem("Bring Back Tossed Note", enabled: store.lastTossed != nil) { [weak self] in
            self?.undoToss()
        })
        menu.addItem(.separator())

        let cornerItem = NSMenuItem(title: "Corner", action: nil, keyEquivalent: "")
        cornerItem.submenu = NSMenu()
        for corner in ScreenCorner.allCases {
            let title = corner.systemActionInUse ? "\(corner.title)  (macOS uses this one too)" : corner.title
            cornerItem.submenu?.addItem(ActionItem(title, checked: corner == settings.corner) { [weak self] in
                self?.settings.corner = corner
            })
        }
        menu.addItem(cornerItem)
        menu.addItem(ActionItem("Customize Peel…") { [weak self] in self?.showSettings() })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Quit Peel") { NSApp.terminate(nil) })
        return menu
    }

    var isLoginEnabled: Bool { SMAppService.mainApp.status == .enabled }

    func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login setting"
            alert.informativeText = "Move Peel into your Applications folder and try again.\n\n\(error.localizedDescription)"
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}
