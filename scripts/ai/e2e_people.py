"""End-to-end check of grouping people against a real Nenapu server.

Does what the phone app does, with the same model files, from Python:
uploads pictures, finds and reads the faces in them, sends them, and
checks that the server groups them, keeps a correction, and deletes
everything when asked. Run it twice around a restart of the server to
check that corrections survive it:

    uv run --with numpy,onnxruntime,opencv-python-headless,scikit-image \\
        scripts/ai/e2e_people.py SERVER_URL EMAIL PASSWORD MODEL_DIR [after-restart]

MODEL_DIR holds the two face models; they are downloaded if missing. Use
an empty account: it ends by deleting its face data. The pictures are
variations of NASA's portrait of astronaut Eileen Collins (public domain)
and pictures without people, all from scikit-image. With one person in
them they cannot show how well people are told apart; try_faces.py on
real photos does.
"""

import base64
import hashlib
import json
import sys
import urllib.error
import urllib.request
import uuid

import cv2
import numpy as np
from skimage import data

from faces import MODEL_ID, Reader

url, email, password, models = sys.argv[1:5]
again = sys.argv[5:] == ["after-restart"]
token = user = None


def call(method, path, body=None, kind="application/json"):
    raw = body if isinstance(body, bytes) else json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(f"{url}/api/{path}", raw, {"Content-Type": kind}, method=method)
    if token:
        request.add_header("Authorization", token)
    with urllib.request.urlopen(request) as answer:
        text = answer.read()
    return json.loads(text) if text else None


def upload(picture):
    jpeg = cv2.imencode(".jpg", picture)[1].tobytes()
    edge = uuid.uuid4().hex
    parts = [
        f'--{edge}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
        for name, value in (
            ("owner", user), ("sha256", hashlib.sha256(jpeg).hexdigest()), ("kind", "photo"))
    ] + [
        f'--{edge}\r\nContent-Disposition: form-data; name="{name}"; filename="p.jpg"\r\n'
        "Content-Type: image/jpeg\r\n\r\n".encode() + jpeg + b"\r\n"
        for name in ("original", "preview")
    ]
    return call("POST", "collections/assets/records", b"".join(parts) + f"--{edge}--\r\n".encode(),
                f"multipart/form-data; boundary={edge}")["id"]


def look(reader, picture, asset):
    height, width = picture.shape[:2]
    found = []
    for score, (left, top, w, h), points in reader.find(picture):
        right, bottom = min(width, left + w), min(height, top + h)
        left, top = max(0, left), max(0, top)
        found.append({
            "box": [left / width, top / height, (right - left) / width, (bottom - top) / height],
            "pixels": round(w), "score": score,
            "vector": base64.b64encode(reader.read(picture, points).tobytes()).decode(),
        })
    return call("POST", "nenapu/faces", {"asset": asset, "model_id": MODEL_ID, "faces": found})["stored"]


def expect(what, got, wanted):
    print("ok  " if got == wanted else "FAIL", what, "" if got == wanted else f": {got}, not {wanted}")
    if got != wanted:
        raise SystemExit(1)


signed_in = call("POST", "collections/users/auth-with-password", {"identity": email, "password": password})
token, user = signed_in["token"], signed_in["record"]["id"]
people = lambda: call("GET", "nenapu/people")["items"]

if not again:
    reader = Reader(models)
    portrait = data.astronaut()[:, :, ::-1]
    photos = [
        cv2.convertScaleAbs(
            cv2.warpAffine(portrait, cv2.getRotationMatrix2D((256, 256), turn, size), (512, 512)),
            alpha=light)
        for turn, size, light in ((0, 1, 1), (12, 0.9, 0.7), (-10, 0.8, 1.2), (5, 0.6, 0.9), (0, 0.5, 1))
    ]
    assets = [upload(p) for p in photos]
    for photo, asset in zip(photos, assets):
        expect("one face in the portrait", look(reader, photo, asset), 1)
    for picture in (data.coffee(), data.chelsea()):
        picture = picture[:, :, ::-1].copy()
        expect("no face in a cup or a cat", look(reader, picture, upload(picture)), 0)
    expect("one person", [p["photos"] for p in people()], [5])
    person = people()[0]["id"]
    call("PATCH", f"nenapu/people/{person}", {"name": "Eileen"})
    call("POST", f"nenapu/people/{person}/not", {"assets": [assets[4]]})
    expect("a correction", [(p["name"], p["photos"]) for p in people()], [("Eileen", 4)])
    print("Now restart the server and run this again with: after-restart")
else:
    expect("after a restart", [(p["name"], p["photos"]) for p in people()], [("Eileen", 4)])
    expect("no question about what was answered", call("GET", "nenapu/people/questions")["items"], [])
    call("DELETE", "nenapu/faces")
    expect("everything deleted", people(), [])
    print("All good")
