package app_test

import (
	"testing"

	"nenapu/server/internal/testutil"
)

func TestOwnerMarksAFavorite(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, sha1)

	if _, there := asset.PublicExport()["favorite"]; !there {
		t.Fatal("assets have no favorite field")
	}
	if reload(t, app, asset).GetBool("favorite") {
		t.Fatal("a new photo should not be a favorite")
	}

	url := "/api/collections/assets/records/" + asset.Id
	patch(t, "mark", app, a, url, `{"favorite":true}`, 200, []string{`"favorite":true`})
	patch(t, "take back", app, a, url, `{"favorite":false}`, 200, []string{`"favorite":false`})
}

func TestOthersCannotMarkAFavorite(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	asset := seedAsset(t, app, a, sha1)

	patch(t, "B marks A's photo", app, b, "/api/collections/assets/records/"+asset.Id,
		`{"favorite":true}`, 404, []string{`"data":{}`})

	if reload(t, app, asset).GetBool("favorite") {
		t.Fatal("someone else's mark was stored")
	}
}
