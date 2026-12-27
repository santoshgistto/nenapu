package gate_test

import (
	"net/http"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/gate"
	"nenapu/server/internal/testutil"
)

func TestNobodySeesWhatOthersUpload(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	mallory, alice := testutil.CreateUser(t, app, "m@example.com"), testutil.CreateUser(t, app, "a@example.com")
	s := testutil.Serve(t, app)
	space, err := app.FindFirstRecordByData("spaces", "owner", mallory.Id)
	if err != nil {
		t.Fatal(err)
	}
	for _, change := range []map[string]any{{"owner": alice.Id}, {"kind": "shared"}, {"name": "Mine"}} {
		if status, _ := s.Call(mallory, "PATCH", "collections/spaces/records/"+space.Id, change); status < 400 {
			t.Errorf("%v: %d", change, status)
		}
	}
}

func TestDoorsThatStayShut(t *testing.T) {
	opts := &accounts.Options{}
	app := testutil.NewTestAppWith(t, opts)
	defer app.Cleanup()
	member := testutil.CreateUser(t, app, "a@example.com")
	supers, err := app.FindCollectionByNameOrId(core.CollectionNameSuperusers)
	if err != nil {
		t.Fatal(err)
	}
	root := core.NewRecord(supers)
	root.SetEmail("root@example.com")
	root.SetPassword("a-long-password")
	if err := app.Save(root); err != nil {
		t.Fatal(err)
	}
	s := testutil.Serve(t, app)
	is := func(as *core.Record, method, path string, want int) {
		t.Helper()
		if status, answer := s.Call(as, method, path, map[string]any{"email": "a@example.com"}); status != want {
			t.Errorf("%s %s: %d %v", method, path, status, answer)
		}
	}
	for _, path := range []string{"settings", "logs", "backups", "crons"} {
		is(root, "GET", path, 404)
	}
	is(root, "GET", "collections/assets/records", 403)
	is(root, "POST", "collections/_superusers/auth-refresh", 404)
	for _, path := range []string{"request-password-reset", "request-verification", "request-email-change", "auth-with-otp"} {
		is(member, "POST", "collections/users/"+path, 404)
	}
	is(member, "GET", "collections/assets/records", 200)

	opts.Gate.Dashboard = true
	is(root, "GET", "settings", 200)
}

func TestATemporaryPasswordOpensNothing(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	user := testutil.CreateUser(t, app, "a@example.com")
	if _, err := accounts.SetTemporaryPassword(app, user); err != nil {
		t.Fatal(err)
	}
	s := testutil.Serve(t, app)
	if status, _ := s.Call(user, "GET", "collections/assets/records", nil); status != 403 {
		t.Errorf("photos: %d", status)
	}
	if status, _ := s.Call(user, "POST", "collections/users/auth-refresh", nil); status != 200 {
		t.Errorf("refresh: %d", status)
	}
}

func TestBodiesAreLimited(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	member := testutil.CreateUser(t, app, "a@example.com")
	s := testutil.Serve(t, app)
	words := func(n int) map[string]any { return map[string]any{"text": strings.Repeat("a", n)} }
	if status, _ := s.Call(nil, "POST", "collections/assets/records", words(100<<10)); status != 401 {
		t.Errorf("a guest: %d", status)
	}
	if status, _ := s.Call(member, "POST", "collections/assets/records", words(9<<20)); status != 413 {
		t.Errorf("a member: %d", status)
	}
	if status, _ := s.Call(member, "POST", "nenapu/people/none/not", map[string]any{"assets": make([]string, 501)}); status != 400 {
		t.Errorf("many ids: %d", status)
	}
}

func TestWhoAsks(t *testing.T) {
	for _, c := range []struct{ remote, forwarded, want string }{
		{"192.168.1.20:4000", "", "192.168.1.20"},
		{"192.168.1.20:4000", "1.2.3.4", "192.168.1.20"},
		{"127.0.0.1:4000", "1.2.3.4", "1.2.3.4"},
		{"127.0.0.1:4000", "9.9.9.9, 1.2.3.4", "1.2.3.4"},
		{"10.0.0.5:4000", "9.9.9.9, 1.2.3.4, 10.0.0.5", "1.2.3.4"},
		{"127.0.0.1:4000", "nonsense", "127.0.0.1"},
		{"[2001:db8:1:2:3::4]:4000", "", "2001:db8:1:2::/64"},
		{"[::ffff:192.168.1.20]:4000", "", "192.168.1.20"},
	} {
		r := &http.Request{RemoteAddr: c.remote, Header: http.Header{}}
		if c.forwarded != "" {
			r.Header.Set("X-Forwarded-For", c.forwarded)
		}
		if got := gate.Client(r, &gate.Options{Proxies: []string{"10.0.0.5"}}); got != c.want {
			t.Errorf("%+v: got %s", c, got)
		}
	}
}
