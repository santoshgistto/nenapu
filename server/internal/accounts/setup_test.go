package accounts_test

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/spaces"
	"nenapu/server/internal/testutil"
)

const setupURL = "/api/nenapu/setup"

func form(code string) string {
	return `{"code":"` + code + `","server_name":"Home photos","name":"Asha","email":"asha@example.com","password":"a-long-password"}`
}

func newServer(t *testing.T) (*tests.TestApp, *accounts.Options) {
	t.Helper()
	opts := &accounts.Options{NewCode: func() string { return "K7M4QX2P" }, Now: time.Now}
	app := testutil.NewTestAppWith(t, opts)
	t.Cleanup(app.Cleanup)
	return app, opts
}

func TestSetup(t *testing.T) {
	app, _ := newServer(t)
	do(t, app, call{method: "GET", url: setupURL, status: 200, want: []string{`"needed":true`, `"name":""`}})
	do(t, app, call{method: "POST", url: setupURL, body: form("k7m4-qx2p"), status: 200,
		want: []string{`"token":"`, `"email":"asha@example.com"`, `"admin":true`}})
	do(t, app, call{method: "GET", url: setupURL, status: 200, want: []string{`"needed":false`, `"name":"Home photos"`}})

	user, err := app.FindAuthRecordByEmail("users", "asha@example.com")
	if err != nil {
		t.Fatal(err)
	}
	if !user.GetBool("admin") || user.GetString("name") != "Asha" {
		t.Fatalf("account = %v", user)
	}
	if _, err := spaces.PersonalSpace(app, user.Id); err != nil {
		t.Fatal(err)
	}
	signIn(t, app, "asha@example.com", "a-long-password", 200)
	// The code is of no use any more.
	do(t, app, call{method: "POST", url: setupURL, body: form("K7M4QX2P"), status: 409, want: []string{`"code":"already_set_up"`}})
}

func TestSetupRefusals(t *testing.T) {
	app, _ := newServer(t)
	do(t, app, call{method: "POST", url: setupURL, body: form("AAAA-AAAA"), status: 403, want: []string{`"code":"wrong_code"`}})
	do(t, app, call{method: "POST", url: setupURL, body: form(""), status: 403, want: []string{`"code":"wrong_code"`}})
	for _, broken := range [][2]string{
		{`"a-long-password"`, `"short"`},
		{`"asha@example.com"`, `"not an email"`},
		{`"Asha"`, `"  "`},
		{`"Home photos"`, `""`},
	} {
		do(t, app, call{method: "POST", url: setupURL, body: strings.Replace(form("K7M4QX2P"), broken[0], broken[1], 1),
			status: 400, want: []string{`"code":"invalid"`}})
	}
	if n, _ := app.CountRecords("users"); n != 0 {
		t.Fatalf("users = %d", n)
	}
	do(t, app, call{method: "POST", url: setupURL, body: form("K7M4QX2P"), status: 200})
}

func TestSetupStopsGuessing(t *testing.T) {
	app, opts := newServer(t)
	now := time.Now()
	opts.Now = func() time.Time { return now }
	for range 10 {
		do(t, app, call{method: "POST", url: setupURL, body: form("AAAA-AAAA"), status: 403})
	}
	do(t, app, call{method: "POST", url: setupURL, body: form("K7M4QX2P"), status: 429, want: []string{`"code":"too_many_tries"`}})
	now = now.Add(61 * time.Second)
	do(t, app, call{method: "POST", url: setupURL, body: form("K7M4QX2P"), status: 200})
}

func TestAnExistingServerNeedsNoSetup(t *testing.T) {
	app, _ := newServer(t)
	testutil.CreateUser(t, app, "a@example.com")
	do(t, app, call{method: "GET", url: setupURL, status: 200, want: []string{`"needed":false`, `"name":"Nenapu"`}})
	do(t, app, call{method: "POST", url: setupURL, body: form("K7M4QX2P"), status: 409})
}

