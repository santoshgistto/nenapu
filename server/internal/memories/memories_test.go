package memories_test

import (
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/security"

	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/testutil"
	"nenapu/server/internal/vectors"
)

type server struct {
	*testutil.Server
	t   testing.TB
	app *tests.TestApp
	a   *core.Record
}

func start(t testing.TB) *server {
	a := testutil.NewTestApp(t)
	t.Cleanup(a.Cleanup)
	return &server{testutil.Serve(t, a), t, a, testutil.CreateUser(t, a, "a@example.com")}
}

// add stores photos of owner, without files, which nothing here reads.
// Each is a time, with more after it: "video", "favorite" or "trash".
func (s *server) add(owner *core.Record, photos ...string) []string {
	s.t.Helper()
	var ids []string
	err := s.app.RunInTransaction(func(tx core.App) error {
		for _, p := range photos {
			id := security.RandomStringWithAlphabet(15, "abcdefghijklmnopqrstuvwxyz0123456789")
			ids = append(ids, id)
			row := dbx.Params{
				"id": id, "owner": owner.Id, "sha256": security.SHA256(id), "kind": "photo", "original": "p.jpg", "preview": "p.jpg",
				"taken_at": "", "trashed_at": "", "favorite": strings.Contains(p, "favorite"),
				"created": "2020-01-01 00:00:00.000Z", "updated": "2020-01-01 00:00:00.000Z",
			}
			if at, _, _ := strings.Cut(p, ","); at != "" {
				row["taken_at"] = at + ".000Z"
			}
			if _, from, ok := strings.Cut(p, "from "); ok {
				row["taken_from"] = from
			}
			if strings.Contains(p, "video") {
				row["kind"] = "video"
			}
			if strings.Contains(p, "trash") {
				row["trashed_at"] = "2026-12-01 00:00:00.000Z"
			}
			if _, err := tx.DB().Insert("assets", row).Execute(); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		s.t.Fatal(err)
	}
	return ids
}

// day is three photos on a day, an hour apart from noon.
func day(d string) []string { return []string{d + " 12:00:00", d + " 13:00:00", d + " 14:00:00"} }

func (s *server) cards(as *core.Record, date string, offset int) []map[string]any {
	s.t.Helper()
	var cards []map[string]any
	for _, c := range s.Must(as, "GET", fmt.Sprintf("nenapu/memories?date=%s&offset=%d", date, offset), nil)["items"].([]any) {
		cards = append(cards, c.(map[string]any))
	}
	return cards
}

// said is "day 2024-12-25..2024-12-25 3/3" for each card.
func said(cards []map[string]any) string {
	var all []string
	for _, c := range cards {
		all = append(all, fmt.Sprintf("%s %s..%s %d/%v", c["kind"], c["from"], c["to"], len(c["assets"].([]any)), c["total"]))
	}
	return strings.Join(all, ", ")
}

func photosIn(c map[string]any) []string {
	var ids []string
	for _, a := range c["assets"].([]any) {
		ids = append(ids, a.(map[string]any)["id"].(string))
	}
	return ids
}

func (s *server) expect(date, want string) {
	s.t.Helper()
	if got := said(s.cards(s.a, date, 0)); got != want {
		s.t.Errorf("%s: %q, not %q", date, got, want)
	}
}

func TestOnThisDay(t *testing.T) {
	s := start(t)
	ids := s.add(s.a, day("2024-12-25")...)
	s.add(s.a, day("2022-12-25")...)
	s.add(s.a, day("2026-12-25")...)
	s.add(s.a, day("2024-11-25")...)
	s.add(s.a, "2023-12-25 12:00:00", "2023-12-25 13:00:00")
	s.add(testutil.CreateUser(t, s.app, "b@example.com"), day("2021-12-25")...)
	s.expect("2026-12-25", "day 2024-12-25..2024-12-25 3/3, day 2022-12-25..2022-12-25 3/3")
	if got := photosIn(s.cards(s.a, "2026-12-25", 0)[0]); !slices.Equal(got, ids) {
		t.Error("not oldest first")
	}

	// The days around fill the third year.
	s.add(s.a, "2023-12-28 23:59:59", "2023-12-29 00:00:00")
	s.expect("2026-12-25", "day 2024-12-25..2024-12-25 3/3, week 2023-12-22..2023-12-28 3/3, day 2022-12-25..2022-12-25 3/3")
}

func TestNothing(t *testing.T) {
	s := start(t)
	s.expect("2026-12-25", "")
	s.add(s.a, "", "", "")
	s.add(s.a, "2024-12-25 12:00:00,trash", "2024-12-25 13:00:00", "2024-12-25 14:00:00")
	// Nor are dates that are only a guess.
	s.add(s.a, "2022-12-25 12:00:00,from file", "2022-12-25 13:00:00,from added", "2022-12-25 14:00:00,from name")
	// One moment is not a day.
	s.add(s.a, "2023-12-25 12:00:00", "2023-12-25 12:00:03", "2023-12-25 12:00:06")
	s.expect("2026-12-25", "")
	s.expect("2020-01-01", "")
}

func TestTheRowIsNotEndless(t *testing.T) {
	s := start(t)
	for year := 2000; year < 2026; year++ {
		s.add(s.a, day(fmt.Sprintf("%d-12-25", year))...)
	}
	cards := s.cards(s.a, "2026-12-25", 0)
	if len(cards) != 8 || cards[0]["from"] != "2025-12-25" {
		t.Fatal(said(cards))
	}
}

func TestTheLastDayOfFebruary(t *testing.T) {
	s := start(t)
	s.add(s.a, day("2023-02-28")...)
	s.add(s.a, day("2024-02-29")...)
	s.expect("2028-02-29", "day 2024-02-29..2024-02-29 3/3, day 2023-02-28..2023-02-28 3/3")
}

func TestTheClock(t *testing.T) {
	s := start(t)
	// Half past eleven in the evening of the 25th in New York.
	s.add(s.a, "2024-12-26 04:30:00", "2024-12-26 04:31:00", "2024-12-26 04:32:00")
	if got := said(s.cards(s.a, "2026-12-25", -300)); got != "day 2024-12-25..2024-12-25 3/3" {
		t.Error(got)
	}
	if got := said(s.cards(s.a, "2026-12-26", -300)); !strings.HasPrefix(got, "week") {
		t.Error(got)
	}
	if got := said(s.cards(s.a, "2026-12-26", 330)); got != "day 2024-12-26..2024-12-26 3/3" {
		t.Error(got)
	}
}

func TestTheCoverIsNoVideo(t *testing.T) {
	s := start(t)
	ids := s.add(s.a, "2024-12-25 12:00:00,video favorite", "2024-12-25 13:00:00,video", "2024-12-25 14:00:00")
	if got := s.cards(s.a, "2026-12-25", 0)[0]["cover"]; got != ids[2] {
		t.Error(got)
	}
}

func TestBadRequests(t *testing.T) {
	s := start(t)
	for _, q := range []string{"", "date=2026-12-25", "date=25.12.2026&offset=0", "date=2026-02-30&offset=0", "date=2026-12-25&offset=841", "date=2026-12-25&offset=x"} {
		if code, _ := s.Call(s.a, "GET", "nenapu/memories?"+q, nil); code != 400 {
			t.Errorf("%q: %d", q, code)
		}
	}
	for _, body := range []map[string]any{
		{}, {"from": "2024-12-25"}, {"from": "2024-12-25", "to": "2024-12-24"}, {"from": "2020-01-01", "to": "2024-12-24"},
		{"from": "2024-12-25", "to": "2024-12-25", "person": "x"}, {"from": "x", "to": "y"},
	} {
		if code, _ := s.Call(s.a, "POST", "nenapu/memories/hidden", body); code != 400 {
			t.Errorf("%v: %d", body, code)
		}
	}
	if code, _ := s.Call(s.a, "POST", "nenapu/memories/hidden", map[string]any{"person": "nobody"}); code != 404 {
		t.Error(code)
	}
	for method, path := range map[string]string{"GET": "?date=2026-12-25&offset=0", "POST": "/hidden", "DELETE": "/hidden"} {
		if code, _ := s.Call(nil, method, "nenapu/memories"+path, nil); code != 401 {
			t.Errorf("a guest, %s: %d", method, code)
		}
	}
}

func TestSendingAway(t *testing.T) {
	s := start(t)
	b := testutil.CreateUser(t, s.app, "b@example.com")
	s.add(s.a, day("2024-12-25")...)
	s.add(s.a, day("2024-12-26")...)
	s.add(b, day("2024-12-25")...)
	hide := func(as *core.Record, from, to string) string {
		return s.Must(as, "POST", "nenapu/memories/hidden", map[string]any{"from": from, "to": to})["id"].(string)
	}
	id := hide(s.a, "2024-12-25", "2024-12-25")
	if again := hide(s.a, "2024-12-25", "2024-12-25"); again != id {
		t.Error("stored twice")
	}
	for _, year := range []string{"2025", "2026", "2027"} {
		// Not even as part of its week.
		s.expect(year+"-12-25", "")
	}
	s.expect("2026-12-26", "day 2024-12-26..2024-12-26 3/3")
	s.expect("2026-12-27", "")
	if got := said(s.cards(b, "2026-12-25", 0)); got == "" {
		t.Error("gone for somebody else")
	}

	if code, _ := s.Call(b, "DELETE", "nenapu/memories/hidden/"+id, nil); code != 404 {
		t.Error("somebody else brought it back", code)
	}
	s.Must(b, "DELETE", "nenapu/memories/hidden", nil)
	s.expect("2026-12-25", "")
	s.Must(s.a, "DELETE", "nenapu/memories/hidden/"+id, nil)
	s.expect("2026-12-25", "day 2024-12-25..2024-12-25 3/3")
	hide(s.a, "2024-12-20", "2024-12-31")
	s.expect("2026-12-26", "")
	if got := s.Must(s.a, "GET", "nenapu/memories/hidden", nil)["count"]; got != 1.0 {
		t.Error("counted", got)
	}
	if got := s.Must(b, "GET", "nenapu/memories/hidden", nil)["count"]; got != 0.0 {
		t.Error("counted for somebody else", got)
	}
	s.Must(s.a, "DELETE", "nenapu/memories/hidden", nil)
	s.expect("2026-12-26", "day 2024-12-26..2024-12-26 3/3")

	hide(s.a, "2024-12-25", "2024-12-25")
	for _, method := range []string{"GET", "POST"} {
		if code, _ := s.Call(s.a, method, "collections/hidden_memories/records", map[string]any{}); code != 403 {
			t.Error("reached directly", method, code)
		}
	}
	if err := s.app.Delete(s.a); err != nil {
		t.Fatal(err)
	}
	if n, _ := s.app.CountRecords("hidden_memories"); n != 0 {
		t.Error("left behind", n)
	}
}

func TestSomebodyHidden(t *testing.T) {
	s := start(t)
	ids := s.add(s.a, append(day("2024-12-25"), "2024-12-25 15:00:00")...)
	space, err := s.app.FindFirstRecordByFilter("spaces", "owner = {:o}", dbx.Params{"o": s.a.Id})
	if err != nil {
		t.Fatal(err)
	}
	insert := func(table string, row dbx.Params) {
		t.Helper()
		if _, err := s.app.DB().Insert(table, row).Execute(); err != nil {
			t.Fatal(err)
		}
	}
	insert("people", dbx.Params{"id": "personpersonper", "space": space.Id, "name": "Ravi", "hidden": true})
	insert("faces", dbx.Params{"id": "facefacefacefac", "asset": ids[1], "person": "personpersonper", "box": "[0,0,1,1]"})
	cards := s.cards(s.a, "2026-12-25", 0)
	if said(cards) != "day 2024-12-25..2024-12-25 3/3" || slices.Contains(photosIn(cards[0]), ids[1]) {
		t.Fatal(said(cards))
	}
	// A person can be sent away, and goes with the person.
	s.Must(s.a, "POST", "nenapu/memories/hidden", map[string]any{"person": "personpersonper"})
	if code, _ := s.Call(testutil.CreateUser(t, s.app, "b@example.com"), "POST", "nenapu/memories/hidden", map[string]any{"person": "personpersonper"}); code != 404 {
		t.Error(code)
	}
	r, err := s.app.FindRecordById("people", "personpersonper")
	if err != nil {
		t.Fatal(err)
	}
	if err := s.app.Delete(r); err != nil {
		t.Fatal(err)
	}
	if n, _ := s.app.CountRecords("hidden_memories"); n != 0 {
		t.Error("left behind", n)
	}
}

func BenchmarkARow(b *testing.B) {
	s := start(b)
	var photos []string
	at := time.Date(2006, 1, 1, 0, 0, 0, 0, time.UTC)
	for range 100_000 {
		photos = append(photos, at.Format(time.DateTime))
		at = at.Add(105 * time.Minute)
	}
	s.add(s.a, photos...)
	for b.Loop() {
		if len(s.cards(s.a, "2026-07-01", 0)) != 8 {
			b.Fatal("not a full row")
		}
	}
}

func TestTheSearchIndexIsUsed(t *testing.T) {
	s := start(t)
	ids := s.add(s.a, append(day("2024-12-25"), "2024-12-25 12:05:00")...)
	axis := func(i int) string {
		v := make([]float32, vectors.Dim)
		v[i] = 1
		return vectors.Encode(v)
	}
	// The last is the first once more, five minutes later.
	for i, a := range []int{0, 1, 2, 0} {
		_, err := s.app.DB().Insert("embeddings", dbx.Params{
			"id": fmt.Sprintf("vectorvector%03d", i), "asset": ids[i], "model_id": embeddings.CurrentModel, "vector": axis(a)}).Execute()
		if err != nil {
			t.Fatal(err)
		}
	}
	s.expect("2026-12-25", "day 2024-12-25..2024-12-25 3/4")

	if _, err := s.app.DB().Update("assets", dbx.Params{"preview": ""}, dbx.HashExp{"id": ids[1]}).Execute(); err != nil {
		t.Fatal(err)
	}
	s.expect("2026-12-25", "")
}
