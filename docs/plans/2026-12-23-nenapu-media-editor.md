# Nenapu Media Package and Photo Editor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Put all media code in its own Flutter package, and let people edit a photo from the viewer and save the result as a new photo.

**Architecture:** A new package, `app/packages/nenapu_media`, holds gallery access, previews, video playback and the editor. It knows nothing about the server, accounts or backup, like `nenapu_ai`. The app finds the photo to edit, opens the package's editor, and saves through the existing `Uploader`.

**Tech Stack:** Flutter 3.50.4, `pro_image_editor` 14.37.0 (BSD 3-Clause), `photo_manager` 3.12, `image` 4.14, `video_player` 2.14.

**Spec:** the Design section below (approved by Santosh, 2026-12-23) and `docs/design.md`, build step 6.

## Design

**Why.** Editing is part of the photo library people expect. Media code is currently spread over the app's backup and viewer folders; Santosh wants it in one package.

**What people see**
- An **Edit** button in the viewer, on photos only, on Android and iOS.
- Five tools: crop and rotate, light and colour, filters, draw, text.
- Save makes a new full-size JPEG with the original's date and place. It appears next to the original in the timeline. The original is never changed.
- Original still on this phone: the copy goes to the phone's gallery **and** Nenapu. Original only on the server: Nenapu only.
- If the upload fails, the editor stays open with the edits. If nothing was changed, nothing is saved.

**Approaches**

| Option | Trade-off | Decision |
|---|---|---|
| Move existing media code and add the editor, in one package | One home for media; one refactoring PR first | **Chosen by Santosh** |
| Package for the editor only | Less work; media code stays split | Rejected |
| Editor directly in the app | Least work; no separate package | Rejected |

| Where Save writes | Trade-off | Decision |
|---|---|---|
| Nenapu only | Simplest; edit missing from the phone's gallery | Rejected |
| Phone and Nenapu when the original is on the phone, otherwise Nenapu only | A few MB per edit; two writes that can fail separately | **Chosen by Santosh** |

**Not included:** editing in the browser (no browser upload yet), video editing, blur, emoji and stickers, reopening an edit to change it, a visible link between an edit and its original, adding the edit to the original's albums.

**Known limits:** the edited file carries date and place but no camera details. Colours are saved as standard sRGB, so very vivid wide-colour photos may look slightly less saturated.

**Checked on 2026-12-23** in a throwaway copy of the app on Flutter 3.50.4, with a 4000 × 3000 JPEG:

| Check | Result |
|---|---|
| `pro_image_editor` 14.37.0 installs with the app's dependencies | Yes |
| Output with the package's default size limit | 2667 × 2000 (shrunk) |
| Output with the limit at 8192 | 4000 × 3000 (full size) |
| Done with no edits | Closes; the save callback is not called |
| After the save callback returns | The editor stays open until the app closes it |
| Date, UTC offset and GPS written with `image`, then read back | Correct |

Not checked: a real phone, HEIC photos, memory use with 50 MP photos.

## Global Constraints

- One GitHub issue, one branch and one PR per task. The issue comes before any code. Merge after CI passes.
- Do not build an APK until Task 4. Build it once, by hand.
- `pro_image_editor: 14.37.0`, exact, no caret: it releases several times a month.
- Android 10+, iOS 16+. The web app must still build.
- `nenapu_media` must not import `package:nenapu/`, `pocketbase` or Riverpod.
- UI code imports `package:material_ui/material_ui.dart`, not `package:flutter/material.dart`.
- The app may add photos to the phone's gallery. It never changes or deletes one.
- Edited JPEG: quality 95, each side at most 8192 px. Preview: long edge 1440 px, quality 80.
- CI runs `dart format --set-exit-if-changed`, `flutter analyze` and `flutter test` for the app and each package.

## Review Focus

1. **The phone's file changed after backup** (edited in the gallery app). Its SHA-256 no longer matches, so edit the server's original, not the changed file. (Task 3)
2. **Save tapped again after a failed upload.** The phone must not get a second copy of the same edit. (Task 3)
3. **Backup finds the new gallery copy.** It must be marked done without a second upload. (Task 3)
4. **A photo the phone cannot decode, or an animated image.** Say so before opening the editor. (Tasks 2 and 3)
5. **Rendering fails, for example for lack of memory.** The editor returns empty bytes; nothing may be saved and the edits must stay. (Task 2)

