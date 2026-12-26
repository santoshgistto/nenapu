# Nenapu: design

Date: 2026-12-23 · Revision 6 · Status: approved by Santosh (revision 4); revisions 5 and 6 only correct facts to match what was built · Name: **Nenapu** (ನೆನಪು, Kannada for "memory"); formerly the working name photo-cloud

What is built so far, and where the build departed from the plans, is in [status.md](status.md).

## 1. Intent

A self-hosted photo and video library that starts with one command on a small home machine (Raspberry Pi or mini PC), with apps that back up automatically and provide the "smart" features people expect from Google Photos: search by description, people grouping, memories, highlights, slideshows.

Santosh is the first user. It is built as a general product from day one, so it can later be released as open source or sold. Nothing in it may be specific to one person's setup.

**Guiding rule: keep it simple.** One binary, one database, one place for files. When two designs both work, the one with fewer moving parts wins.

## 2. Goals, non-goals, anti-goals

**Goals**
- One binary, one command (`./nenapu serve`), no Docker, no second service.
- One database: PocketBase's built-in SQLite. Files stored by PocketBase's own file storage.
- Runs comfortably on a Raspberry Pi 4/5 with an external SSD.
- One Flutter codebase for Android, iOS, web and desktop (macOS first).
- AI indexing on the device; AI-driven features computed on the server from those results.
- Multi-user from the start: every account has a private library.
- Every dependency and model licensed for commercial use.

**Non-goals for now**
- Shared spaces between accounts (data model supports it; UI later).
- S3 storage (PocketBase supports it as a setting; local disk only for now).
- AI indexing in the browser.
- Windows and Linux desktop apps.
- Bulk import from Google Takeout / iCloud exports.
- Auto-edit, video face detection.
- End-to-end encryption. The server can read photos, which is what lets it do search and grouping without an ML runtime.

**Anti-goals** (would make it a failure even if it works)
- Needing a GPU, Python, a container, or a second database to run the server.
- Separate cache layers, sidecar files, or custom storage engines.
- Any model or library that blocks commercial release.
- Photos shared with another account by default or by accident.
- Copying code from AGPL projects (Immich, Noodle Gallery, Ente, PhotoPrism). Features are reimplemented.

## 3. Approaches considered

**Where the AI runs**

| Option | Trade-off | Decision |
|---|---|---|
| Server-side ML (Immich, Noodle, PhotoPrism style) | Works for every upload path, but needs a heavy runtime and real CPU; breaks single-binary and Pi goals | Rejected |
| On-device indexing (Ente style), server does the vector math | Server stays one Go binary; photos that never reach an indexing device stay unindexed until one sees them | **Chosen by Santosh** |

**How the server is built**

| Option | Trade-off | Decision |
|---|---|---|
| A. Custom Go binary embedding PocketBase as a library | One file, one command; we compile it and handle PocketBase upgrades in code | **Chosen by Santosh** |
| B. Stock PocketBase + JS hooks | Fastest start; scripting engine too limited for vector search | Rejected |
| C. Stock PocketBase + helper service | Clean split; two processes, breaks single command | Rejected |

**On-device runtime**

| Option | Trade-off | Decision |
|---|---|---|
| ONNX Runtime everywhere | Same models and same embeddings on every device | **Chosen** |
| ML Kit for faces | Detects faces but does not recognize people; mobile only | Rejected |

**Storage layout**

| Option | Trade-off | Decision |
|---|---|---|
| PocketBase's built-in file fields | Nothing to build; S3 is a settings switch later | **Chosen (Santosh: keep it simple)** |
| PhotoPrism-style originals / cache / sidecar folders | Human-readable library, survives DB loss; more parts to build and keep in sync | Rejected by Santosh |

## 4. Architecture

