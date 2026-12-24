import AppKit
import Vision

/// What a browser told us about the page in front.
struct PageInfo: Equatable {
    var url: String
    var title: String
    var selection: String
}

/// Everything that turns outside stuff into notes: web pages, the clipboard, dropped things, screenshots.
final class Clipper {
    private unowned let app: AppDelegate
    private var clipboardCount = NSPasteboard.general.changeCount
    private var clipboardChangedAt: Date?
    private var clipboardWatch: Timer?

    private static let safariLike: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    private static let chromiumLike: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
        "company.thebrowser.Browser", "com.brave.Browser", "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    ]

    init(app: AppDelegate) {
        self.app = app
        guard !Stealth else { return }
        // Remember when you last copied something, so "copy, then clip" can include it.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let count = NSPasteboard.general.changeCount
            if count != self.clipboardCount {
                self.clipboardCount = count
                self.clipboardChangedAt = Date()
            }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        clipboardWatch = timer
    }

    // MARK: Building notes (pure, so the self test can check it)

    /// A web clip reads: page title, then what you selected as a quote. Plain text stays as it is.
    static func clipText(page: PageInfo?, text: String?) -> String {
        let body = String((text ?? page?.selection ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(6000))
        guard let page else { return body }
        var lines: [String] = []
        let title = page.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { lines.append(title) }
        for line in body.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { lines.append("> " + trimmed) }
        }
        return lines.joined(separator: "\n")
    }

    /// "https://www.example.com/recipes/lemon-pasta" → "lemon pasta · example.com"
    static func readableTitle(for url: URL) -> String {
        var host = url.host ?? url.absoluteString
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        let last = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        guard !last.isEmpty, last != "/", last.count < 80 else { return host }
        return "\(last) · \(host)"
    }

    static func webURL(in string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(" "), !trimmed.contains("\n"), let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil else { return nil }
        return url
    }

    /// How big a picture note starts out (or grows to, when you add a picture to an empty note at `width`).
    static func size(forPicture image: NSImage, width fixedWidth: CGFloat? = nil) -> NSSize {
        guard image.size.width > 0 else { return NoteController.defaultSize }
        let width = fixedWidth ?? min(max(image.size.width, 260), 440)
        return NSSize(width: width, height: height(forPicture: width * image.size.height / image.size.width))
    }

    /// How tall a note is with a picture (or several) this tall on top, and room for a caption.
    static func height(forPicture tall: CGFloat) -> CGFloat {
        let chrome = NoteController.headerHeight + NoteController.footerHeight
            + (Settings.shared.formatBar == .always ? NoteController.barHeight : 0)
        return max(min(tall, 420) + chrome + 46, 190)
    }

    @discardableResult
    private func addClip(page: PageInfo?, text: String?, picture: Data? = nil, more: [Data] = [], screenshot: Bool = false,
                         pending: [PasteConverter.PendingImage] = []) -> NoteController? {
        // Links that become special notes (same as the phone): books and films, chord sheets, Substack essays.
        if let link = page?.url, !Stealth, picture == nil, special(link) { return nil }
        var note = Note(color: app.nextColor(), pinned: app.settings.pinNewNotes)
        var page = page
        // YouTube: the note becomes a little video player.
        let video = page.flatMap { YouTube.videoID(from: $0.url) }
        if video != nil, let title = page?.title, title.hasSuffix(" - YouTube") { page?.title = String(title.dropLast(10)) }
        note.text = Clipper.clipText(page: page, text: text)
        note.source = page?.url
        note.video = video
        // The same "embed" the phone writes, so a clip made on either side plays on both.
        let embedKind = page.flatMap { Embed.kind(for: $0.url) }
        if let embedKind, embedKind != "substack" {
            note.embed = Embed(kind: embedKind, url: page?.url, title: page?.title)
        }
        var size: NSSize?
        if video != nil { size = NSSize(width: 340, height: 330) }
        else if note.embed?.playerURL != nil { size = NSSize(width: 340, height: 420) }
        if let picture, let name = app.store.saveImage(picture) {
            note.image = name
            note.isScreenshot = screenshot
            if let image = app.store.image(name) { size = Clipper.size(forPicture: image) }
            // Several at once: all of them on the same note, side by side.
            if !more.isEmpty {
                note.photos = [name] + more.compactMap { app.store.saveImage($0) }
                let width: CGFloat = 380
                let grid = PhotoGridView(store: app.store, files: note.photos)
                size = NSSize(width: width, height: Clipper.height(forPicture: grid.wantedHeight(width: width)))
            }
        }
        guard !note.isBlank || note.hasPlayer else { return nil }
        // Things you deliberately captured go straight into saved notes.
        note.saved = page != nil || screenshot
        let controller = app.addNote(note, size: size, focus: false)
        if let video, !Stealth { Clipper.fetchThumbnail(video) { [weak controller] png in controller?.setVideoThumbnail(png) } }
        else if let link = page?.url, note.embed != nil, embedKind != "substack", picture == nil, !Stealth {
            Clipper.fetchPreview(link) { [weak controller] png in controller?.setVideoThumbnail(png) }
        }
        if !pending.isEmpty {
            PasteConverter.download(pending, store: app.store) { [weak controller] token, file in controller?.replaceToken(token, withPicture: file) }
        }
        return controller
    }

