package people_test

import (
	"bytes"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/app"
	"nenapu/server/internal/people"
	"nenapu/server/internal/testutil"
	"nenapu/server/internal/vectors"
)

// server is a running Nenapu with its routes, for one test.
type server struct {
	t   *testing.T
	app *tests.TestApp
	mux http.Handler
}

func start(t *testing.T) *server {
	t.Helper()
	a := testutil.NewTestApp(t)
	t.Cleanup(a.Cleanup)
	return &server{t, a, mux(t, a)}
}

func mux(t *testing.T, a *tests.TestApp) http.Handler {
	t.Helper()
	r, err := apis.NewRouter(a)
	if err != nil {
		t.Fatal(err)
	}
	se := &core.ServeEvent{App: a, Router: r}
	var h http.Handler
	if err := a.OnServe().Trigger(se, func(e *core.ServeEvent) error {
		h, err = e.Router.BuildMux()
		return err
	}); err != nil {
		t.Fatal(err)
	}
	return h
}

// again is the same server after a restart: the same data, nothing in
// memory.
func (s *server) again() *server {
	s.t.Helper()
	fresh := &tests.TestApp{BaseApp: s.app.BaseApp}
	base := core.NewBaseApp(core.BaseAppConfig{DataDir: s.app.DataDir()})
	if err := base.Bootstrap(); err != nil {
		s.t.Fatal(err)
	}
	s.t.Cleanup(func() { _ = base.ResetBootstrapState() })
	fresh.BaseApp = base
	app.Register(base, &accounts.Options{})
	return &server{s.t, fresh, mux(s.t, fresh)}
}

func (s *server) call(as *core.Record, method, path string, body any) (int, map[string]any) {
	s.t.Helper()
	var b bytes.Buffer
	if body != nil {
		if err := json.NewEncoder(&b).Encode(body); err != nil {
			s.t.Fatal(err)
		}
	}
	req := httptest.NewRequest(method, "/api/"+path, &b)
	req.Header.Set("Content-Type", "application/json")
	if as != nil {
		req.Header.Set("Authorization", testutil.AuthToken(s.t, as))
	}
	res := httptest.NewRecorder()
	s.mux.ServeHTTP(res, req)
	var answer map[string]any
	if res.Body.Len() > 0 {
		if err := json.Unmarshal(res.Body.Bytes(), &answer); err != nil {
			s.t.Fatalf("%s %s: %s", method, path, res.Body)
		}
	}
	if strings.Contains(res.Body.String(), `"vector"`) && res.Code == 200 {
		s.t.Errorf("%s %s hands out a vector", method, path)
	}
	return res.Code, answer
}

func (s *server) must(as *core.Record, method, path string, body any) map[string]any {
	s.t.Helper()
	code, answer := s.call(as, method, path, body)
	if code != 200 && code != 204 {
		s.t.Fatalf("%s %s: %d %v", method, path, code, answer)
	}
	return answer
}

var photoNumber int

func (s *server) photo(owner *core.Record) *core.Record {
	s.t.Helper()
	photoNumber++
	return s.asset(owner, "photo", fmt.Sprintf("2024-01-01 00:%02d:%02d.000Z", photoNumber/60%60, photoNumber%60))
}

func (s *server) asset(owner *core.Record, kind, taken string) *core.Record {
	s.t.Helper()
	photoNumber++
	col, err := s.app.FindCollectionByNameOrId("assets")
	if err != nil {
		s.t.Fatal(err)
	}
	f, err := filesystem.NewFileFromBytes([]byte("x"), "photo.jpg")
	if err != nil {
		s.t.Fatal(err)
	}
	r := core.NewRecord(col)
	r.Load(map[string]any{"owner": owner.Id, "sha256": fmt.Sprintf("%064x", photoNumber), "kind": kind, "taken_at": taken})
	r.Set("original", f)
	if err := s.app.Save(r); err != nil {
		s.t.Fatal(err)
	}
	return r
}

type found map[string]any

// at is a face of somebody: likeness 1 is their clearest.
func at(somebody int, likeness float64) found {
	v := make([]float32, 128)
	v[somebody*2] = float32(likeness)
	v[somebody*2+1] = float32(math.Sqrt(1 - likeness*likeness))
	return found{"box": []float64{0.1, 0.2, 0.3, 0.4}, "pixels": 100, "score": 0.9, "vector": vectors.Encode(v)}
}

func faces(photo *core.Record, f ...found) map[string]any {
	if f == nil {
		f = []found{}
	}
	return map[string]any{"asset": photo.Id, "model_id": people.CurrentModel, "faces": f}
}

