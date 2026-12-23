# Nenapu Mobile App Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Flutter app for Android and iOS that signs in to a Nenapu server, backs up the phone's photos and videos to it automatically, and lets the user browse them in a timeline, a full-screen viewer and albums.

**Architecture:** One Flutter project in `app/`. Features are folders under `lib/src/`, each with its own data and UI code. State is held in Riverpod providers; navigation uses go_router. The backup engine is a pure-Dart state machine over a local SQLite queue, talking to the phone's photo library and to background upload through two small interfaces, so its logic is tested without a device.

**Tech Stack:** Flutter 3.50.x stable. Packages (versions current on 2026-12-22): `pocketbase` 0.26.0 (official Dart SDK), `flutter_riverpod` 3.5.0, `go_router` 18.2.1, `flutter_secure_storage` 11.2.0, `drift` 2.36.0, `photo_manager` 3.12.0, `background_downloader` 9.8.1, `crypto` 3.0.8, plus `video_player`, `connectivity_plus`, `permission_handler` at their latest stable.

**Spec:** `docs/photo-cloud-design.md` (title "Nenapu: design"), build step 2. The server it talks to is the merged foundation in `santoshgistto/nenapu` (`server/`).

## Global Constraints

- Project lives in `app/` of the `nenapu` repository. Created with `flutter create --org com.nenapu --project-name nenapu --platforms android,ios,web,macos app`. Only Android and iOS are built and verified in this plan.
- Application id / bundle id: `com.nenapu.nenapu`. **Confirm with Santosh before Task 1**; it cannot be changed once the app is on a store.
- Minimum OS: Android 8.0 (API 26), iOS 15.0.
- Every package must permit commercial use (MIT, BSD, Apache 2.0). Check each license when it is first added; stop and report if one does not.
- Sign-in only. The server has public sign-up closed; the app has no "create account" screen.
- The app never deletes or modifies anything in the phone's photo library.
- Uploads run on Wi-Fi only by default.
- No AI indexing or search in this plan (build steps 4 and 5).
- Server API facts (from the foundation):
  - Auth: `POST /api/collections/users/auth-with-password`
  - Duplicate check: `GET /api/nenapu/assets/exists?sha256=<64 lowercase hex>` → `{"exists": bool, "id": string}`
  - Upload: multipart `POST /api/collections/assets/records` with fields `owner`, `sha256`, `kind` (`photo`|`video`), `taken_at`, `width`, `height`, `duration`, `lat`, `lon`, files `original` and `preview` (JPEG). A repeated `sha256` for the same account returns 400.
  - Files are protected: `GET /api/files/assets/{id}/{filename}?token=<file token>`; grid thumbnail adds `&thumb=300x300` on the `preview` file. File tokens come from `POST /api/files/token` and are short-lived.
  - Albums: collections `albums` (`space`, `name`, `cover`, `created_by`) and `album_assets` (`album`, `asset`). The user's personal space is the single record returned by listing `spaces`.
- Workflow: one GitHub issue, one branch, one pull request per task. `flutter analyze` and `flutter test` must pass before a pull request is opened.
- Tests that need a real device are listed in Task 9 and are run by Santosh on his Mac; everything else runs with `flutter test`.

## Review Focus

1. **Photo permission denied or limited.** iOS "Selected Photos" or a denied prompt must leave the app usable for browsing, show why backup is off, and offer a button to Settings. (Test in Task 8.)
2. **Connection drops mid-upload.** The item returns to the queue, is retried with backoff, and never produces a second copy on the server. (Tests in Task 6.)
3. **Wrong or unreachable server address.** `http` vs `https`, a typo, or the server being off must give a specific message on the sign-in screen, not a spinner or a stack trace. (Tests in Task 2.)
4. **Session expires while backing up.** A 401 pauses the queue without losing it, sends the user to sign-in, and resumes afterwards. (Tests in Tasks 2 and 6.)
5. **Original not on the phone.** With iCloud "Optimise Storage", the full file must be fetched from iCloud first; a failure there marks the item failed with a clear reason and moves on. (Test in Task 7.)

---

## File structure

