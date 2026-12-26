"""End-to-end check of memories against a real Nenapu server.

Uploads made-up pictures from earlier years, with made-up faces of two
people, and checks the cards above Photos:

    uv run --with pillow scripts/e2e_memories.py SERVER_URL EMAIL PASSWORD

Use an empty account. The pictures stay, to look at in the app.
"""

import base64
import datetime
import hashlib
import io
import json
import random
import struct
import sys
import urllib.error
import urllib.request
import uuid

from PIL import Image, ImageDraw

url, email, password = sys.argv[1:4]
token = user = None
failed = False
today = datetime.date.today()


def call(method, path, body=None, kind="application/json"):
    raw = body if isinstance(body, bytes) else json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(f"{url}/api/{path}", raw, {"Content-Type": kind}, method=method)
    if token:
        request.add_header("Authorization", token)
    with urllib.request.urlopen(request) as answer:
        text = answer.read()
    return json.loads(text) if text else None


def picture(words):
    pick = random.Random(words)
    colours = [tuple(pick.randrange(40, 220) for _ in range(3)) for _ in range(2)]
    fade = Image.linear_gradient("L").rotate(pick.randrange(4) * 90).resize((640, 480))
    image = Image.composite(*(Image.new("RGB", fade.size, c) for c in colours), fade)
    ImageDraw.Draw(image).text((40, 200), words, fill="white", font_size=44)
    out = io.BytesIO()
    image.save(out, "JPEG")
    return out.getvalue()


def upload(when, words, **more):
    data = picture(f"{when} {words}")
    edge = uuid.uuid4().hex
    fields = {"owner": user, "sha256": hashlib.sha256(data).hexdigest(), "kind": "photo", "taken_at": f"{when}.000Z",
              "width": 640, "height": 480, "taken_from": "camera", **more}
    parts = [f'--{edge}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
             for name, value in fields.items()]
    parts += [f'--{edge}\r\nContent-Disposition: form-data; name="{name}"; filename="p.jpg"\r\n'
              "Content-Type: image/jpeg\r\n\r\n".encode() + data + b"\r\n" for name in ("original", "preview")]
    body = b"".join(parts) + f"--{edge}--\r\n".encode()
    return call("POST", "collections/assets/records", body, f"multipart/form-data; boundary={edge}")["id"]


def face(asset, somebody, score=0.9):
    vector = [0.0] * 128
    vector[somebody] = 1.0
    call("POST", "nenapu/faces", {"asset": asset, "model_id": MODEL, "faces": [{
        "box": [0.3, 0.2, 0.3, 0.4], "pixels": 200, "score": score,
        "vector": base64.b64encode(struct.pack("<128f", *vector)).decode()}]})


def cards(day=today):
    return call("GET", f"nenapu/memories?date={day}&offset=0")["items"]


def kinds(day=today):
    return [c["kind"] if c["kind"] != "person" else c["person"]["name"] for c in cards(day)]


def check(what, good, got=""):
    global failed
    failed |= not good
    print("ok  " if good else "FAIL", what, "" if good else got)


MODEL = "yunet-2026may+sface-2021dec-v1"

answer = call("POST", "collections/users/auth-with-password", {"identity": email, "password": password})
token, user = answer["token"], answer["record"]["id"]
if call("GET", "collections/assets/records?perPage=1")["totalItems"]:
    sys.exit("This account has photos. Use an empty one.")

# 28 February on a 29th, as the server does.
def ago(years, days=0):
    day = today.replace(year=today.year - years, day=min(today.day, 28) if today.month == 2 else today.day)
    return day + datetime.timedelta(days=days)

same = [upload(f"{ago(2)} {hour}:00:00", "two years ago") for hour in (10, 12, 15)]
upload(f"{ago(2)} 15:00:04", "a repeat")
around = [upload(f"{ago(5, days)} 11:00:00", "that week") for days in (-2, 0, 3)]
for hour in (9, 10, 11):
    upload(f"{ago(3)} {hour}:00:00", "a guess", taken_from="added")
for hour in range(6):
    upload(f"{today - datetime.timedelta(days=hour)} 08:00:00", "lately")
people = {}
for somebody, name in enumerate(["Amma", "Appa"]):
    photos = []
    for year in range(2016, 2024):
        for month in (5, 9):
            photos.append(upload(f"{year}-{month:02}-1{somebody} 10:00:00", name))
            face(photos[-1], somebody)
    people[name] = photos

found = cards()
check("nobody has a card without a name", [c["kind"] for c in found] == ["day", "week"], found)
check("the day itself, without the repeat", len(found[0]["assets"]) == 3 and found[0]["total"] == 4, found[0])
check("the days around it", [a["id"] for a in found[1]["assets"]] == around, found[1])

for person in call("GET", "nenapu/people")["items"]:
    covers = json.dumps(person)
    name = next((n for n, photos in people.items() if any(p in covers for p in photos)), None)
    call("PATCH", f"nenapu/people/{person['id']}", {"name": name})
first, second = kinds(), kinds(today + datetime.timedelta(days=1))
check("people take turns, in the last place", {first[-1], second[-1]} == {"Amma", "Appa"}, (first, second))
card = cards()[-1]
years = [a["taken_at"][:4] for a in card["assets"]]
check("every year is there, up to 12 photos", len(years) == 12 and len(set(years)) == 8 and years == sorted(years), years)

away = call("POST", "nenapu/memories/hidden", {"person": card["person"]["id"]})["id"]
check("somebody sent away is gone on every day",
      all(card["person"]["name"] not in kinds(today + datetime.timedelta(days=d)) for d in range(4)))
call("DELETE", f"nenapu/memories/hidden/{away}")
check("and comes back", kinds() == first, kinds())
call("DELETE", f"collections/assets/records/{same[0]}")
check("a deleted photo leaves its card", len(cards()[0]["assets"]) < 3 or cards()[0]["kind"] == "week", cards()[0])
call("POST", "nenapu/trash/restore", {"assets": [same[0]]})
check("and is back in it when restored", kinds() == first, kinds())
sys.exit(failed)
