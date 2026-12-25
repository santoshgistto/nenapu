"""Finds and reads faces the way the phone app does. Shared by the
scripts here; the numbers are those in docs/plans/2026-12-24-nenapu-people.md.
"""

import hashlib
import pathlib
import ssl
import urllib.request

import cv2
import numpy as np
import onnxruntime as ort

MODEL_ID = "yunet-2026may+sface-2021dec-v1"
YUNET = (
    "face_detection_yunet_2026may.onnx",
    "https://media.githubusercontent.com/media/opencv/opencv_zoo/"
    "48b10fa505aeb51fbd127fc60a5c660040e823b7/models/face_detection_yunet/"
    "face_detection_yunet_2026may.onnx",
    "ebafce4e3c118d6554634be5c27ab333b4c047a9a8c3faf1d7cf93101c22f0f0",
)
SFACE = (
    "face_recognition_sface_2021dec.onnx",
    "https://huggingface.co/opencv/face_recognition_sface/resolve/"
    "3d7082438a6e4551e840c9b2bb60b71e8da4b524/"
    "face_recognition_sface_2021dec.onnx",
    "0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79",
)
# SFace's file makes the runtime print a page of harmless warnings.
ort.set_default_logger_severity(3)

READ_EDGE = 1440
FIND_EDGE = 960
MIN_SCORE = 0.7
MAX_OVERLAP = 0.3
MIN_PIXELS = 18
MAX_FACES = 100
PLACES = np.array([
    [38.2946, 51.6963], [73.5318, 51.5014], [56.0252, 71.7366],
    [41.5493, 92.3655], [70.7299, 92.2041],
])


def tls():
    """Checks certificates and host names as usual, without the extra
    strictness of Python 3.13 and later. That refuses the certificates of
    some office networks and virus scanners, which re-sign all traffic."""
    context = ssl.create_default_context()
    context.verify_flags &= ~ssl.VERIFY_X509_STRICT
    return context


def fetch(model, folder):
    """The model file in folder, downloaded and checked if needed."""
    name, url, sha = model
    path = pathlib.Path(folder) / name
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        print("Downloading", name)
        with urllib.request.urlopen(url, context=tls()) as answer:
            data = answer.read()
        if hashlib.sha256(data).hexdigest() != sha:
            raise SystemExit(f"{name} is not the expected file")
        path.write_bytes(data)
    return str(path)


def scaled(picture, edge):
    height, width = picture.shape[:2]
    scale = min(1, edge / max(height, width))
    if scale == 1:
        return picture
    size = max(1, round(width * scale)), max(1, round(height * scale))
    return cv2.resize(picture, size, interpolation=cv2.INTER_AREA)


def decode(outputs, width):
    """Boxes (left, top, width, height), points and scores from YuNet's
    outputs for a picture width pixels wide, best first."""
    found = []
    for stride in (8, 16, 32):
        cls, obj, box, points = (
            outputs[f"{kind}_{stride}"][0] for kind in ("cls", "obj", "bbox", "kps")
        )
        score = np.sqrt(np.clip(cls[:, 0], 0, 1) * np.clip(obj[:, 0], 0, 1))
        for i in np.where(score >= MIN_SCORE)[0]:
            row, column = divmod(int(i), width // stride)
            w, h = np.exp(box[i, 2:]) * stride
            x, y = (column + box[i, 0]) * stride, (row + box[i, 1]) * stride
            found.append((
                float(score[i]),
                np.array([x - w / 2, y - h / 2, w, h], float),
                (points[i].reshape(5, 2) + [column, row]) * stride,
            ))
    found.sort(key=lambda f: -f[0])
    kept = []
    for face in found:
        if all(overlap(face[1], other[1]) <= MAX_OVERLAP for other in kept):
            kept.append(face)
    return kept


def overlap(a, b):
    w = min(a[0] + a[2], b[0] + b[2]) - max(a[0], b[0])
    h = min(a[1] + a[3], b[1] + b[3]) - max(a[1], b[1])
    if w <= 0 or h <= 0:
        return 0
    return w * h / (a[2] * a[3] + b[2] * b[3] - w * h)


def straighten(points):
    """The 2x3 matrix that best takes the points to PLACES by turning,
    scaling and shifting."""
    a, b = points - points.mean(0), PLACES - PLACES.mean(0)
    size = (a**2).sum()
    x = (a * b).sum() / size
    y = (a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]).sum() / size
    turn = np.array([[x, -y], [y, x]])
    return np.c_[turn, PLACES.mean(0) - turn @ points.mean(0)]


class Reader:
    def __init__(self, folder):
        self.finder = ort.InferenceSession(fetch(YUNET, folder))
        self.reader = ort.InferenceSession(fetch(SFACE, folder))

    def find(self, picture):
        """Faces in an upright BGR picture, in its own pixels."""
        small = scaled(picture, FIND_EDGE)
        height, width = small.shape[:2]
        padded = np.zeros((-(-height // 32) * 32, -(-width // 32) * 32, 3), np.float32)
        padded[:height, :width] = small
        names = [o.name for o in self.finder.get_outputs()]
        outputs = dict(zip(names, self.finder.run(
            None, {"input": padded.transpose(2, 0, 1)[None]})))
        scale = picture.shape[1] / width
        return [
            (score, box * scale, points * scale)
            for score, box, points in decode(outputs, padded.shape[1])
            if round(box[2] * scale) >= MIN_PIXELS
        ][:MAX_FACES]

    def cut(self, picture, points):
        return cv2.warpAffine(picture, straighten(points), (112, 112), flags=cv2.INTER_LINEAR)

    def read(self, picture, points):
        """The face's vector, at length 1."""
        face = self.cut(picture, points)[:, :, ::-1].astype(np.float32)
        vector = self.reader.run(None, {"data": face.transpose(2, 0, 1)[None]})[0][0]
        return (vector / np.linalg.norm(vector)).astype("<f4")
