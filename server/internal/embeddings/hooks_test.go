package embeddings_test

import (
	"net/http"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"

	"nenapu/server/internal/assets"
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

func sha(c string) string { return strings.Repeat(c, 64) }

func vec(i int) string {
	v := make([]float32, vectors.Dim)
	v[i] = 3 // deliberately not length 1
	return vectors.Encode(v)
}

func body(asset, model, vector string) *strings.Reader {
	return strings.NewReader(`{"asset":"` + asset + `","model_id":"` + model + `","vector":"` + vector + `"}`)
}

func post(t *testing.T, name string, app *tests.TestApp, as *core.Record, b *strings.Reader, status int, want []string) {
	t.Helper()
	headers := map[string]string{"Content-Type": "application/json"}
	if as != nil {
		headers["Authorization"] = testutil.AuthToken(t, as)
	}
	(&tests.ApiScenario{
		Name:                  name,
		Method:                http.MethodPost,
		URL:                   "/api/collections/embeddings/records",
		Body:                  b,
		Headers:               headers,
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        status,
		ExpectedContent:       want,
	}).Test(t)
}

func state(t *testing.T, app core.App, id string) string {
	t.Helper()
	r, err := app.FindRecordById("assets", id)
	if err != nil {
		t.Fatal(err)
	}
	return r.GetString("index_state")
}

func TestOwnerStoresVectorAndAssetBecomesIndexed(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha("a"))
	if got := state(t, app, asset.Id); got != assets.IndexPending {
		t.Fatalf("new asset state = %q", got)
	}

	post(t, "owner stores a vector", app, a, body(asset.Id, embeddings.CurrentModel, vec(0)), 200,
		[]string{`"asset":"` + asset.Id + `"`, `"model_id":"` + embeddings.CurrentModel + `"`})

	if got := state(t, app, asset.Id); got != assets.IndexDone {
		t.Fatalf("state after vector = %q, want done", got)
	}
}

func TestStoredVectorHasLengthOne(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha("a"))
	post(t, "store", app, a, body(asset.Id, embeddings.CurrentModel, vec(2)), 200, []string{`"model_id"`})

	r, err := app.FindFirstRecordByData("embeddings", "asset", asset.Id)
	if err != nil {
		t.Fatal(err)
	}
	v, err := vectors.Decode(r.GetString("vector"))
	if err != nil {
		t.Fatal(err)
	}
	// Stored as sent would be 3; stored normalized is 1, and decoding
	// a normalized vector leaves it unchanged.
	raw := r.GetString("vector")
	if raw != vectors.Encode(v) || v[2] != 1 {
		t.Fatalf("stored vector is not normalized: v[2] = %v", v[2])
	}
}

func TestOtherAccountCannotStoreOrReadVector(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	asset := seedAsset(t, app, a, sha("a"))

	post(t, "B cannot attach a vector to A's asset", app, b, body(asset.Id, embeddings.CurrentModel, vec(0)), 400, []string{`"status":400`})
	post(t, "guest cannot store", app, nil, body(asset.Id, embeddings.CurrentModel, vec(0)), 400, []string{`"status":400`})
	if got := state(t, app, asset.Id); got != assets.IndexPending {
		t.Fatalf("state = %q, want pending", got)
	}

	post(t, "A stores", app, a, body(asset.Id, embeddings.CurrentModel, vec(0)), 200, []string{`"model_id"`})
	for name, who := range map[string]*core.Record{"B": b, "A": a} {
		want, not := []string{`"totalItems":0`}, []string{asset.Id}
		if who == a {
			want, not = []string{`"totalItems":1`, asset.Id}, nil
		}
		(&tests.ApiScenario{
			Name:                  name + " lists vectors",
			Method:                http.MethodGet,
			URL:                   "/api/collections/embeddings/records",
			Headers:               map[string]string{"Authorization": testutil.AuthToken(t, who)},
			TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
			DisableTestAppCleanup: true,
			ExpectedStatus:        200,
			ExpectedContent:       want,
			NotExpectedContent:    not,
		}).Test(t)
	}
}

