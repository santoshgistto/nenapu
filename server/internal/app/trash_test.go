package app_test

import (
	"fmt"
	"net/url"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/app"
	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/people"
	"nenapu/server/internal/testutil"
	"nenapu/server/internal/vectors"
)

// library is one account with photos of Amma and of somebody unnamed.
type library struct {
	*testutil.Server
	t     *testing.T
	app   *tests.TestApp
	owner *core.Record
	album string
}

func newLibrary(t *testing.T) *library {
	a := testutil.NewTestApp(t)
	t.Cleanup(a.Cleanup)
	l := &library{Server: testutil.Serve(t, a), t: t, app: a, owner: testutil.CreateUser(t, a, "a@example.com")}
	l.album = seedAlbum(t, a, l.owner, "Goa").Id
	return l
}

var shas int

func (l *library) photo(taken string) *core.Record {
	l.t.Helper()
	shas++
	p := seedAsset(l.t, l.app, l.owner, fmt.Sprintf("%064x", shas))
	p.Set("taken_at", taken)
	preview, err := filesystem.NewFileFromBytes([]byte("\xff\xd8\xff\xe0\x00\x10JFIF\x00"), "p.jpg")
	if err != nil {
		l.t.Fatal(err)
	}
	p.Set("preview", preview)
	if err := l.app.Save(p); err != nil {
		l.t.Fatal(err)
	}
	return p
}

func axis(dim, i int) []float32 {
	v := make([]float32, dim)
	v[i] = 1
	return v
}

// face is somebody's face: likeness 1 is the same as their others.
func face(somebody int, likeness, rest float32) map[string]any {
	v := make([]float32, 128)
	v[somebody*2], v[somebody*2+1] = likeness, rest
	return map[string]any{"box": []float64{0.1, 0.1, 0.2, 0.2}, "pixels": 100, "score": 0.9, "vector": vectors.Encode(v)}
}

func (l *library) faces(p *core.Record, faces ...map[string]any) {
	l.t.Helper()
	l.Must(l.owner, "POST", "nenapu/faces", map[string]any{"asset": p.Id, "model_id": people.CurrentModel, "faces": faces})
}

func (l *library) vector(p *core.Record, i int) {
	l.t.Helper()
	l.Must(l.owner, "POST", "collections/embeddings/records", map[string]any{
		"asset": p.Id, "model_id": embeddings.CurrentModel, "vector": vectors.Encode(axis(vectors.Dim, i)),
	})
}

func (l *library) mark(p *core.Record, trashed bool) {
	l.t.Helper()
	fresh := reload(l.t, l.app, p)
	if trashed {
		fresh.Set("trashed_at", types.NowDateTime())
	} else {
		fresh.Set("trashed_at", "")
	}
	if err := l.app.Save(fresh); err != nil {
		l.t.Fatal(err)
	}
}

func ids(answer map[string]any) string {
	var all []string
	for _, item := range answer["items"].([]any) {
		all = append(all, item.(map[string]any)["id"].(string))
	}
	return strings.Join(all, " ")
}

func (l *library) named(name string) map[string]any {
	l.t.Helper()
	for _, item := range l.Must(l.owner, "GET", "nenapu/people?hidden=1", nil)["items"].([]any) {
		if p := item.(map[string]any); p["name"] == name {
			return p
		}
	}
	return nil
}

// everywhere returns, for every place that shows photos, all it says.
func (l *library) everywhere(amma string) map[string]string {
	l.t.Helper()
	get := func(path string) string { return fmt.Sprint(l.Must(l.owner, "GET", path, nil)) }
	filter := func(f string) string { return "collections/assets/records?filter=" + url.QueryEscape(f) }
	return map[string]string{
		"timeline":         ids(l.Must(l.owner, "GET", "collections/assets/records?sort=-taken_at", nil)),
		"months":           get("nenapu/timeline/months"),
		"favorites":        ids(l.Must(l.owner, "GET", filter("favorite = true"), nil)),
		"album":            get("collections/album_assets/records?expand=asset"),
		"album cover":      fmt.Sprint(l.Must(l.owner, "GET", "collections/albums/records?expand=cover", nil)["items"].([]any)[0].(map[string]any)["expand"]),
		"search":           get2(l, "POST", "nenapu/search", map[string]any{"model_id": embeddings.CurrentModel, "vector": vectors.Encode(axis(vectors.Dim, 1))}),
		"people":           get("nenapu/people"),
		"photos of Amma":   get("nenapu/people/" + amma + "/assets"),
		"spaces":           get("collections/spaces/records?expand=space_assets_via_space.asset"),
		"placed":           get("collections/space_assets/records?perPage=200&expand=asset"),
		"memories":         get("nenapu/memories?date=2024-07-01&offset=0"),
		"questions":        get("nenapu/people/questions"),
		"waiting to index": ids(l.Must(l.owner, "GET", filter(`index_state != "done"`), nil)),
		"waiting for faces": ids(l.Must(l.owner, "GET",
			filter(`face_state != "done"`), nil)),
	}
}

