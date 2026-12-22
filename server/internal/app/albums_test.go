package app_test

import (
	"net/http"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"

	"nenapu/server/internal/spaces"
	"nenapu/server/internal/testutil"
)

func seedAsset(t testing.TB, app core.App, owner *core.Record, sha string) *core.Record {
	t.Helper()
	col, err := app.FindCollectionByNameOrId("assets")
	if err != nil {
		t.Fatal(err)
	}
	f, err := filesystem.NewFileFromBytes([]byte("bytes-"+sha), "photo.jpg")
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

func seedAlbum(t testing.TB, app core.App, owner *core.Record, name string) *core.Record {
	t.Helper()
	col, err := app.FindCollectionByNameOrId("albums")
	if err != nil {
		t.Fatal(err)
	}
	personal, err := spaces.PersonalSpace(app, owner.Id)
	if err != nil {
		t.Fatal(err)
	}
	r := core.NewRecord(col)
	r.Set("space", personal.Id)
	r.Set("name", name)
	r.Set("created_by", owner.Id)
	if err := app.Save(r); err != nil {
		t.Fatalf("seed album: %v", err)
	}
	return r
}

func post(t *testing.T, name string, app *tests.TestApp, as *core.Record, url, body string, status int, want []string) {
	t.Helper()
	(&tests.ApiScenario{
		Name:                  name,
		Method:                http.MethodPost,
		URL:                   url,
		Body:                  strings.NewReader(body),
		Headers:               map[string]string{"Authorization": testutil.AuthToken(t, as), "Content-Type": "application/json"},
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        status,
		ExpectedContent:       want,
	}).Test(t)
}

const (
	sha1 = "1111111111111111111111111111111111111111111111111111111111111111"
	sha2 = "2222222222222222222222222222222222222222222222222222222222222222"
)

func TestCreateAlbumInOwnSpace(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	personal, _ := spaces.PersonalSpace(app, a.Id)

	post(t, "A creates album", app, a, "/api/collections/albums/records",
		`{"space":"`+personal.Id+`","name":"Goa 2026","created_by":"`+a.Id+`"}`,
		200, []string{`"name":"Goa 2026"`})
}

func TestCannotCreateAlbumInOthersSpace(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	bSpace, _ := spaces.PersonalSpace(app, b.Id)

	post(t, "A creates album in B's space", app, a, "/api/collections/albums/records",
		`{"space":"`+bSpace.Id+`","name":"sneaky","created_by":"`+a.Id+`"}`,
		400, []string{`"data":{}`})
}

func TestCannotCreateAlbumAsSomeoneElse(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	personal, _ := spaces.PersonalSpace(app, a.Id)

	post(t, "A creates album claiming B made it", app, a, "/api/collections/albums/records",
		`{"space":"`+personal.Id+`","name":"x","created_by":"`+b.Id+`"}`,
		400, []string{`"data":{}`})
}

func TestAddOwnAssetToAlbum(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	album := seedAlbum(t, app, a, "Trip")
	asset := seedAsset(t, app, a, sha1)

	post(t, "A adds own asset", app, a, "/api/collections/album_assets/records",
		`{"album":"`+album.Id+`","asset":"`+asset.Id+`"}`,
		200, []string{`"asset":"` + asset.Id + `"`})
}

func TestCannotAddOthersAssetToAlbum(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	album := seedAlbum(t, app, a, "Trip")
	bAsset := seedAsset(t, app, b, sha2)

	post(t, "A adds B's asset", app, a, "/api/collections/album_assets/records",
		`{"album":"`+album.Id+`","asset":"`+bAsset.Id+`"}`,
		400, []string{`"data":{}`})
}

func TestCannotAddAssetToOthersAlbum(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	bAlbum := seedAlbum(t, app, b, "B's album")
	aAsset := seedAsset(t, app, a, sha1)

	post(t, "A adds own asset to B's album", app, a, "/api/collections/album_assets/records",
		`{"album":"`+bAlbum.Id+`","asset":"`+aAsset.Id+`"}`,
		400, []string{`"data":{}`})
}

func TestAlbumsInvisibleToOtherUsers(t *testing.T) {
	app := testutil.NewTestApp(t)
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	seedAlbum(t, app, a, "Private")

	(&tests.ApiScenario{
		Name:            "B lists albums",
		Method:          http.MethodGet,
		URL:             "/api/collections/albums/records",
		Headers:         map[string]string{"Authorization": testutil.AuthToken(t, b)},
		TestAppFactory:  func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:  200,
		ExpectedContent: []string{`"totalItems":0`},
	}).Test(t)
}

func TestSameAssetTwiceInAlbumRejected(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	album := seedAlbum(t, app, a, "Trip")
	asset := seedAsset(t, app, a, sha1)
	body := `{"album":"` + album.Id + `","asset":"` + asset.Id + `"}`

	post(t, "first", app, a, "/api/collections/album_assets/records", body, 200, []string{asset.Id})
	post(t, "second", app, a, "/api/collections/album_assets/records", body, 400, []string{`"data"`})

	if n, _ := app.CountRecords("album_assets"); n != 1 {
		t.Fatalf("album_assets = %d, want 1", n)
	}
}