func TestSecondVectorForSameAssetAndModelRejected(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha("a"))

	post(t, "first", app, a, body(asset.Id, embeddings.CurrentModel, vec(0)), 200, []string{`"model_id"`})
	post(t, "second", app, a, body(asset.Id, embeddings.CurrentModel, vec(1)), 400, []string{`"validation_not_unique"`})
}

func TestBadVectorsRejected(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha("a"))

	zero := vectors.Encode(make([]float32, vectors.Dim))
	post(t, "too short", app, a, body(asset.Id, embeddings.CurrentModel, "AAAA"), 400, []string{`"vector"`})
	post(t, "all zeros", app, a, body(asset.Id, embeddings.CurrentModel, zero), 400, []string{`"vector"`})
	post(t, "not base64", app, a, body(asset.Id, embeddings.CurrentModel, strings.Repeat("!", vectors.EncodedLen)), 400, []string{`"vector"`})
	post(t, "no model", app, a, body(asset.Id, "", vec(0)), 400, []string{`"model_id"`})
	if got := state(t, app, asset.Id); got != assets.IndexPending {
		t.Fatalf("state = %q, want pending", got)
	}
}

func TestUnknownModelLeavesAssetPending(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha("a"))

	post(t, "other model", app, a, body(asset.Id, "some-other-model", vec(0)), 200, []string{`"model_id"`})
	if got := state(t, app, asset.Id); got != assets.IndexPending {
		t.Fatalf("state = %q, want pending", got)
	}
}

func TestVectorCannotBeChanged(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha("a"))
	post(t, "store", app, a, body(asset.Id, embeddings.CurrentModel, vec(0)), 200, []string{`"model_id"`})
	r, _ := app.FindFirstRecordByData("embeddings", "asset", asset.Id)

	(&tests.ApiScenario{
		Name:                  "owner cannot update",
		Method:                http.MethodPatch,
		URL:                   "/api/collections/embeddings/records/" + r.Id,
		Body:                  strings.NewReader(`{"vector":"` + vec(5) + `"}`),
		Headers:               map[string]string{"Authorization": testutil.AuthToken(t, a), "Content-Type": "application/json"},
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        403,
		ExpectedContent:       []string{`"status":403`},
	}).Test(t)
}

func TestDeletingVectorMakesAssetPendingAgain(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha("a"))
	post(t, "store", app, a, body(asset.Id, embeddings.CurrentModel, vec(0)), 200, []string{`"model_id"`})
	r, _ := app.FindFirstRecordByData("embeddings", "asset", asset.Id)

	if err := app.Delete(r); err != nil {
		t.Fatal(err)
	}
	if got := state(t, app, asset.Id); got != assets.IndexPending {
		t.Fatalf("state = %q, want pending", got)
	}
}

func TestDeletingAssetDeletesItsVector(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha("a"))
	post(t, "store", app, a, body(asset.Id, embeddings.CurrentModel, vec(0)), 200, []string{`"model_id"`})

	if err := app.Delete(asset); err != nil {
		t.Fatalf("delete asset: %v", err)
	}
	if n, _ := app.CountRecords("embeddings"); n != 0 {
		t.Fatalf("vectors left = %d", n)
	}
}

func TestPreviewOffersFitRendition(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	col, err := app.FindCollectionByNameOrId("assets")
	if err != nil {
		t.Fatal(err)
	}
	preview := col.Fields.GetByName("preview").(*core.FileField)
	want := map[string]bool{"300x300": false, embeddings.IndexThumb: false}
	for _, th := range preview.Thumbs {
		if _, ok := want[th]; ok {
			want[th] = true
		}
	}
	for th, found := range want {
		if !found {
			t.Errorf("preview thumbs %v lack %q", preview.Thumbs, th)
		}
	}
	if embeddings.IndexThumb != "448x448f" {
		t.Fatalf("IndexThumb = %q", embeddings.IndexThumb)
	}
}