```
 Device (Flutter: Android, iOS, macOS)       Server (one Go binary)
 ┌────────────────────────────┐              ┌──────────────────────────────┐
 │ Backup: original + preview │──upload────▶ │ PocketBase: auth, API, admin │
 │ Indexer (ONNX Runtime):    │              │ One SQLite database          │
 │  SigLIP 2 image embedding  │──embeddings─▶│ PocketBase file storage      │
 │  face detect + embed       │              │ Jobs: face clustering,       │
 │ Search: SigLIP 2 text      │──query vec──▶│   memories, trips, highlights│
 │   embedding of the query   │◀──results─── │ Vector search in memory      │
 └────────────────────────────┘              │ Serves the web app itself    │
 Web (Flutter web): browse, albums.          └──────────────────────────────┘
 No indexing.
```

**Server.** Go program importing PocketBase v0.43.3 (MIT, pre-1.0, so the version is pinned). The Go module path is `ganigeorgiev.com/pocketbase/pocketbase`; the project moved off GitHub, and the old GitHub path stops at v0.40.6. Needs Go 1.27. Built with `CGO_ENABLED=0` so it cross-compiles to linux/arm64, linux/amd64 and darwin/arm64 as a static binary. The compiled Flutter web app is embedded in the binary, with its rendering engine, so the gallery works with no internet access.

**Files.** Each asset record has two file fields: `original` (up to 20 GB) and `preview` (up to 20 MB). PocketBase stores them on local disk and serves them; both are protected and need a short-lived file token. PocketBase's built-in thumbnail option on the preview gives the grid thumbnail (300x300) and the copy used for indexing (fits inside 448x448, not cropped). No custom storage code.

**Previews are made by the client, always.** Every client creates a JPEG preview (long edge about 1440 px) and uploads it with the original. The server never decodes HEIC, RAW or video, so it needs no ffmpeg or image libraries.

**Dedup.** The client asks `GET /api/nenapu/assets/exists?sha256=…` before uploading; if the same account already has the file, the upload is skipped. A unique index on (owner, sha256) rejects any duplicate that slips past the check.

**Whole files.** Android hands out photos with the place blanked unless the app may see it. A whole file sent later replaces the blanked one inside the same record, after the server has compared the two; the earlier fingerprint is kept, so that a phone with the blanked copy does not send it again. The app knows whether a file is whole only from Android's permission, before and after reading it. See [the repair design](plans/2026-12-26-nenapu-repair-design.md).

**Trash.** Deleting a photo, from any client, sets `trashed_at` and nothing else. Rules on the collections and Nenapu's own queries leave such photos out everywhere but in the trash. After 30 days the server deletes them for good; it looks when it starts and every six hours. A photo in the trash counts as already backed up. Whatever reads photos in future has to leave these out too; `server/internal/app/trash_test.go` is where to add it. See [the trash design](plans/2026-12-25-nenapu-trash-design.md).

**Accounts.** Public sign-up is closed. The first account is made with a setup code from the server's terminal and is an admin. Admins add, turn off and remove accounts in Settings. PocketBase's dashboard is closed unless the server is started with `--dashboard`. See [the first-run design](plans/2026-12-24-nenapu-first-run-design.md).

