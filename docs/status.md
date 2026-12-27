# Nenapu: status

As of 2026-12-26, after the work for the first beta (issue #266). The approved design for the new look is in [plans/2026-12-24-nenapu-ui-design.md](plans/2026-12-24-nenapu-ui-design.md); all of it is built; the check on Santosh's phone is left. First-run setup and accounts ([design](plans/2026-12-24-nenapu-first-run-design.md)) are built; their check on the phone is left too. The design is in [design.md](design.md).

The build plans are in [plans/](plans/). The four up to 2026-12-23 are built (foundation, mobile app, AI indexing, media package and photo editor) and kept as history; where they differ from this page, this page and the code are right. The media editor still needs its check on a phone.

## What works

**Server** (one Go binary, PocketBase v0.43.3)
- Setup with a code from the terminal; the first account is an admin. On a server from before this, the oldest account becomes one.
- Accounts with closed sign-up; a personal space is created with each account. Admins add, turn off, reset and remove them; commands `reset-password` and `make-admin` for when no admin can sign in.
- Photo and video upload (original up to 20 GB, preview up to 20 MB), duplicate rejection per account, albums. Each file that arrives is compared with its fingerprint. It arrives in the data folder, not in the system's temporary one, and 500 MB of the disk always stay free.
- `nenapu backup FOLDER` copies the library to another disk while the server runs, only what is new, and compares each file. It never deletes from the copy. `nenapu report` prints how the server is doing, with nothing private in it.
- Refuses the data of a newer version instead of changing it.
- Limits what strangers and members can do: what they send and for how long, and how often they may guess a password. See [SECURITY.md](../SECURITY.md).
- Vector storage (`embeddings`) and search by vector (`POST /api/nenapu/search`), with no ML runtime on the server.
- Web gallery compiled into the binary and served at `/`. PocketBase's dashboard at `/_/` only with `--dashboard`.
- Binaries for linux/arm64, linux/amd64 and darwin/arm64 are built by the **Server** workflow when it is run by hand (artifact `nenapu-binaries`). A `v*` tag publishes a version, with the Android app, through the **Release** workflow.

**App** (Flutter 3.50.4, `com.santosh.nenapu`, Android 10+, iOS 16+)
- Setting up a new server in two steps, in the gallery and the phone app, ending with what to do next. In wide windows, signing in and setting up have pictures beside the form. Accounts in Settings for admins; own name and password for everyone.
- A temporary password has to be replaced before anything opens. Sessions last 90 days from when they were last used, and are renewed by background backup too.
- Sign-in by server address, with https-then-http fallback for home-network addresses.
- Timeline, viewer (photos and videos), albums.
- Moving around (issue #110): a photo opens with the picture already on screen and grows from its tile; the ones on either side are fetched ahead; swiping follows the grid it was opened from. Albums open with their name and last known photos. Back leads to Photos before leaving the app. A refresh keeps the place in the timeline. In the web gallery each photo and album has its own address.
- Photo editor (Edit in the viewer, not on web): crop and rotate, light and colour, filters, draw, text. Saves a new full-size JPEG to Nenapu, and to the phone's gallery when the original is on the phone.
- Backup of the phone gallery: SHA-256 check, preview creation, upload, retry with backoff, Wi-Fi only option, count of items waiting (shown on the Backup screen and on the backup button).
- Background backup on Android through WorkManager. When nothing was backed up for three days, a notification says so and why; the Backup page shows the last backup. A server that is away or full is waited for, however long it takes.
- App and server say their versions in Settings, and which one to update when they do not fit together. Until the stable release there is no code for older versions.
- Report a problem (Settings): a text of versions, numbers and errors to read, share or copy. Nothing is sent by itself.
- Side bar on wide windows, narrow side bar on medium ones, bottom bar on phones. Search, backup status and the account button at the top; where search does not run, such as the web gallery, a wide window has the account button at the bottom of the side bar instead. Settings and Backup are screens of their own on a phone; in wider windows the side bar stays, and Your account, Accounts, Backup, Trash and About (and Search and people, where they run) are listed beside the chosen page.
- Photos side by side by window width (3 on a phone, 6 or more on a desktop), or small ones with more side by side. In wide windows, days (or months) with few photos share a row. Several photos can be ticked and added to an album, taken out of one, or deleted.
- Viewer: date at the top and actions at the bottom, hidden or shown by a tap. On wide windows the actions are at the top right, details open beside the photo, and there are next and previous buttons, arrow keys and Escape.
- Favorites: a heart in the viewer, on tiles and for several photos at once, and a Favorites section.
- Photos by day, month or year. A year opens its months straight away, with a way back to the newest.
- Search index (a switch in Settings, off by default): indexes photos on the phone with SigLIP 2 while the app is open.
- Search by description (search bar at the top; not on web). What probably does not match is behind "Show weaker matches", with a number on each photo to choose the limit from.
- People ([design](plans/2026-12-24-nenapu-people-design.md)): "Group people" in Settings, off by default, looks for faces on the phone while the app is open, after the search index. The People section, on phones and in the web gallery, shows everybody who is in three photos or more; people can be named, joined, hidden and given a cover. Until somebody chooses a cover, it is a clear face that is typical of the person. Nenapu asks "Same person?" when it is not sure. At the top of a person's page, "Change cover" and "Remove wrong photos" show their face from each photo to choose from. A wrong match is corrected there, for several photos at once, or from the details of a photo. All face data can be deleted. **Test report**, below the switch, tests this on the phone: it reads up to 300 photos (or keeps reading them for 15 minutes), measures speed, memory by kind at each step, battery and heat, checks the models against a known portrait, and shows how the faces would be grouped at four levels, as one web page to share, with faces or numbers only. Nothing of it is stored on the server.
- Trash ([design](plans/2026-12-25-nenapu-trash-design.md)): deleting asks nothing and offers Undo. A deleted photo shows nowhere for 30 days and can be brought back whole from Settings > Trash, where it can also be deleted for good. A backup does not bring it back. Deleting from any app goes to the trash.
- Memories, first part ([design](plans/2026-12-25-nenapu-memories-design.md)): a row of cards above Photos with this day in earlier years, chosen by the server without people having to do anything; a card opens like an album and can be sent away, and Settings brings back what was. Somebody with a name and photos from three years or more gets a card too, "Amma through the years", one person a day. Photos that look alike, that are no real photos, that have no preview, or whose date is only a guess are left out. `nenapu try-memories page.html` shows a page of what would be chosen, and prints how many photos have a place.
- Whole originals and right dates ([design](plans/2026-12-26-nenapu-repair-design.md)): the app asks Android for the place of photos, without which Android blanks it in every file; backup goes on without it and says so. A photo without a date of its own takes it from its name, then from the file, and the details say so. "Complete your backup" on the Backup page corrects what was backed up before that: dates and places first, then the files themselves, and missing previews. The server replaces a file only by one that differs in nothing but what was blanked. A whole file that is uploaded as new completes its blanked copy too, so a phone that has lost its list makes no second photos.
- `nenapu join-copies` counts photos that are there twice, blanked and whole; with `--yes`, and the server stopped, it makes one of each two (issue #226). On 2026-12-26 it brought Santosh's library back from 1,231 to 848, after the app had to be uninstalled because every APK had another signature.
- Android APK built by the **App** workflow when it is run by hand (artifact `nenapu-android`).

**AI package** (`app/packages/nenapu_ai`): model download with hash check, picture preparation, ONNX embedder, SentencePiece tokenizer in Dart, vector encoding, and finding and reading faces with YuNet and SFace.

**Media package** (`app/packages/nenapu_media`): gallery access, previews, video playback, photo editor.

**UI package** (`app/packages/nenapu_ui`): the colours, DM Sans, light and dark themes, and the widgets the screens share (message, photo tile, section heading, status card, the frame, yes/no question, notice). Napi, the Nenapu character, is here too, in the six poses of character sheet v3.2: Welcome (sign-in, setup, empty library), Search (search page, no matches), Favorite (no favorites yet), Flashback (nothing older; meant for memories once they exist), Loading (pages that take more than a moment) and Saved (server ready, backup up to date). It moves briefly, stays still when the device asks for less motion, and has a white edge in the dark theme. The drawings are cut from `tool/napi` by `tool/split_napi.py`.

## How each part was checked

| Part | Checked how |
|---|---|
| Server | Go tests in CI; built binary driven with curl |
| Web gallery in the binary | linux/amd64 binary driven in Chrome: sign-in and timeline with outside network blocked; sign-in on a plain-http home-network address |
| Trash, end to end | `scripts/e2e_trash.py` against a real binary: 12 checks, and the clean-up at the start after moving dates back in the database. Deleting, Undo and the Trash page in Chrome, wide and phone-sized. An independent review of the whole change found nine things, all put right with a test each |
| Memories, end to end | `scripts/e2e_memories.py` against a real binary: 9 checks with made-up photos of two people. In Chrome, wide and phone-sized, outside network blocked: the row, opening a card and moving through it, sending a person away and Undo |
| Completing a backup, end to end | `app/test_server/repair_test.dart`: the app's own backup and repair against a real binary, with made-up photos and a video blanked the way Android's source does it, compared byte for byte afterwards; also an edited, a deleted and a trashed one, and backing up once more with the phone's list lost. An upload that took 5½ minutes arrived whole. An independent review found eight things, one of them critical (the app could not tell a blanked file from a whole one on Android 11 and later); all put right, with tests |
| Strangers and members who mean harm | An independent review attacked a running server and found eleven things, five of them serious; put right with a test each, but for what SECURITY.md names. `scripts/e2e_gate.py`: 8 checks from outside, and a slow upload of six and a half minutes |
| A full disk | `scripts/e2e_full_disk.py`: a real small disk filled to the last byte, 12 checks |
| Copying, restoring, updating | `scripts/e2e_backup.py`: copied while photos arrived and were deleted, a server started on the copy, every file compared; updated from the server of before this work. Also with the ARM binary, emulated |
| A large library | `scripts/measure_large.py` with 20,000 photos and 50,000 faces on two x86 cores: photos 0.05 s, people 0.4 to 0.8 s, search 0.03 s after the first, memories 0.7 s, 500 photos deleted for good 0.7 s, 295 MB of memory |
| App logic | 672 Flutter tests in the app, and the packages' own, in CI; one-off runs against a real server for sign-in, albums, backup, indexing requests, search, saving an edit and sending faces |
| Indexing and search, end to end | `scripts/ai/e2e_search.py` against a real binary with the real model files: 27 sample pictures, 12 searches, 10 right at the top (see PR #84) |
| People, end to end | `scripts/ai/e2e_people.py` against a real binary with the real models. Strictness: 479 faces from Santosh's family photos, children included, checked by him (`scripts/ai/try_faces.py`). Screens in Chrome with real faces, wide and phone-sized, outside network blocked |
| Grouping people on a phone | Two test reports from Santosh's Pixel 10, 2026-12-25; the second unplugged: 300 photos, 1,105 faces, all photos read, the known portrait matches 0.999. 0.5 s a photo, 48 mAh (about 3.5% of the battery for 1,000 photos), 25 to 29 °C and not slowed down by heat. Memory 357 MB before, 715 MB at most (884 and 1,132 MB before the models were freed). At 0.60: 60 groups, no clear mix-up seen in the pictures; 4 questions, 3 of them likely the same person |
| Android | Santosh's phone: sign-in, backup of 40 items, timeline, albums, viewer, video, Wi-Fi wait, waiting count; search returns results |

## Not checked yet

- An APK signed with the key from the secrets, and installing one over another.
- Setting up from the phone app, and Accounts on a phone: checked in tests and in Chrome only.
- Removing an account with thousands of photos: how long it takes on a Raspberry Pi.
- The new colours and font on a phone: checked in Chrome, light and dark, with outside network blocked.
- The faster navigation on a phone: checked in tests and in Chrome only. Whether taps lagged during backup before files were checksummed off the main thread is not known.
- The trash on a phone, and that a backup from the phone leaves a deleted photo in the trash: checked in tests and with made-up uploads only.
- Emptying a trash with thousands of photos on a Raspberry Pi.
- Completing a backup on a phone, on which the gallery package now also asks for permissions through `permission_handler`: how Android blanks a file is known from its source only, for photos as well as videos. Whether photos without a preview are videos is not known yet.
- Memories on a phone; the card of a person was tried with made-up people only, and trips do not exist yet.
- Search quality on a real library, and whether the order of results is good.
- Indexing speed on a phone, and battery and heat while it runs.
- Background backup actually being started by Android while the app is closed (issue #51).
- The photo editor on a phone: the five tools, saving to the gallery, HEIC photos, and memory use with the largest photos.
- Grouping people on a phone: heat over a long run (only 3 minutes measured), and correcting people by hand.
- Placing faces on a Raspberry Pi (one among 100,000 took 26 ms on two x86 cores).
- Anything on iOS.
- The macOS binary, and the ARM one on a real machine. Starting with the machine as docs/install.md says.
- The Release workflow: it needs the signing key and a tag.
- The notification that backup stands still, and the APK since that came in (it brings `flutter_local_notifications`).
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
| CI builds the APK and binaries on every change | Tests on pull requests only; APK and binaries by hand, or published by a tag | The repository is private; saves Actions minutes |
| Vector uploads wait for Wi-Fi | Off Wi-Fi, photos on the phone are still indexed and their 4 KB vectors uploaded; model and picture downloads wait | Avoids a local queue of vectors |
| Phone test picks the image model file | Half precision used without the measurements | Indexing and search ran on the phone; full precision gives the same vectors if a switch is ever needed |
| Web session in secure storage | Browser local storage on web | Secure storage fails on a plain http address |
| Editor draws the photo again after each change (its default) | Drawn once, on Save | Saves memory with large photos |

Other choices made while building: Riverpod 3 and go_router for app structure; uploads run two at a time; a failed item is retried after 1, 5 and 30 minutes, then every 2 hours, up to 8 attempts; the search model is freed when the search screen closes.

## Known gaps

- The app does not check that it talks to its own server when it is on another Wi-Fi without HTTPS.
- The limit for a search match comes from sample pictures, not from a real library.
- Indexing runs only while the app is open and has no battery or heat throttle.
- A photo that cannot be read for indexing is retried only after the app restarts.
- Kannada search gave wrong results in small tests.
- Faces in videos are not looked for, and photos sent by a phone without "Group people" wait until one with it is open.
- The start of a new person can be missed when three photos match each other but a fourth, closer one does not match them; they wait until another photo helps.
- One family's photos set how strict grouping is, at the strictest level tried.
- No upload from the browser; no search on the web.
- Uploads do not resume part-way; an interrupted file starts again.
- A photo whose blanked copy was edited on the phone afterwards stays as it was backed up.
- A date cannot be changed by hand.
- An edit saved from a photo with a wrong date, before dates were corrected, keeps that date and counts as the camera's.
- While a file arrives, the server needs room for about two more copies of it.
- Background uploads show no notification.
- Edited photos keep the date and place but no other camera details, and are saved in standard colour (sRGB) and at most 8192 pixels a side.
- An edit cannot be reopened to change it, is not linked to its original, and is not added to the original's albums.
- If the session ends while the editor is open, the app goes to sign-in and unsaved edits are lost.
- On Android, a backup scan at the exact moment an edited photo is written to the gallery could read half a file. Not seen, only possible in theory.
- If an upload fails and the photo is edited further before saving again, the phone gets a second copy.
- A server whose clock jumps weeks ahead by mistake empties the trash early.
- Shared spaces have a data model but no screens.

## Working pattern

Every change: GitHub issue, then a branch, then a pull request that closes the issue, merged after CI passes.

## Next

The [first beta](plans/2026-12-26-nenapu-beta.md), issue #266. What could be done without a phone, other machines or a decision is done. Left are Santosh's own library, his decisions on testers, the repository, Firebase and the name, and trying it on a Raspberry Pi, a Mac and other phones.