```
app/
  lib/
    main.dart
    src/
      app.dart                    # MaterialApp.router, theme
      router.dart                 # routes and the signed-in redirect
      api/
        nenapu_client.dart        # PocketBase wrapper + exists() + file URLs
        file_token.dart           # cached, auto-refreshing file token
      auth/
        auth_controller.dart      # session state, sign in/out, persistence
        sign_in_screen.dart
      library/
        asset.dart                # Asset model
        asset_repository.dart     # paged listing, delete
        timeline_screen.dart
        asset_image.dart          # authenticated thumbnail/preview widget
      viewer/
        viewer_screen.dart
      albums/
        album.dart
        album_repository.dart
        albums_screen.dart
        album_screen.dart
      backup/
        backup_db.dart            # drift database: backup_items
        backup_engine.dart        # the state machine
        local_library.dart        # interface + photo_manager adapter
        uploader.dart             # interface + background_downloader adapter
        backup_controller.dart    # settings, start/stop, progress
        backup_screen.dart
  test/                           # mirrors lib/src
```

---

### Task 1: Project scaffold and app shell

**Files:** Create the Flutter project; `lib/main.dart`, `lib/src/app.dart`, `lib/src/router.dart`. Test: `test/app_test.dart`.

**Interfaces:**
- Produces: `NenapuApp` (root widget), `routerProvider` (`Provider<GoRouter>`), route paths `/sign-in`, `/` (timeline), `/asset/:id`, `/albums`, `/albums/:id`, `/backup`.

- [ ] **Step 1:** Run the `flutter create` command from Global Constraints; set min OS versions; add the packages; confirm each license.
- [ ] **Step 2: Write the failing test**

```dart
testWidgets('signed-out app opens on sign-in', (t) async {
  await t.pumpWidget(const ProviderScope(child: NenapuApp()));
  await t.pumpAndSettle();
  expect(find.text('Sign in to Nenapu'), findsOneWidget);
});
```

- [ ] **Step 3:** Run `flutter test test/app_test.dart` — Expected: FAIL.
- [ ] **Step 4:** Implement the shell: Material 3 theme with light and dark modes, the router with placeholder screens, and a redirect to `/sign-in` when there is no session.
- [ ] **Step 5:** `flutter analyze && flutter test` — Expected: no issues, all pass.
- [ ] **Step 6:** Commit.

---

### Task 2: Server connection and sign-in

**Files:** `lib/src/api/nenapu_client.dart`, `lib/src/auth/auth_controller.dart`, `lib/src/auth/sign_in_screen.dart`. Tests: `test/auth/auth_controller_test.dart`, `test/auth/sign_in_screen_test.dart`.

**Interfaces:**
- Produces:
  - `class NenapuClient { NenapuClient(String baseUrl, {http.Client? httpClient, AuthStore? store}); PocketBase get pb; Future<void> checkServer(); Future<ExistsResult> exists(String sha256); }`
  - `sealed class ServerCheckFailure` with cases `unreachable`, `notNenapu`, `insecureNotAllowed`.
  - `class AuthController extends Notifier<AuthState>` with `Future<void> signIn({required String serverUrl, required String email, required String password})`, `Future<void> signOut()`, `Future<void> restore()`.
  - `sealed class AuthState`: `SignedOut`, `SignedIn(userId, serverUrl)`.
- `checkServer` calls `GET /api/health` and then `GET /api/nenapu/assets/exists` without auth, expecting 401; any other answer means the address is not a Nenapu server.
- The server URL and auth token persist in `flutter_secure_storage`. A URL typed without a scheme gets `https://`; plain `http://` is accepted only for private network addresses (10.x, 172.16-31.x, 192.168.x, `.local`, localhost).

- [ ] **Step 1: Write the failing tests** (fake `http.Client`)

