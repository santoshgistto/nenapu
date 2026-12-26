package accounts_test

import (
	"bytes"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/testutil"
)

const password = "correct-horse-battery"

type call struct {
	method, url, body string
	token             string
	status            int
	want              []string
	not               []string
}

// do makes one request and returns the body of the answer.
func do(t *testing.T, app *tests.TestApp, c call) string {
	t.Helper()
	headers := map[string]string{"Content-Type": "application/json"}
	if c.token != "" {
		headers["Authorization"] = c.token
	}
	var got string
	if len(c.want) == 0 && c.status != http.StatusNoContent {
		c.want = []string{"{"}
	}
	(&tests.ApiScenario{
		Name:                  c.method + " " + c.url,
		Method:                c.method,
		URL:                   c.url,
		Body:                  strings.NewReader(c.body),
		Headers:               headers,
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        c.status,
		ExpectedContent:       c.want,
		NotExpectedContent:    c.not,
		AfterTestFunc: func(_ testing.TB, _ *tests.TestApp, res *http.Response) {
			b, _ := io.ReadAll(res.Body)
			got = string(b)
		},
	}).Test(t)
	return got
}

func signIn(t *testing.T, app *tests.TestApp, email, pass string, status int) {
	t.Helper()
	do(t, app, call{method: "POST", url: "/api/collections/users/auth-with-password",
		body: `{"identity":"` + email + `","password":"` + pass + `"}`, status: status})
}

func reload(t *testing.T, app core.App, r *core.Record) *core.Record {
	t.Helper()
	fresh, err := app.FindRecordById(r.Collection().Name, r.Id)
	if err != nil {
		t.Fatal(err)
	}
	return fresh
}

func setField(t *testing.T, app core.App, r *core.Record, name string, value any) {
	t.Helper()
	r.Set(name, value)
	if err := app.Save(r); err != nil {
		t.Fatal(err)
	}
}

// seedAsset stores a photo of the given sizes.
func seedAsset(t *testing.T, app core.App, owner *core.Record, sha string, original, preview int) *core.Record {
	t.Helper()
	col, err := app.FindCollectionByNameOrId("assets")
	if err != nil {
		t.Fatal(err)
	}
	file := func(n int, name string, head []byte) *filesystem.File {
		f, err := filesystem.NewFileFromBytes(append(head, bytes.Repeat([]byte{0}, n-len(head))...), name)
		if err != nil {
			t.Fatal(err)
		}
		return f
	}
	r := core.NewRecord(col)
	r.Set("owner", owner.Id)
	r.Set("sha256", strings.Repeat(sha, 64))
	r.Set("kind", "photo")
	r.Set("original", file(original, "a.jpg", nil))
	if preview > 0 {
		r.Set("preview", file(preview, "p.jpg", []byte{0xFF, 0xD8, 0xFF, 0xE0}))
	}
	if err := app.Save(r); err != nil {
		t.Fatal(err)
	}
	return r
}

func TestMemberCannotChangeWhatOnlyAnAdminMay(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	url := "/api/collections/users/records/" + a.Id
	for _, field := range []string{"admin", "disabled", "must_change_password"} {
		for _, value := range []string{"true", "false"} {
			do(t, app, call{method: "PATCH", url: url, token: testutil.AuthToken(t, a),
				body: `{"` + field + `":` + value + `}`, status: 404})
		}
		if reload(t, app, a).GetBool(field) {
			t.Errorf("%s was set", field)
		}
	}
	do(t, app, call{method: "PATCH", url: url, token: testutil.AuthToken(t, a), body: `{"name":"Asha"}`, status: 200, want: []string{`"name":"Asha"`}})
	do(t, app, call{method: "DELETE", url: url, token: testutil.AuthToken(t, a), status: 403})
}

func TestTemporaryPassword(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	old := testutil.AuthToken(t, a)

	temporary, err := accounts.SetTemporaryPassword(app, a)
	if err != nil {
		t.Fatal(err)
	}
	if len(temporary) < 8 {
		t.Fatalf("temporary password is only %d long", len(temporary))
	}
	do(t, app, call{method: "GET", url: "/api/collections/assets/records", token: old, status: 401})
	signIn(t, app, "a@example.com", password, 400)
	signIn(t, app, "a@example.com", temporary, 200)

	a = reload(t, app, a)
	if !a.GetBool("must_change_password") {
		t.Fatal("must_change_password is not set")
	}
	change := func(to string, status int) {
		do(t, app, call{method: "PATCH", url: "/api/collections/users/records/" + a.Id, token: testutil.AuthToken(t, a), status: status,
			body: `{"oldPassword":"` + temporary + `","password":"` + to + `","passwordConfirm":"` + to + `"}`})
	}
	change(temporary, 400)
	change("short", 400)
	if !reload(t, app, a).GetBool("must_change_password") {
		t.Fatal("a refused change cleared must_change_password")
	}
	change("my-own-password", 200)
	if reload(t, app, a).GetBool("must_change_password") {
		t.Fatal("must_change_password is still set")
	}
	signIn(t, app, "a@example.com", "my-own-password", 200)
}

func TestTurnedOffAccount(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	old := testutil.AuthToken(t, a)

	if err := accounts.SetDisabled(app, a, true); err != nil {
		t.Fatal(err)
	}
	signIn(t, app, "a@example.com", password, 403)
	do(t, app, call{method: "GET", url: "/api/collections/assets/records", token: old, status: 401})

	if err := accounts.SetDisabled(app, a, false); err != nil {
		t.Fatal(err)
	}
	signIn(t, app, "a@example.com", password, 200)
	do(t, app, call{method: "GET", url: "/api/collections/assets/records", token: old, status: 401})
}

