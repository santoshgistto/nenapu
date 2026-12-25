package accounts_test

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/spaces"
	"nenapu/server/internal/testutil"
)

const adminURL = "/api/nenapu/admin/"

// family returns a server with an admin and a member.
func family(t *testing.T) (app *tests.TestApp, admin, member *core.Record) {
	t.Helper()
	app = testutil.NewTestApp(t)
	t.Cleanup(app.Cleanup)
	admin = testutil.CreateUser(t, app, "asha@example.com")
	setField(t, app, admin, "admin", true)
	member = testutil.CreateUser(t, app, "ravi@example.com")
	return app, admin, member
}

func TestAdminRoutesAreForAdmins(t *testing.T) {
	app, admin, member := family(t)
	for _, route := range [][3]string{
		{"GET", "users", ""},
		{"POST", "users", `{"name":"X","email":"x@example.com"}`},
		{"PATCH", "users/" + admin.Id, `{"admin":false}`},
		{"POST", "users/" + admin.Id + "/reset-password", ""},
		{"DELETE", "users/" + admin.Id, `{"email":"asha@example.com"}`},
		{"PATCH", "server", `{"name":"X"}`},
	} {
		c := call{method: route[0], url: adminURL + route[1], body: route[2], status: 403, not: []string{"asha@"}}
		c.token = testutil.AuthToken(t, member)
		do(t, app, c)
		c.token, c.status = "", 401
		do(t, app, c)
	}
	if n, _ := app.CountRecords("users"); n != 2 {
		t.Fatalf("users = %d", n)
	}
	// The mark counts, not what the session was opened with.
	token := testutil.AuthToken(t, admin)
	setField(t, app, reload(t, app, admin), "admin", false)
	do(t, app, call{method: "GET", url: adminURL + "users", token: token, status: 403})
}

func TestListing(t *testing.T) {
	app, admin, member := family(t)
	seedAsset(t, app, member, "a", 1000, 200)
	seedAsset(t, app, member, "b", 500, 0)
	body := do(t, app, call{method: "GET", url: adminURL + "users", token: testutil.AuthToken(t, admin), status: 200,
		not: []string{"tokenKey", "a.jpg", "preview", "original"}})
	var got struct {
		Items []struct {
			ID, Name, Email string
			Admin, Disabled bool
			Created         string
			Photos, Bytes   int
		}
	}
	if err := json.Unmarshal([]byte(body), &got); err != nil {
		t.Fatal(err)
	}
	if len(got.Items) != 2 || !got.Items[0].Admin || got.Items[0].Photos != 0 ||
		got.Items[1].Email != "ravi@example.com" || got.Items[1].Photos != 2 || got.Items[1].Bytes != 1700 || got.Items[1].Created == "" {
		t.Fatalf("got %+v", got.Items)
	}
}

func TestAdding(t *testing.T) {
	app, admin, _ := family(t)
	token := testutil.AuthToken(t, admin)
	body := do(t, app, call{method: "POST", url: adminURL + "users", token: token, body: `{"name":"Priya","email":"priya@example.com"}`, status: 200,
		want: []string{`"email":"priya@example.com"`, `"admin":false`}})
	var got struct{ Password string }
	_ = json.Unmarshal([]byte(body), &got)
	signIn(t, app, "priya@example.com", got.Password, 200)
	priya, err := app.FindAuthRecordByEmail("users", "priya@example.com")
	if err != nil {
		t.Fatal(err)
	}
	if !priya.GetBool("must_change_password") {
		t.Fatal("she can keep the temporary password")
	}
	if _, err := spaces.PersonalSpace(app, priya.Id); err != nil {
		t.Fatal(err)
	}
	for body, want := range map[string]string{
		`{"name":"P","email":"PRIYA@example.com"}`: "email_in_use",
		`{"name":"P","email":"nothing"}`:           "invalid",
		`{"name":" ","email":"p@example.com"}`:     "invalid",
	} {
		status := 400
		if want == "email_in_use" {
			status = 409
		}
		do(t, app, call{method: "POST", url: adminURL + "users", token: token, body: body, status: status, want: []string{`"code":"` + want + `"`}})
	}
}

func TestChanging(t *testing.T) {
	app, admin, member := family(t)
	token, theirs := testutil.AuthToken(t, admin), testutil.AuthToken(t, member)
	url := adminURL + "users/" + member.Id

	do(t, app, call{method: "PATCH", url: url, token: token, body: `{"name":"Ravi","admin":true}`, status: 200, want: []string{`"name":"Ravi"`, `"admin":true`}})
	do(t, app, call{method: "GET", url: adminURL + "users", token: theirs, status: 200})
	do(t, app, call{method: "PATCH", url: url, token: token, body: `{"disabled":true}`, status: 200, want: []string{`"disabled":true`, `"admin":true`}})
	do(t, app, call{method: "GET", url: adminURL + "users", token: theirs, status: 401})
	do(t, app, call{method: "PATCH", url: url, token: token, body: `{"disabled":false,"admin":false}`, status: 200, want: []string{`"disabled":false`, `"admin":false`}})
	do(t, app, call{method: "PATCH", url: url, token: token, body: `{"name":""}`, status: 400, want: []string{`"code":"invalid"`}})
	do(t, app, call{method: "PATCH", url: adminURL + "users/nobody", token: token, body: `{}`, status: 404, want: []string{`"code":"not_found"`}})

	body := do(t, app, call{method: "POST", url: url + "/reset-password", token: token, status: 200, want: []string{`"password":"`}})
	var got struct{ Password string }
	_ = json.Unmarshal([]byte(body), &got)
	signIn(t, app, "ravi@example.com", got.Password, 200)

	do(t, app, call{method: "PATCH", url: adminURL + "server", token: token, body: `{"name":"Home photos"}`, status: 200, want: []string{`"name":"Home photos"`}})
	do(t, app, call{method: "GET", url: "/api/nenapu/setup", status: 200, want: []string{`"Home photos"`}})
	do(t, app, call{method: "PATCH", url: adminURL + "server", token: token, body: `{"name":" "}`, status: 400, want: []string{`"code":"invalid"`}})
}