---

## File structure

```
app/packages/nenapu_media/
  pubspec.yaml, analysis_options.yaml, .gitignore   # as in nenapu_ai
  lib/nenapu_media.dart                    # public exports
  lib/src/asset_kind.dart                  # AssetKind
  lib/src/gallery/local_library.dart       # moved from app backup/
  lib/src/gallery/photo_manager_library.dart   # moved
  lib/src/gallery/gallery_platform.dart    # conditional export: _io / _stub
  lib/src/video/network_video.dart         # moved from app viewer/
  lib/src/editor/photo_details.dart        # date and place into a JPEG
  lib/src/editor/photo_preview.dart        # preview of an edited photo
  lib/src/editor/can_edit.dart
  lib/src/editor/photo_editor_screen.dart
app/lib/src/editing/
  edit_source.dart                         # which copy to edit
  edit_saver.dart                          # phone copy + upload
```

---

### Task 1: Media package, with the existing code moved in

No change in behaviour. **Issue title:** "Move media code into its own package".

**Files:**
- Create: the package files listed above, except `editor/`
- Move with `git mv`: `local_library.dart`, `photo_manager_library.dart`, `network_video.dart`, and `test/backup/photo_manager_library_test.dart` to `packages/nenapu_media/test/gallery/`
- Modify: `app/pubspec.yaml`, `library/asset.dart`, `backup/backup_platform_io.dart`, `backup/backup_platform_stub.dart`, every importer of the moved files, `.github/workflows/app.yml`

**Interfaces:**
- Produces, exported by `package:nenapu_media/nenapu_media.dart`:
  - `enum AssetKind { photo, video }`
  - `LocalLibrary`, `LocalItem`, `LocalPermission`, `OriginalUnavailable` (unchanged)
  - `LocalLibrary createLocalLibrary()`: `PhotoManagerLibrary` where `dart:io` exists, the current `_NoLibrary` in a browser
  - `NetworkVideo({required Uri url})`
- `PhotoManagerLibrary` is not exported, so `photo_manager` stays out of the web build as it does today. The moved test imports it from `src/`.

- [ ] **Step 1:** Create the issue and the branch.
- [ ] **Step 2:** Create the package. Copy SDK limits, lints and layout from `nenapu_ai`. Dependencies: `flutter`, `material_ui: ^1.14.0`, `photo_manager: ^3.12.0`, `video_player: ^2.14.1`. Remove the last two from the app's pubspec and add `nenapu_media` by path.
- [ ] **Step 3:** Move the files. `library/asset.dart` keeps `AssetKind` available to its importers with `export 'package:nenapu_media/nenapu_media.dart' show AssetKind;`. `backup_platform_*.dart` lose their library code; `localLibraryProvider` calls the package's `createLocalLibrary()`.
- [ ] **Step 4:** Add Format, Analyze and Test steps for `app/packages/nenapu_media` to `app.yml`, after the `nenapu_ai` ones.
- [ ] **Step 5:** In both `app/` and the package run `dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test`.
  Expected: all pass. App and package test counts together equal the app's count before the move.
- [ ] **Step 6:** Run `flutter build web` in `app/`. Expected: succeeds.
- [ ] **Step 7:** Commit, open the PR, merge after CI passes.

---

### Task 2: The editor, inside the package

**Issue title:** "Add a photo editor to the media package".

**Files:**
- Create: the four files in `lib/src/editor/`
- Modify: package `pubspec.yaml` (add `pro_image_editor: 14.37.0`, `image: ^4.14.0`), `local_library.dart`, `photo_manager_library.dart`, `gallery_platform_stub.dart`, `nenapu_media.dart`, `app/test/backup/backup_fakes.dart`
- Test: `test/editor/photo_details_test.dart`, `photo_preview_test.dart`, `can_edit_test.dart`, `photo_editor_screen_test.dart`

