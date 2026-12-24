import AppKit

/*
 * Special kinds of notes, shared with Peel for Android (docs/MAC-PARITY.md §6): books / movies / shows,
 * diary entries, bucket lists and chord sheets. They're ordinary notes with a few extra JSON fields,
 * kept in `extras` so both apps read each other's notes.
 */

extension JSONValue {
    var string: String? { if case .string(let s) = self, !s.isEmpty { return s }; return nil }
    var number: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        default: return nil
        }
    }
    var object: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
}

// MARK: - Books, movies, shows

struct Media: Equatable {
    enum Kind: String, CaseIterable { case book, movie, show
        var label: String { ["book": "Book", "movie": "Movie", "show": "Show"][rawValue]! }
        var emoji: String { ["book": "📚", "movie": "🎬", "show": "📺"][rawValue]! }
    }
    enum Status: String, CaseIterable { case want, doing, done }

    var type: Kind
    var title: String
    var by: String?
    var year: String?
    var cover: String?
    var status: Status = .want
    var rating: Double?
    var startedAt: String?
    var finishedAt: String?
    var link: String?
    var site: String?
    var genres: [String] = []
    var pages: Int?
    var runtime: Int?
    var summary: String?

    func label(_ s: Status? = nil) -> String {
        switch s ?? status {
        case .want: return type == .book ? "Want to read" : "Want to watch"
        case .doing: return type == .book ? "Reading" : "Watching"
        case .done: return type == .book ? "Read" : "Watched"
        }
    }

    /// The short names used for the shelf's on/off filters and sections:
    /// Reading / Want to read / Read, or Watching / Watchlist / Watched.
    static func shortLabel(_ s: Status, for type: Kind) -> String {
        switch s {
        case .want: return type == .book ? "Want to read" : "Watchlist"
        case .doing: return type == .book ? "Reading" : "Watching"
        case .done: return type == .book ? "Read" : "Watched"
        }
    }

    var siteLabel: String? {
        ["goodreads": "Goodreads", "fable": "Fable", "letterboxd": "Letterboxd", "imdb": "IMDb", "trakt": "Trakt",
         "simkl": "Simkl", "openlibrary": "Open Library", "itunes": "Apple TV", "tvmaze": "TVmaze"][site ?? ""]
    }

    /// Changing the status stamps the start and finish dates, like a reading log.
    func moved(to next: Status) -> Media {
        var m = self
        let today = Kinds.day()
        m.status = next
        switch next {
        case .doing: m.startedAt = startedAt ?? today; m.finishedAt = nil
        case .done: m.startedAt = startedAt ?? today; m.finishedAt = today
        case .want: break
        }
        return m
    }

    init(type: Kind, title: String, by: String? = nil, year: String? = nil, cover: String? = nil, link: String? = nil,
         site: String? = nil, genres: [String] = [], pages: Int? = nil, runtime: Int? = nil, summary: String? = nil) {
        self.type = type; self.title = title; self.by = by; self.year = year; self.cover = cover; self.link = link
        self.site = site; self.genres = genres; self.pages = pages; self.runtime = runtime; self.summary = summary
    }

    init?(_ value: JSONValue?) {
        guard let o = value?.object, let raw = o["type"]?.string, let type = Kind(rawValue: raw), let title = o["title"]?.string else { return nil }
        self.type = type; self.title = title
        by = o["by"]?.string; cover = o["cover"]?.string
        year = o["year"]?.string ?? o["year"]?.number.map { String(Int($0)) }
        status = Status(rawValue: o["status"]?.string ?? "") ?? .want
        rating = o["rating"]?.number
        startedAt = o["startedAt"]?.string; finishedAt = o["finishedAt"]?.string
        link = o["link"]?.string; site = o["site"]?.string; summary = o["summary"]?.string
        pages = o["pages"]?.number.map(Int.init); runtime = o["runtime"]?.number.map(Int.init)
        if case .array(let list)? = o["genres"] { genres = list.compactMap(\.string) }
    }

