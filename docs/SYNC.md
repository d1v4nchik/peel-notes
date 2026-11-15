# Peel phone sync (protocol v1.1)

Peel on Android syncs with Peel on the Mac over the home Wi-Fi. No accounts, no cloud.
The Mac is the hub: it owns `notes.json`, runs a small HTTP server, and merges what phones send.
Phones keep a full offline copy (widgets work away from home) and catch up when they're back on the same network.

A reference server that implements everything here lives in `android/tools/mock_mac.py`
(Python, serves a *copy* of the notes). The Android app is tested against it, and
`android/tools/test_protocol.py` checks any server (the mock or the Mac app) against this document.

---

## 1. What the user sees on the Mac

Settings → a new **Phone** section:

- **Sync with my phone over Wi‑Fi**: toggle, off by default. When it's off, nothing listens.
- **Pair a phone…**: opens a small sheet: *"Open Peel on your phone and tap Pair with Mac."*
  Pairing mode lasts 3 minutes or until the sheet closes. When a phone starts pairing, the sheet shows
  the phone's name and a 6‑digit code in big rounded digits (`482 913`), with **Pair** and **Not me** buttons.
- A list of paired phones: name, "last synced 2 min ago", and **Forget**.

Info.plist needs `NSLocalNetworkUsageDescription` ("Peel syncs your notes with your phone on this Wi‑Fi.")
and `NSBonjourServices` = `["_peel._tcp"]`. macOS will also ask once to accept incoming connections.

## 2. Discovery (Bonjour)

- Service type `_peel._tcp`, domain `local.`, any free port (e.g. `NWListener` with `.any` port).
- Service name: the Mac's name (`Host.current().localizedName`), e.g. "Sofia's MacBook Air".
- TXT record: `v=1`, `id=<macId>` (a UUID generated once and kept in UserDefaults `syncMacId`), `name=<same as service name>`.
- Advertise only while the toggle is on. Phones find the Mac by `id`, so the IP and port can change freely.
- The phone also remembers the last host:port and has a "type the address" fallback for networks where Bonjour is blocked.
  So the Mac's Phone section should show the address, e.g. `192.168.1.20:52814`, in small grey text.

## 3. HTTP basics

- Plain HTTP/1.1 over TCP. Every request has a `Content-Length` header. `Connection: close` is fine.
- Max request body: 40 MB (pictures). Respond with `Content-Length`.
- Pairing endpoints use plain JSON (`application/json`). Everything after pairing is **sealed** (§5).
- Errors: HTTP status plus a plain (unsealed) JSON body `{"error": "<code>"}`. Codes:
  `not-pairing`, `no-session`, `bad-request`, `unknown-device`, `bad-seal`, `clock`, `missing`.

JSON conventions: UTF‑8; dates are ISO8601 without fractional seconds, UTC (`2026-11-14T12:35:00Z`),
the same as `JSONEncoder.dateEncodingStrategy = .iso8601`. Binary values are standard Base64 with padding.
UUIDs are uppercase strings, like Swift writes them. Phones compare ids case‑insensitively.

## 4. Pairing (numeric comparison, like Bluetooth)

Goal: phone and Mac end up sharing one random 32‑byte key `K`. Someone who's only watching the Wi‑Fi learns nothing.
Someone who sits in the middle is caught because the two screens show different codes.
Uses only X25519, SHA‑256, HKDF‑SHA256 and AES‑GCM (all in CryptoKit).

```
phone                                              Mac (in pairing mode)
-----                                              ---------------------
make X25519 key pair (p, P)
commit = SHA256("peel-commit-v1" || P)
POST /v1/pair/start {phoneId, phoneName, commit}  →
                                                   make X25519 key pair (m, M), new session id
                                    ← {session, macId, macName, macPub: M}
POST /v1/pair/reveal {session, phonePub: P}       →
                                                   check SHA256("peel-commit-v1" || P) == commit, else 400 bad-request
                                                   show phoneName + code, Pair / Not me
                                    ← {}
both: code = SAS(M, P); phone shows the same code with "Does your Mac show this? [Yes, pair]"
both: K = HKDF(X25519(own private, other public))
phone (after its user taps Yes):
POST /v1/pair/finish   (sealed with K, §5)        →
                                                   user hasn't answered yet → {"state":"waiting"}
                                                   user tapped Not me       → {"state":"declined"} (end session)
                                                   user tapped Pair         → store phone, {"state":"paired"}
phone retries finish every second until paired/declined or 3 minutes pass.
```