func TestAdminsCannotLockThemselvesOut(t *testing.T) {
	app, admin, _ := family(t)
	token := testutil.AuthToken(t, admin)
	url := adminURL + "users/" + admin.Id
	own := []string{`"code":"own_account"`}
	do(t, app, call{method: "PATCH", url: url, token: token, body: `{"admin":false}`, status: 409, want: own})
	do(t, app, call{method: "PATCH", url: url, token: token, body: `{"disabled":true}`, status: 409, want: own})
	do(t, app, call{method: "POST", url: url + "/reset-password", token: token, status: 409, want: own})
	do(t, app, call{method: "DELETE", url: url, token: token, body: `{"email":"asha@example.com"}`, status: 409, want: own})
	do(t, app, call{method: "PATCH", url: url, token: token, body: `{"name":"Asha","admin":true}`, status: 200})
	if a := reload(t, app, admin); !a.GetBool("admin") || a.GetBool("disabled") {
		t.Fatal("the only admin is gone")
	}
}

// addAlbum puts asset in a new album of owner, as its cover.
func addAlbum(t *testing.T, app core.App, owner, asset *core.Record) {
	t.Helper()
	space, err := spaces.PersonalSpace(app, owner.Id)
	if err != nil {
		t.Fatal(err)
	}
	save := func(collection string, values map[string]any) *core.Record {
		col, err := app.FindCollectionByNameOrId(collection)
		if err != nil {
			t.Fatal(err)
		}
		r := core.NewRecord(col)
		r.Load(values)
		if err := app.Save(r); err != nil {
			t.Fatal(err)
		}
		return r
	}
	album := save("albums", map[string]any{"space": space.Id, "name": "Trip", "cover": asset.Id, "created_by": owner.Id})
	save("album_assets", map[string]any{"album": album.Id, "asset": asset.Id})
}

func files(t *testing.T, app core.App, asset *core.Record) bool {
	t.Helper()
	found, _ := os.ReadDir(filepath.Join(app.DataDir(), "storage", asset.BaseFilesPath()))
	return len(found) > 0
}

func TestRemoving(t *testing.T) {
	app, admin, member := family(t)
	token := testutil.AuthToken(t, admin)
	mine := seedAsset(t, app, admin, "f", 100, 50)
	addAlbum(t, app, admin, mine)
	theirs := []*core.Record{}
	for _, c := range strings.Split("0123456789abcde", "") {
		theirs = append(theirs, seedAsset(t, app, member, c, 100, 50))
	}
	addAlbum(t, app, member, theirs[0])

	url := adminURL + "users/" + member.Id
	remove := func(email string, status int, code string) {
		want := []string{}
		if code != "" {
			want = append(want, `"code":"`+code+`"`)
		}
		do(t, app, call{method: "DELETE", url: url, token: token, body: `{"email":"` + email + `"}`, status: status, want: want})
	}
	remove("ravi@example.com", 409, "not_turned_off")
	setField(t, app, reload(t, app, member), "disabled", true)
	remove("wrong@example.com", 400, "email_does_not_match")

	// Cut off half way: an album that cannot be deleted stops it.
	stop := app.OnRecordDelete("spaces").BindFunc(func(*core.RecordEvent) error { return os.ErrDeadlineExceeded })
	remove("ravi@example.com", 500, "")
	app.OnRecordDelete("spaces").Unbind(stop)
	if _, err := spaces.PersonalSpace(app, member.Id); err != nil {
		t.Fatal("an account that is still there has lost its space")
	}

	remove(" RAVI@example.com", 204, "")
	for table, want := range map[string]int64{"users": 1, "assets": 1, "spaces": 1, "space_members": 1, "space_assets": 1, "albums": 1, "album_assets": 1} {
		if n, err := app.CountRecords(table); err != nil || n != want {
			t.Errorf("%s = %d (%v), want %d", table, n, err, want)
		}
	}
	// PocketBase deletes files in the background, after the record.
	deadline := time.Now().Add(5 * time.Second)
	for _, asset := range theirs {
		for files(t, app, asset) {
			if time.Now().After(deadline) {
				t.Fatal("a file was left behind")
			}
			time.Sleep(10 * time.Millisecond)
		}
	}
	if !files(t, app, mine) {
		t.Fatal("someone else's file is gone")
	}
	remove("ravi@example.com", 404, "not_found")
}

func TestSessionsAndLinksEndWithTheAccount(t *testing.T) {
	app, _, member := family(t)
	token, err := member.NewFileToken()
	if err != nil {
		t.Fatal(err)
	}
	asset := seedAsset(t, app, member, "a", 100, 50)
	url := "/api/files/assets/" + asset.Id + "/" + asset.GetString("original") + "?token=" + token
	do(t, app, call{method: "GET", url: url, status: 200, want: []string{"\x00"}})
	if err := accounts.SetDisabled(app, reload(t, app, member), true); err != nil {
		t.Fatal(err)
	}
	do(t, app, call{method: "GET", url: url, status: 404})
}