**Interfaces:**
- Produces:
  - `Uint8List withPhotoDetails(Uint8List jpeg, {DateTime? takenAt, double lat = 0, double lon = 0})`
  - `class PhotoPreview { final Uint8List jpeg; final int width; final int height; }` where width and height are those of the full photo
  - `Future<PhotoPreview> previewOfPhoto(Uint8List encoded, {int longEdge = 1440, int quality = 80})`
  - `Future<bool> canEditPhoto(Uint8List encoded)`
  - `class PhotoEditorScreen extends StatefulWidget { const PhotoEditorScreen({super.key, required Uint8List photo, required Future<String?> Function(Uint8List jpeg) onSave}); }`. `onSave` returns null when saved, or a message to show while the editor stays open. The route pops with `true` after a save and `false` otherwise.
  - On `LocalLibrary`: `Future<String> savePhoto(Uint8List jpeg, {required String filename, DateTime? takenAt})`, returning the new gallery id and throwing `GallerySaveFailed`

- [ ] **Step 1: Write the failing tests for the helpers**

```dart
test('writes date, offset and place', () {
  final out = withPhotoDetails(jpeg(40, 30),
      takenAt: DateTime.utc(2024, 3, 3, 10), lat: 12.9716, lon: -77.5946);
  final exif = decodeJpgExif(out)!;
  // The two tags together must give back the same instant.
  expect(instantFrom(exif), DateTime.utc(2024, 3, 3, 10));
  expect(exif.gpsIfd[0x1].toString(), 'N');
  expect(exif.gpsIfd[0x3].toString(), 'W');
  expect(degreesFrom(exif.gpsIfd[0x2]!), closeTo(12.9716, 0.0001));
  expect(degreesFrom(exif.gpsIfd[0x4]!), closeTo(77.5946, 0.0001));
});
test('leaves out what is unknown', () {
  final exif = decodeJpgExif(withPhotoDetails(jpeg(40, 30), takenAt: null));
  expect(exif?.exifIfd[0x9003], isNull);
  expect(exif?.gpsIfd[0x2], isNull); // 0,0 means no location
});
test('the same input gives the same bytes', () { /* two calls, expect equal */ });
test('preview fits 1440 and reports the full size', () async {
  final p = await previewOfPhoto(jpeg(4000, 3000));
  expect((p.width, p.height), (4000, 3000));
  final small = decodeJpg(p.jpeg)!;
  expect((small.width, small.height), (1440, 1080));
});
test('a small photo is not enlarged', () { /* 800x600 stays 800x600 */ });
test('canEditPhoto: true for a JPEG; false for random bytes and a two-frame GIF');
```

- [ ] **Step 2:** Run `flutter test test/editor` in the package. Expected: FAIL, functions not defined.
- [ ] **Step 3: Implement the helpers.**
  - `withPhotoDetails`: use `injectJpgExif`. Tag 0x9003 is the local wall-clock time as `yyyy:MM:dd HH:mm:ss`; 0x9011 is its offset as `+05:30`. GPS tags 1 to 4 are a reference letter and degrees, minutes and seconds as rationals, with seconds in hundredths.
  - `previewOfPhoto`: read the size with `ui.ImageDescriptor`, decode at the target size with `dart:ui`, then encode with `image` in an isolate. Reuse `previewSize`.
  - `canEditPhoto`: true only when `dart:ui` can decode it and it has one frame.
- [ ] **Step 4:** Run the tests again. Expected: PASS.
- [ ] **Step 5: Write the failing editor tests**

Drive the real editor through a `GlobalKey<ProImageEditorState>`, passed by an `@visibleForTesting` parameter. Real rendering needs `tester.runAsync` with repeated short delays and pumps. Make an edit with `addLayer(TextLayer(text: 'hi'))`.

```dart
testWidgets('offers exactly crop, tune, filter, paint and text');
testWidgets('an edited 4000x3000 photo is saved at 4000x3000');
testWidgets('done without edits pops false and never calls onSave');
testWidgets('onSave returning null pops true');
testWidgets('onSave returning a message shows it and keeps the edits');
testWidgets('empty bytes never reach onSave and show the message below'); // Review Focus 5
```

  Message for empty bytes: "Couldn't save this edit. Try again."

