#!/usr/bin/env python3
"""
A stand-in for Peel on the Mac that speaks the phone sync protocol in ../SYNC.md.

It works on its OWN data folder (never your real Peel notes): give it a copy of notes.json to start from.

    python3 mock_mac.py --data /tmp/peel-mock --seed ~/Library/Application\\ Support/Peel/notes.json --advertise

  --data DIR       where the mock keeps notes.json, images/, sync.json, tags.json, phones.json
  --seed FILE      copy this notes.json into DIR first (only if DIR has none yet)
  --seed-tags FILE copy this tag library into DIR first (only if DIR has none yet)
  --port N         port to listen on (default 52814)
  --advertise      announce itself with Bonjour (`dns-sd -R`) so a phone on the same Wi-Fi finds it
  --ask            ask in the terminal before pairing (default: accept automatically and print the code)

While it runs, edit DIR/notes.json by hand to play "the Mac changed something": the mock notices within a second.
Needs the `cryptography` package (pip install cryptography).
"""
import argparse
import base64
import difflib
import hashlib
import json
import os
import shutil
import socket
import subprocess
import sys
import threading
import time
import uuid
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey, X25519PublicKey
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

PROTOCOL = 1
CLOCK_SKEW_MS = 10 * 60 * 1000


def now_iso():
    return datetime.now(timezone.utc).replace(microsecond=0).strftime("%Y-%m-%dT%H:%M:%SZ")


def b64(data: bytes) -> str:
    return base64.b64encode(data).decode()


def unb64(text: str) -> bytes:
    return base64.b64decode(text)


def sha256(*parts: bytes) -> bytes:
    h = hashlib.sha256()
    for p in parts:
        h.update(p)
    return h.digest()


def sas(mac_pub: bytes, phone_pub: bytes) -> str:
    h = sha256(b"peel-sas-v1", mac_pub, phone_pub)
    n = int.from_bytes(h[:4], "big") % 1_000_000
    digits = f"{n:06d}"
    return digits[:3] + " " + digits[3:]


def note_hash(note: dict) -> str:
    stripped = {k: v for k, v in note.items() if k != "frame"}
    return hashlib.sha256(json.dumps(stripped, sort_keys=True, ensure_ascii=False).encode()).hexdigest()


# ---------------------------------------------------------------- three-way line merge

def _changes(base, other):
    sm = difflib.SequenceMatcher(None, base, other, autojunk=False)
    return [(i1, i2, other[j1:j2]) for tag, i1, i2, j1, j2 in sm.get_opcodes() if tag != "equal"]


def merge3(base_text: str, a_text: str, b_text: str):
    """diff3 on lines. Returns the merged text, or None when both sides changed the same lines differently."""
    base, a, b = base_text.split("\n"), a_text.split("\n"), b_text.split("\n")
    allc = sorted([(s, e, r, "a") for s, e, r in _changes(base, a)] + [(s, e, r, "b") for s, e, r in _changes(base, b)],
                  key=lambda c: (c[0], c[1]))
    out, pos, i = [], 0, 0
    while i < len(allc):
        s, e = allc[i][0], allc[i][1]
        group = [allc[i]]
        i += 1
        while i < len(allc) and (allc[i][0] < e or allc[i][0] == s):
            group.append(allc[i])
            e = max(e, allc[i][1])
            i += 1
        out += base[pos:s]

        def side(name):
            p, res = s, []
            for c in group:
                if c[3] != name:
                    continue
                res += base[p:c[0]] + c[2]
                p = c[1]
            return res + base[p:e]

        sides = {c[3] for c in group}
        if len(sides) == 1:
            out += side(sides.pop())
        else:
            va, vb = side("a"), side("b")
            if va != vb:
                return None
            out += va
        pos = e
    out += base[pos:]
    return "\n".join(out)


# ---------------------------------------------------------------- the "Mac"

