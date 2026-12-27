package report_test

import (
	"errors"
	"strings"
	"testing"
	"time"

	"nenapu/server/internal/report"
	"nenapu/server/internal/testutil"
)

func TestAReportHasNothingPrivate(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	testutil.CreateUser(t, app, "amma@example.com")
	settings := app.Settings()
	settings.Logs.MinLevel = 0
	settings.Logs.MaxDays = 5
	app.Logger().Error("Could not store the file", "error",
		errors.New(`open /home/amma/pb_data/storage/abc/IMG_2024.jpg: no space left, asked by amma@example.com at 192.168.1.20:8090 for "Beach with Ravi" 15char0123456789`))
	time.Sleep(4 * time.Second)

	var out strings.Builder
	if err := report.Write(&out, app); err != nil {
		t.Fatal(err)
	}
	got := out.String()
	for _, want := range []string{"Server development", "Accounts: 1", "Photos: 0", "Could not store the file", "no space left"} {
		if !strings.Contains(got, want) {
			t.Errorf("%q is missing", want)
		}
	}
	for _, private := range []string{"amma", "Ravi", "IMG_", "192.168", "0123456789"} {
		if strings.Contains(got, private) {
			t.Errorf("it says %q", private)
		}
	}
	if t.Failed() {
		t.Log(got)
	}
}
