package people_test

import (
	"fmt"
	"slices"
	"testing"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/testutil"
)

// known shows somebody in three photos, and returns them and the photos.
func (s *server) known(owner *core.Record, somebody int, name string) (string, []*core.Record) {
	s.t.Helper()
	var photos []*core.Record
	for range 3 {
		photos = append(photos, s.seen(owner, at(somebody, 1)))
	}
	id := s.personIn(photos[0])
	if id == "" {
		s.t.Fatal("nobody was made")
	}
	if name != "" {
		s.must(owner, "PATCH", "nenapu/people/"+id, map[string]any{"name": name})
	}
	return id, photos
}

func (s *server) faceIn(photo *core.Record) string {
	s.t.Helper()
	r, err := s.app.FindFirstRecordByFilter("faces", "asset = {:a}", dbx.Params{"a": photo.Id})
	if err != nil {
		s.t.Fatal(err)
	}
	return r.Id
}

func (s *server) names(owner *core.Record, query string) (names []string) {
	s.t.Helper()
	for _, item := range s.must(owner, "GET", "nenapu/people"+query, nil)["items"].([]any) {
		p := item.(map[string]any)
		names = append(names, fmt.Sprintf("%s:%v", p["name"], p["photos"]))
	}
	return names
}

func (s *server) questions(owner *core.Record) []any {
	s.t.Helper()
	return s.must(owner, "GET", "nenapu/people/questions", nil)["items"].([]any)
}

func TestTheList(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	if got := s.names(a, ""); len(got) != 0 {
		t.Fatal(got)
	}
	s.known(a, 0, " Amma ")
	unnamed, _ := s.known(a, 1, "")
	s.seen(a, at(1, 1))
	ravi, _ := s.known(a, 2, "Ravi")
	s.seen(a, at(2, 1))
	hidden, _ := s.known(a, 3, "")
	s.must(a, "PATCH", "nenapu/people/"+hidden, map[string]any{"hidden": true})

	if got := s.names(a, ""); !slices.Equal(got, []string{"Ravi:4", "Amma:3", ":4"}) {
		t.Fatal(got)
	}
	if got := s.names(a, "?hidden=1"); !slices.Equal(got, []string{"Ravi:4", "Amma:3", ":4", ":3"}) {
		t.Fatal(got)
	}
	one := s.must(a, "GET", "nenapu/people/"+unnamed, nil)
	if one["id"] != unnamed || one["photos"] != 4.0 || one["hidden"] != false {
		t.Fatal(one)
	}
	cover := one["cover"].(map[string]any)
	if cover["asset"].(map[string]any)["sha256"] == nil || len(cover["box"].([]any)) != 4 || cover["face"] == "" {
		t.Fatal(cover)
	}
	if code, _ := s.call(a, "PATCH", "nenapu/people/"+ravi, map[string]any{"name": string(make([]byte, 101))}); code != 400 {
		t.Fatalf("a long name: %d", code)
	}
}

func TestCover(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	amma, photos := s.known(a, 0, "Amma")
	big := at(0, 1)
	big["pixels"] = 400
	largest := s.seen(a, big)
	// Larger, but hard to make out, or not what she usually looks like.
	blurry, side := at(0, 1), at(0, 0.7)
	blurry["pixels"], blurry["score"], side["pixels"] = 900, 0.81, 900
	s.seen(a, blurry)
	s.seen(a, side)
	cover := func() any {
		return s.must(a, "GET", "nenapu/people/"+amma, nil)["cover"].(map[string]any)["face"]
	}
	if cover() != s.faceIn(largest) {
		t.Fatal("not the largest clear one")
	}
	chosen := s.faceIn(photos[1])
	s.must(a, "PATCH", "nenapu/people/"+amma, map[string]any{"cover": chosen})
	if cover() != chosen {
		t.Fatal("not the chosen one")
	}
	for _, p := range s.must(a, "GET", "nenapu/people", nil)["items"].([]any) {
		if got := p.(map[string]any)["cover"].(map[string]any)["face"]; got != chosen {
			t.Fatal("the list has another cover", got)
		}
	}
	_, others := s.known(a, 1, "")
	if code, _ := s.call(a, "PATCH", "nenapu/people/"+amma, map[string]any{"cover": s.faceIn(others[0])}); code != 404 {
		t.Fatalf("somebody else's face: %d", code)
	}
	if err := s.app.Delete(photos[1]); err != nil {
		t.Fatal(err)
	}
	if cover() != s.faceIn(largest) {
		t.Fatal("no cover after its photo was deleted")
	}
}

