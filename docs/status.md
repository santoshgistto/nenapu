# Nenapu: status

As of 2026-12-23, after PR #84. The design is in [design.md](design.md).

The build plans are in [plans/](plans/). Three are finished (foundation, mobile app, AI indexing) and kept as history; where they differ from this page, this page and the code are right. The media package and photo editor plan is not built yet.

## What works

**Server** (one Go binary, PocketBase v0.43.3)
- Accounts with closed sign-up; a personal space is created with each account.
- Photo and video upload (original up to 20 GB, preview up to 20 MB), duplicate rejection per account, albums.
- Vector storage (`embeddings`) and search by vector (`POST /api/nenapu/search`), with no ML runtime on the server.
- Web gallery compiled into the binary and served at `/`; admin dashboard at `/_/`.
- Binaries for linux/arm64, linux/amd64 and darwin/arm64 are built by the **Server** workflow when it is run by hand or for a `v*` tag (artifact `nenapu-binaries`).

**App** (Flutter 3.50.4, `com.santosh.nenapu`, Android 10+, iOS 16+)
- Sign-in by server address, with https-then-http fallback for home-network addresses.
- Timeline, viewer (photos and videos), albums.
- Backup of the phone gallery: SHA-256 check, preview creation, upload, retry with backoff, Wi-Fi only option, count of items waiting (shown on the Backup tab and as a badge).
- Background backup on Android through WorkManager.
- Search index (Backup tab switch, off by default): indexes photos on the phone with SigLIP 2 while the app is open.
- Search by description (search icon on the Photos tab; not on web).
- Android APK built by the **App** workflow when it is run by hand (artifact `nenapu-android`).

**AI package** (`app/packages/nenapu_ai`): model download with hash check, picture preparation, ONNX embedder, SentencePiece tokenizer in Dart, vector encoding.

## How each part was checked

| Part | Checked how |
|---|---|
| Server | Go tests in CI; built binary driven with curl |
| Web gallery in the binary | linux/amd64 binary driven in Chrome: sign-in and timeline with outside network blocked; sign-in on a plain-http home-network address |
| App logic | 282 Flutter tests and 30 package tests in CI; one-off runs against a real server for sign-in, albums, backup, indexing requests and search |
| Indexing and search, end to end | `scripts/ai/e2e_search.py` against a real binary with the real model files: 27 sample pictures, 12 searches, 10 right at the top (see PR #84) |
| Android | Santosh's phone: sign-in, backup of 40 items, timeline, albums, viewer, video, Wi-Fi wait, waiting count; search returns results |

## Not checked yet

- Search quality on a real library, and whether the order of results is good.
- Indexing speed on a phone, and battery and heat while it runs.
- Background backup actually being started by Android while the app is closed (issue #51).
- Anything on iOS.
- The arm64 and macOS binaries with the web gallery inside (they build; nobody has run them).
- The release-on-tag workflow.
- Viewer zoom, details, delete and video playback in a browser.
- Search speed on a Raspberry Pi (100,000 vectors took about 135 ms on two x86 cores).

## Where the build departed from the plans

| Plan said | Built | Why |
|---|---|---|
| PocketBase from `github.com/pocketbase/pocketbase` | `ganigeorgiev.com/pocketbase/pocketbase` v0.43.3 | The project moved hosts |
| App id `com.nenapu`, Android 8+ | `com.santosh.nenapu`, Android 10+ | Santosh's choice |
| iOS 15+ | iOS 16+ | The ONNX runtime requires it |
| `drift` for the backup queue | `sqlite3` with plain SQL behind a `BackupStore` interface | No code generation step |
| `background_downloader` for uploads | In-app uploader, plus WorkManager to run it in the background | Simpler; one upload path |
| Flutter's own image loading | `cached_network_image` | Santosh's request; also fixed video pictures |
| `package:flutter/material.dart` | `package:material_ui` | Deprecated in Flutter 3.50 |
| Sign-up open (PocketBase default) | Closed | Santosh's choice |
| Web shell placeholder | Full web gallery in the binary | Build order step 3 |
| CI builds the APK and binaries on every change | Tests on pull requests only; APK and binaries by hand or on a tag | The repository is private; saves Actions minutes |
| Vector uploads wait for Wi-Fi | Off Wi-Fi, photos on the phone are still indexed and their 4 KB vectors uploaded; model and picture downloads wait | Avoids a local queue of vectors |
| Phone test picks the image model file | Half precision used without the measurements | Indexing and search ran on the phone; full precision gives the same vectors if a switch is ever needed |
| Web session in secure storage | Browser local storage on web | Secure storage fails on a plain http address |

Other choices made while building: Riverpod 3 and go_router for app structure; uploads run two at a time; a failed item is retried after 1, 5 and 30 minutes, then every 2 hours, up to 8 attempts; the search model is freed when the search screen closes.

## Known gaps

- Search has no score cut-off: it returns the closest 60 photos however weak the match, so a small library shows everything, in ranked order.
- Indexing runs only while the app is open and has no battery or heat throttle.
- A photo that cannot be read for indexing is retried only after the app restarts.
- Kannada search gave wrong results in small tests.
- No upload from the browser; no search on the web.
- Uploads do not resume part-way; an interrupted file starts again.
- No repair pass for items that reached the server without a preview.
- Background uploads show no notification.
- Shared spaces have a data model but no screens.

## Working pattern

Every change: GitHub issue, then a branch, then a pull request that closes the issue, merged after CI passes.

## Next

Candidates, none planned yet: a search score cut-off set from real scores; faces and people (YuNet + SFace); memories and highlights; near-duplicate cleanup; background indexing; offline timeline and albums (issue #54).
