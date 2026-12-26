"""Makes server/internal/memories/pick/phrases.json.

Memories leave out screenshots, documents and receipts. The server knows
them by comparing a photo's search vector with the vectors of a few
phrases, which this script works out once, with the phone's text model:

    uv run --with numpy,onnxruntime,sentencepiece scripts/ai/make_memory_phrases.py MODEL_DIR OUT.json

MODEL_DIR holds text_model_quantized.onnx and tokenizer.model, the files
named in app/packages/nenapu_ai/lib/src/model_catalog.dart.
"""

import base64
import json
import sys

import numpy as np
import onnxruntime as ort
import sentencepiece

MODEL_ID = "siglip2-base-p16-224-v1"

NOT_PHOTOS = [
    "a screenshot of a phone",
    "a screenshot of a chat conversation",
    "a screenshot of an app with text and buttons",
    "a screenshot of a website",
    "a scanned document",
    "a photo of a receipt",
    "a page of printed text",
    "a qr code",
    "a map with directions",
    "a greeting card with text",
]

PHOTOS = [
    "a photo of people",
    "a photo of a person smiling",
    "a family photo",
    "a photo of a child playing",
    "a photo of a landscape",
    "a photo of a building or a street",
    "a photo of food on a table",
    "a photo of an animal",
    "a photo of a room at home",
    "a photo taken at a party",
    "a photo of flowers and plants",
    "a photo taken at night",
    "a photo of a person using a phone or a computer",
    "a photo of a desk with a computer",
]


def main(models, out):
    text = ort.InferenceSession(f"{models}/text_model_quantized.onnx", providers=["CPUExecutionProvider"])
    tokenizer = sentencepiece.SentencePieceProcessor(model_file=f"{models}/tokenizer.model")
    names = [o.name for o in text.get_outputs()]

    def vector(phrase):
        ids = tokenizer.encode(phrase.lower())[:63] + [1]
        ids += [0] * (64 - len(ids))
        v = dict(zip(names, text.run(None, {"input_ids": np.array([ids], dtype=np.int64)})))["pooler_output"][0]
        return base64.b64encode((v / np.linalg.norm(v)).astype("<f4").tobytes()).decode()

    with open(out, "w") as f:
        json.dump({
            "model_id": MODEL_ID,
            "not_photos": [{"phrase": p, "vector": vector(p)} for p in NOT_PHOTOS],
            "photos": [{"phrase": p, "vector": vector(p)} for p in PHOTOS],
        }, f, indent=1)
        f.write("\n")


if __name__ == "__main__":
    main(*sys.argv[1:])