Byte-level details:

- `||` is plain concatenation. Strings are UTF‑8 bytes, with no length prefix or terminator.
- `P`, `M` are the 32‑byte raw X25519 public keys (`publicKey.rawRepresentation`), sent as Base64.
- `SAS(M, P)`: `h = SHA256("peel-sas-v1" || M || P)`; `n = UInt32(big-endian h[0..<4]) % 1_000_000`;
  shown as 6 digits with a thin gap after the third: `"482 913"` (zero-padded: `"004 211"`).
- `K = HKDF<SHA256>(ikm: sharedSecret, salt: SHA256(M || P), info: "peel-sync-v1", 32 bytes)`.
  In CryptoKit: `shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(SHA256.hash(data: M + P)), sharedInfo: Data("peel-sync-v1".utf8), outputByteCount: 32)`.
- `/v1/pair/start` answers `403 not-pairing` unless the Pair sheet is open. One session at a time.
  A new `start` replaces the old session, and sessions expire after 3 minutes.
- `/v1/pair/finish` is sealed (§5) with `K`, using the `phoneId` from `start`. Its body is `{"phoneName": "..."}`.
  The paired response is `{"state":"paired","macId":"...","macName":"..."}`.
- Keep paired phones in the Keychain (generic password, service `local.peel.sync`, account = phoneId, data = K).
  Keep name, pairedAt and lastSyncAt in UserDefaults `syncPhones`. Pairing again with the same phoneId replaces it.
- **Why the commit matters:** the phone has to commit to `P` before it sees `M`. Otherwise someone in the middle
  could try keys until both codes matched. Don't skip the check in `reveal`.

## 5. Sealed requests (after pairing)

Every request after pairing is `POST` with these headers:

```
X-Peel-Device: <phoneId>
X-Peel-Time:   <unix time in milliseconds>
Content-Type:  application/x-peel-sealed
```

The body is `AES.GCM.seal(json, using: K, authenticating: AAD).combined`, i.e. `nonce(12) || ciphertext || tag(16)`,
with `AAD = "peel1|" + path + "|" + phoneId + "|" + time` (path like `/v1/sync`, time as the decimal string from the header).

The Mac:
1. Looks up `K` for `X-Peel-Device` (unknown → `401 unknown-device`. The phone then says "Pair again").
2. Rejects if `|now − time| > 10 minutes` (`401 clock`) or if it has already seen this nonce in the last 10 minutes (`401 bad-seal`).
3. Opens the box (fails → `401 bad-seal`).
4. Answers `200` with a sealed body: the same format, a fresh nonce, `AAD = "peel1-resp|" + path + "|" + time` (the *request's* time),
   and `Content-Type: application/x-peel-sealed`.

## 6. Notes on the wire

A note is sent exactly as it appears in `notes.json`: the same keys, same encodings, **including any fields the
Mac adds later** (layouts, keep‑solid, inline pictures…). The phone keeps every field it doesn't understand and
sends it back untouched. The Mac should do the same for fields it doesn't know (decode into the struct and also
keep the raw JSON for leftovers), but that matters less, since the Mac defines the schema.

Field ownership:

| field | who changes it |
|---|---|
| `text`, `color`, `tags`, `saved`, `source`, `image`, `isScreenshot`, `createdAt`, `updatedAt`, new fields | both |
| `isOpen`, `pinned` | both. The phone only changes them when the user asks (phone notes start as a sticky on the Mac, see below) |
| `frame` | Mac only. **Ignore `frame` coming from a phone** and keep the Mac's. |

New notes made on the phone arrive with `isOpen: true, pinned: true, saved: false` and no `frame`.
They pop up on the Mac's desktop as a fresh sticky, like one you just jotted. Place them where a new sticky would go.
The phone never sends notes that are blank (Peel drops unsaved blank notes anyway).