func get2(l *library, method, path string, body any) string {
	l.t.Helper()
	return fmt.Sprint(l.Must(l.owner, method, path, body))
}

func TestAMarkedPhotoIsNowhere(t *testing.T) {
	l := newLibrary(t)
	for i := range 3 {
		l.faces(l.photo(fmt.Sprintf("2024-03-0%d 10:00:00.000Z", i+1)), face(0, 1, 0))
	}
	amma := l.Must(l.owner, "GET", "nenapu/people", nil)["items"].([]any)[0].(map[string]any)["id"].(string)
	l.Must(l.owner, "PATCH", "nenapu/people/"+amma, map[string]any{"name": "Amma"})

	// One photo that is everywhere: alone in its month, a favorite, in an
	// album and its cover, Amma's cover, and with a stranger who may be
	// somebody known.
	p := l.photo("2023-07-01 10:00:00.000Z")
	l.faces(p, face(0, 1, 0), face(1, 1, 0))
	for _, near := range []string{"29", "30"} {
		l.photo("2023-06-" + near + " 10:00:00.000Z")
	}
	unsure := l.photo("2023-08-01 10:00:00.000Z")
	l.faces(unsure, face(0, 0.55, 0.835))
	waiting := l.photo("2023-09-01 10:00:00.000Z")
	l.vector(p, 1)
	l.vector(unsure, 2)
	l.Must(l.owner, "PATCH", "collections/assets/records/"+p.Id, map[string]any{"favorite": true})
	l.Must(l.owner, "POST", "collections/album_assets/records", map[string]any{"album": l.album, "asset": p.Id})
	l.Must(l.owner, "PATCH", "collections/albums/records/"+l.album, map[string]any{"cover": p.Id})
	for _, f := range l.Must(l.owner, "GET", "nenapu/assets/"+p.Id+"/faces", nil)["items"].([]any) {
		if who, ok := f.(map[string]any)["person"].(map[string]any); ok && who["id"] == amma {
			l.Must(l.owner, "PATCH", "nenapu/people/"+amma, map[string]any{"cover": f.(map[string]any)["id"]})
		}
	}

	before := l.everywhere(amma)
	for _, x := range []*core.Record{p, unsure, waiting} {
		seen := 0
		for _, said := range before {
			if strings.Contains(said, x.Id) {
				seen++
			}
		}
		t.Logf("%s is in %d places", x.Id, seen)
		if x == p && seen != 12 || x == unsure && seen != 6 || x == waiting && seen != 6 {
			t.Errorf("%s is in %d places before", x.Id, seen)
		}
		l.mark(x, true)
	}
	for place, said := range l.everywhere(amma) {
		for _, x := range []*core.Record{p, unsure, waiting} {
			if strings.Contains(said, x.Id) {
				t.Errorf("%s still shows %s: %s", place, x.Id, said)
			}
		}
	}
	if got := l.named("Amma"); got["photos"] != 3.0 || got["cover"] == nil {
		t.Errorf("Amma: %v", got)
	}

	// After a restart too.
	base := core.NewBaseApp(core.BaseAppConfig{DataDir: l.app.DataDir()})
	if err := base.Bootstrap(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = base.ResetBootstrapState() })
	app.Register(base, &accounts.Options{})
	fresh := *l
	fresh.Server = testutil.Serve(t, base)
	for place, said := range fresh.everywhere(amma) {
		if strings.Contains(said, p.Id) || strings.Contains(said, unsure.Id) {
			t.Errorf("after a restart, %s shows it", place)
		}
	}

	for _, x := range []*core.Record{p, unsure, waiting} {
		l.mark(x, false)
	}
	for place, said := range l.everywhere(amma) {
		// The time of the last change is all that differs.
		if clean(said) != clean(before[place]) {
			t.Errorf("%s is not as before:\n%s\n%s", place, before[place], said)
		}
	}
}

// clean takes the "updated" times out.
func clean(said string) string {
	parts := strings.Split(said, " updated:")
	for i, p := range parts[1:] {
		parts[i+1] = p[len("2024-01-01 00:00:00.000Z"):]
	}
	return strings.Join(parts, "")
}

func TestAMarkedPhotoIsItsOwners(t *testing.T) {
	l := newLibrary(t)
	other := testutil.CreateUser(t, l.app, "b@example.com")
	p := l.photo("2024-01-01 10:00:00.000Z")
	path := "collections/assets/records/" + p.Id

	l.Must(l.owner, "PATCH", path, map[string]any{"trashed_at": "2024-01-01 10:00:00.000Z"})
	if !reload(t, l.app, p).GetDateTime("trashed_at").IsZero() {
		t.Fatal("a client marked it")
	}
	l.mark(p, true)
	l.Must(l.owner, "PATCH", path, map[string]any{"trashed_at": "", "favorite": true})
	if reload(t, l.app, p).GetDateTime("trashed_at").IsZero() {
		t.Fatal("a client took the mark away")
	}
	if got := l.Must(l.owner, "GET", path, nil); got["id"] != p.Id {
		t.Fatal(got)
	}
	if code, _ := l.Call(other, "GET", path, nil); code != 404 {
		t.Fatal(code)
	}
	exists := l.Must(l.owner, "GET", "nenapu/assets/exists?sha256="+p.GetString("sha256"), nil)
	if exists["exists"] != true || exists["trashed"] != true {
		t.Fatal(exists)
	}
}