class Mac:
    def __init__(self, data_dir, ask):
        self.dir = data_dir
        self.ask = ask
        os.makedirs(os.path.join(data_dir, "images"), exist_ok=True)
        self.lock = threading.RLock()
        self.changed = threading.Condition(self.lock)
        self.mac_id = self._load("mac.json", {}).get("macId") or str(uuid.uuid4()).upper()
        self._save("mac.json", {"macId": self.mac_id})
        try:
            computer = subprocess.run(["scutil", "--get", "ComputerName"], capture_output=True, text=True).stdout.strip()
        except OSError:
            computer = ""
        self.name = (computer or socket.gethostname().split(".")[0] or "Mac") + " (mock Peel)"
        self.notes = self._load("notes.json", [])
        self.tags = self._load("tags.json", [])
        self.ledger = self._load("sync.json", {"seq": 0, "floor": 0, "notes": {}, "tombstones": {}})
        self.phones = self._load("phones.json", {})
        self.session = None
        self.seen_nonces = {}
        self._notes_mtime = self._mtime()
        self.refresh_ledger()

    # disk
    def _path(self, name):
        return os.path.join(self.dir, name)

    def _load(self, name, default):
        try:
            with open(self._path(name)) as f:
                return json.load(f)
        except (FileNotFoundError, json.JSONDecodeError):
            return default

    def _save(self, name, value):
        tmp = self._path(name + ".tmp")
        with open(tmp, "w") as f:
            json.dump(value, f, indent=2, sort_keys=True, ensure_ascii=False)
        os.replace(tmp, self._path(name))

    def _mtime(self):
        try:
            return os.path.getmtime(self._path("notes.json"))
        except FileNotFoundError:
            return 0

    def save_notes(self):
        self._save("notes.json", self.notes)
        self._notes_mtime = self._mtime()

    def watch(self):
        """Pick up hand edits to notes.json (that's "the Mac" changing things)."""
        while True:
            time.sleep(1)
            m = self._mtime()
            if m != self._notes_mtime:
                with self.lock:
                    self._notes_mtime = m
                    self.notes = self._load("notes.json", self.notes)
                    self.tags = self._load("tags.json", self.tags)
                    if self.refresh_ledger():
                        print(f"· notes.json changed on disk, seq is now {self.ledger['seq']}")

    # ledger (SYNC.md §7)
    def refresh_ledger(self):
        with self.lock:
            led = self.ledger
            changed = False
            present = set()
            for n in self.notes:
                nid = n.get("id", "").upper()
                present.add(nid)
                h = note_hash(n)
                entry = led["notes"].get(nid)
                if entry is None or entry["hash"] != h:
                    led["seq"] += 1
                    led["notes"][nid] = {"rev": led["seq"], "hash": h}
                    led["tombstones"].pop(nid, None)
                    changed = True
            for nid in list(led["notes"]):
                if nid not in present:
                    led["seq"] += 1
                    led["tombstones"][nid] = {"seq": led["seq"], "at": now_iso()}
                    del led["notes"][nid]
                    changed = True
            if changed:
                self._save("sync.json", led)
                self.changed.notify_all()
            return changed

    def note(self, nid):
        return next((n for n in self.notes if n.get("id", "").upper() == nid.upper()), None)

    def rev(self, nid):
        e = self.ledger["notes"].get(nid.upper())
        return e["rev"] if e else 0

    def images_of(self, note):
        files = [note["image"]] if note.get("image") else []
        embed = note.get("embed") or {}
        if isinstance(embed, dict) and embed.get("file"):
            files.append(embed["file"])
        return files

    # merging (SYNC.md §8)
    def apply_change(self, change):
        p = change["note"]
        b = change.get("base") or {}
        nid = p["id"].upper()
        m = self.note(nid)
        if m is None:
            restored = nid in self.ledger["tombstones"]
            p = {k: v for k, v in p.items() if k != "frame"}
            self.notes.append(p)
            return {"id": p["id"], "result": "restored" if restored else "applied"}
        if self.rev(nid) == change.get("baseRev", 0):
            new = {k: v for k, v in p.items() if k != "frame"}
            if "frame" in m:
                new["frame"] = m["frame"]
            m.clear()
            m.update(new)
            return {"id": m["id"], "result": "applied"}

        # both changed: three-way, field by field
        result = {"id": m["id"], "result": "merged"}
        phone_newer = p.get("updatedAt", "") > m.get("updatedAt", "")
        merged = dict(m)
        missing = object()
        for k in set(b) | set(p) | set(m):
            if k == "frame":
                continue
            pv, bv, mv = p.get(k, missing), b.get(k, missing), m.get(k, missing)
            if pv == bv or pv == mv:
                continue  # keep the Mac's
            if mv == bv:
                value = pv
            elif k == "tags":
                base_set = set(bv if isinstance(bv, list) else [])
                added = [t for t in (pv or []) if t not in base_set]
                removed = base_set - set(pv or [])
                value = [t for t in (mv or []) if t not in removed] + [t for t in added if t not in (mv or [])]
            elif k == "text":
                value = merge3(bv if isinstance(bv, str) else "", pv, mv)
                if value is None:
                    copy = dict(p)
                    copy.pop("frame", None)
                    lines = pv.split("\n")
                    lines[0] = lines[0] + " 📱"
                    copy.update(id=str(uuid.uuid4()).upper(), text="\n".join(lines), saved=True, isOpen=False,
                                createdAt=now_iso(), updatedAt=now_iso())
                    self.notes.append(copy)
                    result = {"id": m["id"], "result": "copied", "copyId": copy["id"]}
                    value = mv
            elif k == "updatedAt":
                value = max(pv or "", mv or "")
            else:
                value = pv if phone_newer else mv
            if value is missing:
                merged.pop(k, None)
            else:
                merged[k] = value
        m.clear()
        m.update(merged)
        return result

    def apply_delete(self, d):
        nid = d["id"].upper()
        m = self.note(nid)
        if m is None:
            return {"id": d["id"], "result": "applied"}
        if self.rev(nid) == d.get("baseRev", 0):
            self.notes.remove(m)
            return {"id": d["id"], "result": "applied"}
        return {"id": d["id"], "result": "kept"}

    def merge_tags(self, base, phone):
        base = {t["name"]: t for t in (base or [])}
        mine = {t["name"]: t for t in self.tags}
        theirs = {t["name"]: t for t in phone}
        out = []
        for t in self.tags:
            name = t["name"]
            if name in theirs:
                merged = dict(t)
                bt = base.get(name, {})
                for field in ("hue", "emoji"):
                    if theirs[name].get(field) != bt.get(field):
                        merged[field] = theirs[name].get(field)
                        if merged[field] is None:
                            merged.pop(field)
                out.append(merged)
            elif name in base and base[name] == t:
                continue  # deleted on the phone
            else:
                out.append(t)
        for t in phone:
            if t["name"] in mine:
                continue
            if t["name"] in base and t == base[t["name"]]:
                continue  # deleted on the Mac, untouched on the phone
            out.append(t)
        self.tags = out
        self._save("tags.json", self.tags)

    def sync(self, body):
        with self.lock:
            since = body.get("since", 0)
            results, touched = [], set()
            for d in body.get("deletes", []):
                results.append(self.apply_delete(d))
                touched.add(d["id"].upper())
            for c in body.get("changes", []):
                r = self.apply_change(c)
                results.append(r)
                touched.add(c["note"]["id"].upper())
                if "copyId" in r:
                    touched.add(r["copyId"])
            if "tags" in body:
                self.merge_tags(body["tags"].get("base"), body["tags"].get("library", []))
            self.save_notes()
            self.refresh_ledger()
            full = since == 0 or since < self.ledger.get("floor", 0)
            notes = [
                {"rev": self.rev(n["id"]), "images": self.images_of(n), "note": n}
                for n in self.notes
                if full or self.rev(n["id"]) > since or n["id"].upper() in touched
            ]
            deleted = [] if full else [nid for nid, t in self.ledger["tombstones"].items() if t["seq"] > since]
            for r in results:
                print(f"  {r['result']:>8}  {r['id'][:8]}")
            return {"seq": self.ledger["seq"], "full": full, "notes": notes, "deleted": deleted,
                    "tags": self.tags, "results": results}

    def wait(self, since, timeout=25):
        with self.changed:
            self.changed.wait_for(lambda: self.ledger["seq"] > since, timeout=timeout)
            return {"seq": self.ledger["seq"]}


