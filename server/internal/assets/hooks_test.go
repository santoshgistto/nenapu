package assets_test

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"

	"nenapu/server/internal/spaces"
	"nenapu/server/internal/testutil"
)

const boundary = "nenapuTestBoundary7MA4YWxk"

func shaOf(s string) string {
	sum := sha256.Sum256([]byte(s))
	return hex.EncodeToString(sum[:])
}

// zeros is the fingerprint of what assetForm sends.
func zeros(size int64) string {
	hash := sha256.New()
	_, _ = io.CopyN(hash, zeroReader{}, size)
	return hex.EncodeToString(hash.Sum(nil))
}

// assetForm streams a multipart asset upload whose original file is
// size bytes long, without holding the file in memory.
func assetForm(owner, sha string, size int64) (io.Reader, string) {
	pr, pw := io.Pipe()
	w := multipart.NewWriter(pw)
	_ = w.SetBoundary(boundary)
	go func() {
		_ = w.WriteField("owner", owner)
		_ = w.WriteField("sha256", sha)
		_ = w.WriteField("kind", "photo")
		fw, err := w.CreateFormFile("original", "photo.bin")
		if err != nil {
			_ = pw.CloseWithError(err)
			return
		}
		if _, err := io.CopyN(fw, zeroReader{}, size); err != nil {
			_ = pw.CloseWithError(err)
			return
		}
		_ = pw.CloseWithError(w.Close())
	}()
	return pr, "multipart/form-data; boundary=" + boundary
}

type zeroReader struct{}

func (zeroReader) Read(p []byte) (int, error) {
	clear(p)
	return len(p), nil
}

// seedAsset stores an asset for owner directly through the app.
func seedAsset(t testing.TB, app core.App, owner *core.Record, sha string) *core.Record {
	t.Helper()
	col, err := app.FindCollectionByNameOrId("assets")
	if err != nil {
		t.Fatal(err)
	}
	f, err := filesystem.NewFileFromBytes([]byte("original-bytes-"+sha), "photo.jpg")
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

func upload(t *testing.T, name string, app *tests.TestApp, as *core.Record, owner, sha string, size int64, status int, want []string) {
	t.Helper()
	body, ctype := assetForm(owner, sha, size)
	(&tests.ApiScenario{
		Name:                  name,
		Method:                http.MethodPost,
		URL:                   "/api/collections/assets/records",
		Body:                  body,
		Headers:               map[string]string{"Authorization": testutil.AuthToken(t, as), "Content-Type": ctype},
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        status,
		ExpectedContent:       want,
	}).Test(t)
}

func TestUploadCreatesAssetInPersonalSpace(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	sha := zeros(1024)

	upload(t, "A uploads", app, a, a.Id, sha, 1024, 200, []string{`"sha256":"` + sha + `"`, `"index_state":"pending"`})

	asset, err := app.FindFirstRecordByFilter("assets", "sha256 = {:s}", dbx.Params{"s": sha})
	if err != nil {
		t.Fatal(err)
	}
	personal, _ := spaces.PersonalSpace(app, a.Id)
	link, err := app.FindFirstRecordByFilter("space_assets",
		"space = {:s} && asset = {:a}", dbx.Params{"s": personal.Id, "a": asset.Id})
	if err != nil {
		t.Fatalf("asset not linked to personal space: %v", err)
	}
	if link.GetString("added_by") != a.Id {
		t.Fatalf("added_by = %q, want %q", link.GetString("added_by"), a.Id)
	}
}

// A photo that was edited while it was sent, or did not arrive as it was.
func TestAnotherFileThanAnnouncedIsRefused(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	upload(t, "another file", app, a, a.Id, shaOf("announced"), 16, 400, []string{`"validation_other_file"`})
	if n, _ := app.CountRecords("assets"); n != 0 {
		t.Fatalf("%d were stored", n)
	}
}

func TestClientCannotMarkNewAssetIndexed(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	sha := shaOf("x")

	pr, pw := io.Pipe()
	w := multipart.NewWriter(pw)
	_ = w.SetBoundary(boundary)
	go func() {
		_ = w.WriteField("owner", a.Id)
		_ = w.WriteField("sha256", sha)
		_ = w.WriteField("kind", "photo")
		_ = w.WriteField("index_state", "done")
		fw, err := w.CreateFormFile("original", "p.bin")
		if err != nil {
			_ = pw.CloseWithError(err)
			return
		}
		_, _ = fw.Write([]byte("x"))
		_ = pw.CloseWithError(w.Close())
	}()
	(&tests.ApiScenario{
		Name:                  "index_state forced to pending",
		Method:                http.MethodPost,
		URL:                   "/api/collections/assets/records",
		Body:                  pr,
		Headers:               map[string]string{"Authorization": testutil.AuthToken(t, a), "Content-Type": "multipart/form-data; boundary=" + boundary},
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        200,
		ExpectedContent:       []string{`"index_state":"pending"`},
	}).Test(t)
}

func TestUploadLargeFile(t *testing.T) {
	if testing.Short() {
		t.Skip("200 MB upload skipped in -short mode")
	}
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")

	upload(t, "200 MB original", app, a, a.Id, zeros(200<<20), 200<<20, 200, []string{`"kind":"photo"`})
}

func TestOtherUserCannotSeeAsset(t *testing.T) {
	app := testutil.NewTestApp(t)
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	asset := seedAsset(t, app, a, shaOf("private"))

	(&tests.ApiScenario{
		Name:            "B views A's asset",
		Method:          http.MethodGet,
		URL:             "/api/collections/assets/records/" + asset.Id,
		Headers:         map[string]string{"Authorization": testutil.AuthToken(t, b)},
		TestAppFactory:  func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:  404,
		ExpectedContent: []string{`"data":{}`},
	}).Test(t)
}

func TestOtherUserListsNoAssets(t *testing.T) {
	app := testutil.NewTestApp(t)
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	seedAsset(t, app, a, shaOf("private"))

	(&tests.ApiScenario{
		Name:            "B lists assets",
		Method:          http.MethodGet,
		URL:             "/api/collections/assets/records",
		Headers:         map[string]string{"Authorization": testutil.AuthToken(t, b)},
		TestAppFactory:  func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:  200,
		ExpectedContent: []string{`"totalItems":0`},
	}).Test(t)
}

func fileURL(asset *core.Record, token string) string {
	return fmt.Sprintf("/api/files/assets/%s/%s?token=%s", asset.Id, asset.GetString("original"), token)
}

func TestOwnerCanFetchFileWithToken(t *testing.T) {
	app := testutil.NewTestApp(t)
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, shaOf("mine"))
	tok, err := a.NewFileToken()
	if err != nil {
		t.Fatal(err)
	}

	(&tests.ApiScenario{
		Name:            "A fetches own file",
		Method:          http.MethodGet,
		URL:             fileURL(asset, tok),
		TestAppFactory:  func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:  200,
		ExpectedContent: []string{"original-bytes-"},
	}).Test(t)
}