    /// Writes over the original object, so fields a newer phone app added survive.
    func json(over original: JSONValue? = nil) -> JSONValue {
        var o = original?.object ?? [:]
        func put(_ key: String, _ value: JSONValue?) { o[key] = value }
        put("type", .string(type.rawValue)); put("title", .string(title))
        put("by", by.map(JSONValue.string)); put("year", year.map(JSONValue.string)); put("cover", cover.map(JSONValue.string))
        put("status", .string(status.rawValue)); put("rating", rating.map(JSONValue.number))
        put("startedAt", startedAt.map(JSONValue.string)); put("finishedAt", finishedAt.map(JSONValue.string))
        put("link", link.map(JSONValue.string)); put("site", site.map(JSONValue.string))
        put("genres", genres.isEmpty ? nil : .array(genres.map(JSONValue.string)))
        put("pages", pages.map { .number(Double($0)) }); put("runtime", runtime.map { .number(Double($0)) })
        put("summary", summary.map(JSONValue.string))
        return .object(o)
    }
}

// MARK: - Diary, bucket list, chords

struct Diary: Equatable {
    var date: String
    var mood: String?
    static let moods = ["😊", "🥰", "😌", "😴", "🤔", "😢", "😤", "🤩"]
}

struct ChordInfo: Equatable {
    var artist: String?, song: String?, key: String?, capo: String?, link: String?
}

enum Kinds {
    static func day(_ date: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// "Wednesday, 18 November"
    static func diaryHeading(_ date: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: date) else { return date }
        let out = DateFormatter(); out.dateFormat = "EEEE, d MMMM"
        return out.string(from: d)
    }

    /// " · done 18 Nov 2026"
    static func doneStamp(_ date: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "d MMM yyyy"
        return " · done " + f.string(from: date)
    }