- [ ] **Step 6:** Run. Expected: FAIL, `PhotoEditorScreen` not defined.
- [ ] **Step 7: Implement `PhotoEditorScreen`** with `ProImageEditor.memory` and:
  - `MainEditorConfigs(tools: [cropRotate, tune, filter, paint, text])`
  - `ImageGenerationConfigs(maxOutputSize: Size(8192, 8192), jpegQuality: 95, allowEmptyEditingCompletion: false)`
  - `onImageEditingComplete` awaits `onSave` and keeps its answer.
  - `onCloseEditor` runs after every Done as well as on close. When there is a message, show it in a dialog on the next frame (the editor's own loading dialog is still up) and do not pop. Otherwise pop.
- [ ] **Step 8:** Run. Expected: PASS.
- [ ] **Step 9: Add `savePhoto`.** Call `PhotoManager.editor.saveImage(jpeg, filename: filename, relativePath: 'Pictures/Nenapu', creationDate: takenAt)`. Pass `relativePath` on Android only. **Never pass `latitude` or `longitude`: on iOS that throws.** The place is already inside the file. Turn any error into `GallerySaveFailed`. The browser stub throws it. `FakeLibrary.savePhoto` adds an entry and keeps the bytes, so `original()` returns them.
- [ ] **Step 10:** Format, analyze and test the app and the package. Run `flutter build web` in `app/`. Expected: all pass.
- [ ] **Step 11:** Commit, open the PR, merge after CI passes.

---

### Task 3: Edit button and saving

**Issue title:** "Edit a photo from the viewer".

**Files:**
- Create: `app/lib/src/editing/edit_source.dart`, `app/lib/src/editing/edit_saver.dart`
- Modify: `viewer/viewer_screen.dart`, `library/timeline.dart`, `library/timeline_controller.dart`, `ios/Runner/Info.plist`, `test/fake_server.dart`, `docs/design.md`, `docs/status.md`
- Test: `test/editing/edit_source_test.dart`, `test/editing/edit_saver_test.dart`, additions to `viewer_test.dart` and `timeline_test.dart`

**Interfaces:**
- Consumes: everything Task 2 produces; `BackupStore.localIdForSha`, `hashFile`, `Uploader`, `UploadJob`, `NenapuClient.download` and `originalUrl`.
- Produces:
  - `class EditSource { final Uint8List bytes; final bool onThisPhone; }`
  - `Future<EditSource> loadEditSource({required Asset asset, required NenapuClient client, required BackupStore store, required LocalLibrary library})`
  - `class EditSaver { EditSaver({required Uploader uploader, required String ownerId, required LocalLibrary library, required Directory workDir, DateTime Function()? now}); Future<EditOutcome> save({required Asset asset, required Uint8List jpeg, required bool toPhone}); }`, one instance per open editor
  - `sealed class EditOutcome`: `EditSaved({String? remoteId, required bool phoneCopyFailed})`, `EditNotSaved(String message)`
  - `int newestFirst(Asset a, Asset b)`: `sortDate` descending, then `created` descending
  - `TimelineController.insert(Asset asset)`

- [ ] **Step 1: Write the failing tests**

```dart
// edit_source_test.dart
test('uses the phone file when its hash matches; onThisPhone is true');
test('phone file changed since backup: downloads the original, onThisPhone false'); // Review Focus 1
test('phone file gone or unreadable: downloads the original, onThisPhone false');
test('not from this phone: downloads the original, not the preview');

// edit_saver_test.dart
test('uploads a photo with the original date and place and the new size, hash and preview');
test('a photo without a taken date is uploaded with its sortDate, and no date in the file');
test('toPhone true: gallery copy and uploaded file have the same SHA-256');
test('toPhone false: the gallery is not touched');
test('upload fails after the phone copy: EditNotSaved; a second save adds no second copy'); // Review Focus 2
test('phone copy fails, upload works: EditSaved(phoneCopyFailed: true)');
test('UploadDuplicate counts as saved');
test('the working file is removed after success and after failure');
test('backup finds the phone copy afterwards and marks it done without uploading'); // Review Focus 3

// timeline_test.dart
test('assets with the same date: the newer upload comes first'); // use 40 assets: List.sort is not stable
test('insert puts an edited copy directly before its original');
test('insert skips an asset older than everything loaded while more pages remain');
test('loadMore drops assets that are already loaded'); // insert shifts the server pages by one

// viewer_test.dart
testWidgets('Edit shows on photos, not on videos, and not where backup is unsupported');
testWidgets('after saving, the viewer shows the edited copy; the original is one swipe on');
testWidgets('closing the editor without saving leaves the viewer as it was');
testWidgets('an undecodable photo shows the message and no editor');       // Review Focus 4
testWidgets('a failed download shows the message and no editor');
```

- [ ] **Step 2:** Run `flutter test`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement `loadEditSource` and `EditSaver`.** Order inside `save`:
  1. Add date and place with `withPhotoDetails`, then hash.
  2. If `toPhone`, and this hash has not already been saved by this instance, call `savePhoto`. Remember the failure and carry on.
  3. Make the preview, write the JPEG to `workDir`, upload it. File name: `nenapu_edit_yyyyMMdd_HHmmss.jpg`, from the first save.

  The phone comes first so an edit survives a failed upload. If the user changes the edit further after a failed upload, the next save adds another phone copy, because the app never deletes from the gallery.
- [ ] **Step 4: Implement the timeline changes.** `groupByDay` and `insert` both use `newestFirst`.
- [ ] **Step 5: Implement the viewer.** Edit button (`Icons.edit_outlined`, tooltip "Edit") before Details, shown when the asset is a photo and `backupSupportedProvider` is true. Show a progress indicator while the photo loads. After `EditSaved`, fetch the new asset by id, insert it in the timeline and in the viewer's own list before the original, and stay on that position. If there is no id or the fetch fails, refresh the timeline instead.

| When | Text |
|---|---|
| Saved to both | Saved to Nenapu and this phone. |
| Saved to Nenapu only, as intended | Saved to Nenapu. |
| Phone copy failed | Saved to Nenapu. Couldn't save a copy to this phone. |
| Upload failed, phone copy worked | Saved to this phone, but not to Nenapu. Try again. |
| Upload failed, no phone copy | Couldn't save to Nenapu. Your edits are still here. Try again. |
| Session ended | Your session has ended. Sign in again to save to Nenapu. |
| Server refused the file | The reason from `UploadRejected` |
| Photo could not be loaded | Couldn't open this photo. Try again. |
| Format cannot be edited | This photo can't be edited here. |

- [ ] **Step 6:** Add `NSPhotoLibraryAddUsageDescription` to `Info.plist`: "Nenapu saves photos you edit to your gallery."
- [ ] **Step 7:** Format, analyze and test the app and both packages; run `flutter build web`. Expected: all pass.
- [ ] **Step 8:** Update `docs/design.md` (the package in section 4, editor and saving rule in section 7, build step 6) and `docs/status.md` (what works, not checked yet, known limits).
- [ ] **Step 9:** Commit, open the PR, merge after CI passes. Refresh the Project's copies of both docs.

---

### Task 4: Check on an Android phone (Santosh)

- [ ] **Step 1:** Run the **App** workflow by hand once and download `nenapu-android`.
- [ ] **Step 2:** Check:
  - [ ] Edit with each of the five tools and save. The copy sits next to the original in Nenapu and in the phone's gallery, with the original's date.
  - [ ] The original is unchanged in both places.
  - [ ] Wait for backup to finish. The timeline still has one edited copy, not two.
  - [ ] Edit a photo that is no longer on the phone. It is saved to Nenapu only.
  - [ ] Turn off Wi-Fi and mobile data after opening the editor, then save. The message appears and the edits stay. Turn the network on and save again: one copy in each place.
  - [ ] Edit a photo at the camera's highest resolution. The app does not close, and Details shows the full size.
  - [ ] Edit a HEIC photo, if the phone takes them.
- [ ] **Step 3:** Failures become GitHub issues. If the highest resolution runs out of memory, lower the 8192 limit.

iOS stays unchecked, as with the rest of the app.
