import AppKit
import UniformTypeIdentifiers

/// Peel in the Share menu (Safari, Photos, Finder, Notes…). It passes what you shared to Peel and closes straight away.
@objc(PeelShareViewController)
final class PeelShareViewController: NSViewController {
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        var urls: [URL] = []
        var texts: [String] = []
        var images: [NSImage] = []
        var title: String?
        let group = DispatchGroup()
        let lock = NSLock()

        for item in items {
            if let name = item.attributedContentText?.string ?? item.attributedTitle?.string,
               !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { title = name }
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { value, _ in
                        var image: NSImage?
                        if let url = value as? URL { image = NSImage(contentsOf: url) }
                        else if let data = value as? Data { image = NSImage(data: data) }
                        else if let picture = value as? NSImage { image = picture }
                        lock.lock(); if let image { images.append(image) }; lock.unlock()
                        group.leave()
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { value, _ in
                        var url: URL?
                        if let link = value as? URL { url = link }
                        else if let data = value as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                        else if let text = value as? String { url = URL(string: text) }
                        lock.lock(); if let url { urls.append(url) }; lock.unlock()
                        group.leave()
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { value, _ in
                        var text: String?
                        if let string = value as? String { text = string }
                        else if let data = value as? Data { text = String(data: data, encoding: .utf8) }
                        else if let attributed = value as? NSAttributedString { text = attributed.string }
                        lock.lock(); if let text { texts.append(text) }; lock.unlock()
                        group.leave()
                    }
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            let board = NSPasteboard(name: NSPasteboard.Name("local.peel.share"))
            board.clearContents()
            if !images.isEmpty {
                // Every picture you shared (up to ten), not just the first.
                board.writeObjects(images)
            } else if let url = urls.first {
                if url.isFileURL, let image = NSImage(contentsOf: url) {
                    board.writeObjects([image])
                } else {
                    board.declareTypes([.URL, .string, NSPasteboard.PasteboardType("public.url-name")], owner: nil)
                    board.setString(url.absoluteString, forType: .URL)
                    board.setString(url.absoluteString, forType: .string)
                    if let title { board.setString(title, forType: NSPasteboard.PasteboardType("public.url-name")) }
                }
            } else {
                let text = ([title].compactMap { $0 } + texts).joined(separator: "\n")
                board.setString(text, forType: .string)
            }
            if let open = URL(string: "peel://share") { NSWorkspace.shared.open(open) }
            self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
        }
    }
}
