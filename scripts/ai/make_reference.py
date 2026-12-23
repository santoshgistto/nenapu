import sys, json, numpy as np, onnxruntime as ort
from PIL import Image
from skimage import data
M, OUT = sys.argv[1], sys.argv[2]
im = Image.fromarray(data.astronaut()).convert("RGB").resize((224, 224), Image.LANCZOS)
im.save(f"{OUT}/astronaut_224.png")
x = ((np.asarray(Image.open(f"{OUT}/astronaut_224.png").convert("RGB"), dtype=np.float32) / 255.0 - 0.5) / 0.5).transpose(2, 0, 1)[None]
ref = {}
for key, name in (("full", "vision_model.onnx"), ("fp16", "vision_model_fp16.onnx"), ("int8", "vision_model_quantized.onnx")):
    v = ort.InferenceSession(f"{M}/{name}", providers=["CPUExecutionProvider"]).run(["pooler_output"], {"pixel_values": x})[0][0]
    ref[key] = v / np.linalg.norm(v)
print("fp16 vs full", float(ref["fp16"] @ ref["full"]), "int8 vs full", float(ref["int8"] @ ref["full"]))
print("input corners", x[0, :, 0, 0].tolist(), x[0, :, 223, 223].tolist())
json.dump({"fp16": [round(float(a), 6) for a in ref["fp16"]], "int8": [round(float(a), 6) for a in ref["int8"]],
           "first_pixel": [int(v) for v in np.asarray(im)[0, 0]], "last_pixel": [int(v) for v in np.asarray(im)[223, 223]]},
          open(f"{OUT}/reference.json", "w"))
