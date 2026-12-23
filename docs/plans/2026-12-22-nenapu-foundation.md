# Nenapu Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A single Go binary, `nenapu`, that starts with `./nenapu serve` and provides accounts, private per-user spaces, photo/video upload with duplicate rejection, albums, and a placeholder web page.

**Architecture:** A Go program that imports PocketBase as a library. Collections and access rules are defined in Go migrations; behaviour (personal space creation, auto-linking uploads, duplicate check) lives in PocketBase hooks and one custom route. No other services, databases or storage code.

**Tech Stack:** Go 1.27+, PocketBase **v0.43.3** imported as `ganigeorgiev.com/pocketbase/pocketbase` (pinned in go.mod), PocketBase `tests` package for API tests, `embed` for the web shell.

**Spec:** `docs/photo-cloud-design.md` (project doc, title "Nenapu: design"). This plan covers build step 1 only. Steps 2 to 7 each get their own plan.

**PocketBase source note (verified 2026-12-22):** PocketBase moved off GitHub to its author's own host. The Go module path is now `ganigeorgiev.com/pocketbase/pocketbase`; the Go module proxy serves v0.43.3 (tagged 2026-12-18) from `https://ganigeorgiev.com/git/pocketbase/pocketbase`. The old path `github.com/pocketbase/pocketbase` stops at v0.40.6 and must not be used. This supersedes the "v0.39.x" note in the design doc. Sub-packages follow the new path (`.../core`, `.../apis`, `.../tests`, `.../migrations`, `.../tools/...`).

## Global Constraints

