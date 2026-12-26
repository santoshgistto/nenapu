"""End-to-end check of the trash against a real Nenapu server.

Uploads made-up pictures, deletes them the way apps do, and checks that
they are gone from everywhere, come back whole, are not backed up again,
and can be deleted for good:

    uv run --with pillow scripts/e2e_trash.py SERVER_URL EMAIL PASSWORD [KEEP]

Use an empty account. With KEEP, that many pictures stay in the library
and as many in the trash, to look at in the app; otherwise all are
deleted.
"""

import base64
import hashlib
import io
import json
import random
import struct
import sys
import urllib.error
import urllib.request
import uuid

from PIL import Image

url, email, password = sys.argv[1:4]
keep = int(sys.argv[4]) if len(sys.argv) > 4 else 0
token = user = None
failed = False


def call(method, path, body=None, kind="application/json"):
    raw = body if isinstance(body, bytes) else json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(f"{url}/api/{path}", raw, {"Content-Type": kind}, method=method)
    if token:
        request.add_header("Authorization", token)
    with urllib.request.urlopen(request) as answer:
        text = answer.read()
    return json.loads(text) if text else None


def status(method, path, body=None):
    try:
        call(method, path, body)
        return 200
    except urllib.error.HTTPError as error:
        return error.code


def picture(seed):
    """Two colours fading into each other, as a JPEG."""
    pick = random.Random(seed)
    colours = [tuple(pick.randrange(256) for _ in range(3)) for _ in range(2)]
    fade = Image.linear_gradient("L").rotate(pick.randrange(4) * 90).resize((640, 480))
    out = io.BytesIO()
    Image.composite(*(Image.new("RGB", fade.size, colour) for colour in colours), fade).save(out, "JPEG")
    return out.getvalue()


def upload(seed):
    data = picture(seed)
    sha = hashlib.sha256(data).hexdigest()
    edge = uuid.uuid4().hex
    taken = f"2026-{1 + seed % 12:02}-{1 + seed % 28:02} 10:00:00.000Z"
    fields = {"owner": user, "sha256": sha, "kind": "photo", "taken_at": taken, "width": 640, "height": 480}
    parts = [f'--{edge}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
             for name, value in fields.items()]
    parts += [f'--{edge}\r\nContent-Disposition: form-data; name="{name}"; filename="p.jpg"\r\n'
              "Content-Type: image/jpeg\r\n\r\n".encode() + data + b"\r\n" for name in ("original", "preview")]
    made = call("POST", "collections/assets/records", b"".join(parts) + f"--{edge}--\r\n".encode(),
                f"multipart/form-data; boundary={edge}")
    return made["id"], sha


def expect(what, got, wanted):
    global failed
    failed |= got != wanted
    print("ok  " if got == wanted else "FAIL", what, "" if got == wanted else f": {got}, not {wanted}")


signed_in = call("POST", "collections/users/auth-with-password", {"identity": email, "password": password})
token, user = signed_in["token"], signed_in["record"]["id"]

photos = [upload(seed) for seed in range(6)]
ids = [photo[0] for photo in photos]
space = call("GET", "collections/spaces/records")["items"][0]["id"]
album = call("POST", "collections/albums/records",
             {"space": space, "name": "Trip", "created_by": user, "cover": ids[0]})["id"]
for asset in ids[:3]:
    call("POST", "collections/album_assets/records", {"album": album, "asset": asset})
call("PATCH", f"collections/assets/records/{ids[0]}", {"favorite": True})
vector = struct.pack("<768f", 1, *[0] * 767)
call("POST", "collections/embeddings/records",
     {"asset": ids[0], "model_id": "siglip2-base-p16-224-v1", "vector": base64.b64encode(vector).decode()})


def empty():
    call("POST", "nenapu/trash/delete", {"all": True, "until": call("GET", "nenapu/trash?summary=1")["until"]})


def seen():
    """How often the first photo shows, by place."""
    search = call("POST", "nenapu/search",
                  {"model_id": "siglip2-base-p16-224-v1", "vector": base64.b64encode(vector).decode()})
    cover = call("GET", f"collections/albums/records/{album}?expand=cover").get("expand", {}).get("cover")
    return {
        "timeline": call("GET", "collections/assets/records?perPage=200")["totalItems"],
        "months": sum(month["count"] for month in call("GET", "nenapu/timeline/months?offset=0")["items"]),
        "favorites": call("GET", "collections/assets/records?filter=favorite%3Dtrue")["totalItems"],
        "album": call("GET", f"collections/album_assets/records?filter=album%3D%22{album}%22")["totalItems"],
        "album cover": 1 if cover else 0,
        "search": len(search["items"]),
        "trash": call("GET", "nenapu/trash")["total"],
    }


whole = {"timeline": 6, "months": 6, "favorites": 1, "album": 3, "album cover": 1, "search": 1, "trash": 0}
less = {"timeline": 5, "months": 5, "favorites": 0, "album": 2, "album cover": 0, "search": 0, "trash": 1}
expect("at first", seen(), whole)

call("DELETE", f"collections/assets/records/{ids[0]}")
expect("deleted as older apps do", seen(), less)
exists = call("GET", f"nenapu/assets/exists?sha256={photos[0][1]}")
expect("a backup finds it there", (exists["exists"], exists["trashed"]), (True, True))
expect("a second copy is refused", status("POST", "collections/assets/records",
       {"owner": user, "sha256": photos[0][1], "kind": "photo"}), 400)

call("POST", "nenapu/trash/restore", {"assets": [ids[0]]})
expect("restored", seen(), whole)

moved = call("POST", "nenapu/trash", {"assets": ids[:2]})["changed"]
expect("two at once", sorted(moved), sorted(ids[:2]))
expect("only what is in the trash is deleted for good",
       call("POST", "nenapu/trash/delete", {"assets": [ids[0], ids[5]]})["deleted"], 1)
expect("one is gone", status("GET", f"collections/assets/records/{ids[0]}"), 404)
expect("the other is not", status("GET", f"collections/assets/records/{ids[5]}"), 200)
expect("it may be backed up again", call("GET", f"nenapu/assets/exists?sha256={photos[0][1]}")["exists"], False)
empty()
expect("emptied", call("GET", "nenapu/trash")["total"], 0)

call("POST", "nenapu/trash", {"assets": ids[2:]})
empty()
call("DELETE", f"collections/albums/records/{album}")
expect("nothing is left", call("GET", "collections/assets/records")["totalItems"], 0)

if keep:
    kept = [upload(100 + seed)[0] for seed in range(2 * keep)]
    call("POST", "nenapu/trash", {"assets": kept[keep:]})
sys.exit(failed)