**App code.** Three parts of the app are Flutter packages of their own, in `app/packages/`: `nenapu_ai` (on-device AI, section 6), `nenapu_media` (the phone's gallery, previews, video playback and the photo editor) and `nenapu_ui` (colours, font, themes and shared widgets). None of them knows anything about the server, accounts or backup.

## 5. Data model (PocketBase collections)

Built:
- `users`: PocketBase auth collection.
- `spaces`: `name`, `kind` (personal | shared), `owner`. A personal space is created automatically with each user.
- `space_members`: `space`, `user`, `role` (owner | member).
- `assets`: `owner`, `sha256`, `kind` (photo | video), `taken_at`, `width`, `height`, `duration`, `lat`, `lon`, `original`, `preview`, `index_state`, `favorite`, `trashed_at`, `taken_from` (where the date comes from: camera, name, file or added; empty when not looked at), `earlier_sha256` (of the blanked copy a whole file replaced).
- `space_assets`: `space`, `asset`, `added_by`. This link places a photo in a space, so sharing never copies files.
- `albums`, `album_assets`: albums belong to a space.
- `embeddings`: `asset`, `model_id`, `vector`. One per asset and model; cannot be changed after creation; deleted with its asset. The vector is 768 numbers, scaled to length 1, stored as base64 of little-endian float32 (4,096 characters). Storing one with the current model marks the asset as indexed.

- `faces`: `asset`, `box`, `pixels`, `score`, `model_id`, `vector`, `person` (may be empty). Reached only through Nenapu's own routes, which never hand out a vector. `assets.face_state` says whether a photo was looked at.
- `people`: `space`, `name`, `hidden`, `cover`. Scoped to a space, so naming a face privately exposes nothing elsewhere.
- `people_answers`: what was answered with No, so that it is not asked again.

- `hidden_memories`: the memories somebody has sent away. The memories themselves are worked out when asked for and not stored.

Access rules: every read and write is checked through space membership. Ownership fields cannot be changed after creation. Version 1 ships personal spaces only; shared spaces need UI, not schema changes.

`model_id` is stored on every vector so a future model change can re-index gradually. The current value is `siglip2-base-p16-224-v1`.

## 6. AI

| Job | Model | License | Runs on |
|---|---|---|---|
| Image and text embedding (search, similarity, highlights) | SigLIP 2 base, patch 16, 224 px, multilingual | Apache 2.0 | Device |
| Face detection | YuNet (OpenCV Zoo), May 2026, 0.2 MB | MIT | Device |
| Face embedding | SFace (OpenCV Zoo), 128-d, 39 MB | Apache 2.0 | Device |

InsightFace's models (Immich's default) are excluded: their weights are for non-commercial research only.

**SigLIP 2 files in use** (ONNX, from Hugging Face `onnx-community/siglip2-base-patch16-224-ONNX`, pinned to one revision and checked by SHA-256 after download):

| File | Size | Downloaded when |
|---|---|---|
| Image model, half precision | 186 MB | The search index is turned on |
| Text model, 8-bit | 283 MB | The first search |
| Tokenizer (SentencePiece, 256,000 pieces) | 4 MB | The first search |

The text side is large because of the 256,000-piece vocabulary; "86M parameters" describes only the image side. The 8-bit image model (95 MB) is not used: its vectors differ from the full model's (cosine 0.74 to 0.92 in a small test), and every device must produce the same vectors. The full-precision image model (372 MB) gives the same vectors as half precision and is the fallback if half precision proves too slow on a phone.

All of this code is in the Flutter package `app/packages/nenapu_ai`, which knows nothing about the server, accounts or backup: bytes or text go in, vectors come out. The tokenizer is written in Dart and checked against ids from the reference library.

**Indexing flow (built).** A photo that was backed up from this phone is read from the phone's gallery as a small copy (448 px). Any other photo in the account without a vector (from another device, or deleted from the phone since) is indexed from the server's 448 px copy, which waits for Wi-Fi when "Use Wi-Fi only" is on. Indexing runs while the app is open, behind a switch that is off by default.

**Server-side features, all plain Go over stored vectors:**
- Search (built): the device embeds the query text, and `POST /api/nenapu/search` ranks the caller's vectors by cosine similarity. Brute force in memory, loaded per account on its first search. 100,000 photos at 768 dimensions is about 300 MB of memory and took about 135 ms per search on two x86 cores; a Raspberry Pi has not been measured. It returns the closest 60 with no score cut-off yet.
- People (built): each new face joins the closest person when the match is clear, and a new person starts from three photos; what is unclear becomes a question. Nothing that has a person is moved except by hand. See [the design](plans/2026-12-24-nenapu-people-design.md).
- Memories: "on this day" from dates; trips from clusters in time and location; highlights picked by diversity of embeddings, named people, and skipping near-duplicates.
- Cleanup: near-duplicates and bursts from embedding similarity plus timestamps.

