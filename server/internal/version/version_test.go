package version_test

import (
	"fmt"
	"os"
	"strings"
	"testing"

	"nenapu/server/internal/app"
	"nenapu/server/internal/testutil"
	"nenapu/server/internal/version"
)

func TestTheAppHasTheSameNumber(t *testing.T) {
	source, err := os.ReadFile("../../../app/lib/src/version/version.dart")
	if err != nil {
		t.Fatal(err)
	}
	if want := fmt.Sprintf("const fit = %d;", version.Fit); !strings.Contains(string(source), want) {
		t.Fatalf("the app does not say %q", want)
	}
}

func TestVersionIsForPeopleWithAnAccount(t *testing.T) {
	a := testutil.NewTestApp(t)
	user := testutil.CreateUser(t, a, "a@example.com")
	s := testutil.Serve(t, a)

	status, stranger := s.Call(nil, "GET", "nenapu/version", nil)
	if status != 200 || stranger["fit"] != float64(version.Fit) {
		t.Fatalf("stranger got %d %v", status, stranger)
	}
	if _, told := stranger["version"]; told {
		t.Fatalf("a stranger learns the version: %v", stranger)
	}
	if got := s.Must(user, "GET", "nenapu/version", nil); got["version"] != version.Version {
		t.Fatalf("got %v", got)
	}
}

func TestCommandSaysTheVersion(t *testing.T) {
	if got := app.New().RootCmd.Version; got != version.Version {
		t.Fatalf("got %q", got)
	}
}
