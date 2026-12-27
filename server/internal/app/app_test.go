package app_test

import (
	"testing"

	"nenapu/server/internal/testutil"
)

func TestAppBoots(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()

	if _, err := app.FindCollectionByNameOrId("users"); err != nil {
		t.Fatalf("users collection missing: %v", err)
	}
}

func TestCreateUserAndToken(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()

	u := testutil.CreateUser(t, app, "a@example.com")
	if u.Id == "" {
		t.Fatal("user has no id")
	}
	if tok := testutil.AuthToken(t, u); tok == "" {
		t.Fatal("empty auth token")
	}
}
