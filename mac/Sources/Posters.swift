import AppKit

/// Finds the real poster for a film or show. Sites hand out a wide "share banner" for link previews
/// (Simkl's has the title, an advert and a small poster on it), which looks broken in a 2:3 cover.
enum Posters {
    /// Wider than it is tall: a banner or a still, not a cover. (Square artwork is fine.)
    static func isBanner(_ size: NSSize) -> Bool { size.width > size.height * 1.15 }

    static func isBanner(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else { return false }
        return isBanner(NSSize(width: width, height: height))
    }

    /// The portrait poster on a Simkl page. Their picture names end in a size (_m is the tall one, 340 wide, never cropped).
    /// The page also shows posters of similar titles; the first one belongs to the page itself.
    static func simkl(in html: String) -> URL? {
        let page = html.replacingOccurrences(of: "\\/", with: "/")
        guard let found = page.range(of: #"/posters/\d+/[0-9a-zA-Z]+"#, options: .regularExpression) else { return nil }
        return URL(string: "https://simkl.in\(page[found])_m.webp")
    }

    /// Simkl's banner carries the whole poster at full height against its right edge (428 of 1200 × 630 pixels): cut that part out.
    static func cutFromSimklBanner(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width > image.height else { return nil }
        let width = Int((Double(image.height) * 0.68).rounded())
        guard let poster = image.cropping(to: CGRect(x: image.width - width, y: 0, width: width, height: image.height)) else { return nil }
        return pictureData(from: NSImage(cgImage: poster, size: NSSize(width: width, height: image.height)))
    }

    static func download(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Mozilla/5.0 (Macintosh) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
        return pictureData(downloaded: data)
    }

    /// The best cover for a book / film / show: the site's own poster, then the catalogues, and a banner only if
    /// there is nothing better.
    static func best(for media: Media, page html: String?, base: URL?) async -> Data? {
        if media.site == "simkl", let html, let url = simkl(in: html), let poster = await download(url), !isBanner(poster) { return poster }
        var banner: Data?
        if let html, let address = SpecialLinks.meta(html, "og:image"), let url = URL(string: address, relativeTo: base),
           let picture = await download(url) {
            if !isBanner(picture) { return picture }
            banner = picture
        }
        if media.site == "simkl", let banner, let poster = cutFromSimklBanner(banner) { return poster }
        if let poster = await fromCatalogue(media) { return poster }
        return banner
    }

    /// Same title (and year, if we know it) in Open Library, Apple's catalogue or TVmaze.
    private static func fromCatalogue(_ media: Media) async -> Data? {
        let hits = await MediaSearch.search(media.type, media.title).filter { $0.coverURL != nil }
        func same(_ a: String) -> String { a.lowercased().filter { $0.isLetter || $0.isNumber } }
        let named = hits.filter { same($0.title) == same(media.title) }
        guard let url = (named.first { media.year == nil || $0.year == media.year } ?? named.first)?.coverURL else { return nil }
        return await download(url)
    }
}
