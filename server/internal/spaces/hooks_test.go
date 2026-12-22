package spaces_test

import (
	"net/http"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/dbx"

	"nenapu/server/internal/spaces"
	"nenapu/server/internal/testutil"
)

func TestUserGetsPersonalSpace(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()

	u := testutil.CreateUser(t, app, "a@example.com")

	s, err := spaces.PersonalSpace(app, u.Id)
	if err != nil {
		t.Fatalf("personal space: %v", err)
	}
	if s.GetString("kind") != "personal" || s.GetString("owner") != u.Id {
		t.Fatalf("wrong space: kind=%q owner=%q", s.GetString("kind"), s.GetString("owner"))
	}
	if s.GetString("name") != "Personal" {
		t.Fatalf("name = %q, want Personal", s.GetString("name"))
	}

	m, err := app.FindFirstRecordByFilter("space_members",
		"space = {:s} && user = {:u}", dbx.Params{"s": s.Id, "u": u.Id})
	if err != nil || m.GetString("role") != "owner" {
		t.Fatalf("owner membership missing: %v", err)
	}
}

func TestEachUserGetsExactlyOnePersonalSpace(t *testing.T) {
	app := testutil.NewTestApp(t)
	defer app.Cleanup()

	testutil.CreateUser(t, app, "a@example.com")
	testutil.CreateUser(t, app, "b@example.com")

	n, err := app.CountRecords("spaces")
	if err != nil || n != 2 {
		t.Fatalf("spaces = %d (%v), want 2", n, err)
	}
}

func TestSpacesInvisibleToOtherUsers(t *testing.T) {
	app := testutil.NewTestApp(t)
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	aSpace, _ := spaces.PersonalSpace(app, a.Id)
	bSpace, _ := spaces.PersonalSpace(app, b.Id)

	(&tests.ApiScenario{
		Name:               "B lists spaces and sees only their own",
		Method:             http.MethodGet,
		URL:                "/api/collections/spaces/records",
		Headers:            map[string]string{"Authorization": testutil.AuthToken(t, b)},
		TestAppFactory:     func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:     200,
		ExpectedContent:    []string{`"totalItems":1`, bSpace.Id},
		NotExpectedContent: []string{aSpace.Id},
	}).Test(t)
}

func TestGuestSeesNoSpaces(t *testing.T) {
	app := testutil.NewTestApp(t)
	testutil.CreateUser(t, app, "a@example.com")

	(&tests.ApiScenario{
		Name:            "guest lists spaces",
		Method:          http.MethodGet,
		URL:             "/api/collections/spaces/records",
		TestAppFactory:  func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:  200,
		ExpectedContent: []string{`"totalItems":0`},
	}).Test(t)
}

func TestClientCannotCreateSpace(t *testing.T) {
	app := testutil.NewTestApp(t)
	a := testutil.CreateUser(t, app, "a@example.com")

	(&tests.ApiScenario{
		Name:            "A tries to create a space",
		Method:          http.MethodPost,
		URL:             "/api/collections/spaces/records",
		Body:            strings.NewReader(`{"name":"x","kind":"shared","owner":"` + a.Id + `"}`),
		Headers:         map[string]string{"Authorization": testutil.AuthToken(t, a), "Content-Type": "application/json"},
		TestAppFactory:  func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:  403,
		ExpectedContent: []string{`"data":{}`},
	}).Test(t)
}

func TestClientCannotAddThemselvesToAnotherSpace(t *testing.T) {
	app := testutil.NewTestApp(t)
	a := testutil.CreateUser(t, app, "a@example.com")
	b := testutil.CreateUser(t, app, "b@example.com")
	aSpace, _ := spaces.PersonalSpace(app, a.Id)

	(&tests.ApiScenario{
		Name:            "B tries to join A's space",
		Method:          http.MethodPost,
		URL:             "/api/collections/space_members/records",
		Body:            strings.NewReader(`{"space":"` + aSpace.Id + `","user":"` + b.Id + `","role":"member"}`),
		Headers:         map[string]string{"Authorization": testutil.AuthToken(t, b), "Content-Type": "application/json"},
		TestAppFactory:  func(testing.TB) *tests.TestApp { return app },
		ExpectedStatus:  403,
		ExpectedContent: []string{`"data":{}`},
	}).Test(t)
}
