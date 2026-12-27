package app_test

import (
	"net/http"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/gate"
	"nenapu/server/internal/spaces"
	"nenapu/server/internal/testutil"
)

const newUserBody = `{"email":"new@example.com","password":"a-long-password","passwordConfirm":"a-long-password"}`

func signup(t *testing.T, name string, app *tests.TestApp, token string, status int, want []string) {
	t.Helper()
	headers := map[string]string{"Content-Type": "application/json"}
	if token != "" {
		headers["Authorization"] = token
	}
	(&tests.ApiScenario{
		Name:                  name,
		Method:                http.MethodPost,
		URL:                   "/api/collections/users/records",
		Body:                  strings.NewReader(newUserBody),
		Headers:               headers,
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        status,
		ExpectedContent:       want,
	}).Test(t)
}

func TestGuestCannotRegister(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()

	signup(t, "guest registers", app, "", 403, []string{`"data":{}`})

	if n, _ := app.CountRecords("users"); n != 0 {
		t.Fatalf("users = %d, want 0", n)
	}
}

func TestUserCannotCreateAnotherAccount(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")

	signup(t, "user creates account", app, testutil.AuthToken(t, a), 403, []string{`"data":{}`})

	if n, _ := app.CountRecords("users"); n != 1 {
		t.Fatalf("users = %d, want 1", n)
	}
}

func TestSuperuserCanCreateAccount(t *testing.T) {
	app := testutil.NewTestAppWith(t, &accounts.Options{Gate: gate.Options{Dashboard: true}})
	defer app.Cleanup()

	superusers, err := app.FindCollectionByNameOrId(core.CollectionNameSuperusers)
	if err != nil {
		t.Fatal(err)
	}
	admin := core.NewRecord(superusers)
	admin.SetEmail("admin@example.com")
	admin.SetPassword("admin-long-password")
	if err := app.Save(admin); err != nil {
		t.Fatal(err)
	}

	signup(t, "admin creates account", app, testutil.AuthToken(t, admin), 200, []string{`"collectionName":"users"`})

	u, err := app.FindAuthRecordByEmail("users", "new@example.com")
	if err != nil {
		t.Fatalf("account not created: %v", err)
	}
	if _, err := spaces.PersonalSpace(app, u.Id); err != nil {
		t.Fatalf("admin-created account has no personal space: %v", err)
	}
}