## 7. Clients

One Flutter codebase, app identifier `com.santosh.nenapu`. Android 10 or newer; iOS 16 or newer (the ONNX runtime requires 16).

| Client | Backup | Indexing | Free-text search |
|---|---|---|---|
| Android, iOS | Background | Yes | Yes |
| Desktop: macOS first (Windows and Linux later) | Folder upload | Yes, same models, faster than phones | Yes |
| Web | Manual upload (not built yet) | No | No (dates, places, people, albums only) |

**Photo editor (built, Android and iOS).** Opened from the viewer: crop and rotate, light and colour, filters, draw, text. Built on `pro_image_editor` (BSD 3-Clause, pinned to an exact version).
- Saving makes a new full-size JPEG with the original's date and place, which sits next to the original in the timeline. The original is never overwritten.
- When the original is still in this phone's gallery, the copy is added there too (`Pictures/Nenapu`). When it is only on the server, the copy goes to the server only.
- The app adds photos to the phone's gallery but never changes or deletes one.

## 8. Build order

1. **Foundation:** Go binary with PocketBase, collections and access rules, upload with dedup, embedded web shell. *Done.*
2. **Mobile backup and timeline:** Android and iOS, background upload with previews, timeline, viewer, albums. *Built; confirmed on an Android phone except background backup. iOS not run yet.*
3. **Web gallery.** *Browse, viewer and albums are built and served by the binary. Upload from the browser is not built.*
4. **Mobile indexing:** ONNX Runtime, the models, vector upload, catch-up indexing from previews. *Image indexing with SigLIP 2 is built and has run on an Android phone. Finding and reading faces is built, not yet run on a phone.*
5. **Server smarts:** search, people, memories, highlights, cleanup. *Search, people and memories of this day in earlier years are built. Trips, memories of a person and cleanup are not.*
6. **Slideshow and editor.** *The photo editor is built, not yet run on a phone. The slideshow is not.*
7. **macOS desktop app:** gallery, folder upload, indexing.
8. **Later:** shared spaces UI, folder import, S3, Windows and Linux desktop, auto-edit.

## 9. Decisions made by Claude, accepted with the design

- Not end-to-end encrypted (required for server-side search and grouping).
- Every client uploads a preview; the server never decodes media.
- YuNet + SFace for faces: lighter and somewhat less accurate than InsightFace; the commercial-friendly trade.
- Brute-force vector search in memory, no vector database.
- Free-text search on mobile and desktop only.
- Version 1 has personal spaces only; people and memories are scoped per space.
- Edits create a new asset.
- Desktop indexes too, and comes after mobile indexing is proven.

## 10. Left to the builder

Still open: a score cut-off for search, memory-scoring weights, job scheduling inside the binary. The choices already made (state management, background upload, CI) are listed in [status.md](status.md).

## 11. Risks

- **Background work on iOS** is tightly limited; backup and indexing progress mainly while the app is open or charging.
- **SigLIP 2 base on older phones** may be slow, and its speed on a phone has not been measured. The 8-bit export is not a drop-in fallback, because it produces different vectors.
- **Search quality is unmeasured on a real library.** Kannada queries gave wrong results in small tests; English and Hindi did well.
- **PocketBase is pre-1.0**; upgrades can need code changes.
- **Files are stored under PocketBase's own folder names**, not human-readable ones. Getting photos out means using the app or an export command. Accepted for simplicity.
- **Single machine = single copy.** Backing up means copying one folder (the PocketBase data directory); the product should document that before anyone trusts it as their only copy.
- **Name.** A web search found no existing app or project called Nenapu; a formal trademark, app store and domain check is still to do before public release.
