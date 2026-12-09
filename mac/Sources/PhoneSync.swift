import AppKit
import CryptoKit
import Network
import Security

// Peel ↔ phone sync over the home Wi-Fi (protocol v1, see peel-android/SYNC.md).
// The Mac is the hub: it owns notes.json, runs a small HTTP server advertised over Bonjour,
// pairs phones with a 6-digit code, and merges what they send.

// MARK: - Pairing keys (Keychain; memory while testing)

enum SyncKeys {
    private static let service = "local.peel.sync"
    private static var memory: [String: Data] = [:]

    static func save(_ key: Data, phone: String) {
        if Stealth { memory[phone] = key; return }
        delete(phone: phone)
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: phone, kSecValueData as String: key]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func load(phone: String) -> Data? {
        if Stealth { return memory[phone] }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: phone, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func delete(phone: String) {
        if Stealth { memory[phone] = nil; return }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: phone]
        SecItemDelete(query as CFDictionary)
    }
}

struct PairedPhone: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var pairedAt: Date
    var lastSyncAt: Date?
}

/// A phone asking to pair, as shown in Settings.
struct PairRequest: Equatable {
    var phoneName: String
    var code: String
}

// MARK: - The change list (sync.json)

struct SyncLedger: Codable {
    struct Entry: Codable { var rev: Int; var hash: String }
    struct Tombstone: Codable { var seq: Int; var at: String }
    var seq = 0
    var floor = 0
    var notes: [String: Entry] = [:]
    var tombstones: [String: Tombstone] = [:]
}

// MARK: - JSON helpers (notes travel as plain JSON so unknown fields survive)

private enum Wire {
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    static func dict(_ note: Note) -> [String: Any] {
        guard let data = try? encoder.encode(note),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }

    static func note(_ dict: [String: Any]) -> Note? {
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return nil }
        return try? decoder.decode(Note.self, from: data)
    }

    static func data(_ value: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])) ?? Data()
    }

    static func same(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case (nil, _), (_, nil): return false
        default: return data([a!]) == data([b!])
        }
    }

    static func hash(_ dict: [String: Any]) -> String {
        var stripped = dict
        stripped["frame"] = nil
        return SHA256.hash(data: data(stripped)).map { String(format: "%02x", $0) }.joined()
    }

    static func iso(_ date: Date = Date()) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }
}

// MARK: - Three-way line merge (diff3)

enum LineMerge {
    /// Where `other` differs from `base`: (start, end) in base and the lines that replace them.
    private static func changes(_ base: [String], _ other: [String]) -> [(Int, Int, [String])] {
        let n = base.count, m = other.count
        var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                lcs[i][j] = base[i] == other[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
            }
        }
        var out: [(Int, Int, [String])] = []
        var i = 0, j = 0
        var start: (Int, Int)?
        func close() {
            if let (si, sj) = start { out.append((si, i, Array(other[sj..<j]))); start = nil }
        }
        while i < n || j < m {
            if i < n, j < m, base[i] == other[j] {
                close()
                i += 1; j += 1
            } else if j < m, i == n || lcs[i][j + 1] >= lcs[i + 1][j] {
                if start == nil { start = (i, j) }
                j += 1
            } else {
                if start == nil { start = (i, j) }
                i += 1
            }
        }
        close()
        return out
    }

    /// The merged text, or nil when both sides changed the same lines differently.
    static func merge(base: String, _ a: String, _ b: String) -> String? {
        let baseLines = base.components(separatedBy: "\n")
        let all = (changes(baseLines, a.components(separatedBy: "\n")).map { ($0.0, $0.1, $0.2, "a") }
                   + changes(baseLines, b.components(separatedBy: "\n")).map { ($0.0, $0.1, $0.2, "b") })
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
        var out: [String] = []
        var position = 0
        var index = 0
        while index < all.count {
            let s = all[index].0
            var e = all[index].1
            var group = [all[index]]
            index += 1
            while index < all.count, all[index].0 < e || all[index].0 == s {
                group.append(all[index])
                e = max(e, all[index].1)
                index += 1
            }
            out += baseLines[position..<s]
            func side(_ name: String) -> [String] {
                var p = s
                var result: [String] = []
                for change in group where change.3 == name {
                    result += baseLines[p..<change.0] + change.2
                    p = change.1
                }
                return result + baseLines[p..<e]
            }
            let sides = Set(group.map(\.3))
            if sides.count == 1 {
                out += side(sides.first!)
            } else {
                let va = side("a"), vb = side("b")
                guard va == vb else { return nil }
                out += va
            }
            position = e
        }
        out += baseLines[position...]
        return out.joined(separator: "\n")
    }
}