- Binary name `nenapu`; start command `./nenapu serve`.
- One database (PocketBase's SQLite) and PocketBase's own file storage. No cache layer, sidecar files, or custom storage code.
- Build with `CGO_ENABLED=0`; targets `linux/arm64`, `linux/amd64`, `darwin/arm64`.
- The server never decodes media: no image, video or ffmpeg dependencies.
- No code copied from Immich, Noodle Gallery, Ente or PhotoPrism (AGPL).
- Every dependency must permit commercial use (MIT, BSD, Apache 2.0). Confirm PocketBase's LICENSE at the new host is still MIT when the module is first downloaded; stop and report if it is not.
- A user's photos are never visible to another account unless placed in a space that account belongs to. Version 1 creates personal spaces only.
- PocketBase API names below were written against the v0.39 API. Where v0.43.3 names differ, use the v0.43.3 equivalent and keep the behaviour and tests as written. Read the v0.43.3 package docs (`go doc`) before Task 1 rather than relying on memory.

## Review Focus

1. **Large files.** A 200 MB video upload must succeed; phone videos routinely exceed PocketBase's 5 MB default file limit. (Test in Task 3.)
2. **Cross-account access.** User B requesting user A's asset record or file URL must get 404/403, including with a valid token of their own. (Tests in Task 3.)
3. **Owner spoofing.** A client creating an asset with `owner` set to another user's id must be rejected with 400. (Test in Task 3.)
4. **Duplicate race.** Two uploads of the same file by the same user must end with exactly one asset; the second gets 400, never 500. (Test in Task 3.)
5. **Malformed hash.** `sha256` that is uppercase, too short or non-hex must be rejected with 400 on create and on the duplicate check. (Tests in Tasks 3 and 4.)

---

## File structure

```
nenapu/
  server/
    go.mod
    main.go                      # builds the app, registers hooks/routes, serves
    internal/app/app.go          # New(): wires migrations, hooks, routes, web shell
    internal/app/testutil_test.go# newTestApp, createUser, authToken helpers
    migrations/001_spaces.go     # spaces, space_members
    migrations/002_assets.go     # assets, space_assets
    migrations/003_albums.go     # albums, album_assets
    internal/spaces/hooks.go     # personal space on user create
    internal/assets/hooks.go     # link new asset to personal space
    internal/assets/exists.go    # GET /api/nenapu/assets/exists
    internal/web/web.go          # embedded web shell
    internal/web/dist/index.html # placeholder page
  scripts/build.sh               # cross-compile
  README.md
```

The Flutter app will later live in `nenapu/app/`; nothing in this plan creates it.

---

### Task 1: Binary boots

**Files:**
- Create: `server/go.mod`, `server/main.go`, `server/internal/app/app.go`, `server/internal/app/testutil_test.go`
- Test: `server/internal/app/app_test.go`

**Interfaces:**
- Produces: `app.New() *pocketbase.PocketBase` (fully wired, not started); `app.Register(pb core.App)` (attaches hooks and routes to any `core.App`, used by tests); test helpers `newTestApp(t *testing.T) *tests.TestApp` (temp data dir, all migrations applied, `Register` called), `createUser(t, app, email string) *core.Record`, `authToken(t, app, user *core.Record) string`.

- [ ] **Step 1: Write the failing test**

```go
func TestAppBoots(t *testing.T) {
    app := newTestApp(t)
    defer app.Cleanup()
    if _, err := app.FindCollectionByNameOrId("users"); err != nil {
        t.Fatalf("users collection missing: %v", err)
    }
}
```

- [ ] **Step 2: Run it** — `cd server && go test ./internal/app/ -run TestAppBoots` — Expected: FAIL (package does not compile).
- [ ] **Step 3: Implement** `go.mod` (module `nenapu/server`; `go get ganigeorgiev.com/pocketbase/pocketbase@v0.43.3`), check the downloaded LICENSE is MIT, then `app.New`, `app.Register`, `main.go` (calls `app.New().Start()`), and the helpers. `newTestApp` uses `tests.NewTestApp(t.TempDir())`; if migrations registered by the `migrations` package are not applied automatically, call `RunAllMigrations()` in the helper.
- [ ] **Step 4: Run it** — same command — Expected: PASS. Then `go build -o nenapu . && ./nenapu --help` prints the PocketBase command list including `serve`, and `./nenapu --version` reports 0.43.3.
- [ ] **Step 5: Commit** — `git commit -m "server: bootable nenapu binary"`

---

### Task 2: Spaces and the personal space

**Files:**
- Create: `server/migrations/001_spaces.go`, `server/internal/spaces/hooks.go`
- Modify: `server/internal/app/app.go` (import migrations, call `spaces.Register`)
- Test: `server/internal/spaces/hooks_test.go`

**Interfaces:**
- Produces: collections
  - `spaces`: `name` text (required, max 100), `kind` select (`personal`, `shared`; required), `owner` relation → users (required, cascade delete)
  - `space_members`: `space` relation → spaces (required, cascade delete), `user` relation → users (required, cascade delete), `role` select (`owner`, `member`; required); unique index on (`space`, `user`)
- Produces: `spaces.Register(app core.App)`; `spaces.PersonalSpace(app core.App, userID string) (*core.Record, error)`.
- Rules:
  - `spaces` list/view: `space_members_via_space.user ?= @request.auth.id`; update: `owner = @request.auth.id`; create and delete: nil (server only)
  - `space_members` list/view: `user = @request.auth.id || space.owner = @request.auth.id`; create/update/delete: nil

- [ ] **Step 1: Write the failing tests**

```go
func TestUserGetsPersonalSpace(t *testing.T) {
    app := newTestApp(t); defer app.Cleanup()
    u := createUser(t, app, "a@example.com")
    s, err := spaces.PersonalSpace(app, u.Id)
    if err != nil { t.Fatal(err) }
    if s.GetString("kind") != "personal" || s.GetString("owner") != u.Id { t.Fatal("wrong space") }
    m, _ := app.FindFirstRecordByFilter("space_members", "space = {:s} && user = {:u}", dbx.Params{"s": s.Id, "u": u.Id})
    if m == nil || m.GetString("role") != "owner" { t.Fatal("owner membership missing") }
}

func TestSpacesInvisibleToOtherUsers(t *testing.T) // ApiScenario: user B GET /api/collections/spaces/records → 200 with totalItems 1 (only B's own)
func TestClientCannotCreateSpace(t *testing.T)     // ApiScenario: POST /api/collections/spaces/records as user A → 403
```

- [ ] **Step 2: Run** — `go test ./internal/spaces/` — Expected: FAIL (`spaces` undefined).
- [ ] **Step 3: Implement** the migration and `spaces.Register`, which binds a success hook on `users` record creation that creates the space (name `"Personal"`) and the owner membership in one transaction. `PersonalSpace` finds by `owner = {:u} && kind = 'personal'`.
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "server: spaces, memberships, personal space on signup"`

---

### Task 3: Assets and upload

**Files:**
- Create: `server/migrations/002_assets.go`, `server/internal/assets/hooks.go`
- Modify: `server/internal/app/app.go`
- Test: `server/internal/assets/hooks_test.go`

**Interfaces:**
- Consumes: `spaces.PersonalSpace`.
- Produces: collections
  - `assets`: `owner` relation → users (required, cascade delete); `sha256` text (required, pattern `^[a-f0-9]{64}$`); `kind` select (`photo`, `video`; required); `taken_at` date; `width`, `height` number; `duration` number (seconds); `lat`, `lon` number; `original` file (required, max 1 file, **max size 20 GB**, any MIME type, protected); `preview` file (max 1 file, max size 20 MB, MIME `image/jpeg`, thumbs `300x300`, protected); `index_state` select (`pending`, `done`; default set to `pending` by hook). Unique index on (`owner`, `sha256`).
  - `space_assets`: `space` relation → spaces (required, cascade delete), `asset` relation → assets (required, cascade delete), `added_by` relation → users (required); unique index on (`space`, `asset`)
- Produces: `assets.Register(app core.App)`.
- Rules:
  - `assets` list/view: `owner = @request.auth.id || space_assets_via_asset.space.space_members_via_space.user ?= @request.auth.id`; create: `@request.auth.id != "" && @request.body.owner = @request.auth.id`; update/delete: `owner = @request.auth.id`
  - `space_assets` list/view: `space.space_members_via_space.user ?= @request.auth.id`; create: that same membership condition `&& asset.owner = @request.auth.id && @request.body.added_by = @request.auth.id`; delete: `added_by = @request.auth.id || space.owner = @request.auth.id`; update: nil

- [ ] **Step 1: Write the failing tests** (each an `ApiScenario` unless noted; multipart bodies built with a helper `assetForm(owner, sha string, size int) (*bytes.Buffer, string)`)

```go
func TestUploadCreatesAssetInPersonalSpace(t *testing.T) // POST as A → 200; a space_assets row links it to A's personal space with added_by = A; index_state == "pending"
func TestUploadLargeFile(t *testing.T)                   // original of 200 MB → 200   (Review Focus 1)
func TestOtherUserCannotSeeAsset(t *testing.T)           // B GET /api/collections/assets/records/{id} → 404 (Review Focus 2)
func TestOtherUserCannotFetchFile(t *testing.T)          // B GET /api/files/assets/{id}/{original}?token={B's file token} → 404 (Review Focus 2)
func TestCannotCreateAssetForAnotherOwner(t *testing.T)  // A POST with owner = B → 400 (Review Focus 3)
func TestDuplicateShaRejected(t *testing.T)              // A posts same sha256 twice → second is 400; exactly 1 asset exists (Review Focus 4)
func TestSameShaAllowedForDifferentUsers(t *testing.T)   // A then B post same sha256 → both 200
func TestMalformedShaRejected(t *testing.T)              // table: "ABC...", 63 chars, "zz..." → 400 (Review Focus 5)
func TestDeletingUserRemovesAssets(t *testing.T)         // delete A → 0 assets, 0 space_assets
```

- [ ] **Step 2: Run** — `go test ./internal/assets/` — Expected: FAIL.
- [ ] **Step 3: Implement** the migration and `assets.Register`: on asset create request, set `index_state = "pending"`; after successful create, insert the `space_assets` row for the owner's personal space. If PocketBase caps the request body below the `original` field's max size, raise the body limit for the assets create route so `TestUploadLargeFile` passes.
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "server: assets with protected files, dedup index, personal-space linking"`

---

### Task 4: Duplicate check endpoint

**Files:**
- Create: `server/internal/assets/exists.go`
- Modify: `server/internal/assets/hooks.go` (register the route inside `assets.Register`)
- Test: `server/internal/assets/exists_test.go`

**Interfaces:**
- Produces: `GET /api/nenapu/assets/exists?sha256=<hex>` (auth required). Response `200 {"exists": bool, "id": string}`; `id` is empty when `exists` is false. Only the caller's own assets are considered.

- [ ] **Step 1: Write the failing tests**

```go
func TestExistsTrueForOwnAsset(t *testing.T)        // → 200 {"exists":true,"id":"<asset id>"}
func TestExistsFalseForUnknownSha(t *testing.T)     // → 200 {"exists":false,"id":""}
func TestExistsFalseForOtherUsersAsset(t *testing.T)// A uploaded it, B asks → {"exists":false,"id":""}
func TestExistsRequiresAuth(t *testing.T)           // no token → 401
func TestExistsRejectsMalformedSha(t *testing.T)    // → 400 (Review Focus 5)
```

- [ ] **Step 2: Run** — `go test ./internal/assets/ -run Exists` — Expected: FAIL (404 from router).
- [ ] **Step 3: Implement** the handler; validate with the same `^[a-f0-9]{64}$` pattern (one shared constant `assets.SHA256Pattern`, also used by the migration).
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "server: pre-upload duplicate check"`

---

### Task 5: Albums

**Files:**
- Create: `server/migrations/003_albums.go`
- Test: `server/internal/app/albums_test.go`

**Interfaces:**
- Produces: collections
  - `albums`: `space` relation → spaces (required, cascade delete), `name` text (required, max 200), `cover` relation → assets (optional), `created_by` relation → users (required)
  - `album_assets`: `album` relation → albums (required, cascade delete), `asset` relation → assets (required, cascade delete); unique index on (`album`, `asset`)
- Rules, where M = `space.space_members_via_space.user ?= @request.auth.id`:
  - `albums` list/view/update/delete: M; create: M `&& @request.body.created_by = @request.auth.id`
  - `album_assets` list/view/delete: `album.space.space_members_via_space.user ?= @request.auth.id`; create: that condition `&& asset.owner = @request.auth.id`; update: nil

- [ ] **Step 1: Write the failing tests**

```go
func TestCreateAlbumInOwnSpace(t *testing.T)            // A → 200
func TestCannotCreateAlbumInOthersSpace(t *testing.T)   // A, space = B's personal → 400
func TestAddOwnAssetToAlbum(t *testing.T)               // → 200
func TestCannotAddOthersAssetToAlbum(t *testing.T)      // A adds B's asset id → 400
func TestAlbumsInvisibleToOtherUsers(t *testing.T)      // B lists albums → totalItems 0
func TestSameAssetTwiceInAlbumRejected(t *testing.T)    // → 400
```

- [ ] **Step 2: Run** — `go test ./internal/app/ -run Album` — Expected: FAIL.
- [ ] **Step 3: Implement** the migration.
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "server: albums"`

---

### Task 6: Web shell, build script, README

**Files:**
- Create: `server/internal/web/web.go`, `server/internal/web/dist/index.html`, `scripts/build.sh`, `README.md`
- Modify: `server/internal/app/app.go`
- Test: `server/internal/web/web_test.go`

**Interfaces:**
- Produces: `web.Register(app core.App)`, serving the embedded `dist/` at `/`, with unknown non-API paths falling back to `index.html` (the Flutter web build replaces `dist/` in plan 3). `/api/` and `/_/` (PocketBase admin) are untouched.

- [ ] **Step 1: Write the failing tests**

```go
func TestRootServesShell(t *testing.T)        // GET / → 200, body contains "Nenapu"
func TestUnknownPathFallsBack(t *testing.T)   // GET /albums/123 → 200, body contains "Nenapu"
func TestApiNotShadowed(t *testing.T)         // GET /api/health → 200 JSON, not the shell
```

- [ ] **Step 2: Run** — `go test ./internal/web/` — Expected: FAIL.
- [ ] **Step 3: Implement** `web.go` with `//go:embed dist`, and `index.html` with the title and heading "Nenapu" and the line "Server is running."
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Write `scripts/build.sh`** producing `dist/nenapu-linux-arm64`, `dist/nenapu-linux-amd64`, `dist/nenapu-darwin-arm64` with `CGO_ENABLED=0`. Run it. Expected: three files; `file dist/nenapu-linux-arm64` reports a statically linked aarch64 executable.
- [ ] **Step 6: Write `README.md`**: what Nenapu is (two sentences), how to run (`./nenapu serve --http 0.0.0.0:8090`), how to create the first admin (PocketBase's superuser command), where data lives (`pb_data/`), and that backing up means copying `pb_data/`.
- [ ] **Step 7: End-to-end check.** Run `./nenapu serve`, create a user through the admin UI, then with `curl`: authenticate, call `/api/nenapu/assets/exists`, upload a JPEG with a preview, call `exists` again (now true), fetch the preview thumbnail with a file token. All succeed.
- [ ] **Step 8: Commit** — `git commit -m "server: embedded web shell, build script, readme"`

---

## Not in this plan (by design)

`embeddings`, `faces`, `people`, `memories` collections and all AI features (plans 4 and 5); shared-space creation and invitations (later); the Flutter apps (plans 2, 3, 7); S3; import.
