"""Writes what the Dart code in app/packages/nenapu_ai must reproduce for
one picture: the outputs of YuNet that matter, the faces in them, the
straightened face as OpenCV cuts it, and SFace's vector.

    uv run --with numpy,onnxruntime,opencv-python-headless,scikit-image \\
        scripts/ai/make_face_reference.py MODEL_DIR app/packages/nenapu_ai/test/fixtures

The picture is NASA's portrait of astronaut Eileen Collins, which is in
the public domain and ships with scikit-image.
"""

import json
import pathlib
import sys

import cv2
import numpy as np
from skimage import data

from faces import Reader, decode, straighten

models, out = sys.argv[1], pathlib.Path(sys.argv[2])
# The test report of the app reads the same picture on the phone.
assets = pathlib.Path(__file__).resolve().parents[2] / "app/assets/report"
photo = data.astronaut()[:, :, ::-1].copy()
cv2.imwrite(str(out / "astronaut.png"), photo)

reader = Reader(models)
names = [o.name for o in reader.finder.get_outputs()]
values = reader.finder.run(None, {"input": photo.astype(np.float32).transpose(2, 0, 1)[None]})
outputs = dict(zip(names, values))
# Only cells with some score; the test fills in zeros for the rest.
cells = {}
for stride in (8, 16, 32):
    score = np.sqrt(outputs[f"cls_{stride}"][0, :, 0] * outputs[f"obj_{stride}"][0, :, 0])
    cells[stride] = [
        [int(i)] + [
            round(float(v), 6)
            for kind in ("cls", "obj", "bbox", "kps")
            for v in outputs[f"{kind}_{stride}"][0, i]
        ]
        for i in np.where(score > 0.3)[0]
    ]
faces = decode(outputs, photo.shape[1])
score, box, points = faces[0]
cv2.imwrite(str(out / "astronaut_face.png"), reader.cut(photo, points))
(out / "face_reference.json").write_text(json.dumps({
    "side": photo.shape[0],
    "cells": cells,
    "faces": [{"score": s, "box": b.tolist(), "points": p.tolist()} for s, b, p in faces],
    "matrix": straighten(points).tolist(),
    "vector": [round(float(v), 6) for v in reader.read(photo, points)],
}))
print(len(faces), "faces", box.round(1), round(score, 3), {k: len(v) for k, v in cells.items()})

assets.mkdir(parents=True, exist_ok=True)
cv2.imwrite(str(assets / "portrait.jpg"), photo, [cv2.IMWRITE_JPEG_QUALITY, 92])
again = cv2.imread(str(assets / "portrait.jpg"))
vector = reader.read(again, reader.find(again)[0][2])
(assets / "portrait.json").write_text(json.dumps([round(float(v), 6) for v in vector]))
print("portrait.jpg against portrait.png:", round(float(vector @ reader.read(photo, points)), 4))