// MARK: - Tiny HTTP

private struct HTTPRequest {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data

    enum Parse { case incomplete, bad, done(HTTPRequest) }

    static func parse(_ data: Data) -> Parse {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count > 64_000 ? .bad : .incomplete }
        guard let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { return .bad }
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ")
        guard first.count >= 2 else { return .bad }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        guard length <= 150_000_000 else { return .bad }
        let bodyStart = end.upperBound
        guard data.count - bodyStart >= length else { return .incomplete }
        return .done(HTTPRequest(method: String(first[0]), path: String(first[1]), headers: headers,
                                 body: data.subdata(in: bodyStart..<(bodyStart + length))))
    }
}

// MARK: - The sync service

final class PhoneSync: ObservableObject {
    static let protocolVersion = 1
    static let androidApp = URL(string: "https://github.com/d1v4nchik/peel-notes")!

    @Published private(set) var phones: [PairedPhone] = []
    @Published private(set) var pairingOpen = false
    @Published private(set) var request: PairRequest?
    @Published private(set) var address: String?
    @Published private(set) var problem: String?
    @Published private(set) var port: UInt16?

    private unowned let app: AppDelegate
    private var store: Store { app.store }
    private let defaults: UserDefaults
    private var listener: NWListener?
    private var ledger = SyncLedger()
    private var ledgerURL: URL { store.url.deletingLastPathComponent().appendingPathComponent("sync.json") }
    private var seenNonces: [Data: Date] = [:]
    private var waiters: [(id: UUID, since: Int, reply: (Int) -> Void)] = []
    private var pairingUntil = Date.distantPast

    private struct Session {
        let id: String
        let phoneId: String
        var phoneName: String
        let commit: Data
        let key: Curve25519.KeyAgreement.PrivateKey
        var shared: Data?
        var state: String   // started, waiting, accepted, declined
        let expires: Date
    }
    private var session: Session?

    /// Tests: accept pairing requests without asking, and listen on a known port.
    var autoAccept = false
    var fixedPort: UInt16?
    var onReady: ((UInt16) -> Void)?

    var macId: String {
        if let id = defaults.string(forKey: "syncMacId") { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: "syncMacId")
        return id
    }

    var macName: String { Host.current().localizedName ?? "Mac" }

    var enabled: Bool { defaults.bool(forKey: "syncEnabled") }

    init(app: AppDelegate, defaults: UserDefaults) {
        self.app = app
        self.defaults = defaults
        if let data = defaults.data(forKey: "syncPhones"),
           let list = try? Wire.decoder.decode([PairedPhone].self, from: data) { phones = list }
        if let data = try? Data(contentsOf: ledgerURL), let saved = try? JSONDecoder().decode(SyncLedger.self, from: data) {
            ledger = saved
        }
        app.store.onSaved = { [weak self] in self?.refreshLedger() }
        refreshLedger()
        if enabled { start() }
    }

    // MARK: Switching on and off

    func setEnabled(_ on: Bool) {
        objectWillChange.send()
        defaults.set(on, forKey: "syncEnabled")
        if on { start() } else { stop() }
    }

    private func start() {
        guard listener == nil else { return }
        problem = nil
        do {
            let port = fixedPort.flatMap { NWEndpoint.Port(rawValue: $0) } ?? .any
            let listener = try NWListener(using: .tcp, on: port)
            let txt = NWTXTRecord(["v": "\(Self.protocolVersion)", "id": macId, "name": macName])
            listener.service = NWListener.Service(name: macName, type: "_peel._tcp", domain: nil, txtRecord: txt)
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.port = listener.port?.rawValue
                    self.address = Self.localAddress().map { "\($0):\(self.port ?? 0)" }
                    if let port = self.port { self.onReady?(port) }
                case .failed(let error):
                    self.problem = "Couldn't start: \(error.localizedDescription)"
                    self.stop()
                default:
                    break
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            problem = "Couldn't start: \(error.localizedDescription)"
        }
    }

