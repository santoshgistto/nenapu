# Nenapu Repair Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Backed-up originals have their location, and photos their right date, also those already on the server.

**Architecture:** The server gets one route that replaces an original after comparing it with the stored one, and two fields. The app asks for the location, works out dates in one place, and a repair pass walks the finished items of the backup queue.

**Tech stack:** as today; no new dependency.

**Spec:** [2026-12-26-nenapu-repair-design.md](2026-12-26-nenapu-repair-design.md)

## Global constraints

- One issue, one branch and one pull request per task, merged after CI passes. Tests first.
- An original is replaced only when lengths are equal and every differing byte is, in the stored file, 0 or part of the ASCII word `free`. Compared as streams, never whole in memory.
- `taken_from` is `camera`, `name`, `file`, `added` or empty (not looked at; counts as `camera`).
- Memories use photos with `taken_from` empty, `camera` or `name`.
- Backup and repair work without the location permission. Whether photos may be read is always judged without it.
- Background work never puts a question on the screen.
- The phone's gallery is never changed. An app on an older server does not offer the repair.

## Review focus

1. The connection breaks in the middle of a replacement: the stored file is still there and whole. (Task 1)
2. The location is allowed only after the repair, or withdrawn halfway. (Tasks 2 and 3)
3. A photo was edited on the phone after it was backed up: it is not a blanked copy, and must be left alone. (Tasks 1 and 3)
4. A photo in the trash, or deleted for good, is repaired. (Tasks 1 and 3)
5. Two phones have the same photo, one with the location and one without. (Task 1)

## Tasks

### Task 1: Server: replace an original by the whole one
**Files:** create `server/migrations/012_complete.go`, `server/internal/assets/{complete,complete_test}.go`; modify `exists.go`, `hooks.go`, `internal/memories/library.go`.

**Produces**
- Fields on `assets`: `earlier_sha256` (set by the server only), `taken_from`.
- `POST /api/nenapu/assets/{id}/original`, multipart `sha256` and `original` → 200 `{"replaced":true}`; 409 `{"reason":"different"}` when the check refuses, 409 `{"reason":"known"}` when another photo of the account has that fingerprint, 404 for somebody else's, 400 when the file does not match `sha256`.
- `GET exists` also finds a photo by `earlier_sha256`; an upload with one is refused as a duplicate.
- `exists` answers `"preview": bool`; `PATCH` of an asset may set `preview` only while it has none.

- [ ] Tests: a JPEG and an MP4 with blanked places are replaced, the file on disk is the new one, the old one is gone, `bytes`, albums, faces, vectors and favorite unchanged; one other byte differs, a different length, and an original that is *less* complete are refused with the stored file untouched; a request cut off; sending it twice; a trashed photo; both fingerprints are found afterwards; clients cannot set `earlier_sha256`; memories leave out `file` and `added`.

### Task 2: App: whole files and right dates for new photos
**Files:** create `app/packages/nenapu_media/lib/src/gallery/taken.dart`; modify `photo_manager_library.dart`, `local_library.dart`, `backup_engine.dart`, `http_uploader.dart`, the viewer's details.

**Produces:** `LocalLibrary.locationAllowed()`, `askForLocation()`; `LocalItem.takenFrom`; `({DateTime at, TakenFrom from}) takenOf({DateTime? camera, required String name, required DateTime modified, required DateTime added, required DateTime now})`.

Which photos have no date of their own is asked of Android's index in one query (`datetaken` empty), through the plugin's own filter.

- [ ] Tests: names of the Pixel, Samsung, WhatsApp, Signal, screenshots and videos, and names that only look like a date; the order of section 3; refusing the location does not count as refusing photos; the background task never asks; details show where a date is from.

### Task 3: App: the repair
**Files:** create `app/lib/src/backup/{repair,repair_card}.dart`; modify `backup_store.dart`, `sqlite_backup_store.dart` (a column for what has been looked at), `backup_controller.dart`, `background_backup.dart`, `backup_screen.dart`.

For each finished item: read it again; send place and date if they differ; make a preview if the server has none; hash it, and when the fingerprint is not the stored one, send the file. Then mark it. Same lock, Wi-Fi rule and retries as the backup.

- [ ] Tests: each step alone and together; carries on after a restart where it stopped; a refusal by the check is counted and not tried again; gone from the phone; edited since; the location allowed later makes it look again; nothing to do shows no card; an older server shows none; numbers at the end; layouts at 390 and 1360 wide and at 200% text.

### Task 4: Whole check and documents
- [ ] A script against a real binary: back up blanked files, repair, compare the stored files byte for byte with the whole ones.
- [ ] One independent review.
- [ ] Santosh, on his phone: copy `pb_data`, start the repair, and run `try-memories` again. It prints how many photos have a place. Look at 25 December 2026.
- [ ] Find out what the photos without a preview are.
- [ ] Update `docs/design.md`, `docs/status.md`, and the Project's copies.

## Order

1 to 4, one after the other. Then memories go on: people through the years, then trips.