```dart
test('signIn stores session and exposes SignedIn');
test('signIn with wrong password leaves SignedOut and throws InvalidCredentials');
test('unreachable server throws ServerCheckFailure.unreachable');          // Review Focus 3
test('address that is not Nenapu throws ServerCheckFailure.notNenapu');    // Review Focus 3
test('http to a public address throws ServerCheckFailure.insecureNotAllowed');
test('"photos.example.com" is normalised to "https://photos.example.com"');
test('restore() with a saved token yields SignedIn without a network call');
test('a 401 from any request moves state to SignedOut');                   // Review Focus 4
testWidgets('sign-in screen shows the specific message for each failure');
```

- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement. Sign-in screen copy: heading "Sign in to Nenapu"; fields "Server address", "Email", "Password"; button "Sign in"; messages "Can't reach that address. Check it and that the server is on.", "That address isn't a Nenapu server.", "Use https for servers outside your home network.", "Wrong email or password."
- [ ] **Step 4:** `flutter analyze && flutter test` — Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 3: Assets and authenticated images

**Files:** `lib/src/library/asset.dart`, `lib/src/library/asset_repository.dart`, `lib/src/api/file_token.dart`, `lib/src/library/asset_image.dart`. Tests alongside.

**Interfaces:**
- Consumes: `NenapuClient`.
- Produces:
  - `class Asset { id, kind (AssetKind.photo|video), takenAt (DateTime?), created (DateTime), width, height, duration, lat, lon, originalFile, previewFile; DateTime get sortDate => takenAt ?? created; }` with `Asset.fromRecord(RecordModel)`.
  - `class AssetRepository { Future<AssetPage> list({int page = 1, int perPage = 200}); Future<Asset> get(String id); Future<void> delete(String id); }` sorted `-taken_at,-created`.
  - `class FileTokenProvider { Future<String> token(); }` caching the token and refreshing it 30 seconds before its JWT expiry.
  - `Uri thumbUrl(Asset)`, `Uri previewUrl(Asset)`, `Uri originalUrl(Asset)` on `NenapuClient`, each taking a token.
  - `AssetImage(asset: ..., size: AssetImageSize.thumb|preview)` widget.

- [ ] **Step 1: Write the failing tests**

```dart
test('Asset.fromRecord maps every field; empty taken_at becomes null');
test('sortDate falls back to created when takenAt is null');
test('list requests sort=-taken_at,-created and the given page');
test('token() reuses a valid token and fetches a new one near expiry');
test('thumbUrl is /api/files/assets/{id}/{preview}?thumb=300x300&token=...');
test('an asset with no preview uses a placeholder, not a broken image');
```

- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `flutter analyze && flutter test` — Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 4: Timeline

**Files:** `lib/src/library/timeline_screen.dart`, `lib/src/library/timeline_controller.dart`. Tests alongside.

**Interfaces:**
- Consumes: `AssetRepository`, `AssetImage`.
- Produces: `TimelineController extends AsyncNotifier<TimelineState>` with `loadMore()` and `refresh()`; `List<TimelineSection> groupByDay(List<Asset>)` where a section is a local calendar day, newest first.

- [ ] **Step 1: Write the failing tests**

```dart
test('groupByDay groups by local day, newest day first, newest asset first within a day');
test('loadMore appends the next page and stops when the last page is reached');
test('refresh replaces the list');
testWidgets('empty library shows "No photos yet" and a "Set up backup" button');
testWidgets('a load error shows "Couldn\'t load your photos" with "Try again"');
testWidgets('tapping a tile opens /asset/:id');
testWidgets('video tiles show a duration badge');
```

- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement: a sliver grid with sticky day headers ("Today", "Yesterday", then "22 December 2026"), 3 columns in portrait and 5 in landscape, pull to refresh, next page loaded when within two screens of the end. Bottom navigation: Photos, Albums, Backup.
- [ ] **Step 4:** `flutter analyze && flutter test` — Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 5: Viewer and albums

**Files:** `lib/src/viewer/viewer_screen.dart`, `lib/src/albums/*`. Tests alongside.

