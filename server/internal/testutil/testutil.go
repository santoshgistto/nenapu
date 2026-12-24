// Package testutil holds helpers shared by the server's tests.
package testutil

import (
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/app"
)

// NewTestApp returns a PocketBase test app on an empty temporary data
// directory with all migrations applied and Nenapu's hooks registered.
// The caller must call Cleanup.
func NewTestApp(t testing.TB) *tests.TestApp {
	t.Helper()
	return NewTestAppWith(t, &accounts.Options{})
}

// NewTestAppWith is NewTestApp for a server started with opts.
func NewTestAppWith(t testing.TB, opts *accounts.Options) *tests.TestApp {
	t.Helper()
	testApp, err := tests.NewTestApp(t.TempDir())
	if err != nil {
		t.Fatalf("new test app: %v", err)
	}
	app.Register(testApp, opts)
	return testApp
}

// CreateUser saves a verified user with the given email.
func CreateUser(t testing.TB, app core.App, email string) *core.Record {
	t.Helper()
	users, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("users collection: %v", err)
	}
	u := core.NewRecord(users)
	u.SetEmail(email)
	u.SetPassword("correct-horse-battery")
	u.SetVerified(true)
	if err := app.Save(u); err != nil {
		t.Fatalf("save user %s: %v", email, err)
	}
	return u
}

// AuthToken returns a valid auth token for user.
func AuthToken(t testing.TB, user *core.Record) string {
	t.Helper()
	tok, err := user.NewAuthToken()
	if err != nil {
		t.Fatalf("auth token: %v", err)
	}
	return tok
}
