package backup_test

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"

	"nenapu/server/internal/backup"
	"nenapu/server/internal/testutil"
)

func sha(content string) string {
	sum := sha256.Sum256([]byte(content))
	return hex.EncodeToString(sum[:])
}

func photo(t *testing.T, app core.App, owner *core.Record, content string) *core.Record {
	t.Helper()
	col, err := app.FindCollectionByNameOrId("assets")
	if err != nil {
		t.Fatal(err)
	}
	r := core.NewRecord(col)
	r.Load(map[string]any{"owner": owner.Id, "sha256": sha(content), "kind": "photo"})
	for field, bytes := range map[string]string{"original": content, "preview": "\xff\xd8\xff\xe0 small " + content} {
		f, err := filesystem.NewFileFromBytes([]byte(bytes), field+".jpg")
		if err != nil {
			t.Fatal(err)
		}
		r.Set(field, f)
	}
	if err := app.Save(r); err != nil {
		t.Fatal(err)
	}
	return r
}

func library(t *testing.T) (*tests.TestApp, *core.Record) {
	app := testutil.NewTestApp(t)
	t.Cleanup(app.Cleanup)
	return app, testutil.CreateUser(t, app, "a@example.com")
}

var day = time.Date(2026, 12, 26, 3, 0, 0, 0, time.UTC)

func run(t *testing.T, app core.App, to string, everything bool) backup.Result {
	t.Helper()
	day = day.AddDate(0, 0, 1)
	now := day
	r, err := backup.Run(app, to, backup.Options{Everything: everything, Now: func() time.Time { return now }})
	if err != nil {
		t.Fatal(err)
	}
	return r
}

func original(dir string, r *core.Record) string {
	return filepath.Join(dir, "storage", r.BaseFilesPath(), r.GetString("original"))
}

func TestACopyCanBeRestored(t *testing.T) {
	app, user := library(t)
	one := photo(t, app, user, "one")
	to := t.TempDir()
	if r := run(t, app, to, false); r.Photos != 1 || r.New != 2 || len(r.Bad) != 0 {
		t.Fatalf("got %+v", r)
	}
	two := photo(t, app, user, "two")
	if r := run(t, app, to, false); r.Photos != 2 || r.New != 2 {
		t.Fatalf("only what is new is copied: %+v", r)
	}

	// A copy of the copy, because starting on it changes it.
	restored := t.TempDir()
	if err := os.CopyFS(restored, os.DirFS(to)); err != nil {
		t.Fatal(err)
	}
	other, err := tests.NewTestApp(restored)
	if err != nil {
		t.Fatal(err)
	}
	defer other.Cleanup()
	for r, content := range map[*core.Record]string{one: "one", two: "two"} {
		back, err := other.FindRecordById("assets", r.Id)
		if err != nil {
			t.Fatal(err)
		}
		files, err := other.NewFilesystem()
		if err != nil {
			t.Fatal(err)
		}
		defer files.Close()
		file, err := files.GetReader(back.BaseFilesPath() + "/" + back.GetString("original"))
		if err != nil {
			t.Fatal(err)
		}
		got := make([]byte, file.Size())
		_, _ = file.Read(got)
		file.Close()
		if string(got) != content || file.ContentType() == "" {
			t.Fatalf("got %q of %q", got, file.ContentType())
		}
	}
	if again, err := other.FindAuthRecordByEmail("users", "a@example.com"); err != nil || again.TokenKey() != user.TokenKey() {
		t.Fatal("the account is not the same")
	}
}

func TestNothingIsDeletedFromTheCopy(t *testing.T) {
	app, user := library(t)
	one := photo(t, app, user, "one")
	to := t.TempDir()
	run(t, app, to, false)
	if err := app.Delete(one); err != nil {
		t.Fatal(err)
	}
	if r := run(t, app, to, false); r.Photos != 0 || len(r.Bad) != 0 {
		t.Fatalf("got %+v", r)
	}
	if _, err := os.Stat(original(to, one)); err != nil {
		t.Fatal(err)
	}
	for range 20 {
		run(t, app, to, false)
	}
	databases, _ := filepath.Glob(filepath.Join(to, "earlier", "data-*.db"))
	if len(databases) != 14 {
		t.Fatalf("%d earlier databases", len(databases))
	}
}

func TestDamageIsNoticed(t *testing.T) {
	app, user := library(t)
	one, two, three := photo(t, app, user, "one"), photo(t, app, user, "two"), photo(t, app, user, "three")
	to := t.TempDir()

	// On the server: one changed, one gone.
	if err := os.WriteFile(original(app.DataDir(), one), []byte("eno"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.Remove(original(app.DataDir(), two)); err != nil {
		t.Fatal(err)
	}
	r := run(t, app, to, false)
	if len(r.Bad) != 2 || !errors.Is(errors.Join(r.Bad...), fs.ErrNotExist) {
		t.Fatalf("got %v", r.Bad)
	}
	if _, err := os.Stat(original(to, three)); err != nil {
		t.Fatal("the others are not there")
	}

	// In the copy: found by reading everything, and put right.
	if err := os.WriteFile(original(to, three), []byte("eerht"), 0o600); err != nil {
		t.Fatal(err)
	}
	if r := run(t, app, to, true); r.New < 1 {
		t.Fatalf("got %+v", r)
	}
	if got, _ := os.ReadFile(original(to, three)); string(got) != "three" {
		t.Fatalf("got %q", got)
	}
}

func TestRefuses(t *testing.T) {
	app, _ := library(t)
	started := t.TempDir()
	if err := os.WriteFile(filepath.Join(started, "data.db-wal"), nil, 0o600); err != nil {
		t.Fatal(err)
	}
	for to, why := range map[string]string{
		filepath.Join(app.DataDir(), "copy"): "inside",
		filepath.Dir(app.DataDir()):          "inside",
		started:                              "a server has been started",
	} {
		if _, err := backup.Run(app, to, backup.Options{Now: time.Now}); err == nil || !strings.Contains(err.Error(), why) {
			t.Errorf("%s: got %v", to, err)
		}
	}
}
