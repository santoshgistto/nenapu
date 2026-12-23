# Nenapu AI, part 1: photo indexing and search by description

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:executing-plans (or superpowers:subagent-driven-development) to implement this plan task by task. Every task follows the project rule: GitHub issue, branch, pull request that closes the issue, merge after CI passes.

**Status:** finished on 2026-12-23 (pull requests #56 to #84). Where the build departed from this plan is listed in `docs/status.md`. Originally revised 2026-12-23 with Santosh's decisions: local-file indexing, no ML on the server, AI code in its own Flutter package.

**Goal:** Type "beach sunset" or "एक घोड़ा" in the phone app and get the matching photos from the library, with the server still one Go binary and no ML runtime.

**Architecture:** The phone turns each photo into a 768-number vector with the SigLIP 2 image model and uploads the vector. To search, the phone turns the typed text into a vector with the SigLIP 2 text model and sends it; the server ranks the stored vectors by cosine similarity in memory and returns asset ids.

**Tech stack:** Go + PocketBase v0.43.3 (server); Flutter 3.50.4 (app); a local Flutter package `nenapu_ai` holding `flutter_onnxruntime` 1.10.0 and `image`; models from Hugging Face `onnx-community/siglip2-base-patch16-224-ONNX`.

**Spec:** `docs/photo-cloud-design.md` (sections 4 to 6). State of the code: `docs/status.md`.

**Not in this plan** (each gets its own plan): faces and people (YuNet + SFace), memories and highlights, near-duplicate cleanup, indexing in the background while the app is closed, indexing on macOS.

## What was measured before writing this

Run on 2026-12-23 in the build workspace (x86, 2 cores, Python ONNX Runtime) with 15 sample pictures and 14 text queries. This is a small test: it shows the models work and how the variants compare, not how good search will be on a real library.

| Finding | Number |
|---|---|
| Image model, full precision (`vision_model.onnx`) | 372 MB, about 180 ms per picture |
| Image model, half precision (`vision_model_fp16.onnx`) | 186 MB, same vectors as full precision (cosine 1.000), about 375 ms here |
| Image model, 8-bit (`vision_model_quantized.onnx`) | 95 MB, about 170 ms; vectors drift from full precision (cosine 0.74 to 0.92, mean 0.86) |
| Text model, 8-bit (`text_model_quantized.onnx`) | 283 MB, about 18 ms per query; same top results as the half-precision text model in this test |
| Text model, full precision | 1.13 GB: too large for a phone |
| Tokenizer (`tokenizer.model`) | 4.2 MB, SentencePiece BPE, 256,000 pieces |
| Search ranking, English and Hindi queries | Correct top result for 13 of 13 with the full or half image model; 12 or 13 of 13 with the 8-bit image model |
| One Kannada query (ಬೆಕ್ಕು, "cat") | Wrong top result with every variant |

The text model is large because SigLIP 2 uses a 256,000-piece vocabulary; the design doc's "86M parameters" describes only the image side.

Not measured: speed on a phone, and whether `flutter_onnxruntime` loads these files on Android and iOS. Task 1 exists to answer both before anything else is built.

## Decided

- **Indexing reads the phone's own file when the photo is on the phone** (Santosh, 2026-12-23; matches the design doc). The server's small copy is used only for photos that are not on this phone: ones backed up from another device, or deleted locally since.
- **No ML on the server** (Santosh, 2026-12-23). Running SigLIP 2 there is possible and compatible, and stays open for later; this plan does not do it.
- **AI code lives in its own Flutter package inside the app folder** (Santosh, 2026-12-23): `app/packages/nenapu_ai`, used by the app through a path dependency.

## Decisions still open

Both go with the recommendation unless Santosh says otherwise.

1. **Which image model file.** Stored vectors are permanent, and every device must produce the same ones, so this is hard to change later.
   - **Half precision, 186 MB (recommended):** identical vectors to the full model. Slower than 8-bit on this x86 machine; phone speed unknown.
   - **8-bit, 95 MB:** half the download, but measurably different vectors and smaller gaps between right and wrong results.
   - Task 1 measures both on the phone. If half precision is more than twice as slow there, the fallback is the full-precision file (372 MB, same vectors), not 8-bit.
2. **Search needs a second download of about 287 MB** (text model + tokenizer), fetched the first time someone searches, on Wi-Fi. The alternative is SigLIP 1 (about 111 MB, English only, older), which would also change the image model. Recommended: stay with SigLIP 2, as chosen.

## Package boundary

`app/packages/nenapu_ai` knows nothing about Nenapu's server, accounts or backup. It takes bytes or text in and gives vectors out.

| In the package | In the app (`app/lib/src/`) |
|---|---|
| Model catalog and download with hash check | Indexer: which assets need indexing, where their picture comes from, uploading vectors |
| Image preparation (JPEG bytes to model input) | Index card on the Backup screen |
| `Embedder` interface and its ONNX implementation | Search screen and its controller |
| SentencePiece tokenizer | Calls to `/api/nenapu/search` |
| Vector encoding (normalize, base64) | |

Public entry point: `package:nenapu_ai/nenapu_ai.dart`. `flutter_onnxruntime` and `image` are dependencies of the package only; the app never imports them.

The **App** workflow gains format, analyze and test steps for `app/packages/nenapu_ai`.

## Global constraints

- Server stays `CGO_ENABLED=0`, one binary, one database. No ML runtime on the server.
- Models are downloaded on first use, never bundled in the app, and checked against a pinned SHA-256.
- Every stored vector carries a `model_id`. Value for this plan: `siglip2-base-p16-224-v1`. Half and full precision share it (same vectors); an 8-bit file would need a different id.
- Hugging Face revision pinned: `dedd1e35000301332db9d8d769b3c0f9d5af72ad`.
- Pinned files (SHA-256):
  - `onnx/vision_model_fp16.onnx` `a1959f7bd3993a607e48839f6d01e25b876fe76afda301b028b78eef68aabd95`
  - `onnx/vision_model.onnx` `c0573e3f4140c3a7c4e9cc5912bd6b26a033b46a6a8e8af26cbea262b163bcad`
  - `onnx/text_model_quantized.onnx` `3a0603d3a00c05a80a6ded4743c16aaac7b1e62cdcc7e362e7ce418659b96400`
  - `tokenizer.model` `61a7b147390c64585d6c3543dd6fc636906c9af3865a5548f27f31aee1d4c8e2`
- Image input: resize the whole picture to 224x224 (bilinear, aspect ignored), RGB, each value `(v / 255 - 0.5) / 0.5`, layout NCHW float32, input name `pixel_values`. Output name `pooler_output`, 768 floats.
- Text input: lowercase the text, SentencePiece BPE ids, cut to 63, append `1` (end), pad with `0` to exactly 64, int64, input name `input_ids`. Output `pooler_output`, 768 floats.
- Vectors are L2-normalized before upload. On the wire a vector is base64 of 768 little-endian float32 (4,096 characters).
- Web has no indexing and no search box. The web build must still compile with the package present.
- No code copied from Ente, Immich or PhotoPrism.

## Calls made in this plan (Claude's, open to change)

- **The local path reads a small rendition from the phone's gallery (448 px, via `photo_manager`), not the full original.** The model only sees 224x224, and this avoids decoding a 12-megapixel or HEIC file in Dart.
- **Indexing runs while the app is open.** The local path needs no network to read the photo; uploading the vector and the server-copy path wait for Wi-Fi (same setting as backup). Background indexing is a later plan.
- **Models come straight from Hugging Face.** A server with no internet still works; a phone with no internet cannot fetch models.
- **The tokenizer is written in Dart** (about 150 lines) and checked against ids produced by the reference Python library, instead of depending on a tokenizer package.
- **Search returns the best 60, with no score cut-off.** A cut-off needs real-library data; revisit after use.

## Review focus

Conditions the task tests below do not fully pin down, most likely first:

1. A photo that cannot be read locally (deleted, permission lost, iCloud-only) must fall back to the server copy; one whose server preview is also missing must be skipped without stopping the indexer or being retried forever in one session.
2. A model download interrupted half-way must not leave a file that is later loaded; the hash check runs before every first load.
3. Two devices indexing the same account must not create two vectors for one asset (unique index; the loser treats the rejection as success).
4. Search before any photo is indexed returns an empty list with a clear message, not an error.
5. Deleting an asset removes its vector from the in-memory index, so search never returns a deleted photo.

---

### Task 1: Create the package and prove it on the phone (spike)

**Files:** `app/packages/nenapu_ai/` (`pubspec.yaml`, `lib/nenapu_ai.dart`, `analysis_options.yaml`, `test/`), `app/pubspec.yaml` (path dependency), `.github/workflows/app.yml`, `app/lib/src/ai_spike/spike_screen.dart` (throwaway, removed in Task 6).

- [ ] Create the package with `flutter_onnxruntime: ^1.10.0`; add it to the app as `nenapu_ai: {path: packages/nenapu_ai}`.
- [ ] App workflow: format, analyze and test the package. Confirm the Android APK and the web build still build.
- [ ] Add a hidden screen (long-press the Backup tab title) that downloads the half-precision and 8-bit image files, embeds one bundled test picture 20 times with each, and shows: load time, median ms per picture, and cosine against a reference vector committed from the Python run.
- [ ] Santosh runs it on his Android phone and reports the numbers.

**Pass:** both files load; cosine against the reference is at least 0.98 for half precision; median time recorded. **If the package cannot load the files,** stop and re-plan with `onnxruntime_plus` before Task 5.

### Task 2: Server stores vectors

**Files:** `server/migrations/006_embeddings.go`, `server/internal/vectors/vectors.go` (+ test), `server/internal/embeddings/hooks.go` (+ test), `server/internal/app/app.go`.

**Produces:**
- `vectors.Dim = 768`, `vectors.Decode(b64 string) ([]float32, error)` (rejects wrong length, NaN, zero vector; returns it normalized), `vectors.Encode([]float32) string`.
- `embeddings.CurrentModel = "siglip2-base-p16-224-v1"`.
- Collection `embeddings`: `asset` (relation, cascade delete), `model_id` (text), `vector` (text, exactly 4,096 characters); unique index on (`asset`, `model_id`). Create rule: the asset's owner is the caller. List/view: same. No update. Delete: owner.
- Hook: creating an embedding with `CurrentModel` sets that asset's `index_state` to done.
- Preview field gains the thumb size `448x448f` (fits inside, no cropping), used by the fallback path.

**Tests:** round-trip encode/decode; wrong length, NaN and all-zero rejected; owner can create, another account gets 400/404; second vector for the same asset and model rejected; `index_state` becomes done; an unknown `model_id` leaves `index_state` pending; `?thumb=448x448f` returns an image no larger than 448 on either side.

### Task 3: Server search

**Files:** `server/internal/search/index.go`, `server/internal/search/api.go` (+ tests).

**Produces:**
- `POST /api/nenapu/search`, signed-in users only. Body `{"model_id": string, "vector": base64, "limit": 1..200 (default 60)}`. Reply `{"items": [{"asset": id, "score": number}], "indexed": n}`, best first, only assets the caller owns.
- `search.Index`: per owner, loaded from the database on that owner's first search, then kept current by hooks on embedding create and delete.

**Tests:** ranks three known vectors in the right order; never returns another account's asset; a vector created after the first search is found; a deleted asset is no longer returned; wrong `model_id` returns 400; empty library returns `items: []` and `indexed: 0`; 100,000 random vectors search in under 200 ms (benchmark, not a CI gate).

### Task 4: Package downloads and checks models

**Files:** `app/packages/nenapu_ai/lib/src/model_catalog.dart`, `model_store.dart` (+ tests in the package).

**Produces:** `ModelFile {name, url, sha256, bytes}`; `ModelCatalog.image`, `.text`, `.tokenizer` with the pinned values above, and `ModelCatalog.modelId`; `ModelStore(Directory dir, http.Client client)`; `ModelStore.ensure(ModelFile, {onProgress}) → Future<File>` which downloads to a temporary name, checks the SHA-256, then renames; `ModelStore.has(ModelFile)`. The app passes in the directory, so the package needs no `path_provider`.

**Tests** (fake HTTP): good file ends up in place; wrong hash is deleted and reported; an interrupted download leaves nothing at the final name; an existing good file is not downloaded again.

### Task 5: Package turns a picture into a vector

**Files:** `app/packages/nenapu_ai/lib/src/image_input.dart`, `embedder.dart`, `onnx_embedder.dart`, `vector_codec.dart` (+ tests in the package).

**Produces:** `Float32List imageInput(Uint8List jpegBytes)` (decode with `image`, resize to 224x224 bilinear, normalize, NCHW); `abstract class Embedder { Future<Float32List> image(Uint8List jpeg); Future<Float32List> text(String query); Future<void> close(); }`; `OnnxEmbedder` using `flutter_onnxruntime`; `String encodeVector(Float32List)` (normalizes, base64).

**Tests:** `imageInput` on a committed 4-colour test picture gives the expected values at the four corners and length 150,528; `encodeVector` matches the Go encoding for a shared fixture; `OnnxEmbedder` itself is checked on the phone against the Task 1 reference.

### Task 6: App indexes the library

**Files:** `app/lib/src/indexing/indexer.dart`, `index_source.dart`, `index_controller.dart`, a card on the Backup screen (+ tests); additions to `backup/backup_store.dart` and `backup/local_library.dart`; remove the spike screen.

**Consumes:** `Embedder`, `ModelStore`, `ModelCatalog`, `encodeVector` from `nenapu_ai`.

**Produces:**
- `BackupStore.localIdForSha(String sha256) → Future<String?>` (the backup queue already records the hash of each local item).
- `LocalLibrary.rendition(String localId, {int longEdge = 448}) → Future<Uint8List?>` (JPEG bytes; null when the item is gone or unreadable).
- `IndexSource.jpegFor(Asset) → Future<Uint8List?>`: local rendition when `localIdForSha` finds the photo and it reads; otherwise, on Wi-Fi, the server's `preview?thumb=448x448f`; otherwise null.
- `Indexer.run()`: list the caller's assets with `index_state = "pending"` (oldest first, pages of 200), get the JPEG from `IndexSource`, embed, create the `embeddings` record. An asset with no readable source is skipped for the rest of the session; a "duplicate" rejection counts as done. Runs while the app is open.
- Card shows "Search index: 1,240 of 5,000 photos", an on/off switch (off by default), and the model download prompt with its size.

**Tests** (fake server, fake `Embedder`, fake library): a photo on the phone is indexed without any image download; a photo not on the phone uses the server copy; a local read failure falls back to the server copy; with no Wi-Fi, local photos still get embedded and server-copy photos wait; missing local and missing preview is skipped and the run continues; duplicate rejection is success; nothing runs while the switch is off; counts match.

### Task 7: Tokenizer in the package

**Files:** `app/packages/nenapu_ai/lib/src/sentencepiece.dart` (+ test), `app/packages/nenapu_ai/test/tokenizer_fixtures.json`, `scripts/make_tokenizer_fixtures.py`.

**Produces:** `SentencePieceBpe.load(Uint8List modelProto)`; `List<int> encode(String text)`; `Int64List siglipInput(String query)` (lowercase, cut to 63, append 1, pad with 0 to 64). The model is BPE with byte fallback, no dummy prefix, spaces escaped as `▁`, extra spaces kept, 245 user-defined pieces matched first.

**Tests:** fixtures generated by the Python `sentencepiece` library for at least 200 strings (English, Hindi, Kannada, digits, punctuation, emoji, repeated spaces, a 500-character string) must match id for id. Known pairs to include: `"a cat"` → `[235250, 4401]`; `"एक घोड़ा"` → `[124025, 39097, 235631, 93078]`; `"  two  spaces "` → `[139, 9721, 139, 46633, 235248]`.

### Task 8: Search in the app

**Files:** `app/lib/src/search/search_controller.dart`, `search_screen.dart`, route and a search icon on the Photos tab (+ tests).

**Consumes:** `Embedder.text`, `ModelStore`, `encodeVector` from `nenapu_ai`.

**Produces:** search icon (hidden on web) → screen with a text field. First use asks to download the search model (287 MB, Wi-Fi). On submit: embed the text, call `/api/nenapu/search`, show the results in the existing grid; tapping opens the existing viewer.

**Tests:** results appear in server order; empty index shows "Nothing is indexed yet. Turn on the search index in Backup."; no results shows "No matches."; a server error shows a retry; the icon is absent on web.

### Task 9: End-to-end check and docs

- [ ] One-off run against a real server binary: index 30 real photos, run 10 queries, record what came back.
- [ ] Santosh tries search on his phone against his library.
- [ ] Update `README.md` (layout: `app/packages/nenapu_ai`), `docs/status.md` and the design doc (model sizes).

## Self-review notes

- Spec coverage: design section 6 "image and text embedding" and "search" are covered; people, memories and cleanup are deferred by name above.
- The plan depends on Task 1's result. Tasks 2, 3 and 7 do not depend on it and can start in parallel.