    /// Book / film sites, Ultimate Guitar and Substack: fetched in the background, then added as a saved note.
    private func special(_ link: String) -> Bool {
        let store = app.store
        let job: (() async -> Note?)? = SpecialLinks.handles(link) ? { await SpecialLinks.note(for: link, store: store) } : nil
        guard let job else { return false }
        app.toast.show("reading that page…")
        Task { @MainActor [weak self] in
            guard let self else { return }
            if var note = await job() {
                note.isOpen = false
                note.saved = true
                self.app.store.upsert(note)
                self.app.toast.show("added to your library ♡ \(note.title)")
            } else {
                // Couldn't read it: keep the link as an ordinary clip.
                self.app.store.upsert(Note(text: link, color: self.app.nextColor(), pinned: false, saved: true, isOpen: false, source: link))
                self.app.toast.show("saved the link ♡")
            }
        }
        return true
    }

    /// A post's preview picture (og:image) — Instagram only shares it with link-preview robots, so Peel asks like one.
    static func fetchPreview(_ link: String, completion: @escaping (Data) -> Void) {
        guard let url = URL(string: link) else { return }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("facebookexternalhit/1.1", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data, let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                  let range = html.range(of: #"<meta[^>]+property=["']og:image["'][^>]*>"#, options: .regularExpression),
                  let content = html[range].range(of: #"content=["']([^"']+)["']"#, options: .regularExpression) else { return }
            let raw = String(html[range][content]).dropFirst(9).dropLast()
            let address = raw.replacingOccurrences(of: "&amp;", with: "&")
            guard let image = URL(string: address) else { return }
            URLSession.shared.dataTask(with: image) { data, _, _ in
                guard let data, let png = pictureData(downloaded: data) else { return }
                DispatchQueue.main.async { completion(png) }
            }.resume()
        }.resume()
    }

    /// The video's still picture (a public image on YouTube's servers).
    static func fetchThumbnail(_ video: String, completion: @escaping (Data) -> Void) {
        guard let url = URL(string: "https://img.youtube.com/vi/\(video)/hqdefault.jpg") else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let png = pictureData(downloaded: data) else { return }
            DispatchQueue.main.async { completion(png) }
        }.resume()
    }

    // MARK: Web pages

    private func frontBrowser() -> NSRunningApplication? {
        let known = Clipper.safariLike.union(Clipper.chromiumLike)
        if let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier, known.contains(id) {
            return front
        }
        return NSWorkspace.shared.runningApplications.first { known.contains($0.bundleIdentifier ?? "") && !$0.isHidden }
    }

    private enum PageError: Error { case notAllowed, nothingOpen, failed(String) }

    /// Asks the browser (via AppleScript) for the front page's address, title and selected text.
    /// macOS asks for permission the first time, once per browser.
    private func fetchPage(from browser: NSRunningApplication, completion: @escaping (Result<PageInfo, PageError>) -> Void) {
        guard let id = browser.bundleIdentifier else { completion(.failure(.failed("no bundle id"))); return }
        let script: String
        if Clipper.safariLike.contains(id) {
            script = """
            tell application id "\(id)"
                if (count of documents) is 0 then return ""
                set u to URL of front document
                set t to name of front document
                set s to ""
                try
                    set s to (do JavaScript "window.getSelection().toString()" in front document)
                    if s is missing value then set s to ""
                end try
                return u & linefeed & t & linefeed & s
            end tell
            """
        } else {
            script = """
            tell application id "\(id)"
                if (count of windows) is 0 then return ""
                set u to URL of active tab of front window
                set t to title of active tab of front window
                set s to ""
                try
                    set s to (execute active tab of front window javascript "window.getSelection().toString()")
                    if s is missing value then set s to ""
                end try
                return u & linefeed & t & linefeed & s
            end tell
            """
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.terminationHandler = { finished in
            let out = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let err = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            DispatchQueue.main.async {
                if finished.terminationStatus != 0 {
                    completion(.failure(err.contains("-1743") || err.lowercased().contains("not authorized") ? .notAllowed : .failed(err)))
                } else if let page = Clipper.parsePage(out) {
                    completion(.success(page))
                } else {
                    completion(.failure(.nothingOpen))
                }
            }
        }
        do { try process.run() } catch { completion(.failure(.failed(error.localizedDescription))) }
    }

    /// The page showing in a browser's front tab, if Peel is allowed to ask (nil otherwise).
    func currentPage(of browser: NSRunningApplication, completion: @escaping (PageInfo?) -> Void) {
        fetchPage(from: browser) { result in
            if case .success(let page) = result { completion(page) } else { completion(nil) }
        }
    }

    static func parsePage(_ output: String) -> PageInfo? {
        let parts = output.trimmingCharacters(in: .newlines).split(separator: "\n", maxSplits: 2, omittingEmptySubsequences: false)
        guard let first = parts.first, webURL(in: String(first)) != nil else { return nil }
        return PageInfo(url: String(first),
                        title: parts.count > 1 ? String(parts[1]) : "",
                        selection: parts.count > 2 ? String(parts[2]) : "")
    }

    /// Text you copied in the last minute counts as "what I want from this page".
    private func recentlyCopiedText() -> String? {
        guard let changed = clipboardChangedAt, Date().timeIntervalSince(changed) < 60,
              let text = NSPasteboard.general.string(forType: .string),
              Clipper.webURL(in: text) == nil else { return nil }
        return text
    }

    /// Clips the page in the front browser window. `text` / `picture` are used when something was dropped.
    func clipPage(text: String? = nil, picture: Data? = nil) {
        guard !Stealth else { return }
        guard let browser = frontBrowser() else {
            if text != nil || picture != nil {
                addClip(page: nil, text: text, picture: picture)
            } else {
                app.toast.show("open a page in Safari, Chrome, Arc, Brave or Edge first")
            }
            return
        }
        let name = browser.localizedName ?? "your browser"
        fetchPage(from: browser) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let page):
                let chosen = text ?? (page.selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? self.recentlyCopiedText() : nil)
                self.addClip(page: page, text: chosen, picture: picture)
            case .failure(let error):
                if text != nil || picture != nil {
                    self.addClip(page: nil, text: text, picture: picture)
                    return
                }
                switch error {
                case .notAllowed:
                    self.app.toast.show("allow Peel to control \(name) in System Settings › Privacy & Security › Automation", seconds: 9)
                case .nothingOpen:
                    self.app.toast.show("no page open in \(name)")
                case .failed:
                    self.app.toast.show("couldn't read the page from \(name)")
                }
            }
        }
    }

    // MARK: Clipboard and drops

    func newFromClipboard() {
        if !handle(NSPasteboard.general, fromWeb: false) {
            app.toast.show("nothing on the clipboard to make a note from")
        }
    }

    /// Services › Add to Peel: a picture becomes a picture note; words become a tidy note.
    @discardableResult
    func addFromService(_ pasteboard: NSPasteboard) -> Bool {
        let added = handle(pasteboard, fromWeb: false)
        if added { app.toast.show("added to peel ♡") }
        return added
    }

    /// Something was dropped on the corner pad.
    func handleDrop(_ pasteboard: NSPasteboard) -> Bool {
        handle(pasteboard, fromWeb: true)
    }

    /// Whether a dragged picture really came off a web page: it carries a web address (files and screenshots
    /// don't) and the browser is the app in front. A browser merely being open says nothing.
    private func cameFromBrowser(_ pasteboard: NSPasteboard) -> Bool {
        guard !Stealth, Clipper.carriesWebAddress(pasteboard),
              let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return Clipper.safariLike.union(Clipper.chromiumLike).contains(front)
    }

    static func carriesWebAddress(_ pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        guard !types.contains(.fileURL) else { return false }
        return types.contains(.html) || pasteboard.string(forType: .URL).flatMap(webURL(in:)) != nil
    }

    private func handle(_ pasteboard: NSPasteboard, fromWeb: Bool) -> Bool {
        let text = pasteboard.string(forType: .string)
        let linkName = pasteboard.string(forType: NSPasteboard.PasteboardType("public.url-name"))

        // A picture (dragged off a page, an image file, or a copied image) — checked first, because
        // pictures dragged from the web also carry their web address.
        let found = pictures(from: pasteboard)
        if let first = found.first {
            if fromWeb, found.count == 1, !first.isScreenshot, cameFromBrowser(pasteboard) {
                clipPage(picture: first.data)
            } else {
                addPictures(found)
            }
            return true
        }

        // SVG code: a picture note with the code as its caption.
        if let text, let source = SVG.source(in: text), let png = SVG.picture(from: source) {
            addClip(page: nil, text: SVG.noteCaption(source), picture: png)
            return true
        }

        // A link (dragged from a page, the address bar, or copied).
        if let raw = pasteboard.string(forType: .URL) ?? text, let url = Clipper.webURL(in: raw) {
            let title = linkName ?? Clipper.readableTitle(for: url)
            addClip(page: PageInfo(url: url.absoluteString, title: title, selection: ""), text: nil)
            return true
        }

        // A picture (dragged image, image file, or copied image).
        let hasFile = pasteboard.types?.contains(.fileURL) == true
        if text == nil || hasFile, let png = NSImage(pasteboard: pasteboard).flatMap({ pictureData(from: $0) }) {
            if fromWeb, cameFromBrowser(pasteboard) {
                clipPage(picture: png)
            } else {
                addClip(page: nil, text: nil, picture: png)
            }
            return true
        }

        // Plain text: if it came out of a browser, keep where it came from.
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if fromWeb, !Stealth, let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
               Clipper.safariLike.union(Clipper.chromiumLike).contains(front) {
                clipPage(text: text)
            } else if let converted = PasteConverter.convert(pasteboard, store: app.store), !converted.text.isEmpty {
                // Tables stay tables, lists stay lists, pictures come along.
                addClip(page: nil, text: converted.text, pending: converted.pending)
            } else {
                addClip(page: nil, text: text)
            }
            return true
        }
        return false
    }

    // MARK: Screenshots

    /// Drag out an area (like ⇧⌘4) and it lands on a floating note.
    func screenshot() {
        guard !Stealth else { return }
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            app.toast.show("allow Peel under System Settings › Privacy & Security › Screen Recording, then try again", seconds: 9)
            return
        }
        app.pad.close()
        let destination = app.store.newImageURL()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", destination.path]
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                // Pressing Esc leaves no file behind.
                guard let self, let data = try? Data(contentsOf: destination) else { return }
                try? FileManager.default.removeItem(at: destination)
                self.addPicture(data, screenshot: true)
            }
        }
        do { try process.run() } catch { app.toast.show("couldn't start the screenshot tool") }
    }

    @discardableResult
    func addPicture(_ png: Data, screenshot: Bool) -> NoteController? {
        addClip(page: nil, text: nil, picture: png, screenshot: screenshot)
    }

    /// One picture, or several at once: they share a note.
    @discardableResult
    func addPictures(_ pictures: [IncomingPicture]) -> NoteController? {
        guard let first = pictures.first else { return nil }
        return addClip(page: nil, text: nil, picture: first.data, more: pictures.dropFirst().map(\.data),
                       screenshot: pictures.allSatisfy(\.isScreenshot))
    }

    /// Reads the words in a note's picture (on this Mac, nothing is uploaded) and adds them to the note.
    func grabText(from id: UUID, picture: String? = nil) {
        guard let name = picture ?? app.store.note(id)?.image, let image = app.store.image(name),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            DispatchQueue.main.async {
                guard let self else { return }
                if lines.isEmpty {
                    self.app.toast.show("couldn't find any text in that picture")
                } else if let controller = self.app.windows.controller(for: id) {
                    controller.append(lines.joined(separator: "\n"))
                } else {
                    self.app.store.update(id, touch: true) { $0.text += ($0.text.isEmpty ? "" : "\n") + lines.joined(separator: "\n") }
                }
            }
        }
    }
}
