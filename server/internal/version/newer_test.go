package version_test

import (
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/testutil"
	"nenapu/server/internal/version"
)

func TestDataOfANewerServerIsRefused(t *testing.T) {
	a := testutil.NewTestApp(t)
	defer a.Cleanup()
	version.RefuseNewerData(a)
	if err := a.Bootstrap(); err != nil {
		t.Fatalf("its own data: %v", err)
	}
	if _, err := a.DB().Insert(core.DefaultMigrationsTable, dbx.Params{"file": "999_later.go", "applied": 1}).Execute(); err != nil {
		t.Fatal(err)
	}
	if err := a.Bootstrap(); err == nil || !strings.Contains(err.Error(), "newer Nenapu") {
		t.Fatalf("got %v", err)
	}
}
