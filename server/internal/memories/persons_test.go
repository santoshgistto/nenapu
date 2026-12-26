package memories_test

import (
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/security"

	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/testutil"
	"nenapu/server/internal/vectors"
)

func (s *server) insert(table string, row dbx.Params) {
	s.t.Helper()
	if _, err := s.app.DB().Insert(table, row).Execute(); err != nil {
		s.t.Fatal(err)
	}
}

func randomID() string {
	return security.RandomStringWithAlphabet(15, "abcdefghijklmnopqrstuvwxyz0123456789")
}

// person makes somebody of owner's, who is in these photos. An id begins
// with order, which people take their turns by.
func (s *server) person(owner *core.Record, order, name string, photos ...string) string {
	s.t.Helper()
	space, err := s.app.FindFirstRecordByFilter("spaces", "owner = {:o}", dbx.Params{"o": owner.Id})
	if err != nil {
		s.t.Fatal(err)
	}
	id := order + randomID()[len(order):]
	s.insert("people", dbx.Params{"id": id, "space": space.Id, "name": name, "hidden": false})
	s.face(id, 0.9, photos...)
	return id
}

func (s *server) face(person string, score float64, photos ...string) {
	s.t.Helper()
	for _, p := range photos {
		s.insert("faces", dbx.Params{"id": randomID(), "asset": p, "person": person, "box": "[0,0,1,1]", "pixels": 200, "score": score})
	}
}

// yearly is a time in each of these years, away from the day asked for.
func yearly(years ...int) []string {
	var all []string
	for _, y := range years {
		all = append(all, fmt.Sprintf("%d-03-05 12:00:00", y))
	}
	return all
}

func (s *server) names(date string) string {
	s.t.Helper()
	var names []string
	for _, c := range s.cards(s.a, date, 0) {
		if p, ok := c["person"].(map[string]any); ok {
			names = append(names, p["name"].(string))
		}
	}
	return strings.Join(names, " ")
}

func TestAPersonThroughTheYears(t *testing.T) {
	s := start(t)
	photos := s.add(s.a, "2020-03-05 12:00:00", "2020-04-05 12:00:00", "2020-08-05 12:00:00", "2022-03-05 12:00:00", "2026-12-25 08:00:00")
	amma := s.person(s.a, "a", "Amma", photos...)
	// A clearer one of the first half of 2020. Somebody else's face in the
	// other does not count.
	s.face(amma, 0.99, photos[1])
	s.person(s.a, "b", "", photos[0])

	cards := s.cards(s.a, "2026-12-25", 0)
	if said(cards) != "person 2020-04-05..2026-12-25 4/5" {
		t.Fatal(said(cards))
	}
	if who := cards[0]["person"].(map[string]any); who["id"] != amma || who["name"] != "Amma" {
		t.Error(who)
	}
	if got := photosIn(cards[0]); !slices.Equal(got, []string{photos[1], photos[2], photos[3], photos[4]}) {
		t.Error(got, photos)
	}
	if cards[0]["cover"] != photos[1] {
		t.Error("cover")
	}
	// Seen on a day before the last photo.
	s.expect("2026-12-24", "")

	// Not for somebody else, and after the days.
	s.add(s.a, day("2024-12-25")...)
	s.expect("2026-12-25", "day 2024-12-25..2024-12-25 3/3, person 2020-04-05..2026-12-25 4/5")
	if got := s.cards(testutil.CreateUser(t, s.app, "b@example.com"), "2026-12-25", 0); len(got) != 0 {
		t.Error(said(got))
	}
}

func TestWhoHasNoCard(t *testing.T) {
	s := start(t)
	old := yearly(2020, 2021, 2022)
	s.person(s.a, "a", "Two years", s.add(s.a, yearly(2020, 2021, 2021)...)...)
	s.person(s.a, "b", "", s.add(s.a, old...)...)
	hidden := s.person(s.a, "c", "Hidden", s.add(s.a, old...)...)
	if _, err := s.app.DB().Update("people", dbx.Params{"hidden": true}, dbx.HashExp{"id": hidden}).Execute(); err != nil {
		t.Fatal(err)
	}
	s.person(s.a, "d", "Trash", s.add(s.a, old[0], old[1], old[2]+",trash")...)
	s.person(s.a, "e", "Guess", s.add(s.a, old[0], old[1], old[2]+",from added")...)
	s.person(s.a, "f", "Undated", s.add(s.a, old[0], old[1], "")...)
	together := s.add(s.a, old...)
	s.person(s.a, "g", "With somebody hidden", together...)
	s.face(hidden, 0.9, together[1])
	s.expect("2026-12-25", "")
}

func TestPeopleTakeTurns(t *testing.T) {
	s := start(t)
	for i, name := range []string{"Amma", "Appa", "Ravi"} {
		s.person(s.a, fmt.Sprint(i), name, s.add(s.a, yearly(2020, 2021, 2022)...)...)
	}
	var seen []string
	for d := 20; d < 26; d++ {
		date := fmt.Sprintf("2026-12-%d", d)
		seen = append(seen, s.names(date))
		if s.names(date) != seen[len(seen)-1] {
			t.Error("not the same all day")
		}
	}
	first := slices.Clone(seen[:3])
	slices.Sort(first)
	if !slices.Equal(first, []string{"Amma", "Appa", "Ravi"}) || !slices.Equal(seen[:3], seen[3:]) {
		t.Error(seen)
	}
}

