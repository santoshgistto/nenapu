package app_test

import (
	"net/http"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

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

func TestALargeFileHasTheTimeItNeeds(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()

	router, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	server := &http.Server{ReadTimeout: 5 * time.Minute, WriteTimeout: 5 * time.Minute, ReadHeaderTimeout: time.Minute}
	event := &core.ServeEvent{App: app, Router: router, Server: server}
	if err := app.OnServe().Trigger(event, func(*core.ServeEvent) error { return nil }); err != nil {
		t.Fatal(err)
	}
	if server.ReadTimeout < 12*time.Hour || server.WriteTimeout < 12*time.Hour {
		t.Error("a file is cut off after", server.ReadTimeout, server.WriteTimeout)
	}
	if server.ReadHeaderTimeout != time.Minute || server.IdleTimeout != 5*time.Minute {
		t.Error(server.ReadHeaderTimeout, server.IdleTimeout)
	}
}
