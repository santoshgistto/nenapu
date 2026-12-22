package web_test

import (
	"net/http"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/tests"

	"nenapu/server/internal/testutil"
)

func get(t *testing.T, name, url string, want, notWant []string) {
	t.Helper()
	(&tests.ApiScenario{
		Name:               name,
		Method:             http.MethodGet,
		URL:                url,
		TestAppFactory:     func(tb testing.TB) *tests.TestApp { return testutil.NewTestApp(tb) },
		ExpectedStatus:     200,
		ExpectedContent:    want,
		NotExpectedContent: notWant,
	}).Test(t)
}

func TestRootServesShell(t *testing.T) {
	get(t, "root", "/", []string{"<title>Nenapu</title>", "Server is running."}, nil)
}

func TestUnknownPathFallsBack(t *testing.T) {
	get(t, "app route", "/albums/123", []string{"<title>Nenapu</title>"}, nil)
}

func TestApiNotShadowed(t *testing.T) {
	get(t, "health", "/api/health", []string{`"code":200`}, []string{"<title>Nenapu</title>"})
}
