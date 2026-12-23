package search_test

import (
	"net/http"
	"strconv"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"

	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/testutil"
	"nenapu/server/internal/vectors"
)

func seedAsset(t testing.TB, app core.App, owner *core.Record, sha string) *core.Record {
	t.Helper()
	col, err := app.FindCollectionByNameOrId("assets")
	if err != nil {
		t.Fatal(err)
	}
	f, err := filesystem.NewFileFromBytes([]byte("original-"+sha), "photo.jpg")
	if err != nil {
		t.Fatal(err)
	}
	r := core.NewRecord(col)
	r.Set("owner", owner.Id)
	r.Set("sha256", sha)
	r.Set("kind", "photo")
	r.Set("original", f)
	if err := app.Save(r); err != nil {
		t.Fatalf("seed asset: %v", err)
	}
	return r
}

// vec is a vector made of weighted axes, e.g. vec(0, 1.0, 1, 0.5).
func vec(pairs ...float64) []float32 {
	v := make([]float32, vectors.Dim)
	for i := 0; i+1 < len(pairs); i += 2 {
		v[int(pairs[i])] = float32(pairs[i+1])
	}
	return v
}

var shaCount int

// indexed stores an asset for owner together with its vector.
func indexed(t testing.TB, app core.App, owner *core.Record, v []float32) *core.Record {
	t.Helper()
	shaCount++
	sha := strings.Repeat("0", 64-len(strconv.Itoa(shaCount))) + strconv.Itoa(shaCount)
	asset := seedAsset(t, app, owner, sha)
	col, err := app.FindCollectionByNameOrId("embeddings")
	if err != nil {
		t.Fatal(err)
	}
	r := core.NewRecord(col)
	r.Set("asset", asset.Id)
	r.Set("model_id", embeddings.CurrentModel)
	r.Set("vector", vectors.Encode(v))
	if err := app.Save(r); err != nil {
		t.Fatalf("seed vector: %v", err)
	}
	return asset
}

func query(v []float32, extra string) *strings.Reader {
	return strings.NewReader(`{"model_id":"` + embeddings.CurrentModel + `","vector":"` + vectors.Encode(v) + `"` + extra + `}`)
}

func search(t *testing.T, name string, app *tests.TestApp, as *core.Record, body *strings.Reader, status int, want, notWant []string) {
	t.Helper()
	headers := map[string]string{"Content-Type": "application/json"}
	if as != nil {
		headers["Authorization"] = testutil.AuthToken(t, as)
	}
	(&tests.ApiScenario{
		Name:                  name,
		Method:                http.MethodPost,
		URL:                   "/api/nenapu/search",
		Body:                  body,
		Headers:               headers,
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        status,
		ExpectedContent:       want,
		NotExpectedContent:    notWant,
	}).Test(t)
}

func TestRanksBestMatchFirst(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	exact := indexed(t, app, a, vec(0, 1))
	near := indexed(t, app, a, vec(0, 1, 1, 1))
	far := indexed(t, app, a, vec(1, 1))

	search(t, "three vectors, best first", app, a, query(vec(0, 1), ""), 200,
		[]string{
			`"indexed":3`,
			`"items":[{"asset":"` + exact.Id + `","score":1},{"asset":"` + near.Id + `","score":0.70`,
			`{"asset":"` + far.Id + `","score":0}`,
		}, nil)
}

func TestNeverReturnsAnotherAccountsPhotos(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	mine := indexed(t, app, a, vec(0, 1))
	theirs := indexed(t, app, b, vec(0, 1))

	search(t, "A sees only A's", app, a, query(vec(0, 1), ""), 200,
		[]string{`"indexed":1`, mine.Id}, []string{theirs.Id})
	search(t, "B sees only B's", app, b, query(vec(0, 1), ""), 200,
		[]string{`"indexed":1`, theirs.Id}, []string{mine.Id})
}

func TestVectorStoredAfterFirstSearchIsFound(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	first := indexed(t, app, a, vec(0, 1))
	search(t, "before", app, a, query(vec(1, 1), ""), 200, []string{`"indexed":1`}, nil)

	second := indexed(t, app, a, vec(1, 1))
	search(t, "after", app, a, query(vec(1, 1), ""), 200,
		[]string{`"indexed":2`, `"items":[{"asset":"` + second.Id + `"`, first.Id}, nil)
}

func TestDeletedAssetIsNoLongerReturned(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	keep := indexed(t, app, a, vec(0, 1))
	gone := indexed(t, app, a, vec(0, 1, 1, 0.1))
	search(t, "before", app, a, query(vec(0, 1), ""), 200, []string{`"indexed":2`, gone.Id}, nil)

	if err := app.Delete(gone); err != nil {
		t.Fatal(err)
	}
	search(t, "after", app, a, query(vec(0, 1), ""), 200,
		[]string{`"indexed":1`, keep.Id}, []string{gone.Id})
}

func TestEmptyLibrary(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	search(t, "nothing indexed", app, a, query(vec(0, 1), ""), 200,
		[]string{`"items":[]`, `"indexed":0`}, nil)
}

func TestLimit(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	for i := 0; i < 5; i++ {
		indexed(t, app, a, vec(0, 1, float64(i+1), 0.2))
	}
	search(t, "limit 2", app, a, query(vec(0, 1), `,"limit":2`), 200, []string{`"indexed":5`}, nil)
	search(t, "limit 0", app, a, query(vec(0, 1), `,"limit":0`), 400, []string{`"status":400`}, nil)
	search(t, "limit 201", app, a, query(vec(0, 1), `,"limit":201`), 400, []string{`"status":400`}, nil)
}

func TestRejectsBadRequests(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	indexed(t, app, a, vec(0, 1))

	search(t, "guest", app, nil, query(vec(0, 1), ""), 401, []string{`"status":401`}, nil)
	search(t, "another model", app, a,
		strings.NewReader(`{"model_id":"other","vector":"`+vectors.Encode(vec(0, 1))+`"}`), 400, []string{`"status":400`}, nil)
	search(t, "short vector", app, a,
		strings.NewReader(`{"model_id":"`+embeddings.CurrentModel+`","vector":"AAAA"}`), 400, []string{`"status":400`}, nil)
	search(t, "zero vector", app, a, query(make([]float32, vectors.Dim), ""), 400, []string{`"status":400`}, nil)
	search(t, "not json", app, a, strings.NewReader(`nope`), 400, []string{`"status":400`}, nil)
}