MAC: Mac = None


# ---------------------------------------------------------------- HTTP

class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def reply(self, code, body: bytes, content_type="application/json"):
        self.send_response(code)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def json(self, code, value):
        self.reply(code, json.dumps(value, ensure_ascii=False).encode())

    def error(self, code, error):
        self.json(code, {"error": error})

    def do_GET(self):
        if self.path == "/v1/hello":
            self.json(200, {"app": "peel", "protocol": PROTOCOL, "macId": MAC.mac_id, "name": MAC.name,
                            "pairing": True})
        else:
            self.error(404, "missing")

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length) if length else b""
        path = self.path
        try:
            if path.startswith("/v1/pair/") and path != "/v1/pair/finish":
                return self.pairing(path, json.loads(raw or b"{}"))
            return self.sealed(path, raw)
        except Exception as e:  # keep the mock alive
            print("! error:", repr(e))
            self.error(400, "bad-request")

    def pairing(self, path, body):
        if path == "/v1/pair/start":
            key = X25519PrivateKey.generate()
            pub = key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
            MAC.session = {"id": str(uuid.uuid4()), "phoneId": body["phoneId"], "phoneName": body.get("phoneName", "Phone"),
                           "commit": unb64(body["commit"]), "key": key, "pub": pub, "state": "started",
                           "expires": time.time() + 180}
            print(f"\n📱 {MAC.session['phoneName']} wants to pair…")
            return self.json(200, {"session": MAC.session["id"], "macId": MAC.mac_id, "macName": MAC.name, "macPub": b64(pub)})
        s = MAC.session
        if not s or s["id"] != body.get("session") or time.time() > s["expires"]:
            return self.error(400, "no-session")
        if path == "/v1/pair/reveal":
            phone_pub = unb64(body["phonePub"])
            if sha256(b"peel-commit-v1", phone_pub) != s["commit"]:
                return self.error(400, "bad-request")
            shared = s["key"].exchange(X25519PublicKey.from_public_bytes(phone_pub))
            s["K"] = HKDF(hashes.SHA256(), 32, sha256(s["pub"], phone_pub), b"peel-sync-v1").derive(shared)
            s["code"] = sas(s["pub"], phone_pub)
            s["state"] = "waiting"
            print(f"   code on the Mac: {s['code']}")
            if MAC.ask:
                threading.Thread(target=ask_user, args=(s,), daemon=True).start()
            else:
                s["state"] = "accepted"
                print("   (auto-accepted; run with --ask to confirm by hand)")
            return self.json(200, {})
        return self.error(404, "missing")

    def sealed(self, path, raw):
        phone_id = self.headers.get("X-Peel-Device", "")
        stamp = self.headers.get("X-Peel-Time", "0")
        if path == "/v1/pair/finish":
            s = MAC.session
            if not s or s["phoneId"] != phone_id or "K" not in s:
                return self.error(401, "unknown-device")
            key = s["K"]
        else:
            phone = MAC.phones.get(phone_id)
            if not phone:
                return self.error(401, "unknown-device")
            key = unb64(phone["key"])
        if abs(int(time.time() * 1000) - int(stamp)) > CLOCK_SKEW_MS:
            return self.error(401, "clock")
        nonce = raw[:12]
        if nonce in MAC.seen_nonces:
            return self.error(401, "bad-seal")
        try:
            plain = AESGCM(key).decrypt(nonce, raw[12:], f"peel1|{path}|{phone_id}|{stamp}".encode())
        except Exception:
            return self.error(401, "bad-seal")
        MAC.seen_nonces[nonce] = time.time()
        for n, t in list(MAC.seen_nonces.items()):
            if time.time() - t > 600:
                del MAC.seen_nonces[n]
        body = json.loads(plain or b"{}")

        if path == "/v1/pair/finish":
            s = MAC.session
            if s["state"] == "accepted":
                MAC.phones[phone_id] = {"name": body.get("phoneName", s["phoneName"]), "key": b64(key), "pairedAt": now_iso()}
                MAC._save("phones.json", MAC.phones)
                MAC.session = None
                print(f"💕 paired with {body.get('phoneName')}")
                answer = {"state": "paired", "macId": MAC.mac_id, "macName": MAC.name}
            elif s["state"] == "declined":
                MAC.session = None
                answer = {"state": "declined"}
            else:
                answer = {"state": "waiting"}
        elif path == "/v1/sync":
            print(f"↔ sync from {MAC.phones[phone_id]['name']} since {body.get('since')}: "
                  f"{len(body.get('changes', []))} changes, {len(body.get('deletes', []))} deletes"
                  f"{', tags' if 'tags' in body else ''}")
            answer = MAC.sync(body)
            MAC.phones[phone_id]["lastSyncAt"] = now_iso()
            MAC._save("phones.json", MAC.phones)
        elif path == "/v1/wait":
            answer = MAC.wait(body.get("since", 0))
        elif path in ("/v1/image/get", "/v1/image/put"):
            name = body.get("name", "")
            if "/" in name or ".." in name or not name.lower().endswith((".png", ".jpg", ".mp4", ".mov", ".m4v", ".webm")):
                return self.error(400, "bad-request")
            file = os.path.join(MAC.dir, "images", name)
            if path == "/v1/image/get":
                if not os.path.exists(file):
                    return self.error(404, "missing")
                with open(file, "rb") as f:
                    answer = {"name": name, "data": b64(f.read())}
            else:
                if not os.path.exists(file):
                    with open(file, "wb") as f:
                        f.write(unb64(body["data"]))
                    print(f"🖼  got picture {name}")
                answer = {}
        elif path == "/v1/unpair":
            MAC.phones.pop(phone_id, None)
            MAC._save("phones.json", MAC.phones)
            print("👋 phone unpaired")
            answer = {}
        else:
            return self.error(404, "missing")

        out = json.dumps(answer, ensure_ascii=False).encode()
        n = os.urandom(12)
        box = n + AESGCM(key).encrypt(n, out, f"peel1-resp|{path}|{stamp}".encode())
        self.reply(200, box, "application/x-peel-sealed")