// seen sends a new photo with these faces.
func (s *server) seen(owner *core.Record, f ...found) *core.Record {
	s.t.Helper()
	p := s.photo(owner)
	s.must(owner, "POST", "nenapu/faces", faces(p, f...))
	return p
}

func (s *server) personIn(photo *core.Record) string {
	s.t.Helper()
	r, err := s.app.FindFirstRecordByFilter("faces", "asset = {:a}", dbx.Params{"a": photo.Id})
	if err != nil {
		s.t.Fatal(err)
	}
	return r.GetString("person")
}

func (s *server) count(collection string) int {
	s.t.Helper()
	n, err := s.app.CountRecords(collection)
	if err != nil {
		s.t.Fatal(err)
	}
	return int(n)
}

func (s *server) state(photo *core.Record) string {
	s.t.Helper()
	r, err := s.app.FindRecordById("assets", photo.Id)
	if err != nil {
		s.t.Fatal(err)
	}
	return r.GetString("face_state")
}

func TestFacesAreStoredAndGrouped(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	p1, p2 := s.seen(a, at(0, 1)), s.seen(a, at(0, 0.95), at(1, 1))
	if s.personIn(p1) != "" || s.count("people") != 0 {
		t.Fatal("two photos made a person")
	}
	p3 := s.seen(a, at(0, 0.9))
	if s.personIn(p1) == "" || s.personIn(p1) != s.personIn(p3) || s.count("people") != 1 || s.count("faces") != 4 {
		t.Fatalf("%q %q, %d people", s.personIn(p1), s.personIn(p3), s.count("people"))
	}
	if s.state(p2) != "done" {
		t.Fatal("not marked as looked at")
	}
}

func TestAPhotoWithoutFacesIsLookedAt(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	p := s.photo(a)
	if got := s.must(a, "POST", "nenapu/faces", faces(p)); got["stored"] != 0.0 {
		t.Fatal(got)
	}
	if s.state(p) != "done" {
		t.Fatal("still pending")
	}
	// A second phone found something; the first answer stands.
	if got := s.must(a, "POST", "nenapu/faces", faces(p, at(0, 1))); got["stored"] != 0.0 || s.count("faces") != 0 {
		t.Fatal(got)
	}
}

func TestTwoPhonesAtOnce(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	p := s.photo(a)
	var wg sync.WaitGroup
	for range 4 {
		wg.Go(func() { s.must(a, "POST", "nenapu/faces", faces(p, at(0, 1), at(1, 1))) })
	}
	wg.Wait()
	if s.count("faces") != 2 {
		t.Fatalf("%d faces, want 2", s.count("faces"))
	}
}

func TestWhatIsNotAccepted(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	b := testutil.CreateUser(t, s.app, "b@example.com")
	p, video := s.photo(a), s.asset(a, "video", "")
	with := func(key string, value any) map[string]any {
		f := at(0, 1)
		f[key] = value
		return faces(p, f)
	}
	otherModel := faces(p)
	otherModel["model_id"] = "other"
	for name, c := range map[string]struct {
		as   *core.Record
		body map[string]any
		want int
	}{
		"a guest":              {nil, faces(p), 401},
		"another account":      {b, faces(p, at(0, 1)), 404},
		"a video":              {a, faces(video), 400},
		"another model":        {a, otherModel, 400},
		"a box outside":        {a, with("box", []float64{0.8, 0, 0.3, 0.1}), 400},
		"a box with 3 numbers": {a, with("box", []float64{0, 0, 1}), 400},
		"a short vector":       {a, with("vector", "AAAA"), 400},
		"too many":             {a, faces(p, make([]found, 101)...), 400},
		"no face":              {a, faces(p, nil, nil), 400},
	} {
		if code, answer := s.call(c.as, "POST", "nenapu/faces", c.body); code != c.want {
			t.Errorf("%s: %d %v, want %d", name, code, answer, c.want)
		}
	}
	if s.count("faces") != 0 || s.state(p) != "" {
		t.Fatal("something was stored")
	}
}

func TestDeletingPhotos(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	var photos []*core.Record
	for range 3 {
		photos = append(photos, s.seen(a, at(0, 1)))
	}
	for _, p := range photos {
		if err := s.app.Delete(p); err != nil {
			t.Fatal(err)
		}
	}
	if s.count("faces") != 0 || s.count("people") != 0 {
		t.Fatalf("%d faces and %d people left", s.count("faces"), s.count("people"))
	}
	// Nothing is left in memory either.
	if p := s.seen(a, at(0, 1)); s.personIn(p) != "" {
		t.Fatal("joined somebody who is gone")
	}
}

