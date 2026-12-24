package assets_test

import (
	"encoding/json"
	"io"
	"net/http"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"

	"nenapu/server/internal/testutil"
)

type month struct {
	Month string         `json:"month"`
	Count int            `json:"count"`
	Cover map[string]any `json:"cover"`
}

// months asks for the caller's months and returns what came back.
func months(t *testing.T, app *tests.TestApp, as *core.Record, query string, status int) []month {
	t.Helper()
	headers := map[string]string{}
	if as != nil {
		headers["Authorization"] = testutil.AuthToken(t, as)
	}
	var got struct {
		Items []month `json:"items"`
	}
	want := `"items":[`
	if status != http.StatusOK {
		want = `"data":{}`
	}
	(&tests.ApiScenario{
		Name:                  "months" + query,
		Method:                http.MethodGet,
		URL:                   "/api/nenapu/timeline/months" + query,
		Headers:               headers,
		TestAppFactory:        func(testing.TB) *tests.TestApp { return app },
		DisableTestAppCleanup: true,
		ExpectedStatus:        status,
		ExpectedContent:       []string{want},
		AfterTestFunc: func(t testing.TB, _ *tests.TestApp, res *http.Response) {
			body, err := io.ReadAll(res.Body)
			if err != nil {
				t.Fatal(err)
			}
			if err := json.Unmarshal(body, &got); err != nil {
				t.Fatal(err)
			}
		},
	}).Test(t)
	return got.Items
}

// takenAt seeds an asset of owner taken at the given time, or at no
// known time when it is empty.
func takenAt(t *testing.T, app core.App, owner *core.Record, name, when string) *core.Record {
	t.Helper()
	r := seedAsset(t, app, owner, shaOf(name))
	r.Set("taken_at", when)
	if err := app.Save(r); err != nil {
		t.Fatal(err)
	}
	return r
}

func TestMonthsCountsNewestFirst(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	takenAt(t, app, a, "1", "2024-03-05 10:00:00.000Z")
	newest := takenAt(t, app, a, "2", "2024-03-09 10:00:00.000Z")
	takenAt(t, app, a, "3", "2024-03-07 10:00:00.000Z")
	old := takenAt(t, app, a, "4", "1998-12-31 10:00:00.000Z")

	got := months(t, app, a, "", 200)
	if len(got) != 2 || got[0].Month != "2024-03" || got[0].Count != 3 ||
		got[1].Month != "1998-12" || got[1].Count != 1 {
		t.Fatalf("months = %+v", got)
	}
	if got[0].Cover["id"] != newest.Id || got[1].Cover["id"] != old.Id {
		t.Fatalf("covers = %v, %v", got[0].Cover["id"], got[1].Cover["id"])
	}
	if got[0].Cover["original"] == "" || got[0].Cover["collectionName"] != "assets" {
		t.Fatalf("cover is not a whole record: %v", got[0].Cover)
	}
}

func TestMonthsFollowTheCallersClock(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	takenAt(t, app, a, "new year in India", "2023-12-31 20:00:00.000Z")

	for query, want := range map[string]string{"": "2023-12", "?offset=330": "2024-01", "?offset=-300": "2023-12"} {
		if got := months(t, app, a, query, 200); len(got) != 1 || got[0].Month != want {
			t.Errorf("%q: months = %+v, want %s", query, got, want)
		}
	}
}

func TestMonthsUseUploadDateWithoutATakenDate(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	r := takenAt(t, app, a, "scan", "")

	want := r.GetDateTime("created").Time().Format("2006-01")
	if got := months(t, app, a, "", 200); len(got) != 1 || got[0].Month != want {
		t.Fatalf("months = %+v, want %s", got, want)
	}
}

func TestMonthsAreTheCallersOwn(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	takenAt(t, app, a, "1", "2024-03-05 10:00:00.000Z")

	if got := months(t, app, b, "", 200); len(got) != 0 {
		t.Fatalf("B sees %+v", got)
	}
}

func TestMonthsRefuses(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()
	a := testutil.CreateUser(t, app, "a@example.com")
	months(t, app, nil, "", 401)
	for _, offset := range []string{"x", "841", "-841"} {
		months(t, app, a, "?offset="+offset, 400)
	}
}