    private static let stamp = try! NSRegularExpression(pattern: #" · done \d{1,2} \w{3,9} \d{4}$"#)

    /// Bucket lists: ticking adds " · done 18 Nov 2026"; unticking takes it off again.
    static func bucketToggled(_ line: String) -> String {
        let tabs = String(line.prefix { $0 == "\t" })
        let rest = String(line.dropFirst(tabs.count))
        func unstamped(_ s: String) -> String {
            stamp.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        }
        if rest.hasPrefix("☐ ") { return tabs + "☑ " + unstamped(String(rest.dropFirst(2))) + doneStamp() }
        if rest.hasPrefix("☑ ") { return tabs + "☐ " + unstamped(String(rest.dropFirst(2))) }
        return line
    }

    /// A chord in brackets: [Am], [G/B], [F#m7], [Bbsus4]…
    static let chord = try! NSRegularExpression(pattern: #"\[([A-G][#b♯♭]?(?:maj|min|m|dim|aug|sus|add)?\d{0,2}(?:sus\d|add\d{1,2}|b\d|#\d)*(?:/[A-G][#b♯♭]?)?)\]"#)

    /// Ultimate Guitar's "[ch]Am[/ch]" → Peel's "[Am]"; [tab] markers go.
    static func fromUltimateGuitar(_ content: String) -> String {
        var s = content.replacingOccurrences(of: "\r", with: "")
        s = s.replacingOccurrences(of: #"\[ch\](.*?)\[/ch\]"#, with: "[$1]", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[/?tab\]"#, with: "", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension Note {
    /// "diary", "bucket", "chords" (or nil for an ordinary note).
    var kind: String? {
        get { extras["kind"]?.string }
        set { extras["kind"] = newValue.map(JSONValue.string) }
    }

    var media: Media? {
        get { Media(extras["media"]) }
        set { extras["media"] = newValue?.json(over: extras["media"]) }
    }

    var diary: Diary? {
        get {
            guard kind == "diary" else { return nil }
            let o = extras["diary"]?.object
            return Diary(date: o?["date"]?.string ?? Kinds.day(createdAt), mood: o?["mood"]?.string)
        }
        set {
            guard let newValue else { extras["diary"] = nil; return }
            kind = "diary"
            var o = extras["diary"]?.object ?? [:]
            o["date"] = .string(newValue.date)
            o["mood"] = newValue.mood.map(JSONValue.string)
            extras["diary"] = .object(o)
        }
    }

    var chords: ChordInfo? {
        get {
            guard kind == "chords" else { return nil }
            let o = extras["chords"]?.object
            return ChordInfo(artist: o?["artist"]?.string, song: o?["song"]?.string, key: o?["key"]?.string,
                             capo: o?["capo"]?.string ?? o?["capo"]?.number.map { String(Int($0)) }, link: o?["link"]?.string)
        }
        set {
            guard let c = newValue else { extras["chords"] = nil; return }
            kind = "chords"
            var o: [String: JSONValue] = [:]
            for (k, v) in [("artist", c.artist), ("song", c.song), ("key", c.key), ("capo", c.capo), ("link", c.link)] {
                if let v { o[k] = .string(v) }
            }
            extras["chords"] = .object(o)
        }
    }

    var isRecipe: Bool {
        tags.contains { $0.localizedCaseInsensitiveContains("recipe") } || text.contains("\n## Ingredients")
    }
}

// MARK: - Shelves (the library's sidebar)

enum Shelf: String, CaseIterable, Identifiable {
    case all, recipes, books, screen, bucket, diary, chords, videos
    var id: String { rawValue }
    var label: String {
        ["all": "All Notes", "recipes": "Recipes", "books": "Books", "screen": "Movies & Shows", "bucket": "Lists",
         "diary": "Diary", "chords": "Chords", "videos": "Videos & Posts"][rawValue]!
    }
    var symbol: String {
        ["all": "note.text", "recipes": "fork.knife", "books": "books.vertical", "screen": "film", "bucket": "star.circle",
         "diary": "book.closed", "chords": "guitars", "videos": "photo.on.rectangle"][rawValue]!
    }
    func holds(_ note: Note) -> Bool {
        switch self {
        case .all: return true
        case .recipes: return note.isRecipe
        case .books: return note.media?.type == .book
        case .screen: return note.media.map { $0.type != .book } ?? false
        // Every list with checkboxes, not just ones made as bucket lists.
        case .bucket: return note.kind == "bucket" || note.text.contains("☐") || note.text.contains("☑")
        case .diary: return note.kind == "diary"
        case .chords: return note.kind == "chords"
        // Videos, and photo posts and pins too (only the videos get a ▶).
        case .videos: return note.playsVideo || note.isPost
        }
    }
}

// MARK: - Searching the catalogues (no accounts or keys)

struct MediaHit: Identifiable, Equatable {
    let id = UUID()
    var type: Media.Kind
    var title: String
    var by: String?
    var year: String?
    var coverURL: URL?
    var link: String?
    var site: String
    var genres: [String] = []
    var pages: Int?
    var runtime: Int?
    var summary: String?
    var workKey: String?
}

enum MediaSearch {
    private static func get(_ url: URL, agent: String = "Peel-Notes/1.0") async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        return try? await URLSession.shared.data(for: request).0
    }

    static func search(_ type: Media.Kind, _ query: String) async -> [MediaHit] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, let term = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return [] }
        if type == .book {
            guard let url = URL(string: "https://openlibrary.org/search.json?limit=20&fields=key,title,author_name,first_publish_year,cover_i,number_of_pages_median&q=\(term)"),
                  let data = await get(url),
                  let docs = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["docs"] as? [[String: Any]] else { return [] }
            return docs.compactMap { d in
                guard let title = d["title"] as? String else { return nil }
                let key = d["key"] as? String
                return MediaHit(type: .book, title: title, by: (d["author_name"] as? [String])?.first,
                                year: (d["first_publish_year"] as? Int).map(String.init),
                                coverURL: (d["cover_i"] as? Int).flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-L.jpg") },
                                link: key.map { "https://openlibrary.org\($0)" }, site: "openlibrary",
                                pages: d["number_of_pages_median"] as? Int, workKey: key)
            }
        }
        if type == .show, let url = URL(string: "https://api.tvmaze.com/search/shows?q=\(term)"), let data = await get(url),
           let found = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !found.isEmpty {
            return found.compactMap { $0["show"] as? [String: Any] }.compactMap { show in
                guard let title = show["name"] as? String else { return nil }
                let image = show["image"] as? [String: Any]
                let summary = (show["summary"] as? String)?.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                return MediaHit(type: .show, title: title, year: (show["premiered"] as? String).map { String($0.prefix(4)) },
                                coverURL: (image?["original"] as? String).flatMap(URL.init(string:)), link: show["url"] as? String, site: "tvmaze",
                                genres: show["genres"] as? [String] ?? [], runtime: show["averageRuntime"] as? Int,
                                summary: summary.map(SpecialLinks.decode))
            }
        }
        // Films (and shows, if TVmaze can't be reached): Apple's catalogue.
        let (media, entity) = type == .movie ? ("movie", "movie") : ("tvShow", "tvSeason")
        guard let url = URL(string: "https://itunes.apple.com/search?limit=25&media=\(media)&entity=\(entity)&term=\(term)"),
              let data = await get(url),
              let results = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["results"] as? [[String: Any]] else { return [] }
        var hits: [MediaHit] = results.compactMap { r in
            let title = type == .movie ? r["trackName"] as? String
                : (r["artistName"] as? String) ?? (r["collectionName"] as? String)?.components(separatedBy: ", Season").first
            guard let title else { return nil }
            return MediaHit(type: type, title: title, by: type == .movie ? r["artistName"] as? String : nil,
                            year: (r["releaseDate"] as? String).map { String($0.prefix(4)) },
                            coverURL: (r["artworkUrl100"] as? String).flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "600x600")) },
                            link: (r["trackViewUrl"] ?? r["collectionViewUrl"]) as? String, site: "itunes",
                            genres: [r["primaryGenreName"] as? String].compactMap { $0 },
                            runtime: (r["trackTimeMillis"] as? Int).map { $0 / 60_000 }, summary: r["longDescription"] as? String)
        }
        // A show comes back once per season; keep the earliest.
        if type == .show {
            var seen: [String: MediaHit] = [:]
            for hit in hits { let k = hit.title.lowercased(); if (seen[k]?.year ?? "9999") > (hit.year ?? "9999") { seen[k] = hit } }
            hits = hits.filter { seen[$0.title.lowercased()]?.id == $0.id }
        }
        return hits
    }

    /// A search result as a library note (with its cover saved in Peel's pictures).
    static func note(for hit: MediaHit, store: Store) async -> Note {
        var summary = hit.summary
        if summary == nil, let key = hit.workKey, let url = URL(string: "https://openlibrary.org\(key).json"),
           let data = await get(url), let work = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            summary = (work["description"] as? String) ?? (work["description"] as? [String: Any])?["value"] as? String
        }
        var cover: String?
        if let url = hit.coverURL, let data = await get(url), let png = pictureData(downloaded: data) {
            cover = await MainActor.run { store.saveImage(png) }
        }
        var media = Media(type: hit.type, title: hit.title, by: hit.by, year: hit.year, cover: cover, link: hit.link, site: hit.site,
                          genres: hit.genres, pages: hit.pages, runtime: hit.runtime, summary: summary.map { String($0.prefix(1500)) })
        media.status = .want
        return Kinds.libraryNote(media)
    }
}