func TestPhotosOfAPerson(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	amma, photos := s.known(a, 0, "")
	old := s.asset(a, "photo", "1999-01-01 00:00:00.000Z")
	s.must(a, "POST", "nenapu/faces", faces(old, at(0, 1)))
	got := s.must(a, "GET", "nenapu/people/"+amma+"/assets", nil)
	var ids []string
	for _, item := range got["items"].([]any) {
		ids = append(ids, item.(map[string]any)["id"].(string))
	}
	if !slices.Equal(ids, []string{photos[2].Id, photos[1].Id, photos[0].Id, old.Id}) || got["more"] != false {
		t.Fatal(ids, got["more"])
	}
	// Where they are, without anybody else in the same photos.
	both := s.seen(a, at(0, 1), at(1, 1))
	places := map[string]string{}
	for _, item := range s.must(a, "GET", "nenapu/people/"+amma+"/assets", nil)["faces"].([]any) {
		f := item.(map[string]any)
		if len(f["box"].([]any)) != 4 || f["vector"] != nil {
			t.Fatal(f)
		}
		places[f["asset"].(string)] += f["id"].(string)
	}
	if len(places) != 5 || len(places[both.Id]) != 15 || places[old.Id] != s.faceIn(old) {
		t.Fatal(places)
	}
	if got := s.must(a, "GET", "nenapu/people/"+amma+"/assets?page=2", nil); len(got["items"].([]any)) != 0 || len(got["faces"].([]any)) != 0 {
		t.Fatal(got)
	}
	if code, _ := s.call(a, "GET", "nenapu/people/"+amma+"/assets?page=0", nil); code != 400 {
		t.Fatal(code)
	}
}

func TestJoining(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	amma, _ := s.known(a, 0, "Amma")
	other, _ := s.known(a, 1, "")
	if got := s.must(a, "POST", "nenapu/people/"+other+"/join", map[string]string{"from": amma}); got["name"] != "Amma" || got["photos"] != 6.0 {
		t.Fatal(got)
	}
	if got := s.names(a, "?hidden=1"); !slices.Equal(got, []string{"Amma:6"}) {
		t.Fatal(got)
	}
	if code, _ := s.call(a, "POST", "nenapu/people/"+other+"/join", map[string]string{"from": other}); code != 400 {
		t.Fatalf("with themselves: %d", code)
	}
	akka, _ := s.known(a, 2, "Akka")
	if got := s.must(a, "POST", "nenapu/people/"+other+"/join", map[string]string{"from": akka}); got["name"] != "Amma" {
		t.Fatal(got)
	}
}

func TestNotThisPersonSurvives(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	amma, photos := s.known(a, 0, "Amma")
	wrong := s.seen(a, at(0, 0.7))
	s.must(a, "POST", "nenapu/people/"+amma+"/not", map[string]any{"assets": []string{wrong.Id}})
	if s.personIn(wrong) != "" {
		t.Fatal("still there")
	}
	// Joined into somebody else, and after a restart, it holds.
	target, _ := s.known(a, 1, "")
	s.must(a, "POST", "nenapu/people/"+target+"/join", map[string]string{"from": amma})
	s = s.again()
	for range 3 {
		s.seen(a, at(0, 0.8))
	}
	if s.personIn(wrong) == target {
		t.Fatal("came back")
	}
	for _, q := range s.questions(a) {
		if f, _ := q.(map[string]any)["face"].(map[string]any); f != nil && f["id"] == s.faceIn(wrong) {
			t.Fatal("asked again")
		}
	}
	// Taking out the last of somebody removes them.
	all := []string{}
	for _, item := range s.must(a, "GET", "nenapu/people/"+target+"/assets", nil)["items"].([]any) {
		all = append(all, item.(map[string]any)["id"].(string))
	}
	s.must(a, "POST", "nenapu/people/"+target+"/not", map[string]any{"assets": all})
	if code, _ := s.call(a, "GET", "nenapu/people/"+target, nil); code != 404 {
		t.Fatalf("still listed: %d", code)
	}
	_ = photos
}

