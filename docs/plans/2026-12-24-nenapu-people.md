# Nenapu People Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Photos are grouped by the people in them, and people can be named, joined, hidden and corrected.

**Architecture:** The phone finds and reads faces with two ONNX models in `nenapu_ai` and sends one request per photo. A Go package `server/internal/people` stores faces, groups them with plain arithmetic over vectors held in memory, and serves everything through its own routes. The app gets `lib/src/people/`.

**Tech stack:** as today; no new dependency. The trial script (Task 1) uses Python on a computer and is not part of the product.

**Spec:** [2026-12-24-nenapu-people-design.md](2026-12-24-nenapu-people-design.md)

## Global constraints

- One issue, one branch and one pull request per task, merged after CI passes. Tests first. No APK until Task 8.
- Server: `CGO_ENABLED=0`, no ML runtime. No code copied from Immich, Ente or PhotoPrism.
- `model_id` = `yunet-2026may+sface-2021dec-v1`.
- Model files, downloaded on first use and checked:
  - YuNet, 229,738 bytes, SHA-256 `ebafce4e3c118d6554634be5c27ab333b4c047a9a8c3faf1d7cf93101c22f0f0`, `https://media.githubusercontent.com/media/opencv/opencv_zoo/48b10fa505aeb51fbd127fc60a5c660040e823b7/models/face_detection_yunet/face_detection_yunet_2026may.onnx`
  - SFace, 38,696,353 bytes, SHA-256 `0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79`, `https://huggingface.co/opencv/face_recognition_sface/resolve/3d7082438a6e4551e840c9b2bb60b71e8da4b524/face_recognition_sface_2021dec.onnx`
- Grouping values: join 0.60 (0.50 until the trial), ask 0.50 (0.363 until the first report from a phone), margin 0.05, start 3 faces, best matches 3. Usable face: `pixels >= 35` and `score >= 0.8`.
- Face vector on the wire: base64 of 128 little-endian float32 (684 characters), length 1.
- Every route needs a signed-in user and answers 404 for anything that is not the caller's.
- The web build must compile. An app on an older server hides People.

## Review focus

1. Two phones scan the same photo at the same moment: one set of faces, no doubles. (Task 2)
2. The last photo of a named person, or the cover photo, is deleted while the People page is open. (Tasks 3, 6)
3. A "No" given to one group still counts after that group is joined to another. (Task 3)
4. The switch is turned off, or face data deleted, while a photo is being read: nothing is stored afterwards by that phone. (Task 5)
5. A photo with 60 faces, and a portrait photo stored sideways by the camera: all boxes in the right place. (Task 4)

## Tasks

### Task 1: Grouping, tried on real photos
**Files:** create `server/internal/grouping/grouping.go` (a package of its own, so the trial needs no database), `grouping_test.go`, `scripts/ai/faces.py`, `server/cmd/trygroups/main.go`, `scripts/ai/try_faces.py`; modify `server/internal/vectors/vectors.go`.

**Produces**
```go
// vectors: Decode stays as it is and calls this with Dim.
func DecodeDim(s string, dim int) ([]float32, error)

// grouping
type Rules struct { Join, Ask, Margin float32; Start, Best int }
var DefaultRules = Rules{Join: 0.60, Ask: 0.50, Margin: 0.05, Start: 3, Best: 3}

type Face struct { ID, Asset, Person string; Pixels int; Usable bool; Vector []float32 } // Person "" = waiting
type Change struct { Face, Person string }
type Question struct { Face, Person, Other string; Likeness float32 } // Face or Other is empty

type Groups struct { /* one account's faces */ }
func New(r Rules, newID func() string) *Groups
func (g *Groups) Load(faces []Face)                 // as stored; groups nothing
func (g *Groups) Add(faces []Face) []Change         // new faces of one photo, then any that waited
func (g *Groups) Set(face, person string) []Change  // by hand; "" takes it out
func (g *Groups) Join(from, into string) []Change
func (g *Groups) Refuse(face, person string)
func (g *Groups) Apart(a, b string)
func (g *Groups) Remove(face string)
func (g *Groups) Questions(named, hidden map[string]bool, limit int) []Question
```
**Placing a face:** take the best person among those with no face in the same photo and not refused. At `Join` or more, and more than `Margin` above the next: join. Within `Margin` of the next: leave waiting. Below `Join`: go through waiting usable faces from other photos, most alike first, and pick each that matches the face and all picked so far at `Join` or more, one per photo; with `Start` faces in all, they become a new person. After any join, place again the waiting faces that match a newly joined one, until nothing changes.