Videos (protocol v1.1): a note may have an `embed` field:

```json
"embed": { "kind": "youtube" | "instagram" | "tiktok" | "video", "url": "https://…", "title": "…", "file": "<UUID>.mp4" }
```

- `youtube` / `instagram` / `tiktok`: `url` is the link (also in `source`). The note's `image` is the video's thumbnail.
  These can always be worked out again from `source`, so a Mac that drops the field loses nothing important.
- `video`: a video file kept in the pictures folder (`file`, `.mp4`/`.mov`/`.m4v`/`.webm`), with a still frame as `image`.
  **The Mac must keep this field** (decode and re‑encode it), or the video falls off the note.

Pictures: the Mac adds an `images` list next to each note (§7) with **every** file the note uses: `image`,
`embed.file`, plus whatever inline pictures end up being. That way the phone never has to understand the inline-picture syntax
to fetch the files. File names are treated as immutable: a given name always has the same bytes.

## 7. Change tracking on the Mac (the ledger)

Keep `~/Library/Application Support/Peel/sync.json`:

```json
{ "seq": 45,
  "notes":      { "<id>": { "rev": 44, "hash": "<sha256 hex>" } },
  "tombstones": { "<id>": { "seq": 40, "at": "2026-11-14T10:00:00Z" } } }
```