func TestSomebodyWithOnlyMarkedPhotos(t *testing.T) {
	l := newLibrary(t)
	var photos []*core.Record
	for i := range 3 {
		p := l.photo(fmt.Sprintf("2024-03-0%d 10:00:00.000Z", i+1))
		l.faces(p, face(0, 1, 0))
		photos = append(photos, p)
	}
	l.Must(l.owner, "PATCH", "nenapu/people/"+l.named("")["id"].(string), map[string]any{"name": "Ravi"})
	for _, p := range photos {
		l.mark(p, true)
	}
	if got := l.named("Ravi"); got != nil {
		t.Fatal(got)
	}
	// They still count for recognizing him.
	again := l.photo("2024-04-01 10:00:00.000Z")
	l.faces(again, face(0, 1, 0))
	if got := l.named("Ravi"); got["photos"] != 1.0 || got["cover"].(map[string]any)["asset"].(map[string]any)["id"] != again.Id {
		t.Fatal(got)
	}
	l.mark(photos[0], false)
	if got := l.named("Ravi"); got["photos"] != 2.0 {
		t.Fatal(got)
	}
}

func TestJoinedWhileOnePhotoIsMarked(t *testing.T) {
	l := newLibrary(t)
	var ravi []*core.Record
	for i := range 6 {
		p := l.photo(fmt.Sprintf("2024-03-0%d 10:00:00.000Z", i+1))
		l.faces(p, face(i/3, 1, 0))
		if i < 3 {
			ravi = append(ravi, p)
		}
	}
	var people []string
	for _, item := range l.Must(l.owner, "GET", "nenapu/people", nil)["items"].([]any) {
		people = append(people, item.(map[string]any)["id"].(string))
	}
	l.mark(ravi[0], true)
	l.Must(l.owner, "POST", "nenapu/people/"+people[0]+"/join", map[string]any{"from": people[1]})
	l.mark(ravi[0], false)
	if got := l.Must(l.owner, "GET", "nenapu/people/"+people[0], nil); got["photos"] != 6.0 {
		t.Fatal(got)
	}
}

func TestReadWhileInTheTrash(t *testing.T) {
	l := newLibrary(t)
	amma := func() any { return l.named("")["photos"] }
	for i := range 3 {
		l.faces(l.photo(fmt.Sprintf("2024-03-0%d 10:00:00.000Z", i+1)), face(0, 1, 0))
	}
	// Loads the search data before the late vector.
	look := func() string {
		return get2(l, "POST", "nenapu/search", map[string]any{"model_id": embeddings.CurrentModel, "vector": vectors.Encode(axis(vectors.Dim, 1))})
	}
	look()
	p := l.photo("2024-04-01 10:00:00.000Z")
	l.mark(p, true)
	l.faces(p, face(0, 1, 0))
	l.vector(p, 1)
	if amma() != 3.0 || strings.Contains(look(), p.Id) {
		t.Fatal("it turned up", amma(), look())
	}
	l.mark(p, false)
	if amma() != 4.0 || !strings.Contains(look(), p.Id) {
		t.Fatal("it is not back", amma(), look())
	}
}

// A request that read the photo before it was marked must not undo that.
func TestALateSaveKeepsTheMark(t *testing.T) {
	l := newLibrary(t)
	p := l.photo("2024-01-01 10:00:00.000Z")
	stale := reload(t, l.app, p)
	l.mark(p, true)
	stale.Set("index_state", "done")
	if err := l.app.Save(stale); err != nil {
		t.Fatal(err)
	}
	if reload(t, l.app, p).GetDateTime("trashed_at").IsZero() {
		t.Fatal("the mark is gone")
	}
}

// Search follows what is stored, not what a late save remembers.
func TestSearchAfterALateSave(t *testing.T) {
	l := newLibrary(t)
	p := l.photo("2024-01-01 10:00:00.000Z")
	l.vector(p, 1)
	found := func() float64 {
		return l.Must(l.owner, "POST", "nenapu/search", map[string]any{
			"model_id": embeddings.CurrentModel, "vector": vectors.Encode(axis(vectors.Dim, 1))})["indexed"].(float64)
	}
	if found() != 1 {
		t.Fatal("not indexed")
	}
	for _, trashed := range []bool{true, false} {
		stale := reload(t, l.app, p)
		l.mark(p, trashed)
		stale.Set("favorite", trashed)
		if err := l.app.Save(stale); err != nil {
			t.Fatal(err)
		}
		if got := found(); (got == 0) != trashed {
			t.Fatalf("in the trash: %v, but %v found", trashed, got)
		}
	}
}