func TestFacesOfAPhoto(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	amma, _ := s.known(a, 0, "Amma")
	p := s.seen(a, at(0, 1), at(1, 1))
	items := s.must(a, "GET", "nenapu/assets/"+p.Id+"/faces", nil)["items"].([]any)
	if len(items) != 2 {
		t.Fatal(items)
	}
	var stranger string
	for _, item := range items {
		f := item.(map[string]any)
		if f["person"] == nil {
			stranger = f["id"].(string)
		} else if got := f["person"].(map[string]any); got["id"] != amma || got["name"] != "Amma" {
			t.Fatal(got)
		}
	}
	// A new name for the stranger, then the wrong one, then nobody.
	made := s.must(a, "PUT", "nenapu/faces/"+stranger+"/person", map[string]any{"name": "Ravi"})["person"].(map[string]any)
	if made["name"] != "Ravi" || made["id"] == "" {
		t.Fatal(made)
	}
	if got := s.must(a, "PUT", "nenapu/faces/"+stranger+"/person", map[string]any{"person": amma}); got["person"].(map[string]any)["id"] != amma {
		t.Fatal(got)
	}
	if got := s.names(a, ""); !slices.Equal(got, []string{"Amma:4"}) {
		t.Fatalf("Ravi has no photos left: %v", got)
	}
	if got := s.must(a, "PUT", "nenapu/faces/"+stranger+"/person", map[string]any{"person": nil}); got["person"] != nil {
		t.Fatal(got)
	}
	for _, body := range []map[string]any{{}, {"name": "  "}} {
		if code, _ := s.call(a, "PUT", "nenapu/faces/"+stranger+"/person", body); code != 400 {
			t.Errorf("%v: %d", body, code)
		}
	}
}

func TestQuestions(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	amma, _ := s.known(a, 0, "Amma")
	unsure := s.seen(a, at(0, 0.55))
	q := s.questions(a)
	if len(q) != 1 {
		t.Fatal(q)
	}
	first := q[0].(map[string]any)
	if first["person"].(map[string]any)["id"] != amma || first["other"] != nil || first["face"].(map[string]any)["asset"].(map[string]any)["id"] != unsure.Id {
		t.Fatal(first)
	}
	s.must(a, "POST", "nenapu/people/questions", map[string]any{"face": s.faceIn(unsure), "person": amma, "same": true})
	if s.personIn(unsure) != amma || len(s.questions(a)) != 0 {
		t.Fatal("yes was not kept")
	}
	akka, _ := s.known(a, 1, "Akka")
	no := s.seen(a, at(1, 0.55))
	s.must(a, "POST", "nenapu/people/questions", map[string]any{"face": s.faceIn(no), "person": akka, "same": false})
	if s.personIn(no) != "" || len(s.questions(a)) != 0 || len(s.again().questions(a)) != 0 {
		t.Fatal("no was not kept")
	}
	if code, _ := s.call(a, "POST", "nenapu/people/questions", map[string]any{"person": amma, "same": true}); code != 400 {
		t.Fatal(code)
	}
}

// Plainly different people were asked about when the bar was lower.
func TestUnlikelyIsNotAsked(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	s.known(a, 0, "Amma")
	for range 3 {
		s.seen(a, at(0, 0.49))
	}
	s.known(a, 1, "Akka")
	s.seen(a, at(1, 0.49))
	if q := s.questions(a); len(q) != 0 {
		t.Fatal(q)
	}
}