- `hash` = SHA‑256 of the note's JSON with `frame` removed and keys sorted.
- Whenever the store saves (it's already debounced), walk the notes. A new note or one whose hash changed gets
  `rev = ++seq`. An id that's in the ledger but no longer in the store becomes a tombstone with `seq = ++seq`.
  So you don't have to touch every mutation; a diff after save is enough.
- Moving or resizing a sticky doesn't change the hash, so phones aren't bothered.
- Keep tombstones for 90 days. Store the oldest dropped seq as `"floor"`. A phone asking with `since < floor` gets a full resend.

## 8. `POST /v1/sync` (sealed)

Request:

```json
{
  "since": 41,
  "changes": [ { "baseRev": 37, "base": { …note as the phone last got it, or null if new… }, "note": { …full note… } } ],
  "deletes": [ { "id": "…", "baseRev": 37 } ],
  "tags":    { "base": [ …TagInfo… ] | null, "library": [ …TagInfo… ] }
}
```

`tags` is only present when the phone changed the tag library. `TagInfo` is exactly what's in UserDefaults
`tagLibrary`: `{"name": "...", "hue": 0-7, "emoji": "⭐️" | absent}`.

The Mac applies everything in one go (deletes, then changes, then tags), saves, updates the ledger, and answers:

```json
{
  "seq": 45,
  "full": false,
  "notes":   [ { "rev": 44, "images": ["A1B2….png"], "note": { … } } ],
  "deleted": [ "<id>", … ],
  "tags":    [ …the Mac's whole tag library after merging… ],
  "results": [ { "id": "…", "result": "applied" | "merged" | "copied" | "restored" | "kept", "copyId": "…" } ]
}
```

- `notes`: every note with `rev > since`, **plus** every note this request touched (so the phone gets the merged
  version back even in edge cases). With `full: true` (when `since == 0` or `since < floor`), it's every note, and the
  phone drops anything it has that isn't listed and isn't waiting to be sent.
- `deleted`: tombstones with `seq > since` (empty when `full`).
- `results`: one entry per change/delete, just for the phone's logs and the little "synced ✓" toast.

### Merge rules (the heart of it)

For each **change** `c` (phone's version `P`, the base `B` it was edited from, the Mac's current `M`):

1. **No such note on the Mac, no tombstone** → insert `P` (minus `frame`). Result `applied`.
2. **`M.rev == c.baseRev`** (the Mac hasn't touched it since) → take `P`, keep `M.frame`. Result `applied`.
3. **Both changed** → three‑way, field by field, over every key in `B ∪ P ∪ M` except `frame`:
   - `P[k] == B[k]` → keep `M[k]`. `M[k] == B[k]` → take `P[k]`. `P[k] == M[k]` → either.
   - Both changed `tags` → set merge: start from `B`, add what either side added, remove what either side removed.
     Keep `M`'s order, then new ones in `P`'s order.
   - Both changed `text` → **should** try a line‑based three‑way merge (diff3 on lines). Ticking a checkbox on the
     phone while editing a different line on the Mac must merge cleanly. If it merges cleanly, use it.
     Otherwise keep `M.text` on the note **and** make a **conflict copy**: a new note (new id) with `P`'s text
     where the first line gets `" 📱"` appended, the same color and tags, `saved: true`, `isOpen: false`, and
     createdAt/updatedAt now. Result `copied`, with `copyId`.
   - Any other field both changed → the one whose note has the later `updatedAt` wins.
   - `updatedAt` = the later of the two. Result `merged`.
4. **Tombstoned on the Mac** (tossed there, edited on the phone) → edits beat tosses: bring the note back as `P`, and remove the tombstone. Result `restored`.

For each **delete** `d`:
- `M.rev == d.baseRev` → delete it (tombstone). Result `applied`.
- The Mac changed it since → keep it (an edit beats a toss). It goes back in `notes`. Result `kept`.
- Already gone → `applied`.

**Tags** (only if present): merge by name, three‑way against `tags.base`:
- In all three → each of `hue`/`emoji` comes from whichever side changed it (phone wins if both did; it's the newer action).
- New on the phone (not in base) → append. New on the Mac → keep.
- In base, missing on the phone, and the Mac didn't change it → remove it. Missing on the Mac but changed on the phone → keep the phone's version.
- Keep the Mac's order. Renames come through as one tag removed and one added, and the notes' own `tags` arrays sync with the notes.

## 9. Other sealed endpoints

| path | body | answer |
|---|---|---|
| `/v1/wait` | `{"since": 45}` | Long‑poll: answer `{"seq": n}` as soon as `seq > since`, or after 25 s with the current seq. The phone uses this while the app is open, so Mac edits show up live. |
| `/v1/image/get` | `{"name": "A1B2….png"}` | `{"name": "…", "data": "<base64 PNG/JPEG bytes>"}`, or `404 missing` |
| `/v1/image/put` | `{"name": "…", "data": "<base64>"}` | `{}`. Write to `images/<name>` if it doesn't exist. Names are `<UUID>` + `.png`, `.jpg`, `.mp4`, `.mov`, `.m4v` or `.webm`. Reject anything with `/`, `..`, or other extensions (`400 bad-request`). Phones upload files **before** the sync that references them. Videos over ~28 MB stay on the phone (the 40 MB body limit, after Base64). |
| `/v1/unpair` | `{}` | `{}`. Forget the phone (the phone forgets the Mac too). |

`sweepOrphanImages` must not delete a picture that arrived in the last few minutes but whose note hasn't synced yet.
Simplest: skip files younger than 10 minutes.

## 10. When things sync (phone side, for reference)

- When the app opens or comes back to the front, then it long‑polls `/v1/wait` while open.
- 2 seconds after you stop typing, or right after ticking a checkbox (in the app or a widget).
- Every 15 minutes in the background, when on Wi‑Fi (Android's WorkManager minimum).
- If the Mac can't be found, the phone works on its own copy and shows a small "🌙 Mac not around, will sync later" hint.

## 11. What the Mac doesn't need to do

- No push to the phone. The phone always asks.
- No TLS or certificates. Sealing every body with the pairing key does that job, and it ties replies to requests.
- No knowledge of the phone's layout, widgets or theme.

## 12. Trade-offs we chose (for the record)

- Only syncs when both devices are on the same Wi‑Fi and Peel is running on the Mac. Guest, school and hotel networks often block device‑to‑device traffic.
  The design leaves room for a cloud folder transport later: same JSON bodies, just written to files instead of sent over HTTP.
- Someone already on your Wi‑Fi could try to pair while your Pair sheet is open, but they can only finish if you tap **Pair** on a code that matches their screen,
  and you'd see an unfamiliar phone name.
