# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "onnxruntime", "opencv-python-headless", "pillow", "pillow-heif", "go-bin"]
# ///
"""Shows how Nenapu would group the people in a folder of photos, at four
levels of strictness. Everything stays on this computer.

    uv run scripts/ai/try_faces.py FOLDER [RESULT_FOLDER]

Downloads the two face models once (39 MB), looks at every photo in
FOLDER and the folders in it, and writes groups.html to RESULT_FOLDER
(nenapu-faces in your home folder if you leave it out). FOLDER is only
read. Delete RESULT_FOLDER when you are done: it holds pictures of faces.
"""

import base64
import json
import pathlib
import subprocess
import sys
import time
import webbrowser

import cv2
import numpy as np
import pillow_heif
from PIL import Image, ImageOps

from faces import READ_EDGE, Reader

KINDS = {".jpg", ".jpeg", ".png", ".webp", ".heic", ".heif"}


def taken(path):
    """The date in the photo, so that they come in the order they would
    from a phone."""
    try:
        with Image.open(path) as photo:
            exif = photo.getexif()
            return exif.get_ifd(0x8769).get(0x9003) or exif.get(0x0132) or "9999"
    except Exception:
        return "9999"


def open_photo(path):
    with Image.open(path) as photo:
        photo = ImageOps.exif_transpose(photo).convert("RGB")
        photo.thumbnail((READ_EDGE, READ_EDGE))
        return np.asarray(photo)[:, :, ::-1].copy()


def picture(photo, box):
    left, top, width, height = box
    side = max(width, height) * 1.3
    x, y = left + width / 2 - side / 2, top + height / 2 - side / 2
    cut = photo[max(0, int(y)):int(y + side), max(0, int(x)):int(x + side)]
    ok, jpeg = cv2.imencode(".jpg", cv2.resize(cut, (112, 112), interpolation=cv2.INTER_AREA))
    return "data:image/jpeg;base64," + base64.b64encode(jpeg).decode()


def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__)
    folder = pathlib.Path(sys.argv[1]).expanduser()
    result = pathlib.Path(sys.argv[2] if len(sys.argv) == 3 else "~/nenapu-faces").expanduser()
    if not folder.is_dir():
        raise SystemExit(f"There is no folder {folder}")
    pillow_heif.register_heif_opener()
    files = [p for p in folder.rglob("*") if p.suffix.lower() in KINDS and not p.name.startswith(".")]
    if not files:
        raise SystemExit(f"No photos in {folder}")
    files.sort(key=lambda p: (str(taken(p)), str(p)))
    result.mkdir(parents=True, exist_ok=True)
    reader = Reader(result / "models")

    photos, unreadable, spent = [], 0, 0.0
    for number, path in enumerate(files, 1):
        if sys.stdout.isatty():
            print(f"\r{number} of {len(files)}", end="", flush=True)
        try:
            photo = open_photo(path)
        except Exception:
            unreadable += 1
            continue
        start = time.time()
        found = [
            {
                "picture": picture(photo, box),
                "pixels": round(box[2]),
                "score": score,
                "vector": base64.b64encode(reader.read(photo, points).tobytes()).decode(),
            }
            for score, box, points in reader.find(photo)
        ]
        spent += time.time() - start
        photos.append({"file": str(path.relative_to(folder)), "faces": found})

    faces = sum(len(p["faces"]) for p in photos)
    print(f"\r{len(photos)} photos, {faces} faces, {spent / max(1, len(photos)) * 1000:.0f} ms a photo"
          + (f", {unreadable} could not be read" if unreadable else ""))

    data, page = (result / name for name in ("faces.json", "groups.html"))
    data.write_text(json.dumps({"photos": photos}))
    server = pathlib.Path(__file__).resolve().parents[2] / "server"
    subprocess.run(["go", "run", "./cmd/trygroups", str(data.resolve()), str(page.resolve())],
                   cwd=server, check=True)
    data.unlink()
    print("Look at", page)
    webbrowser.open(page.resolve().as_uri())


if __name__ == "__main__":
    main()
