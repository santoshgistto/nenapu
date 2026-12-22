package assets_test

import (
	"net/http"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"

	"nenapu/server/internal/testutil"
)

func exists(t *testing.T, name string, app *tests.TestApp, as *core.Record, query string, status int, want []string) {
	t.Helper()
	headers := map[string]string{}
	if as != nil {
		headers["Authorization"] = testutil.AuthToken(t, as)
	}
	(&tests.ApiScenario{
		Name:                  name,
		Method:                http.MethodGet,
		URL:                   "/api/nenapu/assets/exists" + query,
		Headers:               headers,
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        status,
		ExpectedContent:       want,
	}).Test(t)
}

func TestExistsTrueForOwnAsset(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	sha := shaOf("have-it")
	asset := seedAsset(t, app, a, sha)

	exists(t, "own asset", app, a, "?sha256="+sha, 200, []string{`"exists":true`, `"id":"` + asset.Id + `"`})
}

func TestExistsFalseForUnknownSha(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")

	exists(t, "unknown", app, a, "?sha256="+shaOf("never-uploaded"), 200, []string{`"exists":false`, `"id":""`})
}

func TestExistsFalseForOtherUsersAsset(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	sha := shaOf("a-only")
	seedAsset(t, app, a, sha)

	exists(t, "B asks about A's file", app, b, "?sha256="+sha, 200, []string{`"exists":false`, `"id":""`})
}

func TestExistsRequiresAuth(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()

	exists(t, "guest", app, nil, "?sha256="+shaOf("x"), 401, []string{`"data":{}`})
}

func TestExistsRejectsMalformedSha(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	good := shaOf("x")

	for name, q := range map[string]string{
		"missing":   "",
		"empty":     "?sha256=",
		"uppercase": "?sha256=" + strings.ToUpper(good),
		"too short": "?sha256=" + good[:63],
		"non-hex":   "?sha256=z" + good[1:],
		"injection": "?sha256=" + good[:60] + "'%20||",
	} {
		exists(t, name, app, a, q, 400, []string{`"data":{}`})
	}
}