func TestAPersonHasAPlaceInAFullRow(t *testing.T) {
	s := start(t)
	for year := 2010; year < 2026; year++ {
		s.add(s.a, day(fmt.Sprintf("%d-12-25", year))...)
	}
	s.person(s.a, "a", "Amma", s.add(s.a, yearly(2020, 2021, 2022)...)...)
	cards := s.cards(s.a, "2026-12-25", 0)
	if len(cards) != 8 || cards[7]["kind"] != "person" || cards[6]["from"] != "2019-12-25" {
		t.Fatal(said(cards))
	}
}

func TestAPersonSentAway(t *testing.T) {
	s := start(t)
	amma := s.person(s.a, "a", "Amma", s.add(s.a, yearly(2020, 2021, 2022)...)...)
	mother := s.person(s.a, "b", "Mother", s.add(s.a, yearly(2020, 2021, 2022)...)...)
	hide := func(id string) string {
		return s.Must(s.a, "POST", "nenapu/memories/hidden", map[string]any{"person": id})["id"].(string)
	}
	id := hide(amma)
	for _, date := range []string{"2026-12-24", "2026-12-25", "2027-06-01"} {
		if got := s.names(date); got != "Mother" {
			t.Error(date, got)
		}
	}
	s.Must(s.a, "DELETE", "nenapu/memories/hidden/"+id, nil)
	if got := []string{s.names("2026-12-24"), s.names("2026-12-25")}; got[0] == got[1] {
		t.Error("not back", got)
	}

	// The two are one, and that one was not wanted.
	hide(amma)
	s.Must(s.a, "POST", "nenapu/people/"+mother+"/join", map[string]any{"from": amma})
	if got := s.names("2026-12-24") + s.names("2026-12-25"); got != "" {
		t.Error("back after joining", got)
	}
	if n, _ := s.app.CountRecords("hidden_memories"); n != 1 {
		t.Error(n, "are stored")
	}
	s.Must(s.a, "DELETE", "nenapu/faces", nil)
	if n, _ := s.app.CountRecords("hidden_memories"); n != 0 {
		t.Error("left behind", n)
	}
}

func TestDaysSentAwayAreNotInAPersonsCard(t *testing.T) {
	s := start(t)
	photos := s.add(s.a, yearly(2019, 2020, 2021, 2022)...)
	s.person(s.a, "a", "Amma", photos...)
	hide := func(day string) {
		s.Must(s.a, "POST", "nenapu/memories/hidden", map[string]any{"from": day, "to": day})
	}
	hide("2020-03-05")
	cards := s.cards(s.a, "2026-12-25", 0)
	if said(cards) != "person 2019-03-05..2022-03-05 3/3" || slices.Contains(photosIn(cards[0]), photos[1]) {
		t.Fatal(said(cards))
	}
	hide("2021-03-05")
	s.expect("2026-12-25", "")
}

func TestYearsGoByTheClock(t *testing.T) {
	s := start(t)
	// The evening of 31 December 2021 in New York.
	s.person(s.a, "a", "Amma", s.add(s.a, "2020-03-05 12:00:00", "2021-03-05 12:00:00", "2022-01-01 03:00:00")...)
	if got := said(s.cards(s.a, "2026-12-25", -300)); got != "" {
		t.Error(got)
	}
	if got := said(s.cards(s.a, "2026-12-25", 0)); got != "person 2020-03-05..2022-01-01 3/3" {
		t.Error(got)
	}
}

func TestAPersonsRepeatsAreLeftOut(t *testing.T) {
	s := start(t)
	photos := s.add(s.a, append(yearly(2020, 2021, 2022), "2022-03-05 12:20:00")...)
	s.person(s.a, "a", "Amma", photos...)
	// The last shows the same as the one before it.
	for _, p := range photos[2:] {
		v := make([]float32, vectors.Dim)
		v[3] = 1
		s.insert("embeddings", dbx.Params{"id": randomID(), "asset": p, "model_id": embeddings.CurrentModel, "vector": vectors.Encode(v)})
	}
	s.expect("2026-12-25", "person 2020-03-05..2022-03-05 3/4")
}

func BenchmarkPeople(b *testing.B) {
	s := start(b)
	var photos []string
	at := time.Date(2006, 1, 1, 0, 0, 0, 0, time.UTC)
	for range 100_000 {
		photos = append(photos, at.Format(time.DateTime))
		at = at.Add(105 * time.Minute)
	}
	ids := s.add(s.a, photos...)
	vector := strings.Repeat("AACAPwAA", 512)
	err := s.app.RunInTransaction(func(tx core.App) error {
		for i, id := range ids {
			if _, err := tx.DB().Insert("embeddings", dbx.Params{"id": randomID(), "asset": id, "model_id": "siglip2-base-p16-224-v1", "vector": vector}).Execute(); err != nil {
				return err
			}
			if i%2 == 0 {
				if _, err := tx.DB().Insert("faces", dbx.Params{"id": randomID(), "asset": id, "person": fmt.Sprintf("person%09d", i/2%20), "box": "[0,0,1,1]", "pixels": 200, "score": 0.9}).Execute(); err != nil {
					return err
				}
			}
		}
		return nil
	})
	if err != nil {
		b.Fatal(err)
	}
	space, _ := s.app.FindFirstRecordByFilter("spaces", "owner = {:o}", dbx.Params{"o": s.a.Id})
	for i := range 20 {
		s.insert("people", dbx.Params{"id": fmt.Sprintf("person%09d", i), "space": space.Id, "name": fmt.Sprint("P", i), "hidden": false})
	}
	for b.Loop() {
		if s.names("2026-07-01") == "" {
			b.Fatal("nobody")
		}
	}
}
