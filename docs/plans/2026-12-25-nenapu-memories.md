# Nenapu Memories Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Cards above the timeline bring back good photos from earlier years, trips, and people.

**Architecture:** A Go package `server/internal/memories` works everything out when asked, from dates, places, favorites, faces and stored vectors. Choosing is a package of its own without a database (`internal/memories/pick`), so the trial can use it. The app gets `lib/src/memories/`; the card is a widget in `nenapu_ui`.

**Tech stack:** as today; no new dependency, no new model.

**Spec:** [2026-12-25-nenapu-memories-design.md](2026-12-25-nenapu-memories-design.md)

## Global constraints

- Starts after Trash (#107). One issue, one branch and one pull request per task, merged after CI passes. Tests first.
- Values: 3 photos for a day; 3 days either side; 12 photos in a card, 30 in a trip; 8 cards in the row; home cell about 10 km; trip over 50 km, 2 days, 10 photos, 1 day's gap; 20 located days for a home; 3 years for a person.
- `date` is `YYYY-MM-DD`; `offset` is minutes from UTC, -840 to 840, as in `timeline/months`.
- Only assets with a `taken_at` count.
- Every route needs a signed-in user and sees only that user's photos.
- The web build must compile. An app on an older server shows no row.

## Review focus

1. A card is sent away, and its days come back inside a trip, or the next year. (Task 1, again in 4 and 5)
2. The app is open over midnight: the row is yesterday's until the timeline is refreshed or the app comes back. (Task 2)
3. The photo open from a card is deleted; the last photo of a card is deleted. (Task 2)
4. Somebody moved house: the old city must not turn into one trip of three years. (Task 4)
5. A flight over the date line, and photos with a location of exactly 0, 0, which means none. (Task 4)

## Tasks

### Task 1: Server: on this day, and sending away
**Files:** create `server/migrations/0NN_hidden_memories.go` (next free number), `server/internal/memories/{memories,days,hidden}.go` and tests; modify `internal/app/app.go`.

**Produces**
- `GET /api/nenapu/memories?date&offset` → `{"items":[Card]}`; `Card` = `{"kind":"day"|"week"|"trip"|"person", "from":"YYYY-MM-DD", "to":…, "person":{"id","name"} or null, "total":n, "cover":assetId, "assets":[record]}`, assets oldest first.
- `POST /api/nenapu/memories/hidden` `{"from","to"}` or `{"person"}` → `{"id"}`; `DELETE …/hidden/{id}` brings one back; `DELETE …/hidden` all of them.
- Until Task 3: of photos within 10 seconds of each other one is kept, a favorite first; then up to 12, spread evenly.

- [ ] Tests: three photos on the date two years ago make a card, two do not unless the week has more, and then `kind` is `week`; this year's photos make none; 29 February; `offset` moves a photo at 23:30 to the right day; a photo without `taken_at` is never in one; a video is not the cover unless there is nothing else; hidden days stay away in the next year and after a restart, and come back with either `DELETE`; a hidden person's photos are left out; 400 for a bad date, offset or range; another account sees nothing and cannot bring back; removing the account removes its rows; the collection cannot be read through PocketBase's own routes.
- [ ] Benchmark with 100,000 photos: at most 300 ms on the build machine.

### Task 2: App: the row
**Files:** create `app/lib/src/memories/{memory,memories_repository,memories,memory_row}.dart`, `app/packages/nenapu_ui/lib/src/memory_card.dart`; modify `library/timeline_screen.dart`.

**Consumes:** Task 1. **Produces:** `Memory`, `memoryTitle(Memory, DateTime today)`, `memoriesProvider`, `MemoryRow`, `MemoryCard({picture, title, detail, onTap, onHide})`.

- [ ] Tests: titles ("1 year ago", "2 years ago", "This week, 2 years ago"); the timeline shows before the answer is there, and photos do not move when the person has scrolled; no row without cards, on an older server, on an error, or in Months and Years; a tap opens the viewer and swiping stays in the card; "Don't show this again" removes it at once, Undo brings it back, a failure puts it back with a notice; deleting a card's last photo removes the card; refreshed when the app comes back on another day; labels; layouts at 390, 900 and 1360 wide and at 200% text, light and dark.

### Task 3: Good photos, tried on real ones
**Files:** create `server/internal/memories/pick/{pick,pick_test}.go`, `server/cmd/trymemories/main.go`, `scripts/ai/make_memory_phrases.py`, `server/internal/memories/pick/phrases.json`; modify `memories.go`.

**Produces**
```go
type Photo struct {
	ID string; At time.Time; Video, Favorite, Named bool
	Face   float64   // the best face's score, 0 without a clear one
	Vector []float32 // nil when not in the search index
}
type Limits struct { Same, NotPhoto float32 }
var DefaultLimits Limits // from the trial
func Pick(photos []Photo, n int, l Limits) (chosen []string, cover string)
```
`phrases.json` holds the vectors of a few phrases for screenshots and documents, and a few for ordinary photos; a photo is left out when it is closer to the first by `NotPhoto`. **As built:** it is a command of the server itself, `./nenapu try-memories PAGE.html`, so that nothing else has to be installed; `Pick` takes and gives `Photo`s, and `pick.Tried` has the three settings. `trymemories DATA_DIR PAGE.html` only reads a copy of a server's data and writes one local page: for 20 days, what is chosen at three settings, what was left out, and why.

- [ ] Tests, with made vectors: repeats collapse to the favorite, else the named one, else the clearest face; a favorite is never left out as a screenshot; without vectors the time rule holds; the choice covers the whole time span; the same input gives the same choice.
- [ ] Santosh runs `trymemories` and says which setting is right. Put the values in `DefaultLimits` and the numbers in the design. **If no setting gives good cards,** stop and discuss before Tasks 4 and 5.

### Task 4: Trips, and the Highlights page
**Files:** create `server/internal/memories/trips.go`, `app/lib/src/memories/highlights_screen.dart`; modify `memories.go`, `router.dart`, `home_frame.dart`, `memory_row.dart`.

**Consumes:** Tasks 1 to 3. **Produces:** `trip` cards; `all=1` (trips, newest first); route `/highlights`; "See all" beside the row; "Show hidden memories again".

- [ ] First count how many of Santosh's photos have a location (`trymemories` prints it). Under 200: postpone this task and tell him.
- [ ] Tests: a weekend 100 km away; 30 km away is none; one day without photos in between; two days without end it; photos without a location between two located ones belong; moving house gives no trip and a new home; fewer than 20 located days gives none; 0, 0 counts as no location; both sides of the date line; the row shows it only in its week in later years; days sent away are left out, and a trip that falls under 10 photos disappears. App: the side bar item only with cards; layouts as in Task 2.

### Task 5: A person through the years
**As built:** before Task 4, which waits for more photos with a location (39 of 848 on 2026-12-26). So the card is in the row only; the Highlights page still comes with trips.

**Files:** create `server/internal/memories/persons.go`; modify `memories.go`, `highlights_screen.dart`.

- [x] Tests: photos in 3 years make a card, in 2 none; unnamed and hidden people have none; two of each year, oldest first; the row takes turns by date and is the same all day; "Don't show this again" keeps the person away; joining two people keeps that, and removing the person removes the row; without "Group people" there are none and nothing fails.

### Task 6: Whole check and documents
- [x] A built binary and the web gallery in Chrome, outside network blocked: the row, a card, sending away and Undo. Highlights comes with trips.
- [ ] Santosh checks on his phone: which cards are good, which are not, and that the timeline opens as fast as before.
- [ ] Update `docs/design.md` (sections 5, 6 and 8: no `memories` collection), `docs/status.md`, and the Project's copies.

## Order

1, 2, 3, then 4 and 5 in either order, then 6. The app is usable after each.