func TestTwoSetUpAtOnce(t *testing.T) {
	app, _ := newServer(t)
	router, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	event := &core.ServeEvent{App: app, Router: router}
	var server *httptest.Server
	if err := app.OnServe().Trigger(event, func(e *core.ServeEvent) error {
		mux, err := e.Router.BuildMux()
		server = httptest.NewServer(mux)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	defer server.Close()

	var wait sync.WaitGroup
	statuses := make([]int, 8)
	for i := range statuses {
		wait.Go(func() {
			body := strings.Replace(form("K7M4QX2P"), "asha@", fmt.Sprintf("asha%d@", i), 1)
			res, err := http.Post(server.URL+setupURL, "application/json", strings.NewReader(body))
			if err != nil {
				t.Error(err)
				return
			}
			defer res.Body.Close()
			b, _ := io.ReadAll(res.Body)
			statuses[i] = res.StatusCode
			var answer struct{ Code any }
			_ = json.Unmarshal(b, &answer)
			if res.StatusCode != 200 && answer.Code != "already_set_up" {
				t.Errorf("%d %s", res.StatusCode, b)
			}
		})
	}
	wait.Wait()
	won := 0
	for _, status := range statuses {
		if status == 200 {
			won++
		}
	}
	if n, _ := app.CountRecords("users"); won != 1 || n != 1 {
		t.Fatalf("%d were told they set it up, %d accounts", won, n)
	}
}

func TestNewCodes(t *testing.T) {
	seen := map[string]bool{}
	for range 200 {
		code := accounts.NewCode()
		if len(code) != 8 || strings.ContainsAny(code, "0O1IL") || seen[code] {
			t.Fatalf("code %q", code)
		}
		seen[code] = true
	}
}

func superuser(t *testing.T, app core.App) {
	t.Helper()
	col, err := app.FindCollectionByNameOrId(core.CollectionNameSuperusers)
	if err != nil {
		t.Fatal(err)
	}
	r := core.NewRecord(col)
	r.SetEmail("root@example.com")
	r.SetPassword("a-long-password")
	if err := app.Save(r); err != nil {
		t.Fatal(err)
	}
}

func TestDashboard(t *testing.T) {
	app, opts := newServer(t)
	superuser(t, app)
	signInRoot := func(status int) {
		do(t, app, call{method: "POST", url: "/api/collections/_superusers/auth-with-password",
			body: `{"identity":"root@example.com","password":"a-long-password"}`, status: status})
	}
	for _, url := range []string{"/_", "/_/", "/_/index.html"} {
		do(t, app, call{method: "GET", url: url, status: 404})
	}
	signInRoot(404)
	do(t, app, call{method: "GET", url: "/", status: 200, want: []string{"<"}})

	opts.Gate.Dashboard = true
	signInRoot(200)
}

func TestStartText(t *testing.T) {
	all := accounts.Start{URL: "http://0.0.0.0:8090", Address: "192.168.1.20", Program: "./nenapu", Code: "K7M4QX2P"}
	local := accounts.Start{URL: "http://127.0.0.1:8090", Address: "192.168.1.20", Program: "./nenapu", Code: "K7M4QX2P"}
	domain := accounts.Start{URL: "https://photos.example.com", Address: "192.168.1.20", Program: "./nenapu", Code: "K7M4QX2P"}
	const phones = "./nenapu serve --http 0.0.0.0:8090"

	for name, c := range map[string]struct {
		start     accounts.Start
		want, not []string
	}{
		"all addresses": {all, []string{"http://192.168.1.20:8090/#/setup?code=K7M4-QX2P\n", "The code is K7M4-QX2P"}, []string{"0.0.0.0", "/_/"}},
		"this machine":  {local, []string{"http://127.0.0.1:8090/#/setup?code=K7M4-QX2P\n", phones}, []string{"192.168"}},
		"domain":        {domain, []string{"https://photos.example.com/#/setup?code=K7M4-QX2P\n"}, []string{phones, "192.168"}},
		"no network":    {accounts.Start{URL: "http://[::]:8090", Program: "./nenapu", Code: "K7M4QX2P"}, []string{"http://127.0.0.1:8090/#/setup"}, nil},
		"set up":        {accounts.Start{URL: all.URL, Address: all.Address, Program: "./nenapu"}, []string{"Nenapu is running: http://192.168.1.20:8090\n"}, []string{"setup", "code"}},
		"dashboard":     {accounts.Start{URL: all.URL, Address: all.Address, Program: "./nenapu", Dashboard: true}, []string{"http://192.168.1.20:8090/_/"}, nil},
	} {
		got := c.start.String()
		for _, w := range c.want {
			if !strings.Contains(got, w) {
				t.Errorf("%s: %q is missing from\n%s", name, w, got)
			}
		}
		for _, w := range c.not {
			if strings.Contains(got, w) {
				t.Errorf("%s: %q should not be in\n%s", name, w, got)
			}
		}
	}
}
