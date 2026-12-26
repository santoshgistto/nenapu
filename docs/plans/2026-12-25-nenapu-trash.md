# Nenapu Trash Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deleted photos can be brought back for 30 days, and appear nowhere else in the meantime.

**Architecture:** `assets.trashed_at` marks a photo. Collection rules and Nenapu's own queries leave marked photos out. A Go package `server/internal/trash` has the routes, turns the ordinary delete request into a move to the trash, and cleans up. The app gets `lib/src/trash/`.

**Tech stack:** as today; no new dependency.

**Spec:** [2026-12-25-nenapu-trash-design.md](2026-12-25-nenapu-trash-design.md)

## Global constraints

- One issue, one branch and one pull request per task, merged after CI passes. Tests first. No server binary or APK is handed out before Task 4.
- 30 days (`trash.Days`). Clean-up at start and every 6 hours, 100 photos at a time. At most 500 photos in one request.
- Only the server sets `trashed_at`; a client's value is ignored on create and update.
- Every route needs a signed-in user; photos of others are left alone and not reported.
- The phone's own gallery is never touched.
- An app on an older server asks before deleting, says it cannot be undone, and offers neither Trash nor deleting several.

## Review focus

1. A photo is put in the trash while a phone is reading its faces or its search data: what arrives later is stored, but does not make it turn up. (Task 1)
2. Two people are joined while a photo of one is in the trash, and it is restored afterwards: it belongs to the joined person. (Task 1)
3. Restoring at the moment the clean-up runs: the photo is either back whole or gone, never half. (Task 2)
4. Undo after the timeline was refreshed, or after leaving the screen. (Task 3)
5. An older app deletes: the photo is in the trash, and that app shows it gone. (Task 2)

## Tasks

### Task 1: Server: a marked photo appears nowhere
**Files:** create `server/migrations/010_trash.go`, `server/internal/app/trash_test.go`; modify `internal/assets/{hooks,months,exists}.go`, `internal/search/{api,index}.go`, `internal/people/{people_api,questions_api}.go`, `internal/grouping/grouping.go`.

**Produces**
- `assets.trashed_at` (date), index on `owner, trashed_at`.
- Rules: `assets` list: as today and `trashed_at = ""`; view: the owner always, members of a shared space only while it is empty. `album_assets` list and view: also `asset.trashed_at = ""`.
- `search`: `(ix *index) deleted(asset)` when marked; the vector is added again when the mark goes, if the library is loaded. `loaded` and `stored` leave marked ones out. Driven by record hooks on `assets`, so that it does not matter who changes the mark.
- `grouping`: `Cover(person string, skip func(asset string) bool) string`. Marked faces stay in the groups. Counts, covers, photos and questions leave them out; somebody with only marked photos is not listed but is not removed either.
- `exists`: still true for a marked photo, with `"trashed": true`.

- [ ] One test that marks a photo and asks everything: assets list, timeline page, months (count and cover), album list, count and cover, favorites, search, people (count, cover, photos), questions about a face and about two people, faces of a photo, photos waiting for search data or faces. Then it takes the mark away and expects all of it back.
- [ ] Tests: the owner can read one marked photo and its files, another account cannot; a client cannot set or clear the mark; somebody's last photos marked and unmarked keep their name; review focus 1 and 2; restart gives the same.

### Task 2: Server: into the trash, back, and gone
**Files:** create `server/internal/trash/{trash,routes,cleanup}.go` and tests; modify `internal/app/app.go`.

**Consumes:** Task 1. **Produces**

| Route | Does |
|---|---|
| `DELETE /api/collections/assets/records/{id}` | Marks the photo instead of deleting it; 204 as before |
| `GET /api/nenapu/trash?page=` | `{"items":[asset records],"more":bool,"total":n,"bytes":n,"days":30}`, 200 a page, last deleted first |
| `POST trash` `{"assets":[…]}` | Marks them; `{"changed":[ids]}` |
| `POST trash/restore` `{"assets":[…]}` | Takes the mark away; `{"changed":[ids]}` |
| `POST trash/delete` `{"assets":[…]}` or `{"all":true}` | Deletes for good, only what is in the trash; `{"deleted":n}` |

- [ ] Tests: each row, with a second account changing nothing; marking twice keeps the first date; `trash/delete` leaves a photo that is not in the trash alone; `all` with 250 photos; files, faces, search data and album places are gone after deleting for good; clean-up removes 31 days and keeps 29; one photo that cannot be removed does not stop the rest; it runs at start; review focus 3 and 5; removing an account with a full trash.

### Task 3: App: deleting is safe
**Files:** create `app/lib/src/trash/{trash_repository,trash,delete_button}.dart`; modify `viewer/viewer_screen.dart`, `library/{asset,timeline_screen}.dart`, `albums/{album,album_screen,album_repository}.dart`, `favorites/favorites_screen.dart`, `people/person_screen.dart`, `search/search_screen.dart`, `nenapu_ui` `notice.dart` (a notice with an action).

**Consumes:** Task 2. **Produces:** `TrashRepository` (one method per route), `trashOfferedProvider` (false on an older server and until known), `moveToTrash(context, ref, assets)` which updates every open list and shows Undo, `DeleteButton({selection, assets})`.

- [ ] Tests: the viewer deletes without asking and Undo puts the photo back in its place; several from Photos, an album, Favorites and a person; in an album "Remove from album" stays its own action; a failure puts them back with a notice; an album whose cover is in the trash shows its icon; an older server asks first, with "This cannot be undone", and has no button for several; while it is not known which server it is, it asks; review focus 4.

### Task 4: App: the Trash page
**Files:** create `app/lib/src/trash/trash_screen.dart`; modify `router.dart` (`/settings/trash`), `settings/settings_screen.dart` and the list of settings in wide windows.

- [ ] Tests: number and size in Settings; order and "12 days"; restore several, and they are in the timeline without a refresh; delete forever and Empty trash ask first and do nothing on Cancel; pages of 200; empty; labels; layouts at 390, 900 and 1360 wide and at 200% text, light and dark; not there on an older server.

### Task 5: Whole check and documents
- [ ] A script against a real binary with real files: delete as an old app would, restore, a clean-up with the date set back, and the disk really freed.
- [ ] Web gallery in Chrome, outside network blocked: delete, Undo, Trash, restore, empty.
- [ ] Santosh checks on his phone: delete one and several, restore, and that the next backup does not bring a deleted photo back.
- [ ] Update `docs/design.md`, `docs/status.md`, and the Project's copies.

## Order

1 to 5, one after the other.