func TestDeletingAllFaceData(t *testing.T) {
	s := start(t)
	a, b := testutil.CreateUser(t, s.app, "a@example.com"), testutil.CreateUser(t, s.app, "b@example.com")
	var p *core.Record
	for range 3 {
		p = s.seen(a, at(0, 1))
		s.seen(b, at(0, 1))
	}
	s.must(a, "DELETE", "nenapu/faces", nil)
	if s.count("faces") != 3 || s.count("people") != 1 || s.state(p) != "" {
		t.Fatalf("%d faces, %d people, state %q", s.count("faces"), s.count("people"), s.state(p))
	}
	// It can start again.
	if got := s.must(a, "POST", "nenapu/faces", faces(p, at(0, 1))); got["stored"] != 1.0 || s.personIn(p) != "" {
		t.Fatal(got)
	}
}

func TestAccountsAreApart(t *testing.T) {
	s := start(t)
	a, b := testutil.CreateUser(t, s.app, "a@example.com"), testutil.CreateUser(t, s.app, "b@example.com")
	s.seen(a, at(0, 1))
	s.seen(a, at(0, 1))
	if p := s.seen(b, at(0, 1)); s.personIn(p) != "" {
		t.Fatal("grouped across accounts")
	}
}

func TestRemovingAnAccount(t *testing.T) {
	s := start(t)
	admin, a := testutil.CreateUser(t, s.app, "admin@example.com"), testutil.CreateUser(t, s.app, "a@example.com")
	for range 3 {
		s.seen(a, at(0, 1))
	}
	for u, field := range map[*core.Record]string{admin: accounts.FieldAdmin, a: accounts.FieldDisabled} {
		u.Set(field, true)
		if err := s.app.Save(u); err != nil {
			t.Fatal(err)
		}
	}
	s.must(admin, "DELETE", "nenapu/admin/users/"+a.Id, map[string]string{"email": "a@example.com"})
	if s.count("faces") != 0 || s.count("people") != 0 {
		t.Fatal("something is left")
	}
}

func TestAfterARestart(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	var p *core.Record
	for range 3 {
		p = s.seen(a, at(0, 1))
	}
	s = s.again()
	if q := s.seen(a, at(0, 0.8)); s.personIn(q) != s.personIn(p) {
		t.Fatal("not the same person after a restart")
	}
}

func TestOnlyTheServerDecides(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	p := s.seen(a, at(0, 1))
	for _, collection := range []string{"faces", "people", "people_answers"} {
		for _, method := range []string{"GET", "POST"} {
			if code, _ := s.call(a, method, "collections/"+collection+"/records", nil); code != 403 {
				t.Errorf("%s %s: %d", method, collection, code)
			}
		}
	}
	s.must(a, "PATCH", "collections/assets/records/"+p.Id, map[string]any{"face_state": "pending", "favorite": true})
	if s.state(p) != "done" {
		t.Fatal("a client changed the state")
	}
}

func TestTryingStoresNothing(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	body := func(photos ...[]found) map[string]any {
		return map[string]any{"model_id": people.CurrentModel, "photos": photos}
	}
	three := body([]found{at(0, 1)}, []found{}, []found{at(0, 1), at(1, 1)}, []found{at(0, 0.95)})
	levels := s.must(a, "POST", "nenapu/faces/try", three)["levels"].([]any)
	chosen := levels[2].(map[string]any)
	if len(levels) != 4 || chosen["chosen"] != true || chosen["join"] != 0.6 {
		t.Fatal(levels)
	}
	if got := fmt.Sprint(chosen["people"], chosen["waiting"]); got != "[[0 1 3]] [2]" {
		t.Error(got)
	}
	if s.count("faces") != 0 || s.count("people") != 0 {
		t.Error("something was stored")
	}

	if code, _ := s.call(nil, "POST", "nenapu/faces/try", three); code != 401 {
		t.Errorf("signed out: %d", code)
	}
	other := body()
	other["model_id"] = "other"
	many := make([]found, 3001)
	for i := range many {
		many[i] = at(0, 1)
	}
	for name, b := range map[string]map[string]any{
		"other model": other,
		"bad vector":  body([]found{{"vector": "x"}}),
		"too many":    body(many),
	} {
		if code, _ := s.call(a, "POST", "nenapu/faces/try", b); code != 400 {
			t.Errorf("%s: %d", name, code)
		}
	}
}