    private func stop() {
        listener?.cancel()
        listener = nil
        port = nil
        address = nil
        endPairing()
    }

    /// This Mac's address on the Wi-Fi, for typing into the phone when Bonjour is blocked.
    static func localAddress() -> String? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }
        var fallback: String?
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(entry.pointee.ifa_flags)
            guard let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let ip = String(cString: host)
            if String(cString: entry.pointee.ifa_name) == "en0" { return ip }
            fallback = fallback ?? ip
        }
        return fallback
    }

    // MARK: Pairing (Settings side)

    /// While sync is on, a phone can ask to pair at any time — the Mac pops up a little window with the code to check.
    var acceptsPairing: Bool { enabled || Date() < pairingUntil }

    func beginPairing() {
        pairingOpen = true
        pairingUntil = Date().addingTimeInterval(180)
        request = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 181) { [weak self] in
            guard let self, Date() >= self.pairingUntil else { return }
            self.endPairing()
        }
    }

    func endPairing() {
        pairingOpen = false
        pairingUntil = .distantPast
        request = nil
        if session?.state != "accepted" { session = nil }
    }

    /// The person tapped Pair (true) or Not me (false).
    func answer(_ accept: Bool) {
        guard session?.state == "waiting" else { return }
        session?.state = accept ? "accepted" : "declined"
        request = nil
        PairPrompt.shared.close()
    }

    func forget(_ phone: PairedPhone) {
        SyncKeys.delete(phone: phone.id)
        phones.removeAll { $0.id == phone.id }
        savePhones()
    }

    private func savePhones() {
        defaults.set(try? Wire.encoder.encode(phones), forKey: "syncPhones")
    }

    // MARK: The change list

    private func refreshLedger() {
        var changed = false
        var present = Set<String>()
        for note in store.notes {
            let id = note.id.uuidString
            present.insert(id)
            let hash = Wire.hash(Wire.dict(note))
            if ledger.notes[id]?.hash != hash {
                ledger.seq += 1
                ledger.notes[id] = .init(rev: ledger.seq, hash: hash)
                ledger.tombstones[id] = nil
                changed = true
            }
        }
        for id in ledger.notes.keys where !present.contains(id) {
            ledger.seq += 1
            ledger.tombstones[id] = .init(seq: ledger.seq, at: Wire.iso())
            ledger.notes[id] = nil
            changed = true
        }
        // Tombstones are kept for 90 days.
        let old = Date().addingTimeInterval(-90 * 86_400)
        let formatter = ISO8601DateFormatter()
        for (id, tomb) in ledger.tombstones {
            if let at = formatter.date(from: tomb.at), at < old {
                ledger.floor = max(ledger.floor, tomb.seq)
                ledger.tombstones[id] = nil
                changed = true
            }
        }
        guard changed else { return }
        if let data = try? JSONEncoder().encode(ledger) { try? data.write(to: ledgerURL, options: .atomic) }
        let seq = ledger.seq
        let ready = waiters.filter { $0.since < seq }
        waiters.removeAll { $0.since < seq }
        ready.forEach { $0.reply(seq) }
    }

    func rev(_ id: String) -> Int { ledger.notes[id.uppercased()]?.rev ?? 0 }

    // MARK: Connections

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            switch HTTPRequest.parse(buffer) {
            case .done(let request):
                self.route(request) { status, body, type in
                    self.send(connection, status: status, body: body, type: type)
                }
            case .bad:
                self.send(connection, status: 400, body: Self.error("bad-request"), type: "application/json")
            case .incomplete:
                if done || error != nil { connection.cancel() } else { self.read(connection, buffer) }
            }
        }
    }

    private func send(_ connection: NWConnection, status: Int, body: Data, type: String) {
        let reason = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found"][status] ?? "Error"
        let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func error(_ code: String) -> Data { Wire.data(["error": code]) }
    private static func json(_ value: Any) -> Data { Wire.data(value) }

    private typealias Reply = (Int, Data, String) -> Void

    private func route(_ request: HTTPRequest, reply: @escaping Reply) {
        let json = "application/json"
        if request.method == "GET", request.path == "/v1/hello" {
            reply(200, Self.json(["app": "peel", "protocol": Self.protocolVersion, "macId": macId, "name": macName,
                                  "pairing": acceptsPairing]), json)
            return
        }
        guard request.method == "POST" else { reply(404, Self.error("missing"), json); return }
        if request.path.hasPrefix("/v1/pair/"), request.path != "/v1/pair/finish" {
            pairing(request, reply: reply)
        } else {
            sealed(request, reply: reply)
        }
    }

    // MARK: Pairing (network side)

    private func pairing(_ request: HTTPRequest, reply: Reply) {
        let json = "application/json"
        guard let body = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] else {
            reply(400, Self.error("bad-request"), json); return
        }
        if request.path == "/v1/pair/start" {
            guard acceptsPairing else { reply(403, Self.error("not-pairing"), json); return }
            guard let phoneId = body["phoneId"] as? String, let commitText = body["commit"] as? String,
                  let commit = Data(base64Encoded: commitText) else { reply(400, Self.error("bad-request"), json); return }
            let key = Curve25519.KeyAgreement.PrivateKey()
            let id = UUID().uuidString
            session = Session(id: id, phoneId: phoneId, phoneName: body["phoneName"] as? String ?? "Phone", commit: commit,
                              key: key, shared: nil, state: "started", expires: Date().addingTimeInterval(180))
            reply(200, Self.json(["session": id, "macId": macId, "macName": macName,
                                  "macPub": key.publicKey.rawRepresentation.base64EncodedString()]), json)
            return
        }
        guard request.path == "/v1/pair/reveal" else { reply(404, Self.error("missing"), json); return }
        guard var current = session, current.id == body["session"] as? String, Date() < current.expires else {
            reply(400, Self.error("no-session"), json); return
        }
        guard let phonePubText = body["phonePub"] as? String, let phonePub = Data(base64Encoded: phonePubText),
              Data(SHA256.hash(data: Data("peel-commit-v1".utf8) + phonePub)) == current.commit,
              let theirs = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: phonePub),
              let shared = try? current.key.sharedSecretFromKeyAgreement(with: theirs) else {
            reply(400, Self.error("bad-request"), json); return
        }
        let macPub = current.key.publicKey.rawRepresentation
        let key = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(SHA256.hash(data: macPub + phonePub)),
                                                 sharedInfo: Data("peel-sync-v1".utf8), outputByteCount: 32)
        current.shared = key.withUnsafeBytes { Data($0) }
        let digest = Array(SHA256.hash(data: Data("peel-sas-v1".utf8) + macPub + phonePub))
        let number = (UInt32(digest[0]) << 24 | UInt32(digest[1]) << 16 | UInt32(digest[2]) << 8 | UInt32(digest[3])) % 1_000_000
        let digits = String(format: "%06u", number)
        current.state = autoAccept ? "accepted" : "waiting"
        session = current
        self.request = PairRequest(phoneName: current.phoneName, code: String(digits.prefix(3)) + " " + String(digits.suffix(3)))
        if !Stealth, !autoAccept { PairPrompt.shared.show(sync: self) }
        reply(200, Self.json([String: Any]()), json)
    }

    // MARK: Picture and video files (off the main thread)

    private static let fileQueue = DispatchQueue(label: "peel.sync.files", qos: .userInitiated)

    /// /v1/image/get and /v1/image/put: unseal, read or write the file, seal the answer. Touches nothing but the images folder.
    private static func fileRequest(path: String, sealed: Data, key: SymmetricKey, incoming: Data, outgoing: Data,
                                    directory: URL) -> (status: Int, body: Data, type: String, arrived: String?) {
        let json = "application/json"
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key, authenticating: incoming) else {
            return (401, error("bad-seal"), json, nil)
        }
        let body = (try? JSONSerialization.jsonObject(with: plain.isEmpty ? Data("{}".utf8) : plain)) as? [String: Any] ?? [:]
        func answer(_ value: Any) -> (Int, Data, String, String?) {
            guard let sealedAnswer = try? AES.GCM.seal(Wire.data(value), using: key, authenticating: outgoing),
                  let combined = sealedAnswer.combined else { return (400, error("bad-request"), json, nil) }
            return (200, combined, "application/x-peel-sealed", nil)
        }
        let name = body["name"] as? String ?? ""
        let lower = name.lowercased()
        let allowed = [".png", ".jpg", ".jpeg", ".webp", ".gif", ".mp4", ".mov", ".m4v", ".webm"]
        guard !name.isEmpty, !name.contains("/"), !name.contains(".."), allowed.contains(where: { lower.hasSuffix($0) }) else {
            return (400, error("bad-request"), json, nil)
        }
        let file = directory.appendingPathComponent(name)
        if path == "/v1/image/get" {
            guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return (404, error("missing"), json, nil) }
            return answer(["name": name, "data": data.base64EncodedString()])
        }
        var arrived: String?
        if !FileManager.default.fileExists(atPath: file.path), let text = body["data"] as? String, let data = Data(base64Encoded: text) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if (try? data.write(to: file, options: .atomic)) != nil { arrived = name }
        }
        var result = answer([String: Any]())
        result.3 = arrived
        return result
    }

    // MARK: Sealed requests

    private func sealed(_ request: HTTPRequest, reply: @escaping Reply) {
        let json = "application/json"
        let phoneId = request.headers["x-peel-device"] ?? ""
        let stamp = request.headers["x-peel-time"] ?? "0"
        var keyData: Data?
        if request.path == "/v1/pair/finish" {
            if let s = session, s.phoneId.caseInsensitiveCompare(phoneId) == .orderedSame { keyData = s.shared }
        } else {
            keyData = SyncKeys.load(phone: phoneId.uppercased()) ?? SyncKeys.load(phone: phoneId)
        }
        guard let keyData else { reply(401, Self.error("unknown-device"), json); return }
        let now = Date().timeIntervalSince1970 * 1000
        guard let time = Double(stamp), abs(now - time) <= 600_000 else { reply(401, Self.error("clock"), json); return }
        let key = SymmetricKey(data: keyData)
        let nonce = request.body.prefix(12)
        seenNonces = seenNonces.filter { Date().timeIntervalSince($0.value) < 600 }
        // Pictures and videos can be tens of megabytes: unsealing, decoding and writing them on the main
        // thread froze Peel (sometimes long enough that it looked like it quit). They're handled in the background.
        if request.path == "/v1/image/get" || request.path == "/v1/image/put" {
            guard seenNonces[nonce] == nil else { reply(401, Self.error("bad-seal"), json); return }
            seenNonces[nonce] = Date()
            let path = request.path, body = request.body, directory = store.imagesDirectory
            let incoming = Data("peel1|\(path)|\(phoneId)|\(stamp)".utf8), outgoing = Data("peel1-resp|\(path)|\(stamp)".utf8)
            PhoneSync.fileQueue.async { [weak self] in
                let result = PhoneSync.fileRequest(path: path, sealed: body, key: key, incoming: incoming, outgoing: outgoing, directory: directory)
                DispatchQueue.main.async {
                    reply(result.status, result.body, result.type)
                    if let arrived = result.arrived { self?.store.pictureArrived(arrived) }
                }
            }
            return
        }
        guard seenNonces[nonce] == nil,
              let box = try? AES.GCM.SealedBox(combined: request.body),
              let plain = try? AES.GCM.open(box, using: key, authenticating: Data("peel1|\(request.path)|\(phoneId)|\(stamp)".utf8)) else {
            reply(401, Self.error("bad-seal"), json); return
        }
        seenNonces[nonce] = Date()
        let body = (try? JSONSerialization.jsonObject(with: plain.isEmpty ? Data("{}".utf8) : plain)) as? [String: Any] ?? [:]

        let answer: (Any) -> Void = { value in
            let data = Wire.data(value)
            guard let sealed = try? AES.GCM.seal(data, using: key, authenticating: Data("peel1-resp|\(request.path)|\(stamp)".utf8)),
                  let combined = sealed.combined else { reply(400, Self.error("bad-request"), json); return }
            reply(200, combined, "application/x-peel-sealed")
        }

        switch request.path {
        case "/v1/pair/finish":
            guard var s = session else { reply(401, Self.error("unknown-device"), json); return }
            switch s.state {
            case "accepted":
                let name = body["phoneName"] as? String ?? s.phoneName
                let id = s.phoneId.uppercased()
                SyncKeys.save(keyData, phone: id)
                phones.removeAll { $0.id == id }
                phones.append(PairedPhone(id: id, name: name, pairedAt: Date(), lastSyncAt: nil))
                savePhones()
                session = nil
                self.request = nil
                pairingOpen = false
                pairingUntil = .distantPast
                if !Stealth { app.toast.show("paired with \(name) ♡") }
                answer(["state": "paired", "macId": macId, "macName": macName])
            case "declined":
                session = nil
                answer(["state": "declined"])
            default:
                s.state = s.state == "started" ? "started" : s.state
                answer(["state": "waiting"])
            }
        case "/v1/sync":
            let result = sync(body)
            if let i = phones.firstIndex(where: { $0.id.caseInsensitiveCompare(phoneId) == .orderedSame }) {
                phones[i].lastSyncAt = Date()
                savePhones()
            }
            answer(result)
        case "/v1/wait":
            let since = body["since"] as? Int ?? 0
            if ledger.seq > since { answer(["seq": ledger.seq]); return }
            let id = UUID()
            waiters.append((id, since, { seq in answer(["seq": seq]) }))
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
                guard let self, self.waiters.contains(where: { $0.id == id }) else { return }
                self.waiters.removeAll { $0.id == id }
                answer(["seq": self.ledger.seq])
            }
        case "/v1/unpair":
            SyncKeys.delete(phone: phoneId.uppercased())
            phones.removeAll { $0.id.caseInsensitiveCompare(phoneId) == .orderedSame }
            savePhones()
            answer([String: Any]())
        default:
            reply(404, Self.error("missing"), json)
        }
    }

    // MARK: Merging (SYNC.md §8)

    private func images(of note: [String: Any]) -> [String] {
        var files: [String] = []
        if let image = note["image"] as? String { files.append(image) }
        if let text = note["text"] as? String { files += InlineImage.files(in: text) }
        // Video files and extra carousel photos (embed), and book / movie covers (media).
        if let embed = note["embed"] as? [String: Any] {
            if let file = embed["file"] as? String { files.append(file) }
            files += embed["images"] as? [String] ?? []
        }
        if let media = note["media"] as? [String: Any], let cover = media["cover"] as? String { files.append(cover) }
        var seen = Set<String>()
        return files.filter { seen.insert($0).inserted }
    }

    func sync(_ body: [String: Any]) -> [String: Any] {
        let since = body["since"] as? Int ?? 0
        var results: [[String: Any]] = []
        var touched = Set<String>()
        var changedIDs = Set<UUID>()
        var removedIDs = Set<UUID>()

        for delete in body["deletes"] as? [[String: Any]] ?? [] {
            guard let idText = delete["id"] as? String, let id = UUID(uuidString: idText) else { continue }
            touched.insert(id.uuidString)
            guard store.note(id) != nil else { results.append(["id": idText, "result": "applied"]); continue }
            if rev(id.uuidString) == delete["baseRev"] as? Int ?? 0 {
                store.remove(id)
                removedIDs.insert(id)
                results.append(["id": idText, "result": "applied"])
            } else {
                results.append(["id": idText, "result": "kept"])
            }
        }

        for change in body["changes"] as? [[String: Any]] ?? [] {
            guard var phone = change["note"] as? [String: Any], let idText = phone["id"] as? String,
                  let id = UUID(uuidString: idText) else { continue }
            phone["frame"] = nil
            let base = change["base"] as? [String: Any] ?? [:]
            touched.insert(id.uuidString)
            guard let current = store.note(id) else {
                let restored = ledger.tombstones[id.uuidString] != nil
                if let note = Wire.note(phone) { store.upsert(note); changedIDs.insert(id) }
                results.append(["id": idText, "result": restored ? "restored" : "applied"])
                continue
            }
            let mac = Wire.dict(current)
            if rev(id.uuidString) == change["baseRev"] as? Int ?? 0 {
                var taken = phone
                taken["frame"] = mac["frame"]
                if var note = Wire.note(taken) { note.frame = current.frame; store.upsert(note); changedIDs.insert(id) }
                results.append(["id": idText, "result": "applied"])
                continue
            }
            // Both changed: three-way, field by field.
            var result: [String: Any] = ["id": idText, "result": "merged"]
            let phoneNewer = (phone["updatedAt"] as? String ?? "") > (mac["updatedAt"] as? String ?? "")
            var merged = mac
            for key in Set(base.keys).union(phone.keys).union(mac.keys) where key != "frame" {
                let p = phone[key], b = base[key], m = mac[key]
                if Wire.same(p, b) || Wire.same(p, m) { continue }
                var value: Any?
                if Wire.same(m, b) {
                    value = p
                } else if key == "tags" {
                    let baseSet = Set(b as? [String] ?? [])
                    let theirs = p as? [String] ?? [], mine = m as? [String] ?? []
                    let added = theirs.filter { !baseSet.contains($0) }
                    let removed = baseSet.subtracting(theirs)
                    value = mine.filter { !removed.contains($0) } + added.filter { !mine.contains($0) }
                } else if key == "text" {
                    if let text = LineMerge.merge(base: b as? String ?? "", p as? String ?? "", m as? String ?? "") {
                        value = text
                    } else {
                        // Same lines changed on both: keep the Mac's, and the phone's version as a copy.
                        var copy = phone
                        var lines = (p as? String ?? "").components(separatedBy: "\n")
                        if !lines.isEmpty { lines[0] += " 📱" }
                        let copyId = UUID().uuidString
                        copy["id"] = copyId
                        copy["text"] = lines.joined(separator: "\n")
                        copy["saved"] = true
                        copy["isOpen"] = false
                        copy["createdAt"] = Wire.iso()
                        copy["updatedAt"] = Wire.iso()
                        if let note = Wire.note(copy) { store.upsert(note) }
                        touched.insert(copyId)
                        result = ["id": idText, "result": "copied", "copyId": copyId]
                        value = m
                    }
                } else if key == "updatedAt" {
                    value = max(p as? String ?? "", m as? String ?? "")
                } else {
                    value = phoneNewer ? p : m
                }
                merged[key] = value
            }
            if var note = Wire.note(merged) { note.frame = current.frame; store.upsert(note); changedIDs.insert(id) }
            results.append(result)
        }

        if let tags = body["tags"] as? [String: Any] {
            mergeTags(base: tags["base"] as? [[String: Any]], phone: tags["library"] as? [[String: Any]] ?? [])
        }

        store.saveNow()   // also refreshes the change list
        app.syncApplied(changed: changedIDs, removed: removedIDs)

        let full = since == 0 || since < ledger.floor
        var notes: [[String: Any]] = []
        for note in store.notes {
            let id = note.id.uuidString
            guard full || rev(id) > since || touched.contains(id) else { continue }
            let dict = Wire.dict(note)
            notes.append(["rev": rev(id), "images": images(of: dict), "note": dict])
        }
        let deleted = full ? [] : ledger.tombstones.filter { $0.value.seq > since }.map(\.key)
        return ["seq": ledger.seq, "full": full, "notes": notes, "deleted": deleted, "tags": tagLibrary(), "results": results]
    }

    private func tagLibrary() -> [[String: Any]] {
        app.settings.tagLibrary.map { info in
            var entry: [String: Any] = ["name": info.name, "hue": info.hue]
            if let emoji = info.emoji { entry["emoji"] = emoji }
            return entry
        }
    }

    private func mergeTags(base: [[String: Any]]?, phone: [[String: Any]]) {
        func byName(_ list: [[String: Any]]) -> [String: [String: Any]] {
            Dictionary(list.compactMap { entry in (entry["name"] as? String).map { ($0, entry) } }, uniquingKeysWith: { a, _ in a })
        }
        let baseMap = byName(base ?? []), theirs = byName(phone)
        let mine = tagLibrary()
        let mineMap = byName(mine)
        var out: [[String: Any]] = []
        for tag in mine {
            guard let name = tag["name"] as? String else { continue }
            if let theirsTag = theirs[name] {
                var merged = tag
                let baseTag = baseMap[name] ?? [:]
                for field in ["hue", "emoji"] where !Wire.same(theirsTag[field], baseTag[field]) {
                    merged[field] = theirsTag[field]
                }
                out.append(merged)
            } else if let baseTag = baseMap[name], Wire.same(baseTag, tag) {
                continue   // deleted on the phone
            } else {
                out.append(tag)
            }
        }
        for tag in phone {
            guard let name = tag["name"] as? String, mineMap[name] == nil else { continue }
            if let baseTag = baseMap[name], Wire.same(baseTag, tag) { continue }   // deleted on the Mac
            out.append(tag)
        }
        app.settings.tagLibrary = out.compactMap { entry in
            guard let name = entry["name"] as? String else { return nil }
            return TagInfo(name: name, hue: entry["hue"] as? Int ?? Tags.defaultHue(name), emoji: entry["emoji"] as? String)
        }
    }
}