func TestQuestionsAboutTwoPeople(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	amma, _ := s.known(a, 0, "Amma")
	var p *core.Record
	for range 3 {
		p = s.seen(a, at(0, 0.55))
	}
	two := s.personIn(p)
	if two == "" || two == amma {
		t.Fatal("expected a second group")
	}
	q := s.questions(a)
	if len(q) != 1 || q[0].(map[string]any)["other"].(map[string]any)["id"] != two {
		t.Fatal(q)
	}
	answer := map[string]any{"other": two, "person": amma, "same": false}
	s.must(a, "POST", "nenapu/people/questions", answer)
	// Answering twice is not an error.
	s.must(a, "POST", "nenapu/people/questions", answer)
	if len(s.questions(a)) != 0 || len(s.again().questions(a)) != 0 {
		t.Fatal("asked again")
	}
	answer["same"] = true
	s.must(a, "POST", "nenapu/people/questions", answer)
	if got := s.names(a, ""); !slices.Equal(got, []string{"Amma:6"}) {
		t.Fatal(got)
	}
	if code, _ := s.call(a, "POST", "nenapu/people/questions", answer); code != 404 {
		t.Fatalf("somebody who is gone: %d", code)
	}
}

func TestNobodyElsesPeople(t *testing.T) {
	s := start(t)
	a, b := testutil.CreateUser(t, s.app, "a@example.com"), testutil.CreateUser(t, s.app, "b@example.com")
	amma, photos := s.known(a, 0, "Amma")
	mine, myPhotos := s.known(b, 0, "Mine")
	face := s.faceIn(photos[0])
	for _, c := range []struct {
		method, path string
		body         any
	}{
		{"GET", "people/" + amma, nil},
		{"GET", "people/" + amma + "/assets", nil},
		{"PATCH", "people/" + amma, map[string]any{"name": "x"}},
		{"PATCH", "people/" + mine, map[string]any{"cover": face}},
		{"POST", "people/" + amma + "/join", map[string]any{"from": mine}},
		{"POST", "people/" + mine + "/join", map[string]any{"from": amma}},
		{"POST", "people/" + amma + "/not", map[string]any{"assets": []string{photos[0].Id}}},
		{"GET", "assets/" + photos[0].Id + "/faces", nil},
		{"PUT", "faces/" + face + "/person", map[string]any{"person": mine}},
		{"PUT", "faces/" + s.faceIn(myPhotos[0]) + "/person", map[string]any{"person": amma}},
		{"POST", "people/questions", map[string]any{"face": face, "person": mine, "same": true}},
		{"POST", "people/questions", map[string]any{"other": amma, "person": mine, "same": false}},
	} {
		if code, answer := s.call(b, c.method, "nenapu/"+c.path, c.body); code != 404 {
			t.Errorf("%s %s: %d %v", c.method, c.path, code, answer)
		}
		if code, _ := s.call(nil, c.method, "nenapu/"+c.path, c.body); code != 401 {
			t.Errorf("a guest, %s %s: %d", c.method, c.path, code)
		}
	}
	if got := s.names(a, ""); !slices.Equal(got, []string{"Amma:3"}) {
		t.Fatal(got)
	}
	if got := s.names(b, ""); !slices.Equal(got, []string{"Mine:3"}) {
		t.Fatal(got)
	}
	// Photos of others in the list are left alone.
	s.must(b, "POST", "nenapu/people/"+mine+"/not", map[string]any{"assets": []string{photos[0].Id}})
	if s.personIn(photos[0]) != amma {
		t.Fatal("changed somebody else's photo")
	}
}

func TestTakenOutTogetherIsNotAskedAbout(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	amma, _ := s.known(a, 0, "Amma")
	var sister []string
	for range 3 {
		sister = append(sister, s.seen(a, at(0, 0.8)).Id)
	}
	s.must(a, "POST", "nenapu/people/"+amma+"/not", map[string]any{"assets": sister})
	if s.count("people") != 2 {
		t.Fatalf("%d people, want Amma and her sister", s.count("people"))
	}
	if q := s.questions(a); len(q) != 0 {
		t.Fatalf("asked what was just answered: %v", q)
	}
	if q := s.again().questions(a); len(q) != 0 {
		t.Fatalf("asked again after a restart: %v", q)
	}
}