extension Kinds {
    /// A new library entry: the title line, room for your thoughts, and the media details.
    static func libraryNote(_ media: Media) -> Note {
        var note = Note()
        note.text = media.title + "\n"
        note.color = media.type == .book ? .sky : (media.type == .movie ? .lilac : .blush)
        note.media = media
        note.saved = true
        note.isOpen = false
        return note
    }

    static func diaryNote(date: Date = Date()) -> Note {
        var note = Note()
        let day = Kinds.day(date)
        note.text = Kinds.diaryHeading(day) + "\n"
        note.color = .blush
        note.diary = Diary(date: day, mood: nil)
        note.saved = true
        return note
    }

    static func bucketNote() -> Note {
        var note = Note()
        note.text = "Bucket list ✨\n☐ "
        note.color = .mint
        note.kind = "bucket"
        note.saved = true
        return note
    }
}

// MARK: - Links that become special notes

enum SpecialLinks {
    /// Book / movie / show sites whose links become library entries.
    static func mediaSite(_ url: String) -> String? {
        let u = url.lowercased()
        if u.contains("goodreads.com/book") { return "goodreads" }
        if u.contains("fable.co/"), u.contains("/book") || u.contains("/b/") { return "fable" }
        if u.contains("letterboxd.com/film/") || u.contains("boxd.it/") { return "letterboxd" }
        if u.contains("imdb.com/title/") { return "imdb" }
        if u.contains("trakt.tv/movies/") || u.contains("trakt.tv/shows/") { return "trakt" }
        if u.contains("simkl.com/movies/") || u.contains("simkl.com/tv/") || u.contains("simkl.com/anime/") { return "simkl" }
        if u.contains("openlibrary.org/works/") || u.contains("openlibrary.org/books/") { return "openlibrary" }
        return nil
    }