**Interfaces:**
- Consumes: `AssetRepository`, `AssetImage`, `NenapuClient`.
- Produces: `class Album { id, name, coverAssetId, created }`; `class AlbumRepository { Future<List<Album>> list(); Future<Album> create(String name); Future<void> rename(String id, String name); Future<void> delete(String id); Future<List<Asset>> assets(String albumId); Future<void> add(String albumId, List<String> assetIds); Future<void> remove(String albumId, String assetId); }`. `create` uses the user's personal space and the signed-in user as `created_by`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('viewer swipes between neighbouring assets in timeline order');
testWidgets('photos pinch-zoom; double tap toggles zoom');
testWidgets('videos show a play button and play the original with a file token');
testWidgets('details sheet shows date, dimensions and, when present, coordinates');
testWidgets('delete asks "Delete from Nenapu? The copy on this phone is not affected." and removes on confirm');
test('AlbumRepository.create posts space, name and created_by');
test('add() skips assets already in the album instead of failing on the 400');
testWidgets('albums screen: create, rename, delete; empty state "No albums yet"');
testWidgets('album screen: add from timeline via multi-select, remove an asset');
```

- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `flutter analyze && flutter test` — Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 6: Backup engine (pure Dart)

**Files:** `lib/src/backup/backup_db.dart`, `lib/src/backup/backup_engine.dart`, and the two interfaces in `local_library.dart` and `uploader.dart`. Tests: `test/backup/backup_engine_test.dart` with in-memory drift and fakes.

**Interfaces:**
- Produces:
  - Table `backup_items`: `localId` (text, primary key), `sha256` (text, nullable), `state` (`pending`|`hashing`|`uploading`|`done`|`skipped`|`failed`), `attempts` (int), `nextAttemptAt` (datetime, nullable), `error` (text, nullable), `remoteId` (text, nullable).
  - `abstract class LocalLibrary { Future<PermissionStatus> permission(); Stream<LocalItem> items({DateTime? modifiedAfter}); Future<File> original(String localId); Future<Uint8List> preview(String localId, {int longEdge = 1440, int quality = 80}); }`
  - `class LocalItem { localId, kind, takenAt, width, height, duration, lat, lon, modifiedAt }`
  - `abstract class Uploader { Future<UploadResult> upload(UploadJob job); }` with `UploadResult` cases `created(remoteId)`, `duplicate`, `unauthorized`, `retryable(reason)`, `rejected(reason)`.
  - `class BackupEngine { Future<void> scan(); Future<void> run(); void pause(); Stream<BackupProgress> get progress; }`
- Per item: hash the original as a stream (never loading it whole into memory) → `exists` check → if present mark `done` with `remoteId` → otherwise upload original and preview → `done`.
- Retry: `retryable` schedules the next attempt at 1, 5, 30 minutes, then every 2 hours; after 8 attempts the item becomes `failed`. `duplicate` counts as `done`. `rejected` becomes `failed` immediately. `unauthorized` pauses the engine and leaves the item `pending`.
- Two items upload at a time.

- [ ] **Step 1: Write the failing tests**

```dart
test('scan adds new local items as pending and leaves known ones untouched');
test('an item the server already has is marked done without uploading');
test('a new item is hashed, uploaded with all metadata fields, and marked done');
test('duplicate result marks done');                                           // Review Focus 2
test('retryable result reschedules with 1, 5, 30 minute backoff');            // Review Focus 2
test('an interrupted upload is retried and yields exactly one upload success'); // Review Focus 2
test('after 8 retryable attempts the item is failed with the last reason');
test('rejected marks failed immediately');
test('unauthorized pauses the engine and keeps the item pending');            // Review Focus 4
test('run() after sign-in resumes pending items');                            // Review Focus 4
test('hashing reads the file in chunks (a 64 MB fake file never exceeds 4 MB in memory)');
test('progress reports done/total/failed and the current item');
test('at most two uploads are in flight');
```

- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `flutter analyze && flutter test` — Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 7: Platform adapters

**Files:** adapters in `lib/src/backup/local_library.dart` (`PhotoManagerLibrary`) and `lib/src/backup/uploader.dart` (`BackgroundUploader`); Android manifest and iOS `Info.plist` entries. Tests alongside, with the plugins' platform channels mocked.

**Interfaces:**
- Consumes: the Task 6 interfaces.
- `PhotoManagerLibrary` maps `photo_manager` entities to `LocalItem`; `original()` requests the origin file with network access allowed so iCloud-only items are downloaded, and throws `OriginalUnavailable(reason)` when that fails; `preview()` uses the library's own thumbnail generation, which covers HEIC and video without extra codecs.
- `BackgroundUploader` sends one multipart request with both files through `background_downloader`, with the `Authorization` header, mapping HTTP 200 → `created`, 400 whose body names `sha256` → `duplicate`, other 400 → `rejected`, 401 → `unauthorized`, network errors and 5xx → `retryable`.
- Permission strings: iOS `NSPhotoLibraryUsageDescription` = "Nenapu backs up your photos and videos to your own server."; Android `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `ACCESS_MEDIA_LOCATION`, `POST_NOTIFICATIONS`, and a foreground service of type `dataSync` with the notification "Backing up to Nenapu".