def ask_user(session):
    answer = input(f"   Pair with {session['phoneName']}? Code {session['code']} [y/N] ").strip().lower()
    session["state"] = "accepted" if answer.startswith("y") else "declined"


def main():
    global MAC
    sys.stdout.reconfigure(line_buffering=True)
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", required=True)
    ap.add_argument("--seed")
    ap.add_argument("--seed-tags", help="a tag library JSON (like UserDefaults tagLibrary) to start from")
    ap.add_argument("--port", type=int, default=52814)
    ap.add_argument("--advertise", action="store_true")
    ap.add_argument("--ask", action="store_true")
    args = ap.parse_args()

    os.makedirs(args.data, exist_ok=True)
    real = os.path.realpath(os.path.expanduser("~/Library/Application Support/Peel"))
    if os.path.realpath(args.data).startswith(real):
        sys.exit("Refusing to use Peel's real data folder. Pass a copy with --seed instead.")
    if args.seed and not os.path.exists(os.path.join(args.data, "notes.json")):
        shutil.copy(args.seed, os.path.join(args.data, "notes.json"))
        seed_images = os.path.join(os.path.dirname(args.seed), "images")
        if os.path.isdir(seed_images):
            shutil.copytree(seed_images, os.path.join(args.data, "images"), dirs_exist_ok=True)

    if args.seed_tags and not os.path.exists(os.path.join(args.data, "tags.json")):
        shutil.copy(args.seed_tags, os.path.join(args.data, "tags.json"))
    MAC = Mac(args.data, args.ask)
    threading.Thread(target=MAC.watch, daemon=True).start()
    server = ThreadingHTTPServer(("0.0.0.0", args.port), Handler)
    print(f"🍑 mock Peel '{MAC.name}' on port {args.port}, {len(MAC.notes)} notes, seq {MAC.ledger['seq']}")
    if args.advertise:
        subprocess.Popen(["dns-sd", "-R", MAC.name, "_peel._tcp", "local", str(args.port),
                          "v=1", f"id={MAC.mac_id}", f"name={MAC.name}"], stdout=subprocess.DEVNULL)
        print("   advertising _peel._tcp with Bonjour")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