**Questions:** a waiting usable face and a named person at `Ask` or more; two people, not both named, at `Ask` or more (average of the `Best` highest likenesses between the 10 largest faces of each, by `Pixels`), who are not apart and never share a photo. Hidden people are skipped. Most alike first. In very large libraries only the 200 largest people and 2,000 largest waiting faces are considered.

- [x] Tests, with vectors made in the test from chosen angles: three alike from three photos make a person, two do not, three from two photos do not; 0.49 waits and 0.51 joins; two people 0.03 apart leaves it waiting; two alike faces in one photo never share a person, but `Set` allows it; a refused face does not come back; an unusable face never joins and never attracts; one person holding two unlike sets attracts faces like either; a waiting face joins when a later one links it; `Join` moves refusals and aparts to the surviving person, and removes an apart between the two; a hand-set face is never in a later `Change`; the same faces give the same result every time.
- [x] `go test ./internal/grouping/ ./internal/vectors/` fails, implement, passes.
- [x] `try_faces.py FOLDER`: reads photos upright at 1440, finds and reads faces as in Task 4, writes `faces.json` and calls `trygroups`, which writes one local page with the groups at four levels of join, the waiting faces, and the questions. Nothing is uploaded. It prints the time and the number of faces.
- [x] Santosh runs it on a few hundred photos with family, children included, and says which column is right. Put the chosen values in `DefaultRules` and the numbers in the design. **If no column keeps the children apart,** stop and discuss before Task 6; Tasks 2 to 4 do not depend on the answer.

### Task 2: Server stores faces
**Files:** create `server/migrations/009_people.go`, `server/internal/people/{people,store,faces_api}.go` and tests; modify `internal/app/app.go`, `internal/assets/hooks.go`.

**Consumes:** Task 1. **Produces**
- Collections as in design section 7, all rules nil. `faces.asset` and `people.space` cascade; `faces.person` and `people.cover` are cleared. `people_answers`: `person` (cascade), `face` (cascade, may be empty), `other` (cascade, may be empty). Indexes on `faces.asset`, `faces.person`, `people.space`.
- `assets.face_state`: `pending` or `done`; empty counts as pending. A client's value is ignored on create and update.
- `POST /api/nenapu/faces` `{"asset", "model_id", "faces": [{"box": [l,t,w,h], "pixels", "score", "vector"}]}` → `{"stored": n}`. At most 100 faces. A photo already done answers 200 with `stored: 0`. 400 for another model, a video, a box outside 0 to 1, or a bad vector.
- `DELETE /api/nenapu/faces` removes the caller's faces, people and answers, and sets their photos back to pending.
- `people.Register(app core.App)`. One lock per account around grouping; faces, changes and the photo's state are one transaction. The account's `Groups` load on first use and are dropped when a transaction fails.

- [x] Tests: faces stored and grouped across three requests; no faces still marks the photo; the same photo sent twice at once stores one set; another account's photo is 404; each 400; deleting a photo removes its faces from storage and memory, and a person left empty is removed; `DELETE` leaves another account untouched; removing an account leaves nothing behind; the collections cannot be read through PocketBase's own routes; the migration runs on a database with photos; restart gives the same groups.
- [x] Benchmark (in `internal/grouping`): placing one face among 100,000 takes 26 ms on two x86 cores; working out the questions 0.2 s.

### Task 3: Server serves and corrects people
**Files:** create `server/internal/people/{people_api,questions_api}.go` and tests.

**Produces** (under `/api/nenapu`; `Person` = `{"id","name","hidden","photos","cover":{"face","box","asset":record}}`)