- [ ] **Step 1: Write the failing tests**

```dart
test('LocalItem carries takenAt, size, duration and coordinates from the entity');
test('original() failure surfaces OriginalUnavailable and the engine marks the item failed, then continues'); // Review Focus 5
test('HTTP 200 maps to created with the record id');
test('HTTP 400 mentioning sha256 maps to duplicate; other 400 maps to rejected');
test('HTTP 401 maps to unauthorized; 503 and socket errors map to retryable');
test('upload request contains owner, sha256, kind, original and preview parts');
```

- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `flutter analyze && flutter test` — Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 8: Backup screen and settings

**Files:** `lib/src/backup/backup_controller.dart`, `lib/src/backup/backup_screen.dart`. Tests alongside.

**Interfaces:**
- Consumes: `BackupEngine`, `LocalLibrary.permission()`.
- Produces: `BackupSettings { enabled (default false), wifiOnly (default true), includeVideos (default true) }` persisted locally; `BackupController` that starts the engine when enabled, signed in, permitted and (if `wifiOnly`) on Wi-Fi, and pauses it otherwise.

- [ ] **Step 1: Write the failing tests**

```dart
test('engine runs only when enabled, signed in, permitted and network allowed');
test('leaving Wi-Fi with wifiOnly pauses; rejoining resumes');
test('includeVideos=false skips videos');
testWidgets('first visit shows "Back up this phone\'s photos to your server" with "Turn on backup"');
testWidgets('denied permission shows the reason and an "Open Settings" button');          // Review Focus 1
testWidgets('limited (selected photos) access shows "Only selected photos will be backed up"'); // Review Focus 1
testWidgets('progress shows "1,204 of 5,310 backed up" and a bar');
testWidgets('failed items are listed with their reason and a "Retry" button');
testWidgets('browsing works with backup off or permission denied');                       // Review Focus 1
```

- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `flutter analyze && flutter test` — Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 9: On-device verification (Santosh, on a Mac)

No code. Run `./nenapu serve --http 0.0.0.0:8090` on the same network, create an account in the admin dashboard, then on an Android emulator or phone and on an iPhone:

- [ ] Sign in with the server address, email and password. Wrong password and wrong address each show their message.
- [ ] Turn on backup; grant photo access. Photos appear on the server and in the timeline.
- [ ] Take a new photo; it backs up without opening the backup screen.
- [ ] Record a video longer than one minute; it backs up and plays in the viewer.
- [ ] Turn Wi-Fi off mid-backup; backup pauses and resumes when Wi-Fi returns, with no duplicates in the timeline.
- [ ] Put the app in the background during a backup; uploads continue (Android: notification visible).
- [ ] iPhone with iCloud "Optimise Storage": an old photo not on the device backs up.
- [ ] Deny photo access; the app still browses and explains why backup is off.
- [ ] Create an album, add photos, remove one, delete the album.
- [ ] Delete a photo in the app; it leaves the server and stays in the phone's gallery.

Report any failures as GitHub issues; each becomes a fix task with a test where one is possible.

---

## Not in this plan (by design)

AI indexing and search (plans 4 and 5), the web gallery as a product (plan 3; it builds from this same code), slideshow and editor (plan 6), macOS app (plan 7), shared spaces, resumable uploads for very large videos, invitations.
