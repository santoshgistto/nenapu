"""End-to-end check of indexing and search against a real Nenapu server.

Does what the phone app does, with the same model files, from Python:
uploads sample pictures, fetches the server's 448 px copy of each,
turns it into a vector, stores the vector, then runs text searches and
prints what comes back with its scores.

    python scripts/ai/e2e_search.py SERVER_URL EMAIL PASSWORD MODEL_DIR

MODEL_DIR holds vision_model_fp16.onnx, text_model_quantized.onnx and
tokenizer.model. The pictures are sample images that ship with
scikit-image, scikit-learn and matplotlib, so nothing is downloaded.
Needs: numpy, onnxruntime, pillow, sentencepiece, requests, and the
three libraries above.
"""

import base64
import hashlib
import io
import os
import sys

import matplotlib
import numpy as np
import onnxruntime as ort
import requests
import sentencepiece
import sklearn.datasets
from PIL import Image
from skimage import data

MODEL_ID = "siglip2-base-p16-224-v1"

SKIMAGE = [
    "astronaut", "chelsea", "coffee", "rocket", "camera", "coins", "horse",
    "page", "text", "brick", "grass", "gravel", "moon", "hubble_deep_field",
    "retina", "immunohistochemistry", "cell", "colorwheel", "logo",
    "motorcycle", "chessboard_RGB", "clock_motion", "microaneurysms",
    "shepp_logan_phantom", "checkerboard", "binary_blobs",
]

QUERIES = [
    "an astronaut", "a cat", "a cup of coffee", "a rocket launch",
    "a man taking a photo", "coins", "a flower", "a chinese temple",
    "a woman in uniform", "the moon", "एक घोड़ा", "ಬೆಕ್ಕು",
]


def pictures():
    for name in SKIMAGE:
        fn = getattr(data, name, None)
        if fn is None:
            continue
        try:
            arr = fn()
        except Exception:  # needs a download; skip
            continue
        if isinstance(arr, tuple):
            arr = arr[0]
        arr = np.asarray(arr)
        if arr.dtype == bool:
            arr = arr.astype(np.uint8) * 255
        if arr.dtype != np.uint8:
            arr = (255 * (arr - arr.min()) / max(float(np.ptp(arr)), 1e-9)).astype(np.uint8)
        yield name, Image.fromarray(arr).convert("RGB")
    for name, arr in zip(("china", "flower"), sklearn.datasets.load_sample_images().images):
        yield name, Image.fromarray(arr).convert("RGB")
    sample = os.path.join(os.path.dirname(matplotlib.__file__), "mpl-data", "sample_data")
    for name, file in (("grace_hopper", "grace_hopper.jpg"), ("present_pack", "Minduka_Present_Blue_Pack.png")):
        yield name, Image.open(os.path.join(sample, file)).convert("RGB")


def jpeg(image, long_edge=None):
    if long_edge:
        image = image.copy()
        image.thumbnail((long_edge, long_edge))
    out = io.BytesIO()
    image.save(out, "JPEG", quality=90)
    return out.getvalue()


def unit(v):
    return v / np.linalg.norm(v)


def wire(v):
    return base64.b64encode(unit(v).astype("<f4").tobytes()).decode()


def main():
    server, email, password, models = sys.argv[1:5]
    http = requests.Session()
    http.trust_env = False

    auth = http.post(f"{server}/api/collections/users/auth-with-password",
                     json={"identity": email, "password": password}).json()
    http.headers["Authorization"] = auth["token"]
    owner = auth["record"]["id"]

    opts = ort.SessionOptions()
    opts.intra_op_num_threads = 2
    vision = ort.InferenceSession(f"{models}/vision_model_fp16.onnx", opts, providers=["CPUExecutionProvider"])
    text = ort.InferenceSession(f"{models}/text_model_quantized.onnx", opts, providers=["CPUExecutionProvider"])
    tokenizer = sentencepiece.SentencePieceProcessor(model_file=f"{models}/tokenizer.model")

    def out(session, feeds):
        names = [o.name for o in session.get_outputs()]
        return dict(zip(names, session.run(None, feeds)))["pooler_output"][0]

    names = {}
    for name, image in pictures():
        original = jpeg(image)
        made = http.post(f"{server}/api/collections/assets/records", data={
            "owner": owner, "kind": "photo", "sha256": hashlib.sha256(original).hexdigest(),
        }, files={
            "original": (f"{name}.jpg", original, "image/jpeg"),
            "preview": ("preview.jpg", jpeg(image, 1440), "image/jpeg"),
        })
        made.raise_for_status()
        asset = made.json()
        names[asset["id"]] = name

        token = http.post(f"{server}/api/files/token").json()["token"]
        small = http.get(f"{server}/api/files/assets/{asset['id']}/{asset['preview']}",
                         params={"thumb": "448x448f", "token": token})
        small.raise_for_status()
        pixels = Image.open(io.BytesIO(small.content)).convert("RGB").resize((224, 224), Image.BILINEAR)
        x = ((np.asarray(pixels, dtype=np.float32) / 255 - 0.5) / 0.5).transpose(2, 0, 1)[None]
        vector = out(vision, {"pixel_values": x})
        http.post(f"{server}/api/collections/embeddings/records",
                  json={"asset": asset["id"], "model_id": MODEL_ID, "vector": wire(vector)}).raise_for_status()

    pending = http.get(f"{server}/api/collections/assets/records",
                       params={"perPage": 1, "filter": 'index_state = "pending"'}).json()["totalItems"]
    print(f"indexed {len(names)} pictures; still pending on the server: {pending}\n")

    for query in QUERIES:
        ids = tokenizer.encode(query.lower())[:63] + [1]
        ids += [0] * (64 - len(ids))
        vector = out(text, {"input_ids": np.array([ids], dtype=np.int64)})
        found = http.post(f"{server}/api/nenapu/search",
                          json={"model_id": MODEL_ID, "vector": wire(vector), "limit": 200}).json()
        scores = [item["score"] for item in found["items"]]
        top = ", ".join(f"{names[i['asset']]} {i['score']:.3f}" for i in found["items"][:4])
        print(f"{query!r}: {top}  | median of all {np.median(scores):.3f}")


if __name__ == "__main__":
    main()
