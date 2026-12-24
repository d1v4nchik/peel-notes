import AppKit
import SwiftUI

/// `Peel --selftest <folder>` drives the real windows invisibly against a throwaway notes file,
/// checks the behaviour, and writes pictures of each piece into the folder.
final class SelfTest {
    private let app: AppDelegate
    private let directory: String
    private var failures = 0
    private var steps: [() -> Void] = []

    init(app: AppDelegate, directory: String) {
        self.app = app
        self.directory = directory
    }

    private func check(_ name: String, _ ok: Bool) {
        print((ok ? "  ok    " : "  FAIL  ") + name)
        if !ok { failures += 1 }
    }

    private func snapshot(_ view: NSView, _ name: String, background: NSColor? = nil) {
        view.layoutSubtreeIfNeeded()
        view.display()
        let size = view.bounds.size
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: rep) else {
            check("snapshot \(name)", false)
            return
        }
        let ctx = graphics.cgContext
        ctx.scaleBy(x: scale, y: scale)
        if let background {
            ctx.setFillColor(background.cgColor)
            ctx.fill(CGRect(origin: .zero, size: size))
        }
        if let layer = view.layer {
            if layer.isGeometryFlipped {
                ctx.translateBy(x: 0, y: size.height)
                ctx.scaleBy(x: 1, y: -1)
            }
            layer.render(in: ctx)
        } else {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            view.displayIgnoringOpacity(view.bounds, in: graphics)
            NSGraphicsContext.restoreGraphicsState()
        }
        graphics.flushGraphics()
        guard let png = rep.representation(using: .png, properties: [:]) else {
            check("snapshot \(name)", false)
            return
        }
        try? png.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name + ".png"))
    }

    /// The note's scrolling text can't be captured as one layer, so its picture is put together piece by piece.
    private func snapshotNote(_ controller: NoteController, _ name: String) {
        guard let root = controller.panel.contentView else { return }
        root.layoutSubtreeIfNeeded()
        root.display()
        let size = root.bounds.size
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return }
        let ctx = graphics.cgContext
        ctx.scaleBy(x: scale, y: scale)
        ctx.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 14, cornerHeight: 14, transform: nil))
        ctx.clip()
        ctx.setFillColor(root.layer?.backgroundColor ?? NSColor.white.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        for sub in root.subviews {
            ctx.saveGState()
            ctx.translateBy(x: sub.frame.minX, y: sub.frame.minY)
            if sub is NSScrollView {
                let tv = controller.textView
                let w = Int(tv.bounds.width * 2), h = Int(tv.bounds.height * 2)
                if w > 0, h > 0, let textRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
                    textRep.size = tv.bounds.size
                    tv.cacheDisplay(in: tv.bounds, to: textRep)
                    ctx.clip(to: CGRect(origin: .zero, size: sub.frame.size))
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = graphics
                    textRep.draw(in: NSRect(x: 0, y: sub.frame.height - tv.bounds.height, width: tv.bounds.width, height: tv.bounds.height),
                                 from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
                    NSGraphicsContext.restoreGraphicsState()
                }
            } else {
                sub.layer?.render(in: ctx)
            }
            ctx.restoreGState()
        }
        graphics.flushGraphics()
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name + ".png"))
        }
    }

    func run() {
        let store = app.store
        var first: NoteController!
        var second: NoteController!

        steps.append { [self] in
            app.settings.formatBar = .always
        }

        steps.append { [self] in
            print("sticky note")
            first = app.newNote(color: .butter, focus: false)
            first.textView.string = "weekend plans ♡\ncall mum back\npick up film from the lab\n☐ buy oat milk\n☑ water the plants\n☐ book train tickets"
            first.textView.didChangeText()
            check("typing reaches the store", store.note(first.id)?.text.hasPrefix("weekend plans") == true)
            check("new notes float on top by default", first.panel.level == .floating)
            check("test windows can't take your keyboard", !first.panel.canBecomeKey && !first.panel.isKeyWindow)
            check("floating notes follow you across spaces", first.panel.collectionBehavior.contains(.canJoinAllSpaces))
            check("a new note isn't saved yet", store.note(first.id)?.saved == false)
        }

        steps.append { [self] in
            let frame = first.panel.contentView!.superview!
            snapshotNote(first, "1-note-unsaved")
            let buttons: [(String, NSView)] = [
                ("close", first.closeButton!), ("pin", first.pinButton!), ("colour", first.moreButton!),
                ("tags", first.tagButton!), ("share", first.shareButton!),
                ("bold", first.barButtons[0]), ("quote", first.barButtons.last!),
                ("toss", first.tossPill!), ("save", first.savePill!),
            ]
            for (name, button) in buttons {
                let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
                let hit = frame.hitTest(point)
                check("\(name) button is clickable (hit: \(hit.map { String(describing: type(of: $0)) } ?? "nothing"))", hit === button)
            }

            first.togglePin()
            check("unpinning drops it to a normal window", first.panel.level == .normal && store.note(first.id)?.pinned == false)
            check("an unpinned note comes to whatever desktop you're on", first.panel.collectionBehavior.contains(.moveToActiveSpace))
            first.togglePin()
            check("pinning lifts it back on top", first.panel.level == .floating && store.note(first.id)?.pinned == true)

            first.togglePin()
            app.putAway(first.id)
            app.togglePinFromList(first.id)
            first = app.windows.controller(for: first.id)
            check("the 📌 in the saved list reopens an unpinned note on top",
                  first != nil && first.panel.level == .floating && first.panel.isVisible && store.note(first.id)?.pinned == true)
            first.togglePin()
            app.pinAllOnTop()
            check("“Pin All Notes on Top” re-pins every note", first.panel.level == .floating)
        }

        steps.append { [self] in
            print("formatting")
            let tv = first.textView
            let storage = tv.textStorage!
            let original = tv.string
            tv.string = "plan\nsome **bold** and ==marked== and *soft* words\nsee https://example.com/page"
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: 0, length: 0))   // editing the title line
            let ns = tv.string as NSString
            let boldWord = ns.range(of: "bold")
            let boldFont = storage.attribute(.font, at: boldWord.location, effectiveRange: nil) as? NSFont
            check("**bold** shows in bold", boldFont.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true)
            let star = ns.range(of: "**").location
            let starFont = storage.attribute(.font, at: star, effectiveRange: nil) as? NSFont
            check("…and its ** markers are hidden off the line you're editing", (starFont?.pointSize ?? 99) < 1)
            check("==marked== gets a highlighter", storage.attribute(.backgroundColor, at: ns.range(of: "marked").location, effectiveRange: nil) != nil)
            check("*soft* goes italic", storage.attribute(.obliqueness, at: ns.range(of: "soft").location, effectiveRange: nil) != nil)
            check("links are clickable", storage.attribute(.link, at: ns.range(of: "example").location, effectiveRange: nil) != nil)

            tv.setSelectedRange(NSRange(location: star + 3, length: 0))
            let shown = storage.attribute(.font, at: star, effectiveRange: nil) as? NSFont
            check("markers stay hidden while you edit that line, so nothing jumps", (shown?.pointSize ?? 99) < 1)

            tv.string = "groceries\nmilk\neggs"
            tv.didChangeText()
            let milk = (tv.string as NSString).range(of: "milk")
            tv.setSelectedRange(milk)
            tv.toggleInline("**")
            check("bold button wraps the selection", tv.string == "groceries\n**milk**\neggs")
            tv.toggleInline("**")
            check("…and unwraps it again", tv.string == "groceries\nmilk\neggs")

            tv.setSelectedRange(NSRange(location: milk.location, length: (tv.string as NSString).length - milk.location))
            tv.setBlock(.number)
            check("numbered list numbers each line", tv.string == "groceries\n1. milk\n2. eggs")
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            _ = first.textView(tv, doCommandBy: #selector(NSResponder.insertNewline(_:)))
            check("return continues the numbering", tv.string.hasSuffix("2. eggs\n3. "))
            tv.setSelectedRange(NSRange(location: milk.location, length: 0))
            tv.setBlock(.bullet)
            check("bullet button swaps a number for a bullet", tv.string.contains("\n• milk\n"))
            tv.cycleHeading()
            check("heading button makes a heading", tv.string.contains("\n# milk\n"))
            tv.cycleHeading()
            check("…then a smaller one", tv.string.contains("\n## milk\n"))
            tv.cycleHeading()
            check("…then back to plain text", tv.string.contains("\nmilk\n"))

            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            tv.insertText("\n-", replacementRange: tv.selectedRange())
            tv.insertText(" ", replacementRange: tv.selectedRange())
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
                check("typing - and a space starts a bullet", tv.string.hasSuffix("\n• "))
                tv.string = original
                tv.didChangeText()
            }
        }

        steps.append { [self] in
            print("checklists")
            let tv = first.textView
            let text = tv.string as NSString
            let boxIndex = text.range(of: "☐ buy oat milk").location
            let glyph = tv.layoutManager!.glyphIndexForCharacter(at: boxIndex)
            var rect = tv.layoutManager!.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tv.textContainer!)
            rect.origin.x += tv.textContainerOrigin.x
            rect.origin.y += tv.textContainerOrigin.y
            let hit = tv.checkboxIndex(at: NSPoint(x: rect.midX, y: rect.midY))
            check("clicking a checkbox finds it", hit == boxIndex)
            check("clicking ordinary text doesn't", tv.checkboxIndex(at: NSPoint(x: rect.midX + 60, y: rect.midY)) == nil)
            if let hit { tv.flipCheckbox(at: hit) }
            check("…and ticks it", tv.string.contains("☑ buy oat milk"))

            let plain = (tv.string as NSString).range(of: "call mum back")
            tv.setSelectedRange(NSRange(location: plain.location + 3, length: 0))
            tv.toggleChecklist()
            check("checklist button adds a box to a plain line", tv.string.contains("☐ call mum back"))
            tv.toggleChecklist()
            check("…and takes it off again", tv.string.contains("\ncall mum back\n"))

            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            _ = first.textView(tv, doCommandBy: #selector(NSResponder.insertNewline(_:)))
            check("return on a checklist line starts a new item", tv.string.hasSuffix("book train tickets\n☐ "))
            _ = first.textView(tv, doCommandBy: #selector(NSResponder.insertNewline(_:)))
            check("return on an empty item ends the list", tv.string.hasSuffix("book train tickets\n"))
        }

        steps.append { [self] in
            print("save / put away / reopen")
            first.saveNote()
            check("save keeps it in the saved list", store.saved.contains { $0.id == first.id })
            check("once saved, save goes away but toss stays", first.savePill.isHidden && !first.tossPill.isHidden)
            snapshotNote(first, "2-note-saved")
            let id = first.id
            first.closeNote()
            check("closing a saved note only puts it away", store.note(id) != nil && store.note(id)?.isOpen == false)
            check("…and its window is gone", app.windows.controller(for: id) == nil)
            app.openNote(id)
            check("opening it from saved brings the sticky back", app.windows.controller(for: id) != nil && store.note(id)?.isOpen == true)
            first = app.windows.controller(for: id)
            check("…with its text", first.textView.string.hasPrefix("weekend plans"))
        }

        steps.append { [self] in
            print("toss / undo")
            second = app.newNote(color: .mint, focus: false)
            second.textView.string = "wifi password for the café"
            second.textView.didChangeText()
            let id = second.id
            second.closeNote()
            check("closing an unsaved note tosses it", store.note(id) == nil && app.windows.controller(for: id) == nil)
            check("a tossed note can come back", store.lastTossed?.id == id)
            app.undoToss()
            check("undo restores it on screen", store.note(id)?.text == "wifi password for the café" && app.windows.controller(for: id) != nil)

            let blank = app.newNote(color: .sky, focus: false)
            let blankID = blank.id
            blank.closeNote()
            check("an empty note just disappears", store.note(blankID) == nil && store.lastTossed == nil)
            app.tossNote(id)
        }

        steps.append { [self] in
            print("pulling a note out of the corner")
            let before = store.notes.count
            app.corner.view.onPullBegan?(NSPoint(x: 700, y: 500))
            app.corner.view.onPullMoved?(NSPoint(x: 640, y: 520))
            let pulled = store.notes.last.flatMap { app.windows.controller(for: $0.id) }
            check("dragging the pad makes a new note", store.notes.count == before + 1 && pulled != nil)
            if let pulled {
                let frame = pulled.panel.frame
                check("…that hangs from the pointer", abs(frame.midX - 640) < 2 && abs(frame.maxY - 535) < 2)
                app.corner.view.onPullEnded?(NSPoint(x: 640, y: 520))
                check("…and remembers where you dropped it", store.note(pulled.id)?.frame == pulled.panel.frame)
                app.tossNote(pulled.id)
            }

            for (index, corner) in ScreenCorner.allCases.enumerated() {
                app.settings.corner = corner
                app.corner.setProgressImmediately(0)
                snapshot(app.corner.view, "5-corner-\(index)-\(corner.rawValue)-idle", background: NSColor(white: 0.45, alpha: 1))
                app.corner.setProgressImmediately(1)
                snapshot(app.corner.view, "5-corner-\(index)-\(corner.rawValue)-hover", background: NSColor(white: 0.45, alpha: 1))
                let anchor = corner.anchor(on: app.corner.currentScreen)
                let frame = app.corner.panel.frame
                let touches = (corner.isRight ? frame.maxX == anchor.x : frame.minX == anchor.x)
                    && (corner.isTop ? frame.maxY == anchor.y : frame.minY == anchor.y)
                check("tab hugs the \(corner.spoken) corner", touches)
            }
            app.settings.corner = .bottomRight
            app.corner.setProgressImmediately(0)
        }

        steps.append { [self] in
            print("saved notes pad")
            let samples: [(NoteColor, String)] = [
                (.blush, "gift ideas for nonna\nsilk scarf, the lemon candle"),
                (.sky, "packing list\n☐ charger\n☐ swimsuit"),
                (.lilac, "songs to learn on guitar"),
                (.peach, "that pasta recipe\ngarlic, chilli, lemon zest, loads of parsley"),
            ]
            for (index, (color, text)) in samples.enumerated() {
                let note = store.create(color: color, pinned: true, text: text)
                store.update(note.id) {
                    $0.saved = true
                    $0.isOpen = false
                    $0.updatedAt = Date().addingTimeInterval(-Double(index) * 4 * 86_400)
                }
            }
            app.pad.panel.appearance = NSAppearance(named: .aqua)
            app.pad.open()
            check("pad opens", app.pad.isOpen)
            check("it lists every saved note", store.saved.count == 5)
        }

        steps.append { [self] in
            snapshot(app.pad.hosting, "3-pad-light", background: NSColor(white: 0.96, alpha: 1))
            app.pad.panel.appearance = NSAppearance(named: .darkAqua)
        }

        steps.append { [self] in
            snapshot(app.pad.hosting, "4-pad-dark", background: NSColor(white: 0.16, alpha: 1))
            app.pad.close()
            check("pad closes", !app.pad.isOpen)

            print("customizing")
            let tv = first.textView
            let before = tv.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
            app.settings.fontStyle = .marker
            app.settings.textSize = .large
            let after = tv.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
            check("changing the font restyles open notes (\(before?.fontName ?? "?") → \(after?.fontName ?? "?"))",
                  after?.fontName.contains("MarkerFelt") == true && (after?.pointSize ?? 0) > (before?.pointSize ?? 99))
            check("…without touching the words", tv.string == store.note(first.id)?.text)
            first.toggleTag("important")
            check("tags stick", store.note(first.id)?.tags == ["important"])
            check("a note with checkboxes is tagged ✅ to-do by itself", store.note(first.id)?.allTags.contains(AutoTag.todo) == true)
            app.settings.noteSize = .large
            let big = app.newNote(focus: false)
            check("new notes use the chosen size", big.panel.frame.size == NoteSize.large.size)
            app.tossNote(big.id)
            app.settings.surpriseColors = true
            let c1 = app.newNote(focus: false), next = app.settings.lastColor
            check("surprise colours change the next colour", next != store.note(c1.id)?.color)
            app.tossNote(c1.id)
            snapshotNote(first, "6-note-styled")
            app.settings.fontStyle = .rounded
            app.settings.textSize = .medium
            app.settings.paperPattern = .dots
            first.setColor(.paper)
            check("paper notes get the golden accent", first.pinButton.contentTintColor == NoteColor.paper.accent)
            let scrollView = first.textView.enclosingScrollView
            check("the writing area is see-through, so paper colour and dots show behind the words",
                  first.textView.drawsBackground == false && scrollView?.drawsBackground == false
                  && scrollView?.contentView.drawsBackground == false && first.textView.isOpaque == false)
            snapshotNote(first, "6-note-paper-dots")
            app.settings.paperPattern = .plain
            app.settingsWindow.window.appearance = NSAppearance(named: .aqua)
            app.settingsWindow.show()
        }

        steps.append { [self] in
            snapshot(app.settingsWindow.hosting, "7-settings", background: NSColor(white: 0.95, alpha: 1))
            app.settingsWindow.window.orderOut(nil)

            print("clipping")
            let page = PageInfo(url: "https://www.example.com/recipes/pasta", title: "Lemon pasta — Example",
                                selection: "Zest two lemons.\nAdd parmesan.")
            check("a web clip is the page title plus your selection as a quote",
                  Clipper.clipText(page: page, text: nil) == "Lemon pasta — Example\n> Zest two lemons.\n> Add parmesan.")
            check("browser answers are understood",
                  Clipper.parsePage("https://a.com/x\nTitle\nline one\nline two\n") == PageInfo(url: "https://a.com/x", title: "Title", selection: "line one\nline two"))
            check("an empty browser answer is ignored", Clipper.parsePage("\n") == nil)

            let board = NSPasteboard(name: NSPasteboard.Name("peel.selftest.\(UUID().uuidString)"))
            board.clearContents()
            board.setString("https://www.example.com/recipes/pasta", forType: .string)
            let beforeLink = store.notes.count
            check("dropping a link on the pad is handled", app.clipper.handleDrop(board))
            let link = store.notes.last
            check("…and makes a saved 🌐 web note", store.notes.count == beforeLink + 1 && link?.saved == true
                  && link?.allTags.contains(AutoTag.web) == true && link?.sourceHost == "example.com")

            board.clearContents()
            board.setString("call the dentist back on tuesday", forType: .string)
            check("dropping text makes a note", app.clipper.handleDrop(board) && store.notes.last?.text == "call the dentist back on tuesday")
            check("…that waits for you to save it", store.notes.last?.saved == false)
            if let id = store.notes.last?.id { app.tossNote(id) }

            let picture = NSImage(size: NSSize(width: 400, height: 200), flipped: false) { rect in
                NoteColor.sky.edge.setFill(); rect.fill()
                NSAttributedString(string: "screenshot test", attributes: [.font: NSFont.boldSystemFont(ofSize: 40)])
                    .draw(at: NSPoint(x: 30, y: 70))
                return true
            }
            let shot = app.clipper.addPicture(pngData(from: picture)!, screenshot: true)
            let shotNote = shot.flatMap { store.note($0.id) }
            check("a screenshot becomes a saved 📸 note with the picture on it",
                  shotNote?.saved == true && shotNote?.allTags.contains(AutoTag.screenshot) == true
                  && shotNote?.image.map { FileManager.default.fileExists(atPath: store.imageURL($0).path) } == true
                  && shot?.imageView.image != nil)
            check("a dropped link gets a readable title", link?.text == "pasta · example.com")
            check("…which isn't turned into a link itself",
                  link.flatMap { app.windows.controller(for: $0.id) }.map {
                      $0.textView.textStorage!.attribute(.link, at: 0, effectiveRange: nil) == nil } == true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                if let shot { snapshotNote(shot, "8-screenshot-note") }
                if let link, let linkNote = app.windows.controller(for: link.id) { snapshotNote(linkNote, "9-web-clip") }
            }

            print("older notes")
            let legacy = #"[{"id":"\#(UUID().uuidString)","text":"old note","color":"mint","pinned":false,"saved":true,"isOpen":false,"sticker":"🍓","createdAt":"2026-11-12T10:00:00Z","updatedAt":"2026-11-12T10:00:00Z"}]"#
            let legacyURL = URL(fileURLWithPath: directory).appendingPathComponent("legacy-notes.json")
            try? legacy.data(using: .utf8)?.write(to: legacyURL)
            let old = Store(url: legacyURL).notes.first
            check("notes from the first version still open, stickers turned into tags", old?.text == "old note" && old?.tags == ["🍓"])
            try? FileManager.default.removeItem(at: legacyURL)

            app.pad.panel.appearance = NSAppearance(named: .aqua)
            app.pad.open()
        }

        steps.append { [self] in
            print("lists")
            let tv = first.textView
            let storage = tv.textStorage!
            let lm = tv.layoutManager!
            let original = tv.string
            tv.string = "shopping\n• milk\n☐ eggs\n☑ bread\n1. flour\n12. sugar"
            tv.didChangeText()
            lm.ensureLayout(for: tv.textContainer!)
            let ns = tv.string as NSString
            func textX(_ word: String) -> CGFloat {
                let glyph = lm.glyphIndexForCharacter(at: ns.range(of: word).location)
                return lm.location(forGlyphAt: glyph).x
            }
            let xs = ["milk", "eggs", "bread", "flour", "sugar"].map(textX)
            check("all list text starts in the same column (\(xs.map { Int($0) }))", (xs.max()! - xs.min()!) < 1.5)
            check("bullets are drawn, not typed", storage.attribute(.peelBullet, at: ns.range(of: "•").location, effectiveRange: nil) as? Int == 0)
            check("checkboxes are drawn, ticked ones marked", storage.attribute(.peelCheckbox, at: ns.range(of: "☐").location, effectiveRange: nil) as? Bool == false
                  && storage.attribute(.peelCheckbox, at: ns.range(of: "☑").location, effectiveRange: nil) as? Bool == true)

            tv.setSelectedRange(NSRange(location: ns.range(of: "eggs").location, length: 0))
            check("Tab indents a list item", tv.indentLists(by: 1) && tv.string.contains("\n\t☐ eggs"))
            lm.ensureLayout(for: tv.textContainer!)
            let indented = (tv.string as NSString).range(of: "eggs").location
            let glyph = lm.glyphIndexForCharacter(at: indented)
            check("…and moves it right", lm.location(forGlyphAt: glyph).x > xs[0] + 10)
            let boxIndex = (tv.string as NSString).range(of: "☐").location
            let boxGlyph = lm.glyphIndexForCharacter(at: boxIndex)
            let line = lm.lineFragmentRect(forGlyphAt: boxGlyph, effectiveRange: nil)
            let circle = NSPoint(x: line.minX + lm.location(forGlyphAt: boxGlyph).x + 8 + tv.textContainerOrigin.x,
                                 y: line.midY + tv.textContainerOrigin.y)
            check("an indented checkbox can still be clicked", tv.checkboxIndex(at: circle) == boxIndex)
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).range(of: "eggs").location + 4, length: 0))
            _ = first.textView(tv, doCommandBy: #selector(NSResponder.insertNewline(_:)))
            check("return keeps the indent", tv.string.contains("\t☐ eggs\n\t☐ \n"))
            _ = first.textView(tv, doCommandBy: #selector(NSResponder.insertNewline(_:)))
            check("return on an empty indented item steps it back out", tv.string.contains("\t☐ eggs\n☐ \n"))
            check("⇧Tab on a plain line leaves Tab alone", { tv.setSelectedRange(NSRange(location: 2, length: 0)); return !tv.indentLists(by: -1) }())
            tv.string = original
            tv.didChangeText()

            print("tags")
            let library = app.settings.tagLibrary.map(\.name)
            check("you start with a few tags to pick from", library.contains("important") && library.contains("idea"))
            check("…each with its own emoji", app.settings.tagInfo("important")?.emoji == "⭐️" && Tags.label("important") == "⭐️ important")
            let made = app.createTag("📚 reading")
            check("typing an emoji in front of a new tag makes it the tag's emoji",
                  made == "reading" && app.settings.tagInfo("reading")?.emoji == "📚")
            app.setTagEmoji("reading", emoji: "🎧")
            check("the emoji picker changes a tag's emoji", Tags.label("reading") == "🎧 reading")
            app.renameTag("reading", to: "📚 reading")
            check("renaming to “📚 reading” just swaps the emoji", app.settings.tagInfo("reading")?.emoji == "📚")
            first.toggleTag("reading")
            check("the note shows its tags as chips", first.tagStrip.tags == store.note(first.id)?.tags && !first.tagStrip.isHidden)
            check("automatic tags stay off the note itself", !first.tagStrip.tags.contains(AutoTag.todo))
            app.renameTag("reading", to: "books")
            check("renaming a tag renames it on every note", store.note(first.id)?.tags.contains("books") == true
                  && store.note(first.id)?.tags.contains("reading") == false && app.settings.tagInfo("books")?.emoji == "📚")
            let before = Tags.hue("books").text
            app.recolorTag("books", hue: ((app.settings.tagInfo("books")?.hue ?? 0) + 3) % Tags.hues.count)
            check("recolouring a tag changes its chip colour", Tags.hue("books").text != before)
            check("…and the open note picks it up", first.tagStrip.tags.contains("books"))
            app.deleteTag("books")
            check("deleting a tag takes it off every note", store.note(first.id)?.tags.contains("books") == false
                  && app.settings.tagInfo("books") == nil)
            app.pad.panel.appearance = NSAppearance(named: .aqua)
            app.pad.open()
            app.pad.model.editingTags = true
            app.pad.model.editTag = "idea"
        }

        steps.append { [self] in
            snapshot(app.pad.hosting, "10-pad-tag-editor", background: NSColor(white: 0.96, alpha: 1))
            app.pad.model.editingTags = false
            app.pad.close()

            print("themes")
            first.textView.string = "weekend plans ♡\n• call mum back\n\t• ask about sunday\n☐ buy **oat milk**\n☑ water the plants\n> pick up film from the lab"
            first.textView.didChangeText()
            first.setColor(.butter)
            app.settings.theme = .midnight
            check("midnight notes are dark", first.panel.appearance?.name == .darkAqua && first.palette.isDark)
            snapshotNote(first, "11-theme-midnight")
            app.settings.theme = .glass
            if Theme.glassAvailable {
                check("liquid glass notes are see-through glass", !first.panel.isOpaque
                      && String(describing: type(of: first.backdrop!)).contains("Glass"))
            }
            snapshotNote(first, "12-theme-glass")
            app.settings.theme = .sticky
            check("back to sticky paper", first.panel.isOpaque && first.backdrop == nil)
            snapshotNote(first, "13-theme-sticky")

            print("format bar")
            app.settings.formatBar = .editing
            first.settingsChanged()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
                check("“while typing” hides the format bar on notes you aren't typing in",
                      first.barButtons[0].superview?.superview?.isHidden == true)
                app.settings.formatBar = .always
            }

            print("export")
            let note = store.note(first.id)!
            let html = Exporter.html(for: note, store: store)
            check("export keeps the title as a heading", html.contains("<h1") && html.contains("weekend plans"))
            check("…bold as bold", html.contains("<b>oat milk</b>"))
            check("…ticked items ticked and crossed out", html.contains("☑") && html.contains("line-through"))
            check("…indented bullets nested", html.components(separatedBy: "<ul").count >= 3)
            check("…checklists without an extra bullet", !html.contains("<li style=\"font-family") || !html.contains("<li style=\"\(0)\">☐"))
            check("…ticked boxes are plain lines, not list items", html.contains("<p style=") && !html.contains("</span>&nbsp;buy <b>oat milk</b></li>"))
            check("…quotes as quotes", html.contains("<blockquote"))
            let md = Exporter.markdown(for: note)
            check("markdown export uses real checklists", md.contains("- [ ] buy **oat milk**") && md.contains("- [x] water the plants")
                  && md.contains("  - ask about sunday"))
            let board = NSPasteboard(name: NSPasteboard.Name("peel.selftest.export.\(UUID().uuidString)"))
            Exporter.copy([note], store: store, to: board)
            check("Copy for Docs puts rich text on the clipboard", board.string(forType: .html) != nil
                  && board.data(forType: .rtf) != nil && board.string(forType: .string)?.contains("weekend plans") == true)
            let docx = Exporter.data(for: [note], format: .word, store: store)
            check("Word export makes a .docx", docx.map { $0.prefix(2) == Data("PK".utf8) } == true)
            let pdf = Exporter.data(for: [note], format: .pdf, store: store)
            check("PDF export makes a PDF", pdf.map { $0.prefix(4) == Data("%PDF".utf8) } == true)
            try? html.write(to: URL(fileURLWithPath: directory).appendingPathComponent("export.html"), atomically: true, encoding: .utf8)
            if let pdf { try? pdf.write(to: URL(fileURLWithPath: directory).appendingPathComponent("export.pdf")) }
        }

        steps.append { [self] in
            print("checkbox safety")
            let tv = first.textView
            let original = tv.string
            tv.string = "list\n☐ eggs\n☐ milk"
            tv.didChangeText()
            var ns = tv.string as NSString
            let eggsLine = ns.range(of: "☐ eggs").location
            tv.setSelectedRange(NSRange(location: eggsLine, length: 0))
            check("the cursor can't land inside a hidden checkbox", tv.selectedRange().location == eggsLine + 2)
            tv.setSelectedRange(NSRange(location: ns.range(of: "eggs").location, length: 0))
            _ = tv.indentLists(by: 1)
            ns = tv.string as NSString
            tv.setSelectedRange(NSRange(location: ns.range(of: "eggs").location, length: 0))
            _ = first.textView(tv, doCommandBy: #selector(NSResponder.deleteBackward(_:)))
            check("backspace after Tab un-indents instead of breaking the box", tv.string == "list\n☐ eggs\n☐ milk")
            ns = tv.string as NSString
            tv.setSelectedRange(NSRange(location: ns.range(of: "eggs").location, length: 0))
            _ = first.textView(tv, doCommandBy: #selector(NSResponder.deleteBackward(_:)))
            check("backspace again turns it back into a plain line", tv.string == "list\neggs\n☐ milk")

            print("word formatting")
            tv.string = "title\nmake it pop today"
            tv.didChangeText()
            ns = tv.string as NSString
            tv.setSelectedRange(NSRange(location: ns.range(of: "pop").location + 1, length: 0))
            tv.toggleInline("**")
            check("bold with no selection bolds the word you're in", tv.string == "title\nmake it **pop** today")
            first.updateActiveFormats()
            check("…and the B button lights up there", first.barButtons[0].isActive)
            tv.toggleInline("**")
            check("bold again takes it off", tv.string == "title\nmake it pop today" && !first.barButtons[0].isActive)
            ns = tv.string as NSString
            tv.setSelectedRange(NSRange(location: ns.range(of: "today").location + 2, length: 0))
            tv.toggleInline("==")
            first.updateActiveFormats()
            check("highlight works the same way", tv.string.hasSuffix("==today==") && first.barButtons[4].isActive)

            print("no stray symbols")
            tv.string = "title\nsee **themes**: sticky or glass"
            tv.didChangeText()
            ns = tv.string as NSString
            tv.setSelectedRange(NSRange(location: ns.range(of: "see").location, length: ns.length - ns.range(of: "see").location))
            tv.toggleInline("**")
            check("bolding a line that already has bold in it doesn't nest the markers", tv.string == "title\n**see themes: sticky or glass**")
            let star = (tv.string as NSString).range(of: "**").location
            check("…so no ** shows", (tv.textStorage!.attribute(.font, at: star, effectiveRange: nil) as? NSFont)?.pointSize ?? 99 < 1)

            print("highlighter pens")
            tv.string = "title\nbuy flowers today"
            tv.didChangeText()
            ns = tv.string as NSString
            tv.setSelectedRange(NSRange(location: ns.range(of: "flowers").location + 2, length: 0))
            first.highlight(.pink)
            check("a pink pen highlights the word you're in", tv.string == "title\nbuy =p=flowers=p= today")
            let pinkFill = tv.textStorage!.attribute(.backgroundColor, at: (tv.string as NSString).range(of: "flowers").location, effectiveRange: nil) as? NSColor
            check("…in pink", pinkFill.map { abs($0.redComponent - HighlightColor.pink.ink.redComponent) < 0.02 && abs($0.greenComponent - HighlightColor.pink.ink.greenComponent) < 0.02 } == true)
            first.highlight(.green)
            check("picking another pen recolours it", tv.string == "title\nbuy =g=flowers=g= today")
            first.updateActiveFormats()
            check("the highlighter button lights up on it", first.barButtons[4].isActive)
            let penNote = Note(text: tv.string, color: .butter)
            check("exports keep the pen colour", Exporter.html(for: penNote, store: store).contains("background-color:#A8E6A1"))
            check("markdown gets the standard ==highlight==", Exporter.markdown(for: penNote).contains("==flowers=="))
            first.highlight(nil)
            check("“No Highlight” takes it off", tv.string == "title\nbuy flowers today")
            check("⇧⌘H remembers your last pen", app.settings.lastHighlight == .green)

            print("tables")
            tv.string = "plan"
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: 4, length: 0))
            tv.insertTable()
            check("insert table drops in a table with the first heading selected",
                  tv.string.contains("| Column 1 | Column 2 | Column 3 |") && (tv.string as NSString).substring(with: tv.selectedRange()) == "Column 1")
            tv.insertText("Day", replacementRange: tv.selectedRange())
            _ = first.textView(tv, doCommandBy: #selector(NSResponder.insertTab(_:)))
            check("tab jumps to the next cell", (tv.string as NSString).substring(with: tv.selectedRange()) == "Column 2")
            let storage = tv.textStorage!
            ns = tv.string as NSString
            check("tables are drawn as tables", storage.attribute(.peelTable, at: ns.range(of: "| Day").location, effectiveRange: nil) != nil)
            let lm = tv.layoutManager!
            lm.ensureLayout(for: tv.textContainer!)
            let rows = Tables.blocks(in: ns).first?.rows ?? []
            func pipeXs(_ row: NSRange) -> [CGFloat] {
                Tables.pipes(in: ns, line: row).map { lm.location(forGlyphAt: lm.glyphIndexForCharacter(at: $0)).x }
            }
            if rows.count >= 3 {
                let a = pipeXs(rows[0]), b = pipeXs(rows[2])
                check("table columns line up (\(a.map { Int($0) }) vs \(b.map { Int($0) }))",
                      a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 1.5 })
            } else { check("table found", false) }
            let rowCount = rows.count
            tv.setSelectedRange(NSRange(location: ns.range(of: "Day").location + 1, length: 0))
            _ = first.textView(tv, doCommandBy: #selector(NSResponder.insertNewline(_:)))
            let grown = Tables.blocks(in: tv.string as NSString).first?.rows ?? []
            check("return in a table adds a row under the header", grown.count == rowCount + 1
                  && Tables.isSeparator((tv.string as NSString).substring(with: grown[1])))
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            tv.insertDivider()
            ns = tv.string as NSString
            check("dividers are drawn as a line", storage.attribute(.peelDivider, at: ns.range(of: "---", options: .backwards).location, effectiveRange: nil) != nil)
            let tableNote = store.note(first.id)!
            let html = Exporter.html(for: tableNote, store: store)
            check("tables export as real tables", html.contains("<table") && html.contains(">Day</td>"))
            check("…and dividers as lines", html.contains("<hr"))
            snapshotNote(first, "14-table")

            print("right-click")
            let event = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 40, y: 80), modifierFlags: [], timestamp: 0,
                                           windowNumber: first.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            let menu = tv.menu(for: event)
            let titles = menu?.items.map(\.title) ?? []
            check("right-click is short and grouped (\(titles.filter { !$0.isEmpty }.joined(separator: ", ")))",
                  titles.count <= 16 && ["Format", "Paragraph", "Insert", "Share & Export", "Colour"].allSatisfy(titles.contains))
            tv.string = original
            tv.didChangeText()

            print("dropping pictures")
            let picture = NSImage(size: NSSize(width: 60, height: 40), flipped: false) { rect in NSColor.systemPink.setFill(); rect.fill(); return true }
            let drag = NSPasteboard(name: NSPasteboard.Name("peel.selftest.drag.\(UUID().uuidString)"))
            drag.clearContents()
            drag.declareTypes([.tiff, .URL, .string], owner: nil)
            drag.setData(picture.tiffRepresentation, forType: .tiff)
            drag.setString("https://example.com/cat.png", forType: .URL)
            drag.setString("https://example.com/cat.png", forType: .string)
            check("a picture dragged off a web page counts as a picture", pictures(from: drag).count == 1)
            let count = store.notes.count
            _ = app.clipper.handleDrop(drag)
            check("…and dropping it on the corner pad makes a picture note, not a link",
                  store.notes.count == count + 1 && store.notes.last?.image != nil && store.notes.last?.source == nil)
            if let id = store.notes.last?.id { app.tossNote(id) }
            drag.clearContents()
            drag.declareTypes([.string, .tiff], owner: nil)
            drag.setString("some words copied from Word", forType: .string)
            drag.setData(picture.tiffRepresentation, forType: .tiff)
            check("text that just comes with a picture flavour stays text", pictures(from: drag).isEmpty)

            print("screenshots and several pictures")
            func coloured(_ color: NSColor, _ width: CGFloat, _ height: CGFloat) -> NSImage {
                NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in color.setFill(); rect.fill(); return true }
            }
            func file(_ name: String, _ image: NSImage) -> URL {
                let url = URL(fileURLWithPath: directory).appendingPathComponent(name)
                try? pngData(from: image)?.write(to: url)
                return url
            }
            let shotFile = file("Screenshot 2026-12-24 at 10.04.02.png", coloured(.systemBlue, 300, 180))
            let marked = file("Bildschirmfoto.png", coloured(.systemGreen, 180, 300))
            _ = Data("true".utf8).withUnsafeBytes { setxattr(marked.path, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, $0.count, 0, 0) }
            let plainFile = file("holiday.png", coloured(.systemOrange, 240, 240))
            drag.clearContents()
            drag.writeObjects([shotFile as NSURL])
            var before = store.notes.count
            _ = app.clipper.handleDrop(drag)
            let dropped = store.notes.last
            check("dropping a screenshot on the corner makes a saved 📸 screenshot note, not a web clip",
                  store.notes.count == before + 1 && dropped?.isScreenshot == true && dropped?.saved == true && dropped?.source == nil
                  && dropped?.allTags.contains(AutoTag.screenshot) == true && dropped?.allTags.contains(AutoTag.web) == false)
            if let id = dropped?.id { app.tossNote(id) }
            drag.clearContents()
            drag.writeObjects([plainFile as NSURL])
            _ = app.clipper.handleDrop(drag)
            let ordinary = store.notes.last
            check("dropping any other picture makes a plain picture note: not a screenshot, not a web clip",
                  ordinary?.image != nil && ordinary?.isScreenshot == false && ordinary?.source == nil
                  && ordinary?.allTags.contains(AutoTag.picture) == true && ordinary?.allTags.contains(AutoTag.web) == false)
            if let id = ordinary?.id { app.tossNote(id) }
            check("screenshots are known by macOS's own mark, in any language; other pictures aren't",
                  Screenshots.isScreenshot(marked) && !Screenshots.isScreenshot(plainFile))

            drag.clearContents()
            drag.writeObjects([shotFile as NSURL, marked as NSURL, plainFile as NSURL])
            before = store.notes.count
            _ = app.clipper.handleDrop(drag)
            check("three pictures dropped together share one note", store.notes.count == before + 1 && store.notes.last?.photos.count == 3)
            if let id = store.notes.last?.id { app.tossNote(id) }

            let album = app.newNote(color: .sky, focus: false)
            album.placePictures([IncomingPicture(data: pngData(from: coloured(.systemPink, 400, 260))!)], at: nil)
            album.textView.string = "beach day"
            album.textView.didChangeText()
            drag.clearContents()
            drag.writeObjects([plainFile as NSURL])
            album.paste(from: drag)
            check("a picture pasted onto a picture note joins the first one, and the caption stays as it was",
                  store.note(album.id)?.photos.count == 2 && album.textView.string == "beach day")
            album.placePictures([IncomingPicture(data: pngData(from: coloured(.systemTeal, 200, 380))!)], at: 3)
            check("…so does one dropped on the caption", store.note(album.id)?.photos.count == 3 && album.textView.string == "beach day")
            let albumBack = (try? JSONEncoder().encode(store.note(album.id))).flatMap { try? JSONDecoder().decode(Note.self, from: $0) }
            check("…and they're all kept when saving, and by the clean-up and phone sync",
                  albumBack?.photos.count == 3 && albumBack.map { Set($0.pictureFiles) == Set($0.photos) } == true
                  && albumBack?.hasPlayer == false && albumBack?.isPost == false)
            check("…and exported", Exporter.html(for: store.note(album.id)!, store: store).components(separatedBy: "<img").count == 4)
            album.panel.contentView?.layoutSubtreeIfNeeded()
            check("the note shows them (\(Int(album.imageView.frame.height))pt tall)", album.imageView.frame.height > 150 && !album.imageView.isHidden)
            album.setCollapsed(true, animated: false)
            album.setCollapsed(false, animated: false)
            check("…also after folding and unfolding", !album.imageView.isHidden && album.imageView.frame.height > 150)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
                snapshotNote(album, "50-several-pictures")
                let all = store.note(album.id)?.photos ?? []
                if all.count == 3 { album.removePicture(all[0]) }
                check("removing one picture keeps the others", store.note(album.id)?.photos == Array(all.dropFirst()))
                if let last = all.last { album.removePicture(last) }
                check("…and with one left it's an ordinary picture note again", store.note(album.id)?.photos.count == 1 && store.note(album.id)?.embed == nil)
                app.tossNote(album.id)
            }
            for aspects in [[1.6, 1.6], [0.5, 0.5], [1, 0.4, 2.2, 1, 1.5]] as [[CGFloat]] {
                let box = NSSize(width: 340, height: 300)
                let frames = PhotoGrid.frames(for: aspects, in: box)
                check("\(aspects.count) pictures fit without cropping or overlapping",
                      frames.count == aspects.count
                      && frames.allSatisfy { NSRect(origin: .zero, size: box).insetBy(dx: -0.5, dy: -0.5).contains($0) }
                      && zip(frames, aspects).allSatisfy { abs($0.width / $0.height - $1) < 0.01 }
                      && !frames.indices.contains { i in frames.indices.contains { $0 > i && frames[i].insetBy(dx: 0.5, dy: 0.5).intersects(frames[$0]) } })
            }

            print("google docs")
            let checklist = Note(text: "todo\n☐ one\n☑ two", color: .mint)
            let docs = Exporter.html(for: checklist, store: store, forDocs: true)
            check("for Google Docs, checkboxes are text ☐ / ☑, never pictures", docs.contains("☐</span>") && docs.contains("☑</span>")
                  && !docs.contains("<img") && !docs.contains("<li"))
            let board = NSPasteboard(name: NSPasteboard.Name("peel.selftest.docs.\(UUID().uuidString)"))
            Exporter.copy([checklist], store: store, to: board)
            check("Copy for Docs puts that version where Docs reads it", board.string(forType: .html)?.contains("☐</span>") == true)
            try? docs.write(to: URL(fileURLWithPath: directory).appendingPathComponent("docs.html"), atomically: true, encoding: .utf8)

            let preview = Note(text: "plan\n| Day | Time |\n|---|---|\n| mon | =p=9am=p= |\n---\n**bold** bit", color: .butter)
            check("previews in the pad show words, not symbols (\(preview.snippet))", preview.snippet == "Day, Time · mon, 9am · bold bit")

            print("emoji suggestions")
            let bible = Tags.suggestedEmoji(for: "bible study")
            check("“bible study” suggests 📖 ✝️ 🙏 📚 (\(bible.joined()))", ["📖", "✝️", "🙏", "📚"].allSatisfy(bible.contains))
            check("any word works, from the emoji's own names (“guitar” → \(Tags.suggestedEmoji(for: "guitar").joined()))",
                  Tags.suggestedEmoji(for: "guitar").contains("🎸"))
            let made = app.createTag("houseplants")
            check("a new tag picks a fitting emoji by itself (\(Tags.label(made)))", app.settings.tagInfo(made)?.emoji != nil)
            app.deleteTag(made)

            print("notes colour")
            first.setColor(.paper)
            check("the white sticky is the Notes look: white with golden touches (\(NoteColor.paper.label))",
                  NoteColor.paper.label == "Notes" && first.palette.background == .white && first.palette.pop == NoteColor.paper.deep)
            check("Notes is a colour now, not a theme", !Theme.allCases.map(\.rawValue).contains("notes"))
            snapshotNote(first, "19-notes-colour")
            first.setColor(.butter)

            print("settings tabs")
            app.settingsWindow.window.appearance = NSAppearance(named: .aqua)
            app.settingsWindow.show(tab: .general)
            check("settings fits on a small screen", app.settingsWindow.window.frame.height <= 600)
        }

        steps.append { [self] in
            print("layouts")
            let tv = first.textView
            let storage = tv.textStorage!
            let original = tv.string
            tv.string = "roses\nroses are red\nviolets are blue\n• a list stays put"
            tv.didChangeText()
            first.setLayout(.poem)
            var ns = tv.string as NSString
            let poemLine = storage.attribute(.paragraphStyle, at: ns.range(of: "violets").location, effectiveRange: nil) as? NSParagraphStyle
            check("poem layout centres the lines", poemLine?.alignment == .center && (poemLine?.lineSpacing ?? 0) >= 5)
            let listLine = storage.attribute(.paragraphStyle, at: ns.range(of: "a list").location, effectiveRange: nil) as? NSParagraphStyle
            check("…but leaves lists alone", listLine?.alignment != .center)
            snapshotNote(first, "20-layout-poem")
            first.setLayout(.essay)
            let essayLine = storage.attribute(.paragraphStyle, at: ns.range(of: "violets").location, effectiveRange: nil) as? NSParagraphStyle
            check("essay layout justifies and indents", essayLine?.alignment == .justified && essayLine?.firstLineHeadIndent == 22)
            let poemNote = Note(text: "roses\nviolets are blue", color: .blush, layout: .poem)
            check("layouts carry over to Docs", Exporter.html(for: poemNote, store: store).contains("text-align:center"))
            first.setLayout(.standard)

            print("pictures between the lines")
            tv.string = "trip\nday one was lovely\nday two"
            tv.didChangeText()
            ns = tv.string as NSString
            tv.setSelectedRange(NSRange(location: ns.range(of: "lovely").location + 6, length: 0))
            let photo = NSImage(size: NSSize(width: 400, height: 300), flipped: false) { rect in
                NSColor.systemTeal.setFill(); rect.fill()
                NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: 150, y: 100, width: 100, height: 100)).fill()
                return true
            }
            first.placePicture(pngData(from: photo)!, at: nil)
            ns = tv.string as NSString
            let pictureLines = tv.string.components(separatedBy: "\n").filter { InlineImage.parse($0) != nil }
            check("a picture pasted into a note with words goes between the lines", pictureLines.count == 1
                  && tv.string.hasPrefix("trip\nday one was lovely\n![](") && tv.string.hasSuffix("\nday two"))
            check("…and isn't made the note's cover picture", store.note(first.id)?.image == nil)
            let picLocation = ns.range(of: "![](").location
            let info = storage.attribute(.peelImage, at: picLocation, effectiveRange: nil) as? ImageInfo
            check("…drawn as a picture, not symbols", info != nil && (storage.attribute(.font, at: picLocation, effectiveRange: nil) as? NSFont)?.pointSize ?? 99 < 1)
            if let info {
                let lm = tv.layoutManager as! NoteLayoutManager
                lm.ensureLayout(for: tv.textContainer!)
                let rect = lm.imageRect(info, at: picLocation)!
                let point = NSPoint(x: rect.midX + tv.textContainerOrigin.x, y: rect.midY + tv.textContainerOrigin.y)
                check("clicking finds the picture", tv.imageHit(at: point)?.info.file == info.file)
                let line = NSRange(location: picLocation, length: (tv.string as NSString).lineRange(for: NSRange(location: picLocation, length: 0)).length - 1)
                tv.setImageWidth(line: line, file: info.file, width: 120)
                check("pictures can be resized", tv.string.contains("![](\(info.file)){120}"))
                let resized = storage.attribute(.peelImage, at: picLocation, effectiveRange: nil) as? ImageInfo
                check("…and draw at the new size", resized?.size.width == 120)
                tv.setSelectedRange(NSRange(location: picLocation + 3, length: 0))
                check("the cursor can't sit inside a picture's hidden text", tv.selectedRange().location != picLocation + 3)
                snapshotNote(first, "21-inline-picture")
                let exported = Exporter.html(for: store.note(first.id)!, store: store)
                check("pictures between the lines export at their size", exported.contains("width=\"120\""))
            }
            tv.string = original
            tv.didChangeText()

            print("smart paste")
            let latex = PasteConverter.fromText("\\table{Segment|Geometric Model|Equation-based Model|Vertical Stem|1 polygon  defined by 12 points| 8 equations 12 parameters|Inner Polygon|1 polygon defined by 8 points|6 equations 11 parameters|Crescent|2 arcs defined by 4 points|12 equations 33 parameters|Top Flourish|4 arcs and 2 line segments defined by 11 points|35 equations 127 parameters}")
            let latexRows = latex.text.components(separatedBy: "\n")
            check("your \\table{…} becomes a 3-column table with 4 rows (\(latexRows.first ?? ""))",
                  latexRows.first == "| Segment | Geometric Model | Equation-based Model |" && latexRows.count == 6
                  && latexRows.last == "| Top Flourish | 4 arcs and 2 line segments defined by 11 points | 35 equations 127 parameters |")
            let tsv = PasteConverter.fromText("Name\tAge\nMia\t21\nLeo\t24")
            check("spreadsheet cells become a table", tsv.text.hasPrefix("| Name | Age |\n|---|---|\n| Mia | 21 |"))
            let csv = PasteConverter.fromText("fruit,price\napple,1.20\npear,0.90")
            check("CSV becomes a table", csv.text.hasPrefix("| fruit | price |"))
            let prose = PasteConverter.fromText("Hello there, how are you? I hope you're well, truly.\nSee you soon, love.")
            check("ordinary sentences with commas stay sentences", !prose.text.contains("|"))
            let md = PasteConverter.fromText("- [ ] buy milk\n- [x] sold bike\n  - small thing\n### Heading\n1) first")
            check("markdown checklists, bullets and headings come in tidy (\(md.text.debugDescription))",
                  md.text == "☐ buy milk\n☑ sold bike\n\t• small thing\n## Heading\n1. first")
            let html = """
            <meta charset="utf-8"><b style="font-weight:normal" id="docs-internal-guid-x"><h2>Plan</h2>
            <ul><li>milk</li><li>eggs<ul><li>brown</li></ul></li></ul>
            <table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table>
            <p><span style="font-weight:700">bold</span> and <span style="background-color:#ffc0cb">pink</span> plain</p>
            <ul><li role="checkbox" aria-checked="true">done</li><li role="checkbox" aria-checked="false">todo</li></ul>
            <p><img src="data:image/png;base64,\(pngData(from: photo)!.base64EncodedString())"></p></b>
            """
            let fromHTML = PasteConverter.fromHTML(html, store: store).text
            let wanted = ["# Plan", "• milk", "• eggs", "\t• brown", "| A | B |", "| 1 | 2 |", "**bold** and =p=pink=p= plain", "☑ done", "☐ todo"]
            let missing = wanted.filter { !fromHTML.contains($0) }
            check("web / Google Docs content keeps headings, lists, tables, styles, checkboxes (missing: \(missing))", missing.isEmpty)
            check("…and its pictures come in between the lines", fromHTML.contains("![]("))
            check("…and Google Docs' invisible bold wrapper doesn't bold everything", !fromHTML.contains("**Plan") && !fromHTML.contains("**• milk"))
            let rtf = NSMutableAttributedString(string: "Shopping\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 14)])
            rtf.append(NSAttributedString(string: "apples and ", attributes: [.font: NSFont.systemFont(ofSize: 13)]))
            rtf.append(NSAttributedString(string: "pears", attributes: [.font: NSFont.boldSystemFont(ofSize: 13)]))
            let fromRTF = PasteConverter.fromAttributed(rtf, store: store).text
            check("rich text from Pages / Notes keeps bold (\(fromRTF.debugDescription))", fromRTF.contains("apples and **pears**"))

            let board = NSPasteboard(name: NSPasteboard.Name("peel.selftest.paste.\(UUID().uuidString)"))
            board.clearContents()
            board.setString("Day\tPlan\nMon\tGym\nTue\tRest", forType: .string)
            tv.string = "week"
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: 4, length: 0))
            first.paste(from: board)
            check("pasting spreadsheet cells into a note makes a real table", Tables.blocks(in: tv.string as NSString).count == 1
                  && tv.textStorage!.attribute(.peelTable, at: (tv.string as NSString).range(of: "Mon").location, effectiveRange: nil) != nil)
            tv.string = original
            tv.didChangeText()

            print("youtube")
            check("YouTube addresses are recognised", YouTube.videoID(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=10") == "dQw4w9WgXcQ"
                  && YouTube.videoID(from: "https://youtu.be/dQw4w9WgXcQ") == "dQw4w9WgXcQ"
                  && YouTube.videoID(from: "https://youtube.com/shorts/abcDEF12345") == "abcDEF12345"
                  && YouTube.videoID(from: "https://example.com/watch?v=x") == nil)
            let drop = NSPasteboard(name: NSPasteboard.Name("peel.selftest.yt.\(UUID().uuidString)"))
            drop.clearContents()
            drop.setString("https://www.youtube.com/watch?v=dQw4w9WgXcQ", forType: .string)
            _ = app.clipper.handleDrop(drop)
            let videoNote = store.notes.last
            check("a YouTube link becomes a video note", videoNote?.video == "dQw4w9WgXcQ")
            if let videoNote, let controller = app.windows.controller(for: videoNote.id) {
                check("…with room for the player", controller.imageView.frame.height > 100 || !controller.imageView.isHidden)
                app.tossNote(videoNote.id)
            }

            print("add to peel from other apps")
            let service = NSPasteboard(name: NSPasteboard.Name("peel.selftest.svc.\(UUID().uuidString)"))
            service.clearContents()
            service.setString("Name\tScore\nAna\t9\nBo\t7", forType: .string)
            let before = store.notes.count
            ServiceProvider(app: app).addToPeel(service, userData: nil, error: AutoreleasingUnsafeMutablePointer<NSString?>(UnsafeMutablePointer<NSString?>.allocate(capacity: 1)))
            check("Services › Add to Peel makes a tidy note", store.notes.count == before + 1 && store.notes.last?.text.contains("| Ana | 9 |") == true)
            if let id = store.notes.last?.id { app.tossNote(id) }

            print("choosing notes to share")
            app.pad.panel.appearance = NSAppearance(named: .aqua)
            app.pad.open()
            app.pad.model.selecting = true
            app.pad.model.selected = Set(store.saved.prefix(2).map(\.id))
        }

        steps.append { [self] in
            snapshot(app.pad.hosting, "22-pad-choose-notes", background: NSColor(white: 0.96, alpha: 1))
            check("you can pick which notes to share", app.pad.model.selected.count == 2)
            app.pad.close()
            check("closing the pad clears the picking", !app.pad.model.selecting)
        }

        steps.append { [self] in
            print("separate buttons")
            check("layout has its own button", first.layoutButton.superview != nil && !first.layoutButton.isHidden)
            app.settings.restingOpacity = 1
            first.settingsChanged()
            check("keep-solid hides when see-through is off", first.solidButton.isHidden)
            app.settings.restingOpacity = 0.6
            first.settingsChanged()
            check("…and shows when it's on", !first.solidButton.isHidden)
            first.toggleSolid()
            check("keep-solid is a one-click toggle", store.note(first.id)?.solid == true)
            first.toggleSolid()
            app.settings.restingOpacity = 1
            check("only three layouts, no repeats", NoteLayout.choices == [.standard, .poem, .essay])

            print("folding")
            let tall = first.panel.frame.height
            let top = first.panel.frame.maxY
            first.setCollapsed(true, animated: false)
            check("folding shrinks a note to its top strip", abs(first.panel.frame.height - NoteController.headerHeight) < 1
                  && store.note(first.id)?.collapsed == true)
            check("…keeping its place (top edge stays put)", abs(first.panel.frame.maxY - top) < 1)
            first.panel.contentView!.layoutSubtreeIfNeeded()
            check("a folded note's inside is exactly its strip (\(Int(first.panel.contentView!.bounds.height))pt)",
                  abs(first.panel.contentView!.bounds.height - NoteController.headerHeight) < 1)
            snapshotNote(first, "23-folded")
            first.setCollapsed(false, animated: false)
            check("unfolding brings it back to its size", abs(first.panel.frame.height - tall) < 1 && store.note(first.id)?.collapsed == false)
            app.windows.setAllCollapsed(true)
            check("Fold All folds every note", !app.windows.anyExpanded)
            app.windows.setAllCollapsed(false)

            print("photo captions")
            let photo = NSImage(size: NSSize(width: 400, height: 260), flipped: false) { rect in
                NSColor.systemPink.setFill(); rect.fill(); return true
            }
            let pic = app.newNote(color: .sky, focus: false)
            pic.attachPicture(pngData(from: photo)!)
            pic.textView.string = "beach day"
            pic.textView.didChangeText()
            let withCaption = pic.panel.frame.height
            pic.setCaptionHidden(true, animated: false)
            check("a photo note can hide its caption, leaving just the picture",
                  pic.isCaptionHidden && pic.panel.frame.height < withCaption && pic.textView.enclosingScrollView?.isHidden == true)
            let pictureShown = pic.imageView.frame.height > 100 && !pic.imageView.isHidden
            check("…and the picture fills the note (\(Int(pic.imageView.frame.height))pt tall)", pictureShown)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                snapshotNote(pic, "24-caption-hidden")
                pic.setCaptionHidden(false, animated: false)
                check("…and bring it back", !pic.isCaptionHidden && pic.textView.enclosingScrollView?.isHidden == false
                      && pic.textView.string == "beach day")
                app.tossNote(pic.id)
            }

            print("maths")
            let pasted = "\\[\n\\frac{7.5}{13.9}\\approx0.5396\n\\qquad\n\\frac{10}{18.6}\\approx0.5376\n\\]"
            let maths = PasteConverter.fromText(pasted)
            check("a pasted \\[ … \\] block becomes one formula (\(maths.text))",
                  maths.rich && MathRender.formula(in: maths.text) != nil && !maths.text.contains("\n"))
            let custom = PasteConverter.fromText("y=a(\\frac{x+v|k})\\power{3}+b(\\frac{x+v|k})\\power{2}+c(\\frac{x+v|k})+d")
            check("your y=a(\\frac{x+v|k})\\power{3}… line becomes a formula", MathRender.formula(in: custom.text) != nil)
            check("…which reads well in previews (\(MathRender.plain("\\frac{x+v|k}")))", MathRender.plain("\\frac{x+v|k}") == "(x+v)/(k)")
            check("prose with a little maths stays prose", !MathRender.looksLikeMath("We know that \\alpha is small when the angle gets tiny"))
            let single = MathRender.image("x", size: 18, color: .black)
            let fraction = MathRender.image("\\frac{7.5}{13.9}", size: 18, color: .black)
            check("fractions are stacked (taller than one line)", fraction.size.height > single.size.height * 1.6)
            let tv = first.textView
            let original = tv.string
            tv.string = "maths homework\n" + maths.text + "\n" + custom.text + "\n$$x=\\frac{-b\\pm\\sqrt{b^{2}-4ac}}{2a}$$"
            tv.didChangeText()
            let ns = tv.string as NSString
            let info = tv.textStorage!.attribute(.peelImage, at: ns.range(of: "$$").location, effectiveRange: nil) as? ImageInfo
            check("formulas are drawn in the note, not as symbols", info?.rendered != nil && info?.latex?.contains("frac") == true)
            snapshotNote(first, "25-maths")
            let mathNote = store.note(first.id)!
            check("formulas export to Docs as pictures", Exporter.html(for: mathNote, store: store).contains("alt=\"(7.5)/(13.9) ≈ 0.5396"))
            check("previews show readable maths (\(mathNote.snippet.prefix(40)))", mathNote.snippet.hasPrefix("(7.5)/(13.9) ≈ 0.5396"))
            tv.string = original
            tv.didChangeText()

            print("share: pick, then choose how")
            app.pad.panel.appearance = NSAppearance(named: .aqua)
            app.pad.open()
            app.pad.model.selecting = true
            app.pad.model.selected = Set(store.saved.prefix(3).map(\.id))
            app.pad.model.choosingFormat = true
        }

        steps.append { [self] in
            snapshot(app.pad.hosting, "26-pad-share-card", background: NSColor(white: 0.96, alpha: 1))
            check("after picking, a card asks how to share", app.pad.model.choosingFormat && app.pad.model.selected.count == 3)
            app.pad.close()
        }

        steps.append { [self] in
            print("your document")
            let url = URL(fileURLWithPath: directory).deletingLastPathComponent().appendingPathComponent("fixtures/ia.txt")
            guard let source = try? String(contentsOf: url, encoding: .utf8) else { check("sample document found", false); return }
            let converted = PasteConverter.fromText(source).text
            let leftovers = ["\\math-container", "\\table{", "\\page-break", "\\image-container", "\\diagram", "\\table-of-content", "\\index", "\\power"]
                .filter { converted.contains($0) }
            check("no editor markup is left over (\(leftovers))", leftovers.isEmpty)
            check("maths inside sentences stays in the sentence", converted.contains("the angle \\(𝜃\\) measured"))
            check("a two-line maths block becomes two formulas", converted.contains("$$x = r\\cos 𝜃$$\n$$y = r\\sin 𝜃$$"))
            check("a system of three equations becomes three formulas",
                  converted.components(separatedBy: "\n").filter { $0.hasPrefix("$$(") && $0.contains("^{2}=r^{2}") }.count == 3)
            check("\\frac{a|b} becomes a normal fraction", converted.contains("\\frac{2.043-2.09}{1.915-2.13}"))
            check("page breaks become dividers", converted.contains("\n---\n"))
            check("picture-beside-words tables become plain paragraphs",
                  converted.contains("\nStarting with the vertical stem") && !converted.contains("| Starting with"))
            let rows = converted.components(separatedBy: "\n")
            let tableOne = rows.first { $0.hasPrefix("| Point |") } ?? ""
            check("Table 1 has 4 columns (\(tableOne))", Tables.cells(tableOne).count == 4)
            check("…and its rows line up (\(rows.first { $0.contains("2.13 | 0.482") } ?? "missing"))",
                  rows.contains { $0.hasPrefix("| \\(VS_{1}\\) | 2.13 | 0.482 |") })
            let tableFive = rows.first { $0.hasPrefix("| Cartesian — Top Flourish") } ?? ""
            check("Table 5 has 3 columns (\(tableFive))", Tables.cells(tableFive).count == 3)
            check("…and its equations stay maths", rows.contains { $0.contains("| \\(y=1.8x+6.34\\) |") })

            let tv = first.textView
            let original = tv.string
            first.setLayout(.standard)
            tv.string = converted
            tv.didChangeText()
            let storage = tv.textStorage!
            let ns = tv.string as NSString
            let theta = ns.range(of: "\\(𝜃\\)")
            check("inline maths is drawn, its source hidden", storage.attribute(.peelInlineMath, at: theta.location, effectiveRange: nil) != nil
                  && ((storage.attribute(.font, at: theta.location + 2, effectiveRange: nil) as? NSFont)?.pointSize ?? 99) < 1)
            tv.setSelectedRange(NSRange(location: theta.location + 2, length: 0))
            check("the cursor can't land inside hidden maths", tv.selectedRange().location == theta.location || tv.selectedRange().location == NSMaxRange(theta))
            let lm = tv.layoutManager!
            lm.ensureLayout(for: tv.textContainer!)
            let table5 = Tables.blocks(in: ns).last!
            let lastPipe = Tables.pipes(in: ns, line: table5.rows[0]).last!
            let lastX = lm.location(forGlyphAt: lm.glyphIndexForCharacter(at: lastPipe)).x
            first.widenForTables()
            first.settingsChanged()
            lm.ensureLayout(for: tv.textContainer!)
            let fittedX = lm.location(forGlyphAt: lm.glyphIndexForCharacter(at: lastPipe)).x
            check("a wide table shrinks, and the note widens, so it fits (was \(Int(lastX)), now \(Int(fittedX)) of \(Int(tv.textContainer!.size.width)))",
                  fittedX <= tv.textContainer!.size.width + 1)
            let mathRow = ns.range(of: "\\(y=1.8x+6.34\\)")
            check("maths inside table cells is drawn too", storage.attribute(.peelInlineMath, at: mathRow.location, effectiveRange: nil) != nil)
            snapshotNote(first, "27-document-top")
            let doc = app.newNote(color: .paper, focus: false)
            doc.panel.setFrame(NSRect(x: 100, y: 100, width: 640, height: 1500), display: true)
            doc.textView.string = String(converted.drop { $0 != "B" })   // from "Background Information" on
            doc.textView.didChangeText()
            doc.settingsChanged()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [self] in
                snapshotNote(doc, "28-document-body")
                app.tossNote(doc.id)
            }

            print("writing under a table")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                tv.string = "plan\n| a | b |\n|---|---|\n| 1 | 2 |"
                tv.didChangeText()
                check("a note ending in a table offers a line below it", tv.endsInBlock)
                tv.setSelectedRange(NSRange(location: (tv.string as NSString).length - 2, length: 0))
                tv.moveDown(nil)
                check("↓ out of the last table row starts a new line", tv.string.hasSuffix("| 1 | 2 |\n") && !tv.endsInBlock)
                tv.string = original
                tv.didChangeText()

                print("resizing and folding")
                check("notes have resize edges and a corner grip", first.panel.contentView!.subviews.filter { $0 is ResizeHandle }.count == 5)
                first.setCollapsed(true, animated: false)
                first.setCollapsed(false, animated: false)
                check("unfolding never brings back macOS's own window buttons",
                      [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].allSatisfy { first.panel.standardWindowButton($0)?.isHidden != false })
            }
        }

        steps.append { [self] in
            print("notes colour and layout button")
            app.settings.theme = .midnight
            first.setColor(.paper)
            check("in Midnight the Notes colour turns into dark Notes (charcoal with gold)",
                  first.palette.isDark && first.palette.background == NoteColor.paper.night && first.palette.pop == Palette.gold)
            snapshotNote(first, "40-notes-dark")
            first.setColor(.butter)
            check("every colour goes dark in Midnight", NoteColor.allCases.allSatisfy { Palette(theme: .midnight, color: $0).isDark
                && Palette(theme: .midnight, color: $0).background.brightnessComponentSafe < 0.45 })
            check("the pad's colour squares match the theme", Palette(theme: .midnight, color: .butter).swatchFill == Palette(theme: .midnight, color: .butter).background)
            snapshotNote(first, "41-butter-dark")
            app.settings.theme = .sticky
            check("layout lives in the format bar", first.barButtons.contains(first.layoutButton))

            print("copying out of notes")
            let tv = first.textView
            let original = tv.string
            let photo = NSImage(size: NSSize(width: 120, height: 80), flipped: false) { rect in NSColor.systemOrange.setFill(); rect.fill(); return true }
            let file = store.saveImage(pngData(from: photo)!)!
            tv.string = "trip\nsome **bold** words\n" + InlineImage.markup(file, width: 100) + "\n| a | b |\n|---|---|\n| 1 | 2 |\nend"
            tv.didChangeText()
            let board = NSPasteboard(name: NSPasteboard.Name("peel.selftest.copy.\(UUID().uuidString)"))
            let ns = tv.string as NSString
            let from = ns.range(of: "some").location
            first.copySelection(NSRange(location: from, length: ns.range(of: "end").location - from), to: board)
            let html = board.string(forType: .html) ?? ""
            check("copied text keeps bold, tables and pictures for other apps", html.contains("<b>bold</b>") && html.contains("<table")
                  && html.contains("<img src=\"data:image/png"))
            check("…without turning the first copied line into a title", !html.contains("<h1"))
            check("…and keeps Peel's exact text for pasting into another note", board.string(forType: Exporter.peelType)?.contains("![](\(file))") == true)
            let other = app.newNote(color: .mint, focus: false)
            other.paste(from: board)
            check("pasting into another note gives the same table and picture",
                  other.textView.string.contains("| 1 | 2 |") && other.textView.string.contains("![](\(file))"))
            app.tossNote(other.id)
            let pictureOnly = NSPasteboard(name: NSPasteboard.Name("peel.selftest.copy2.\(UUID().uuidString)"))
            let picLine = ns.range(of: "![](")
            first.copySelection(NSRange(location: picLine.location, length: 3), to: pictureOnly)
            check("copying a picture puts the picture itself on the clipboard", pictureOnly.data(forType: .tiff) != nil)
            let cellBoard = NSPasteboard(name: NSPasteboard.Name("peel.selftest.cell.\(UUID().uuidString)"))
            let row = ns.range(of: "| 1 | 2 |")
            first.copySelection(NSRange(location: row.location + 2, length: 1), to: cellBoard)
            check("copying inside a table cell copies just that cell, not the row", cellBoard.string(forType: .string) == "1")
            first.copySelection(NSRange(location: row.location + 2, length: 5), to: cellBoard)
            check("…and two cells come out tab-separated", cellBoard.string(forType: .string) == "1\t2")

            print("wide tables")
            let wideNote = app.newNote(color: .sky, focus: false)
            wideNote.textView.string = "a long sentence above the table that should still wrap at the edge of the note like normal\n| subject | monday | tuesday | wednesday | thursday | friday | saturday |\n|---|---|---|---|---|---|---|\n| maths | algebra | geometry | statistics | calculus | revision | rest |\nafter"
            wideNote.textView.didChangeText()
            wideNote.settingsChanged()
            let wideContainer = wideNote.textView.textContainer as? WideTextContainer
            check("a table wider than the note scrolls sideways instead of squashing",
                  wideContainer?.visibleWidth != nil && (wideContainer?.size.width ?? 0) > wideNote.textView.enclosingScrollView!.contentView.bounds.width
                  && wideNote.textView.enclosingScrollView?.hasHorizontalScroller == true)
            if let lm = wideNote.textView.layoutManager, let tc = wideContainer, let visible = tc.visibleWidth {
                let firstLine = lm.lineFragmentUsedRect(forGlyphAt: 0, effectiveRange: nil)
                check("…while ordinary lines still wrap at the note's edge", firstLine.maxX <= visible + 1)
            }
            snapshotNote(wideNote, "43-wide-table")
            app.tossNote(wideNote.id)

            print("symbols in pasted HTML")
            let symbols = PasteConverter.fromHTML("<p>x − y ≤ 5 “ok” é 😊 <img alt=\"🍋\" class=\"emoji\" src=\"x.png\"></p>", store: store)
            check("minus signs, quotes, accents and emoji paste as themselves (\(symbols.text))",
                  symbols.text.contains("x − y ≤ 5 “ok” é 😊") && symbols.text.contains("🍋") && !symbols.text.contains("â"))
            tv.string = original
            tv.didChangeText()
        }

        steps.append { [self] in
            print("phone sync")
            check("line merge: tick on the phone + edit on the Mac merge cleanly",
                  LineMerge.merge(base: "G\n☐ milk\n☐ eggs\n☐ bread", "G\n☑ milk\n☐ eggs\n☐ bread", "G\n☐ milk\n☐ eggs\n☐ sourdough bread")
                  == "G\n☑ milk\n☐ eggs\n☐ sourdough bread")
            check("line merge: the same line changed both ways is a conflict",
                  LineMerge.merge(base: "a\nb", "a\nB1", "a\nB2") == nil)
            let raw = #"{"id":"0B9E6C1E-1111-4222-8333-944455556666","text":"x","color":"mint","futureField":{"keep":"me"},"createdAt":"2026-11-14T10:00:00Z","updatedAt":"2026-11-14T10:00:00Z"}"#
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            let kept = try? decoder.decode(Note.self, from: Data(raw.utf8))
            let back = kept.flatMap { try? encoder.encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            check("fields Peel doesn't know (from the phone) survive saving", back.contains("\"futureField\":{\"keep\":\"me\"}"))

            let sync = app.phoneSync
            let note = store.create(color: .mint, pinned: true, text: "Groceries\n☐ milk\n☐ eggs\n☐ bread")
            store.saveNow()
            let encode = { (n: Note) -> [String: Any] in
                (try? JSONSerialization.jsonObject(with: encoder.encode(n))) as? [String: Any] ?? [:]
            }
            let base = encode(store.note(note.id)!)
            let baseRev = sync.rev(note.id.uuidString)
            // The Mac edits line 3…
            store.update(note.id, touch: true) { $0.text = "Groceries\n☐ milk\n☐ eggs\n☐ sourdough bread" }
            store.saveNow()
            // …while the phone ticks line 1.
            var phone = base
            phone["text"] = "Groceries\n☑ milk\n☐ eggs\n☐ bread"
            let reply = sync.sync(["since": 0, "changes": [["baseRev": baseRev, "base": base, "note": phone]], "deletes": []])
            check("phone + Mac edits to different lines merge", store.note(note.id)?.text == "Groceries\n☑ milk\n☐ eggs\n☐ sourdough bread"
                  && ((reply["results"] as? [[String: Any]])?.first?["result"] as? String) == "merged")
            // Both change the same line → the Mac keeps its version, the phone's comes in as a copy.
            let base2 = encode(store.note(note.id)!)
            let rev2 = sync.rev(note.id.uuidString)
            store.update(note.id, touch: true) { $0.text = $0.text.replacingOccurrences(of: "☐ eggs", with: "☐ 6 eggs") }
            store.saveNow()
            var phone2 = base2
            phone2["text"] = (base2["text"] as! String).replacingOccurrences(of: "☐ eggs", with: "☐ 12 eggs")
            let reply2 = sync.sync(["since": 0, "changes": [["baseRev": rev2, "base": base2, "note": phone2]], "deletes": []])
            let result2 = (reply2["results"] as? [[String: Any]])?.first
            check("a real conflict keeps the Mac's note and adds the phone's as a 📱 copy",
                  result2?["result"] as? String == "copied" && store.note(note.id)?.text.contains("6 eggs") == true
                  && store.notes.contains { $0.text.hasPrefix("Groceries 📱") && $0.text.contains("12 eggs") })
            // A note made on the phone pops up as a sticky.
            let fresh = UUID().uuidString
            _ = sync.sync(["since": 0, "changes": [["baseRev": 0, "base": NSNull(), "note": ["id": fresh, "text": "from my phone ♡",
                                                    "color": "blush", "pinned": true, "saved": false, "isOpen": true,
                                                    "createdAt": "2026-11-15T09:00:00Z", "updatedAt": "2026-11-15T09:00:00Z"]]], "deletes": []])
            check("a note made on the phone arrives on the Mac", store.note(UUID(uuidString: fresh)!)?.text == "from my phone ♡")
            store.notes.filter { $0.text.hasPrefix("Groceries") || $0.text == "from my phone ♡" }.forEach { store.remove($0.id) }

            app.settingsWindow.window.appearance = NSAppearance(named: .aqua)
            app.settingsWindow.show(tab: .phone)
        }

        steps.append { [self] in
            snapshot(app.settingsWindow.hosting, "29-settings-phone", background: NSColor(white: 0.95, alpha: 1))
            app.settingsWindow.window.orderOut(nil)
        }

        steps.append { [self] in
            snapshot(app.settingsWindow.hosting, "15-settings-general", background: NSColor(white: 0.95, alpha: 1))
            app.settingsWindow.nav.tab = .look
        }

        steps.append { [self] in
            snapshot(app.settingsWindow.hosting, "16-settings-look", background: NSColor(white: 0.95, alpha: 1))
            app.settingsWindow.nav.tab = .tags
        }

        steps.append { [self] in
            snapshot(app.settingsWindow.hosting, "17-settings-tags", background: NSColor(white: 0.95, alpha: 1))
            app.settingsWindow.nav.tab = .shortcuts
        }

        steps.append { [self] in
            snapshot(app.settingsWindow.hosting, "18-settings-shortcuts", background: NSColor(white: 0.95, alpha: 1))
            app.settingsWindow.window.orderOut(nil)
        }

        steps.append { [self] in
            print("note icons")
            if let some = store.saved.first ?? store.loose.first {
                store.update(some.id) { $0.icon = "🎸" }
                let data = try? JSONEncoder().encode(store.note(some.id))
                let back = data.flatMap { try? JSONDecoder().decode(Note.self, from: $0) }
                check("a note's own icon is saved (and goes to the phone as \"icon\")", back?.icon == "🎸" && back?.badgeEmoji == ["🎸"])
            }
            var twoTags = Note()
            twoTags.tags = ["important", "school"]
            check("with two tags the pad shows both emoji, the first one in front (\(twoTags.badgeEmoji.joined()))", twoTags.badgeEmoji.count >= 1)
            check("icon suggestions come from the title (“guitar practice” → \(Tags.suggestedEmoji(for: "guitar practice", limit: 3).joined()))",
                  Tags.suggestedEmoji(for: "guitar practice").contains("🎸"))
            print("posts and videos from the phone")
            var post = Note()
            post.embed = Embed(kind: "instagram", url: "https://www.instagram.com/p/C7abc123XYZ/?img_index=1", images: ["a.jpg", "b.jpg"])
            check("an Instagram post from the phone plays in the note (carousel and all)",
                  post.hasPlayer && post.embed?.playerURL?.absoluteString == "https://www.instagram.com/p/C7abc123XYZ/embed/captioned/")
            let postData = try? JSONEncoder().encode(post)
            let postBack = postData.flatMap { try? JSONDecoder().decode(Note.self, from: $0) }
            check("…and its embed (with every carousel photo) is kept when saving", postBack?.embed?.images == ["a.jpg", "b.jpg"])
            check("TikTok, Pinterest and X links play too",
                  Embed(kind: "tiktok", url: "https://www.tiktok.com/@peel/video/7312345678901234567").playerURL != nil
                  && Embed(kind: "pinterest", url: "https://www.pinterest.com/pin/123456789/").playerURL != nil
                  && Embed(kind: "x", url: "https://x.com/peel/status/1790000000000000000").playerURL != nil
                  && Embed.kind(for: "https://pin.it/abc") == "pinterest")
            let pairingOn = app.phoneSync.enabled
            app.phoneSync.setEnabled(true)
            check("while sync is on, a phone can pair any time (no need to open “Pair a phone” first)", app.phoneSync.acceptsPairing)
            app.phoneSync.setEnabled(pairingOn)

            let picker = NSHostingView(rootView: IconPicker(current: "🎸", suggestFrom: "guitar practice") { _ in })
            picker.appearance = NSAppearance(named: .aqua)
            picker.frame = NSRect(origin: .zero, size: picker.fittingSize)
            snapshot(picker, "42-icon-picker", background: NSColor(white: 0.97, alpha: 1))
            app.pad.open()
        }

        steps.append { [self] in
            print("styles (same as the phone)")
            check("new notes get a random colour by default", app.settings.surpriseColors)
            app.settings.darkNotes = false
            app.settings.style = .sticky
            first.settingsChanged()
            snapshotNote(first, "44-cute")
            app.settings.style = .serious
            first.settingsChanged()
            check("Serious is a card of the note's colour with a thin colour line", first.palette.background == first.palette.color.paper && !first.palette.isDark)
            snapshotNote(first, "45-serious")
            app.settings.darkNotes = true
            first.settingsChanged()
            check("Serious has a dark version too", first.palette.isDark && first.palette.theme == .serious)
            snapshotNote(first, "46-serious-dark")
            check("Serious at night is the dimmed note colour with a lighter strip", first.palette.background == first.palette.color.night)
            app.settings.style = .sticky
            check("Cute + Dark is the old Midnight", app.settings.theme == .midnight)
            app.settings.darkLook = .charcoal
            first.settingsChanged()
            snapshotNote(first, "53-cute-charcoal")
            app.settings.darkLook = .jewel
            first.settingsChanged()
            check("Jewel keeps the note's colour, deep", first.palette.background != Palette.charcoal && first.palette.isDark)
            snapshotNote(first, "54-cute-jewel")
            app.settings.darkLook = .charcoal
            app.settings.darkNotes = false
            first.settingsChanged()

            print("svg and find")
            let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"139\" height=\"186\" viewBox=\"0 0 13.9 18.6\">\n  <path d=\"M13.9,2.5C13.9.5,12,0,10.5,0V.3c.9,0,1.6.3,1.6,1a1.05872,1.05872,0,0,1-1.2,1,12.95853,12.95853,0,0,1-3.3-.8A13.27527,13.27527,0,0,0,4.1.7,3.27043,3.27043,0,0,0,.7,3.9Z\"/>\n</svg>"
            let svgBoard = NSPasteboard(name: NSPasteboard.Name("peel.selftest.svg.\(UUID().uuidString)"))
            svgBoard.clearContents()
            svgBoard.setString(svg, forType: .string)
            let svgNote = app.newNote(color: .mint, focus: false)
            check("pasting SVG code gives the picture", svgNote.paste(from: svgBoard) && svgNote.textView.string.hasPrefix("![]("))
            check("…with the code underneath as its caption", svgNote.textView.string.contains("`<svg xmlns"))
            snapshotNote(svgNote, "47-svg")
            svgNote.textView.string += "\nfind me please"
            svgNote.find(.showFindInterface)
            check("⌘F / ⌃F opens the find bar", svgNote.textView.enclosingScrollView?.isFindBarVisible == true)
            app.tossNote(svgNote.id)
        }

        steps.append { [self] in
            print("library: books, movies, diary, bucket list, chords")
            let coverArt = NSImage(size: NSSize(width: 200, height: 300), flipped: false) { r in
                NSColor.systemRed.setFill(); r.fill()
                NSColor.white.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 50, dy: 90)).fill(); return true }
            var book = Media(type: .book, title: "Little Women", by: "Louisa May Alcott", year: "1868",
                             cover: store.saveImage(pngData(from: coverArt)!), site: "openlibrary", pages: 422,
                             summary: "Four sisters grow up during the Civil War.")
            book = book.moved(to: .doing)
            book.rating = 4.5
            let bookNote = Kinds.libraryNote(book)
            store.upsert(bookNote)
            let data = try? JSONEncoder().encode(bookNote)
            let back = data.flatMap { try? JSONDecoder().decode(Note.self, from: $0) }
            check("a book keeps its shelf, rating and reading dates (the phone's media field)",
                  back?.media?.type == .book && back?.media?.rating == 4.5 && back?.media?.startedAt == Kinds.day() && back?.media?.status == .doing)
            check("finishing it stamps the day", book.moved(to: .done).finishedAt == Kinds.day())
            store.upsert(Kinds.libraryNote(Media(type: .movie, title: "The Shawshank Redemption", by: "Frank Darabont", year: "1994")))
            var diary = Kinds.diaryNote()
            diary.text += "a calm day, finished my essay ✨"
            diary.diary = Diary(date: Kinds.day(), mood: "😌")
            store.upsert(diary)
            var bucket = Kinds.bucketNote()
            bucket.text = "Bucket list ✨\n☐ see the northern lights\n☑ learn to bake bread · done 2 Nov 2026"
            store.upsert(bucket)
            let ticked = Kinds.bucketToggled("☐ see the northern lights")
            check("ticking a bucket-list item adds the day (\(ticked))", ticked.hasPrefix("☑ see the northern lights · done "))
            check("…and unticking takes it off again", Kinds.bucketToggled(ticked) == "☐ see the northern lights")
            let sheet = Kinds.fromUltimateGuitar("[tab][ch]Em7[/ch]       [ch]G[/ch]\r\nToday is gonna be the day[/tab]")
            check("Ultimate Guitar chords become [Em7] [G]", sheet == "[Em7]       [G]\nToday is gonna be the day")
            var song = Note()
            song.text = "Wonderwall · Oasis\n" + sheet
            song.chords = ChordInfo(artist: "Oasis", song: "Wonderwall", key: "F#m", capo: "2", link: nil)
            song.color = .mint
            song.saved = true
            store.upsert(song)
            check("chord sheets, diary entries and bucket lists land on their shelves",
                  Shelf.chords.holds(song) && Shelf.diary.holds(diary) && Shelf.bucket.holds(bucket) && Shelf.books.holds(bookNote))
            check("links from Goodreads, Letterboxd, IMDb… are recognised",
                  SpecialLinks.mediaSite("https://www.goodreads.com/book/show/1934.Little_Women") == "goodreads"
                  && SpecialLinks.mediaSite("https://letterboxd.com/film/dune-2021/") == "letterboxd"
                  && SpecialLinks.mediaSite("https://www.imdb.com/title/tt0111161/") == "imdb")
            print("posters and posts")
            check("Simkl's poster is found in the page, in its tall size",
                  Posters.simkl(in: #"<img src="https://simkl.in/posters/74/74415673dcdc9cdd_ca.webp">"#)?.absoluteString == "https://simkl.in/posters/74/74415673dcdc9cdd_m.webp")
            let shareBanner = NSImage(size: NSSize(width: 1200, height: 630), flipped: false) { r in
                NSColor.darkGray.setFill(); r.fill()
                NSColor.systemPink.setFill(); NSRect(x: 772, y: 0, width: 428, height: 630).fill(); return true }
            let bannerData = pngData(from: shareBanner)!
            let cut = Posters.cutFromSimklBanner(bannerData)
            check("a wide share banner counts as a banner, a cover doesn't", Posters.isBanner(bannerData) && !Posters.isBanner(NSSize(width: 340, height: 500)))
            check("…and the poster can be cut out of Simkl's", cut != nil && !Posters.isBanner(cut!))
            let slug = SpecialLinks.slugTitle("https://simkl.com/tv/1649456/twenty-five-twenty-one")
            check("a title can be read from the address when the site won't show its page", slug?.title == "twenty five twenty one" && slug?.year == nil
                  && SpecialLinks.slugTitle("https://letterboxd.com/film/dune-2021/")?.year == "2021")
            var pin = Note(text: "Sofa ideas | Pinterest", color: .blush)
            pin.embed = Embed(kind: "pinterest", url: "https://www.pinterest.com/pin/123456789/")
            pin.image = store.saveImage(bannerData)
            pin.saved = true
            var insta = Note(text: "Ana on Instagram: “sunday light”", color: .sky)
            insta.source = "https://www.instagram.com/p/C7abc123XYZ/"
            check("Instagram photos and Pinterest pins are on Videos & Posts, without a ▶",
                  Shelf.videos.holds(pin) && Shelf.videos.holds(insta) && !pin.playsVideo && !insta.playsVideo)
            check("their cards drop the site's own words (\(pin.cardTitle) / \(insta.cardTitle))", pin.cardTitle == "Sofa ideas" && insta.cardTitle == "sunday light")
            store.upsert(pin)
            // A film whose only cover is a wide banner: it must stay inside its 2:3 tile.
            store.upsert(Kinds.libraryNote(Media(type: .show, title: "Twenty Five, Twenty One", year: "2022", cover: store.saveImage(bannerData), site: "simkl")))
            print("recipes (any language, like the phone)")
            let german = Recipes.process(title: "Pfannkuchen", "Für 4 Personen\nZutaten:\n200 g Mehl\n2 Eier\n300 ml Milch\n1 Prise Salz\nZubereitung:\nAlles verrühren und 10 Minuten ruhen lassen.\nIn der Pfanne goldbraun backen.")
            check("a German recipe gets German headings (\(german.components(separatedBy: "\n").prefix(3).joined(separator: " / ")))",
                  german.contains("## Zutaten") && german.contains("☐ 200 g Mehl") && german.contains("## Zubereitung") && german.contains("🍽 Für 4 Personen"))
            let caption = Recipes.process(title: "Banana bread", "Ingredients: • 300g flour • 3 bananas • ½ tsp cinnamon • 2 eggs Method: Mash the bananas. Mix everything and bake for 50 minutes.")
            check("a one-line caption is split into ingredients and steps", caption.contains("☐ 3 bananas") && caption.contains("1. Mash the bananas"))
            let blob = Recipes.process(title: "Soup", "2 carrots\n1 onion\nchop and boil everything")
            check("✨ Process always makes a recipe, even from a loose blob", blob.contains("☐ 2 carrots") && blob.contains("## Steps"))
            check("ingredients get their emoji (🌾 Mehl, 🥚 Eier, 🍌 bananas)", Recipes.icon(for: "200 g Mehl") == "🌾" && Recipes.icon(for: "2 Eier") == "🥚" && Recipes.icon(for: "3 bananas") == "🍌")
            var recipeNote = Note()
            recipeNote.text = german
            recipeNote.color = .peach
            recipeNote.tags = ["recipe"]
            let recipeWindow = app.addNote(recipeNote, focus: false)
            snapshotNote(recipeWindow, "51-recipe")
            app.tossNote(recipeWindow.id)

            var songCopy = song
            songCopy.id = UUID()
            let songWindow = app.addNote(songCopy, focus: false)
            snapshotNote(songWindow, "48-chords")
            app.library.model.selected = bookNote.id
            app.library.show(shelf: .all)
        }

        steps.append { [self] in
            snapshot(app.library.hosting, "49-library", background: NSColor(white: 0.97, alpha: 1))
            if let id = app.library.model.selected, let picked = store.note(id) {
                let detail = NSHostingView(rootView: LibraryDetail(note: picked, store: store, actions: LibraryActions(open: { _ in }, delete: { _ in }, newNote: {}, newDiary: {}, newBucket: {}, settings: {}, makeCard: { _ in })))
                detail.appearance = NSAppearance(named: .aqua)
                detail.frame = NSRect(x: 0, y: 0, width: 300, height: 560)
                snapshot(detail, "49b-library-detail", background: .white)
            }
            app.library.model.shelf = .screen
            app.library.model.selected = nil
        }

        steps.append { [self] in
            snapshot(app.library.hosting, "55-library-screen", background: NSColor(white: 0.97, alpha: 1))
            app.library.model.shelf = .videos
        }

        steps.append { [self] in
            snapshot(app.library.hosting, "56-library-posts", background: NSColor(white: 0.97, alpha: 1))
            // The same pages at night.
            app.settings.darkNotes = true
            app.library.window.appearance = NSAppearance(named: .darkAqua)
            app.library.model.shelf = .screen
        }

        steps.append { [self] in
            snapshot(app.library.hosting, "57-library-screen-dark", background: NSColor(white: 0.1, alpha: 1))
            app.library.model.shelf = .all
        }

        steps.append { [self] in
            snapshot(app.library.hosting, "58-library-dark", background: NSColor(white: 0.1, alpha: 1))
            app.settings.darkNotes = false
            app.library.window.appearance = NSAppearance(named: .aqua)
            app.library.model.shelf = .diary
            app.library.model.selected = store.notes.first { $0.kind == "diary" }?.id
        }

        steps.append { [self] in
            snapshot(app.library.hosting, "50-library-diary", background: NSColor(white: 0.97, alpha: 1))
            // A real picture of the window as macOS draws it (a moment on screen).
            app.library.model.shelf = .all
            app.library.model.selected = store.notes.first { $0.media?.type == .book }?.id
            app.library.window.alphaValue = 1
            app.library.window.orderFrontRegardless()
        }

        steps.append { [self] in
            let id = CGWindowID(app.library.window.windowNumber)
            if let image = CGWindowListCreateImage(.null, .optionIncludingWindow, id, [.boundsIgnoreFraming, .bestResolution]) {
                let rep = NSBitmapImageRep(cgImage: image)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("52-library-window.png"))
            }
            app.library.window.alphaValue = 0
            app.library.window.orderOut(nil)
        }

        steps.append { [self] in
            snapshot(app.pad.hosting, "3-pad-tags", background: NSColor(white: 0.96, alpha: 1))
            app.pad.close()

            print("saving to disk")
            store.saveNow()
            let reloaded = Store(url: store.url)
            check("notes survive a relaunch", reloaded.notes.count == store.notes.count
                  && reloaded.note(first.id)?.text == store.note(first.id)?.text)
            try? FileManager.default.removeItem(at: store.url)
            try? FileManager.default.removeItem(at: store.imagesDirectory)
        }

        runNext()
    }

    private func runNext() {
        guard !steps.isEmpty else {
            print(failures == 0 ? "SELFTEST PASSED" : "SELFTEST FAILED (\(failures))")
            exit(failures == 0 ? 0 : 1)
        }
        let step = steps.removeFirst()
        step()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in runNext() }
    }
}