func TestStorageIsCounted(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	asset := seedAsset(t, app, a, "a", 1000, 200)
	if got := reload(t, app, asset).GetInt("bytes"); got != 1200 {
		t.Fatalf("bytes = %d, want 1200", got)
	}
	do(t, app, call{method: "PATCH", url: "/api/collections/assets/records/" + asset.Id, token: testutil.AuthToken(t, a),
		body: `{"bytes":1,"width":10}`, status: 200})
	if got := reload(t, app, asset).GetInt("bytes"); got != 1200 {
		t.Fatalf("a client changed bytes to %d", got)
	}
}

// atVersion undoes the accounts migration and all later ones, lets prepare fill the
// database as it was before, and updates it again.
func atVersion(t *testing.T, app *tests.TestApp, prepare func()) {
	t.Helper()
	runner := core.NewMigrationsRunner(app, core.AppMigrations)
	for {
		users, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			t.Fatal(err)
		}
		if users.Fields.GetByName(accounts.FieldAdmin) == nil {
			break
		}
		if _, err := runner.Down(1); err != nil {
			t.Fatal(err)
		}
	}
	prepare()
	if _, err := runner.Up(); err != nil {
		t.Fatal(err)
	}
}

func TestUpdatingAnExistingServer(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	var first, second, kept, lost *core.Record
	atVersion(t, app, func() {
		second = testutil.CreateUser(t, app, "second@example.com")
		first = testutil.CreateUser(t, app, "first@example.com")
		// The older one, although it was stored later.
		if _, err := app.DB().NewQuery("UPDATE users SET created = '2020-01-01 00:00:00.000Z' WHERE id = '" + first.Id + "'").Execute(); err != nil {
			t.Fatal(err)
		}
		kept = seedAsset(t, app, first, "a", 1000, 200)
		lost = seedAsset(t, app, first, "b", 1000, 0)
		if err := os.Remove(filepath.Join(app.DataDir(), "storage", lost.BaseFilesPath(), lost.GetString("original"))); err != nil {
			t.Fatal(err)
		}
		time.Sleep(5 * time.Millisecond)
	})
	if !reload(t, app, first).GetBool("admin") || reload(t, app, second).GetBool("admin") {
		t.Fatal("the oldest account, and only it, should be the admin")
	}
	now := reload(t, app, kept)
	if now.GetInt("bytes") != 1200 || reload(t, app, lost).GetInt("bytes") != 0 {
		t.Fatalf("bytes = %d and %d, want 1200 and 0", now.GetInt("bytes"), reload(t, app, lost).GetInt("bytes"))
	}
	if now.GetString("updated") != kept.GetString("updated") {
		t.Fatal("counting changed when the photo was last updated")
	}
	signIn(t, app, "first@example.com", password, 200)
}

func TestUpdatingKeepsAnAdmin(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	atVersion(t, app, func() {})
	testutil.CreateUser(t, app, "a@example.com")
	if _, err := core.NewMigrationsRunner(app, core.AppMigrations).Up(); err != nil {
		t.Fatal(err)
	}
	if n, _ := app.CountRecords("users"); n != 1 {
		t.Fatalf("users = %d", n)
	}
}

func run(t *testing.T, app core.App, args ...string) (string, error) {
	t.Helper()
	for _, cmd := range accounts.Commands(app) {
		if cmd.Name() == args[0] {
			var out bytes.Buffer
			cmd.SetOut(&out)
			cmd.SetErr(&out)
			cmd.SetArgs(args[1:])
			err := cmd.Execute()
			return out.String(), err
		}
	}
	t.Fatalf("no command %q", args[0])
	return "", nil
}

func TestCommands(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")

	out, err := run(t, app, "reset-password", "a@example.com")
	if err != nil {
		t.Fatal(err)
	}
	words := strings.Fields(strings.TrimSpace(out))
	signIn(t, app, "a@example.com", password, 400)
	found := false
	for _, word := range words {
		found = found || reload(t, app, a).ValidatePassword(word)
	}
	if !found {
		t.Fatalf("the new password is not in %q", out)
	}

	setField(t, app, reload(t, app, a), "disabled", true)
	if _, err := run(t, app, "make-admin", "a@example.com"); err != nil {
		t.Fatal(err)
	}
	if a = reload(t, app, a); !a.GetBool("admin") || a.GetBool("disabled") {
		t.Fatal("make-admin should leave an admin who can sign in")
	}

	for _, name := range []string{"reset-password", "make-admin"} {
		if _, err := run(t, app, name, "nobody@example.com"); err == nil || !strings.Contains(err.Error(), "nobody@example.com") {
			t.Errorf("%s with an unknown email: %v", name, err)
		}
		if _, err := run(t, app, name); err == nil {
			t.Errorf("%s without an email was accepted", name)
		}
	}
}

// Backup on a phone that is away from home for weeks must still find itself
// signed in.
func TestSessionsLastNinetyDays(t *testing.T) {
	app := testutil.NewTestApp(t)
	users, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	if got := users.AuthToken.DurationTime(); got != 90*24*time.Hour {
		t.Fatalf("sessions last %v", got)
	}
}