func TestOtherUserCannotFetchFile(t *testing.T) {
	app := testutil.NewTestApp(t)
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	asset := seedAsset(t, app, a, shaOf("private"))
	tok, err := b.NewFileToken()
	if err != nil {
		t.Fatal(err)
	}

	(&tests.ApiScenario{
		Name:               "B fetches A's file with B's token",
		Method:             http.MethodGet,
		URL:                fileURL(asset, tok),
		TestAppFactory:     func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:     404,
		ExpectedContent:    []string{`"data":{}`},
		NotExpectedContent: []string{"original-bytes-"},
	}).Test(t)
}

func TestFileNotServedWithoutToken(t *testing.T) {
	app := testutil.NewTestApp(t)
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, shaOf("private"))

	(&tests.ApiScenario{
		Name:               "no token",
		Method:             http.MethodGet,
		URL:                fmt.Sprintf("/api/files/assets/%s/%s", asset.Id, asset.GetString("original")),
		TestAppFactory:     func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:     404,
		ExpectedContent:    []string{`"data":{}`},
		NotExpectedContent: []string{"original-bytes-"},
	}).Test(t)
}

func TestCannotCreateAssetForAnotherOwner(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")

	upload(t, "A uploads as B", app, a, b.Id, shaOf("spoof"), 16, 400, []string{`"data":{}`})

	if n, _ := app.CountRecords("assets"); n != 0 {
		t.Fatalf("assets = %d, want 0", n)
	}
}

func TestGuestCannotUpload(t *testing.T) {
	app := testutil.NewTestApp(t)
	a := testutil.CreateUser(t, app, "a@example.com")
	body, ctype := assetForm(a.Id, shaOf("guest"), 16)

	(&tests.ApiScenario{
		Name:            "guest uploads",
		Method:          http.MethodPost,
		URL:             "/api/collections/assets/records",
		Body:            body,
		Headers:         map[string]string{"Content-Type": ctype},
		TestAppFactory:  func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:  400,
		ExpectedContent: []string{`"data":{}`},
	}).Test(t)
}

func TestDuplicateShaRejected(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	sha := zeros(16)

	upload(t, "first", app, a, a.Id, sha, 16, 200, []string{sha})
	upload(t, "second", app, a, a.Id, sha, 16, 400, []string{`"sha256"`})

	if n, _ := app.CountRecords("assets"); n != 1 {
		t.Fatalf("assets = %d, want 1", n)
	}
	if n, _ := app.CountRecords("space_assets"); n != 1 {
		t.Fatalf("space_assets = %d, want 1", n)
	}
}

func TestSameShaAllowedForDifferentUsers(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	sha := zeros(16)

	upload(t, "A", app, a, a.Id, sha, 16, 200, []string{sha})
	upload(t, "B", app, b, b.Id, sha, 16, 200, []string{sha})
}

func TestMalformedShaRejected(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	good := shaOf("x")

	for name, sha := range map[string]string{
		"uppercase": strings.ToUpper(good),
		"too short": good[:63],
		"too long":  good + "a",
		"non-hex":   "z" + good[1:],
		"empty":     "",
	} {
		upload(t, name, app, a, a.Id, sha, 16, 400, []string{`"sha256"`})
	}
}

func TestDeletingUserRemovesAssets(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	seedAsset(t, app, a, shaOf("gone"))

	if err := app.Delete(a); err != nil {
		t.Fatal(err)
	}
	for _, c := range []string{"assets", "space_assets", "spaces", "space_members"} {
		if n, _ := app.CountRecords(c); n != 0 {
			t.Fatalf("%s = %d after user delete, want 0", c, n)
		}
	}
}