| Route | Does |
|---|---|
| `GET people?hidden=1` | `{"items":[Person]}`, named first, then by photos. `photos` counts photos, not faces. Without a chosen cover: a clear, typical face (the largest usable one until #186) |
| `GET people/{id}` | One Person |
| `GET people/{id}/assets?page=` | `{"items":[asset records],"more":bool}`, 200 a page, newest first as in the timeline |
| `PATCH people/{id}` | `name` (trimmed, up to 100), `hidden`, `cover` (a face of theirs) |
| `POST people/{id}/join` `{"from"}` | `from` disappears into `{id}`. Keeps `{id}`'s name, or takes the other's if it has none |
| `POST people/{id}/not` `{"assets":[…]}` | Takes them out of these photos and remembers it |
| `GET assets/{id}/faces` | `{"items":[{"id","box","person":{"id","name"} or null}]}` |
| `PUT faces/{id}/person` | `{"person"}` moves it; `{"name"}` makes a new person; `{"person":null}` means not this person |
| `GET people/questions` | Up to 20: `{"face":{id,box,asset} or null,"person":Person,"other":Person or null}` |
| `POST people/questions` | `{"face" or "other","person","same":bool}`; yes joins or moves, no is remembered |

- [x] Tests: every row, with a second account getting 404 on each; a No survives a join and a restart; joining somebody with themselves is 400; moving the last face removes the empty person; the cover falls back when its photo is deleted; a question whose person is gone answers 404 and is not offered again; no answer contains a vector.

### Task 4: The package finds and reads faces
**Files:** create `app/packages/nenapu_ai/lib/src/{face_geometry,face_models,face_reader}.dart` and tests, `scripts/ai/make_face_reference.py`; modify `model_catalog.dart`, `nenapu_ai.dart`.

**Produces**
```dart
class FoundFace { final Rect4 box; final int pixels; final double score; final Float32List vector; }
typedef Rect4 = ({double left, double top, double width, double height}); // fractions
abstract class FaceReader { Future<List<FoundFace>> read(Uint8List jpeg); Future<void> close(); }
class OnnxFaceReader implements FaceReader { static Future<OnnxFaceReader> load(String yunet, String sface); }
// ModelCatalog.faceFinder, ModelCatalog.faceReader, ModelCatalog.faceModelId
```
**Finding.** Turn the picture upright, scale its long edge to 960 (never up), pad right and bottom to multiples of 32. Input `input`: NCHW float32, blue-green-red, 0 to 255. For stride `s` in 8, 16, 32, cell column `c`, row `r`, index `r * (width / s) + c`: score = `sqrt(clamp01(cls) * clamp01(obj))`; centre = `((c + b0) * s, (r + b1) * s)`; size = `(exp(b2) * s, exp(b3) * s)`; point `i` = `((k[2i] + c) * s, (k[2i+1] + r) * s)`. Keep scores from 0.7; drop overlaps above 0.3, best first; keep faces at least 18 pixels wide in the 1440 copy, and the 100 best.

**Reading.** From the 1440 copy: the best-fitting turn, scale and shift (least squares, no mirroring) that takes the five points, in YuNet's order, to (38.2946, 51.6963), (73.5318, 51.5014), (56.0252, 71.7366), (41.5493, 92.3655), (70.7299, 92.2041) in a 112 square, bilinear. Input `data`: NCHW float32, red-green-blue, 0 to 255. Output `fc1`, scaled to length 1. Decoding and geometry run off the main thread.

- [x] Tests, against values the script writes with Python and OpenCV: decoding fixed outputs gives the reference boxes and points within 0.5 pixel; the fitted transform within 0.001; the 112 square within 2 levels on average. Boxes at the picture's edge stay within 0 to 1. A sideways camera photo gives upright boxes. 60 faces all come back. Not a picture throws `NotAPicture`. Test pictures must be ones the repository may contain (public domain; note the source).
- [ ] The models themselves are checked on the phone in Task 8 (likeness to the reference vector 0.98 or more).

### Task 5: The app scans for faces
**Files:** create `app/lib/src/people/{face_scanner,people_controller,people_card}.dart` and `app/lib/src/indexing/pending_photos.dart`; modify `indexing/{indexer,index_source,index_controller,index_platform*}.dart`, `home_shell.dart`; tests beside the existing ones.

**Consumes:** Tasks 2 and 4. **Produces**
- `PendingPhotos`: the paging loop now inside `Indexer.run`, moved out unchanged in behaviour and used by both; its filter is given to it. The existing indexer tests stay as they are and pass.
- `DefaultIndexSource(longEdge: 448)`; 1440 uses the phone's rendition or the server's whole preview.
- `FaceScanner.run()`; filter `owner = me && kind = "photo" && face_state != "done"`.
- `peopleEnabledProvider` (key `people.enabled`, off), `faceScanProvider` with the same phases as `IndexPhase`. Scanning waits while the search index is preparing or running.
- `ScanController`: what decides when photos may be gone through, moved out of `IndexController` and shared by both.
- The "Group people" switch (`PeopleCard`; put into Settings in Task 6, together with the page that shows its results) with the texts of design section 6; off offers Keep, Delete all and Cancel.

- [x] Tests: a photo on the phone needs no download; without Wi-Fi, server-only photos wait; a photo with no faces is sent and not read again; an unreadable one is skipped and the run goes on; nothing is sent after the switch goes off, also for the photo in hand; Delete all stops the scan first, then deletes; the two never run together; an older server (404) turns the switch into "Update your server to use this"; not shown in a browser.

### Task 6: People and a person's page
**Files:** create `app/lib/src/people/{person,people_repository,people_screen,person_screen,face_picture}.dart`; modify `settings_screen.dart` and `search_settings_screen.dart` (the switch), `router.dart` (`/people`, `/people/:id`), `home_shell.dart`, `home_frame.dart`; `nenapu_ui`: a round picture with name and count.

**Consumes:** Task 3's routes. **Produces:** `Person`, `PeopleRepository` (one method per route), `peopleOfferedProvider` (somebody exists, hidden included, or the switch is on), `FacePicture({required Asset asset, required Rect4 box, required double size})`.

`FacePicture` cuts a square 1.6 times the face from the 448 copy, or from the preview when the face is under 64 pixels wide in the 448 one.

- [x] People is the section after Favorites, index 3. Tests: order and labels; hidden people only with "Show hidden"; empty and scanning texts; the grid, viewer swiping and selecting work as in Favorites; rename to an existing name offers to join; join asks first and names both; a person who disappeared leads back to People with a notice; the address `/people/:id` survives a refresh; not offered on an older server; layouts at 390, 900 and 1360 wide and at 200% text, light and dark.

### Task 7: Corrections in the app
**Files:** create `app/lib/src/people/{question_card,photo_people,person_picker}.dart`; modify `person_screen.dart`, `viewer/viewer_screen.dart`.

**Consumes:** Tasks 3 and 6.
- [x] Tests: "Not Amma" on several photos removes them at once and puts them back with a notice when saving fails; the question card shows the next one after an answer, and goes away after the last; details list the people and follow the photo when swiping; naming, moving and "not this person" from details show on the People page without a reload; details without faces, on videos and on older servers look as they do today.

### Task 8: Whole check and documents
- [x] `scripts/ai/e2e_people.py` against a real binary with the real models, on public domain photos: people found, a correction, a restart, deleting everything.
- [x] Web gallery in Chrome with outside network blocked: People, a person, corrections.
- [ ] One APK by hand. Santosh checks on his phone: the reference vector, time per photo, heat over 500 photos, the groups, one correction of each kind. The app's test report (#175) measures the first four.
- [x] Update `docs/design.md` (sections 4 to 8), `docs/status.md`, `README.md`, and the Project's copies.

## Order

Task 1 first. Tasks 2 and 4 can follow side by side; 3 needs 2, 5 needs 2 and 4, 6 needs 3, 7 needs 6, 8 needs all.