    static func isChords(_ url: String) -> Bool { url.lowercased().contains("ultimate-guitar.com/") }

    static func isSubstack(_ url: String) -> Bool { url.contains("substack.com/p/") }

    /// Can this link become a card (book / film / show), a chord sheet or an essay?
    static func handles(_ url: String) -> Bool { mediaSite(url) != nil || isChords(url) || isSubstack(url) }

    /// Fetches what a link is and builds its special note (nil if the page couldn't be read).
    static func note(for link: String, store: Store) async -> Note? {
        if let site = mediaSite(link) { return await mediaNote(link, site: site, store: store) }
        if isChords(link) { return await chordsNote(link) }
        if isSubstack(link) { return await substackNote(link, store: store) }
        return nil
    }

    /// The link in a plain link note (its source, or a lone address as its text).
    static func link(in note: Note) -> String? {
        if let source = note.source, handles(source) { return source }
        let text = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return handles(text) && !text.contains(" ") ? text : nil
    }

    static func fetch(_ url: URL, agent: String) async -> String? {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        guard let data = try? await URLSession.shared.data(for: request).0 else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    static func meta(_ html: String, _ name: String) -> String? {
        let pattern = #"<meta[^>]+(?:property|name)=["']"# + NSRegularExpression.escapedPattern(for: name) + #"["'][^>]*>"#
        guard let tag = html.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
              let content = html[tag].range(of: #"content=(["'])(.*?)\1"#, options: .regularExpression) else { return nil }
        let raw = html[tag][content].dropFirst(9).dropLast()
        return decode(String(raw))
    }

    static func decode(_ s: String) -> String {
        var out = s
        for (a, b) in [("&quot;", "\""), ("&#039;", "'"), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&"), ("&#x27;", "'")] {
            out = out.replacingOccurrences(of: a, with: b)
        }
        return out
    }

    /// Goodreads, Fable, Letterboxd, IMDb, Trakt, Simkl: a pretty library card from the page's preview info.
    static func mediaNote(_ link: String, site: String, store: Store) async -> Note? {
        guard let url = URL(string: link) else { return nil }
        // Link-preview robots get the real page where browsers sometimes get a bot check (IMDb).
        var html = await fetch(url, agent: "facebookexternalhit/1.1")
        if html.flatMap({ meta($0, "og:title") }) == nil { html = await fetch(url, agent: "Mozilla/5.0 (Macintosh) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15") }
        guard let html, var title = meta(html, "og:title") else { return await fromAddress(link, site: site, store: store) }
        let description = meta(html, "og:description") ?? meta(html, "description")
        let ogType = meta(html, "og:type") ?? ""
        let type: Media.Kind = ["goodreads", "fable", "openlibrary"].contains(site) ? .book
            : (link.contains("/shows/") || link.contains("/tv/") || ogType.contains("tv_show") || title.contains("TV Series") || ogType.contains("episode") ? .show : .movie)
        title = title.replacingOccurrences(of: #"\s*[|•–-]\s*(IMDb|Letterboxd|Goodreads|Trakt|Simkl|Fable|Open Library).*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s*⭐.*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{200E}", with: "").trimmingCharacters(in: .whitespaces)
        var by = meta(html, "books:author").flatMap { $0.hasPrefix("http") ? nil : $0 }
        if type == .book, let r = title.range(of: #"\s+by\s+"#, options: .regularExpression) {
            by = by ?? String(title[r.upperBound...]); title = String(title[..<r.lowerBound])
        }
        if let r = title.range(of: #"\s+directed by\s+"#, options: [.regularExpression, .caseInsensitive]) {
            by = String(title[r.upperBound...]); title = String(title[..<r.lowerBound])
        }
        var year: String?
        if let r = title.range(of: #"\s*\((?:TV Series |TV Mini Series )?(\d{4})(?:[–-]\d{0,4}\s*)?\)\s*$"#, options: .regularExpression) {
            year = title[r].range(of: #"\d{4}"#, options: .regularExpression).map { String(title[r][$0]) }
            title = String(title[..<r.lowerBound])
        }
        var media = Media(type: type, title: title, by: by, year: year, link: link, site: site,
                          summary: description.map { String($0.prefix(1200)) })
        if let picture = await Posters.best(for: media, page: html, base: url) {
            media.cover = await MainActor.run { store.saveImage(picture) }
        }
        var note = Kinds.libraryNote(media)
        note.source = link
        return note
    }

    /// Simkl, Letterboxd and Trakt sometimes answer with a bot check instead of the page. Their addresses spell out the
    /// title ("/tv/1649456/twenty-five-twenty-one"), so look that up in the catalogues instead of giving up.
    static func fromAddress(_ link: String, site: String, store: Store) async -> Note? {
        guard ["simkl", "letterboxd", "trakt"].contains(site), let name = slugTitle(link) else { return nil }
        let type: Media.Kind = ["/tv/", "/shows/", "/anime/"].contains { link.contains($0) } ? .show : .movie
        func same(_ a: String) -> String { a.lowercased().filter { $0.isLetter || $0.isNumber } }
        let hit = await MediaSearch.search(type, name.title).first { same($0.title) == same(name.title) && (name.year == nil || $0.year == name.year) }
        var media = Media(type: type, title: hit?.title ?? name.title.capitalized, by: hit?.by, year: hit?.year ?? name.year, link: link, site: site,
                          genres: hit?.genres ?? [], runtime: hit?.runtime, summary: hit?.summary)
        if let url = hit?.coverURL, let picture = await Posters.download(url) {
            media.cover = await MainActor.run { store.saveImage(picture) }
        }
        var note = Kinds.libraryNote(media)
        note.source = link
        return note
    }

    /// "…/film/dune-2021/" → ("dune", "2021")
    static func slugTitle(_ link: String) -> (title: String, year: String?)? {
        guard let slug = URL(string: link)?.pathComponents.last(where: { part in part.contains { $0.isLetter } }),
              !["tv", "movies", "shows", "anime", "film"].contains(slug) else { return nil }
        var words = slug.split(separator: "-").map(String.init)
        var year: String?
        if words.count > 1, let last = words.last, last.range(of: #"^(19|20)\d{2}$"#, options: .regularExpression) != nil { year = last; words.removeLast() }
        return words.isEmpty ? nil : (words.joined(separator: " "), year)
    }

    /// Ultimate Guitar: the chord sheet with chords inline as [Am].
    static func chordsNote(_ link: String) async -> Note? {
        guard let url = URL(string: link), let html = await fetch(url, agent: "Mozilla/5.0 (Macintosh) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15"),
              let r = html.range(of: #"data-content="([^"]*)""#, options: .regularExpression) else { return nil }
        let raw = decode(String(html[r].dropFirst(14).dropLast()))
        guard let json = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let data = ((json["store"] as? [String: Any])?["page"] as? [String: Any])?["data"] as? [String: Any],
              let content = ((data["tab_view"] as? [String: Any])?["wiki_tab"] as? [String: Any])?["content"] as? String else { return nil }
        let tab = data["tab"] as? [String: Any]
        let song = tab?["song_name"] as? String, artist = tab?["artist_name"] as? String
        let key = tab?["tonality_name"] as? String
        let capoValue = ((data["tab_view"] as? [String: Any])?["meta"] as? [String: Any])?["capo"]
        let capo = capoValue.map { "\($0)" }.flatMap { $0 == "0" || $0 == "<null>" ? nil : $0 }
        var note = Note()
        note.text = ([song, artist].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? "Chords") + "\n" + Kinds.fromUltimateGuitar(content)
        note.color = .mint
        note.source = link
        note.chords = ChordInfo(artist: artist, song: song, key: key.flatMap { $0.isEmpty ? nil : $0 }, capo: capo, link: link)
        note.saved = true
        return note
    }

    /// Substack: the essay itself as the note (so you can read and highlight it), with its audio if it has one.
    static func substackNote(_ link: String, store: Store) async -> Note? {
        guard let base = link.range(of: #"^https?://[^/]+"#, options: .regularExpression).map({ String(link[$0]) }),
              let slugRange = link.range(of: #"/p/[\w-]+"#, options: .regularExpression) else { return nil }
        let slug = String(link[slugRange].dropFirst(3))
        guard let url = URL(string: "\(base)/api/v1/posts/\(slug)"), let data = try? await URLSession.shared.data(from: url).0,
              let post = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let title = post["title"] as? String else { return nil }
        let subtitle = post["subtitle"] as? String
        let body = post["body_html"] as? String ?? ""
        let author = (post["publishedBylines"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ")
        let audio = (post["podcast_url"] as? String) ?? (post["audio_items"] as? [[String: Any]])?.compactMap { $0["audio_url"] as? String }.first
        let essay = await MainActor.run { PasteConverter.fromHTML(body, store: store).text }
        var note = Note()
        note.text = ([title] + [subtitle.map { "> " + $0 }].compactMap { $0 } + [essay]).joined(separator: "\n")
        note.color = .paper
        note.source = link
        note.embed = Embed(kind: "substack", url: link, title: title, author: author?.nonEmpty, audio: audio)
        note.saved = true
        return note
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}


// MARK: - Covers that went missing

/// Book and film notes whose cover is missing (never downloaded, deleted by an old clean-up, or unreadable) or is a
/// wide share banner get a proper one in the background. Photo posts and pins saved without their picture get that
/// too. Each note is tried once per launch.
enum CoverRepair {
    @MainActor private static var tried = Set<UUID>()

    @MainActor static func run(_ store: Store) {
        for note in store.notes where !tried.contains(note.id) {
            let id = note.id
            if let media = note.media {
                let size = media.cover.flatMap { store.pictureSize($0) }
                if let size, !Posters.isBanner(size) { continue }
                tried.insert(id)
                let saved = size == nil ? nil : media.cover.map { store.imageURL($0) }
                Task.detached(priority: .utility) {
                    // Simkl's banner already holds the poster: cut it out, no need to ask the site again.
                    var found = media.site == "simkl" ? saved.flatMap { try? Data(contentsOf: $0) }.flatMap(Posters.cutFromSimklBanner) : nil
                    if found == nil { found = await cover(for: media) }
                    // A banner is only worth replacing with a real cover.
                    guard let picture = found, size == nil || !Posters.isBanner(picture) else { return }
                    await MainActor.run {
                        guard let name = store.saveImage(picture) else { return }
                        store.update(id, touch: true) { n in var m = n.media; m?.cover = name; n.media = m }
                        store.pictureArrived(name)
                    }
                }
            } else if note.isPost, note.image == nil, note.embed?.images.isEmpty ?? true, let link = note.webLink?.absoluteString {
                tried.insert(id)
                Clipper.fetchPreview(link) { picture in
                    guard store.note(id)?.image == nil, let name = store.saveImage(picture) else { return }
                    store.update(id, touch: true) { $0.image = name }
                    store.pictureArrived(name)
                }
            }
        }
    }

    static func cover(for media: Media) async -> Data? {
        var html: String?
        let url = media.link.flatMap { $0.contains("itunes.apple.com") ? nil : URL(string: $0) }
        if let url {
            html = await SpecialLinks.fetch(url, agent: "facebookexternalhit/1.1")
            if html.flatMap({ SpecialLinks.meta($0, "og:image") }) == nil {
                html = await SpecialLinks.fetch(url, agent: "Mozilla/5.0 (Macintosh) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15")
            }
        }
        return await Posters.best(for: media, page: html, base: url)
    }
}
