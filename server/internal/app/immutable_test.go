package app_test

import (
	"net/http"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"

	"nenapu/server/internal/spaces"
	"nenapu/server/internal/testutil"
)

func patch(t *testing.T, name string, app *tests.TestApp, as *core.Record, url, body string, status int, want []string) {
	t.Helper()
	(&tests.ApiScenario{
		Name:                  name,
		Method:                http.MethodPatch,
		URL:                   url,
		Body:                  strings.NewReader(body),
		Headers:               map[string]string{"Authorization": testutil.AuthToken(t, as), "Content-Type": "application/json"},
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        status,
		ExpectedContent:       want,
	}).Test(t)
}

func reload(t *testing.T, app core.App, r *core.Record) *core.Record {
	t.Helper()
	fresh, err := app.FindRecordById(r.Collection().Name, r.Id)
	if err != nil {
		t.Fatal(err)
	}
	return fresh
}

func TestAssetOwnerCannotBeChanged(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	asset := seedAsset(t, app, a, sha1)

	patch(t, "A gives asset to B", app, a, "/api/collections/assets/records/"+asset.Id,
		`{"owner":"`+b.Id+`"}`, 404, []string{`"data":{}`})

	if got := reload(t, app, asset).GetString("owner"); got != a.Id {
		t.Fatalf("owner = %q, want %q", got, a.Id)
	}
}

func TestAssetShaCannotBeChanged(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha1)

	patch(t, "A rewrites sha256", app, a, "/api/collections/assets/records/"+asset.Id,
		`{"sha256":"`+sha2+`"}`, 404, []string{`"data":{}`})

	if got := reload(t, app, asset).GetString("sha256"); got != sha1 {
		t.Fatalf("sha256 = %q, want %q", got, sha1)
	}
}

func TestAssetMetadataCanStillBeUpdated(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha1)

	patch(t, "A marks asset indexed", app, a, "/api/collections/assets/records/"+asset.Id,
		`{"index_state":"done","width":4000,"height":3000}`, 200, []string{`"index_state":"done"`, `"width":4000`})
}

func TestAlbumCannotBeMovedToAnotherSpace(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	album := seedAlbum(t, app, a, "Trip")
	aSpace, _ := spaces.PersonalSpace(app, a.Id)
	bSpace, _ := spaces.PersonalSpace(app, b.Id)

	patch(t, "A moves album into B's space", app, a, "/api/collections/albums/records/"+album.Id,
		`{"space":"`+bSpace.Id+`"}`, 404, []string{`"data":{}`})

	if got := reload(t, app, album).GetString("space"); got != aSpace.Id {
		t.Fatalf("space = %q, want %q", got, aSpace.Id)
	}
}

func TestAlbumCreatorCannotBeChanged(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	album := seedAlbum(t, app, a, "Trip")

	patch(t, "A rewrites created_by", app, a, "/api/collections/albums/records/"+album.Id,
		`{"created_by":"`+b.Id+`"}`, 404, []string{`"data":{}`})

	if got := reload(t, app, album).GetString("created_by"); got != a.Id {
		t.Fatalf("created_by = %q, want %q", got, a.Id)
	}
}

func TestAlbumCanStillBeRenamed(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	album := seedAlbum(t, app, a, "Trip")

	patch(t, "A renames album", app, a, "/api/collections/albums/records/"+album.Id,
		`{"name":"Goa 2026"}`, 200, []string{`"name":"Goa 2026"`})
}
