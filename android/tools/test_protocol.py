#!/usr/bin/env python3
"""
Plays "the phone" against a Peel sync server (the mock, or the real Mac once it's built) and checks SYNC.md behaviour.

    python3 test_protocol.py --port 52814 [--host 127.0.0.1] [--data /tmp/peel-mock]

With --data pointing at the mock's folder it also plays "the Mac editing" by writing notes.json.
Against the real Mac, leave out --data, and click Pair on the Mac when asked.
"""
import argparse
import base64
import hashlib
import json
import os
import time
import urllib.request
import uuid

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey, X25519PublicKey
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

ap = argparse.ArgumentParser()
ap.add_argument("--host", default="127.0.0.1")
ap.add_argument("--port", type=int, default=52814)
ap.add_argument("--data")
args = ap.parse_args()
BASE = f"http://{args.host}:{args.port}"
PHONE_ID = str(uuid.uuid4()).upper()


def post(path, body: bytes, headers):
    req = urllib.request.Request(BASE + path, data=body, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


def post_json(path, value):
    code, body = post(path, json.dumps(value).encode(), {"Content-Type": "application/json"})
    assert code == 200, (path, code, body)
    return json.loads(body)


def sealed(key, path, value):
    t = str(int(time.time() * 1000))
    n = os.urandom(12)
    box = n + AESGCM(key).encrypt(n, json.dumps(value).encode(), f"peel1|{path}|{PHONE_ID}|{t}".encode())
    code, body = post(path, box, {"X-Peel-Device": PHONE_ID, "X-Peel-Time": t, "Content-Type": "application/x-peel-sealed"})
    assert code == 200, (path, code, body)
    return json.loads(AESGCM(key).decrypt(body[:12], body[12:], f"peel1-resp|{path}|{t}".encode()))


def sha(*parts):
    h = hashlib.sha256()
    for p in parts:
        h.update(p)
    return h.digest()


# hello
with urllib.request.urlopen(BASE + "/v1/hello", timeout=5) as r:
    hello = json.loads(r.read())
print("hello:", hello)

# pairing
priv = X25519PrivateKey.generate()
pub = priv.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
start = post_json("/v1/pair/start", {"phoneId": PHONE_ID, "phoneName": "Test phone", "commit": base64.b64encode(sha(b"peel-commit-v1", pub)).decode()})
mac_pub = base64.b64decode(start["macPub"])
post_json("/v1/pair/reveal", {"session": start["session"], "phonePub": base64.b64encode(pub).decode()})
n = int.from_bytes(sha(b"peel-sas-v1", mac_pub, pub)[:4], "big") % 1_000_000
code = f"{n:06d}"
print(f"code on the phone: {code[:3]} {code[3:]} (should match the Mac)")
K = HKDF(hashes.SHA256(), 32, sha(mac_pub, pub), b"peel-sync-v1").derive(priv.exchange(X25519PublicKey.from_public_bytes(mac_pub)))
while True:
    state = sealed(K, "/v1/pair/finish", {"phoneName": "Test phone"})["state"]
    if state != "waiting":
        break
    time.sleep(1)
assert state == "paired", state
print("paired ✓")

# first sync: everything comes down
r = sealed(K, "/v1/sync", {"since": 0, "changes": [], "deletes": []})
assert r["full"]
seq = r["seq"]
print(f"full sync ✓ {len(r['notes'])} notes, seq {seq}")

# a new note from the phone
nid = str(uuid.uuid4()).upper()
note = {"id": nid, "text": "Groceries\n☐ milk\n☐ eggs\n☐ bread", "color": "mint", "pinned": True, "saved": False,
        "isOpen": True, "tags": ["shopping"], "isScreenshot": False, "createdAt": "2026-11-14T10:00:00Z",
        "updatedAt": "2026-11-14T10:00:00Z", "futureField": {"keep": "me"}}
r = sealed(K, "/v1/sync", {"since": seq, "changes": [{"baseRev": 0, "base": None, "note": note}], "deletes": []})
got = next(x for x in r["notes"] if x["note"]["id"] == nid)
assert got["note"]["futureField"] == {"keep": "me"}, "unknown fields must survive"
base, base_rev, seq = got["note"], got["rev"], r["seq"]
print("new note ✓ (unknown field kept)")

if args.data:
    # The Mac edits line 3 while the phone ticks line 1: must merge cleanly.
    path = os.path.join(args.data, "notes.json")
    notes = json.load(open(path))
    m = next(x for x in notes if x["id"] == nid)
    m["text"] = m["text"].replace("☐ bread", "☐ sourdough bread")
    m["updatedAt"] = "2026-11-14T10:05:00Z"
    json.dump(notes, open(path, "w"))
    time.sleep(1.6)
    phone = dict(base, text=base["text"].replace("☐ milk", "☑ milk"), updatedAt="2026-11-14T10:06:00Z")
    r = sealed(K, "/v1/sync", {"since": seq, "changes": [{"baseRev": base_rev, "base": base, "note": phone}], "deletes": []})
    merged = next(x for x in r["notes"] if x["note"]["id"] == nid)
    assert merged["note"]["text"] == "Groceries\n☑ milk\n☐ eggs\n☐ sourdough bread", merged["note"]["text"]
    print("line merge ✓")
    base, base_rev, seq = merged["note"], merged["rev"], r["seq"]

    # Both change the same line: conflict copy.
    notes = json.load(open(path))
    m = next(x for x in notes if x["id"] == nid)
    m["text"] = m["text"].replace("☐ eggs", "☐ 6 eggs")
    json.dump(notes, open(path, "w"))
    time.sleep(1.6)
    phone = dict(base, text=base["text"].replace("☐ eggs", "☐ 12 eggs"))
    r = sealed(K, "/v1/sync", {"since": seq, "changes": [{"baseRev": base_rev, "base": base, "note": phone}], "deletes": []})
    res = next(x for x in r["results"] if x["id"] == nid)
    assert res["result"] == "copied", res
    copy = next(x for x in r["notes"] if x["note"]["id"] == res["copyId"])
    assert copy["note"]["text"].startswith("Groceries 📱")
    print("conflict copy ✓")
    seq = r["seq"]
    base = next(x for x in r["notes"] if x["note"]["id"] == nid)

    # The phone tosses the note; the Mac hasn't changed it since: gone.
    r = sealed(K, "/v1/sync", {"since": seq, "changes": [], "deletes": [{"id": nid, "baseRev": base["rev"]}]})
    assert next(x for x in r["results"] if x["id"] == nid)["result"] == "applied"
    seq = r["seq"]
    print("delete ✓")

# picture round trip
name = str(uuid.uuid4()).upper() + ".png"
png = base64.b64encode(b"\x89PNG\r\n\x1a\n fake").decode()
sealed(K, "/v1/image/put", {"name": name, "data": png})
assert sealed(K, "/v1/image/get", {"name": name})["data"] == png
print("pictures ✓")

# wait returns promptly when nothing changes? (only checks it answers)
t0 = time.time()
w = sealed(K, "/v1/wait", {"since": seq - 1})
assert w["seq"] >= seq and time.time() - t0 < 3
print("wait ✓")

sealed(K, "/v1/unpair", {})
print("unpaired ✓\nall good 🎉")
