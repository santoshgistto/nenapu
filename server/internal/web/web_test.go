package web_test

import (
	"io/fs"
	"net/http"
	"strings"
	"testing"
	"testing/fstest"

	"ganigeorgiev.com/pocketbase/pocketbase/tests"

	"nenapu/server/internal/testutil"
	"nenapu/server/internal/web"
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

// The repository carries no web build, so the binary under test serves
// the placeholder.
func TestRootServesPlaceholderWithoutAWebBuild(t *testing.T) {
	get(t, "root", "/", []string{"<title>Nenapu</title>", "Server is running."}, nil)
}

func TestUnknownPathFallsBack(t *testing.T) {
	get(t, "app route", "/albums/123", []string{"<title>Nenapu</title>"}, nil)
}

func TestApiNotShadowed(t *testing.T) {
	get(t, "health", "/api/health", []string{`"code":200`}, []string{"<title>Nenapu</title>"})
}

func TestSiteUsesTheWebBuildWhenThereIsOne(t *testing.T) {
	build := fstest.MapFS{
		"index.html":   {Data: []byte("<title>Nenapu</title> the real gallery")},
		"main.dart.js": {Data: []byte("console.log('app')")},
		".gitkeep":     {Data: nil},
	}
	placeholder := fstest.MapFS{"index.html": {Data: []byte("placeholder")}}

	site := web.Site(build, placeholder)
	body, err := fs.ReadFile(site, "index.html")
	if err != nil || !strings.Contains(string(body), "the real gallery") {
		t.Fatalf("index.html = %q, %v; want the web build", body, err)
	}
	if _, err := fs.ReadFile(site, "main.dart.js"); err != nil {
		t.Fatalf("main.dart.js missing from site: %v", err)
	}
}

func TestSiteFallsBackToPlaceholderWhenTheBuildIsEmpty(t *testing.T) {
	empty := fstest.MapFS{".gitkeep": {Data: nil}}
	placeholder := fstest.MapFS{"index.html": {Data: []byte("placeholder")}}

	body, err := fs.ReadFile(web.Site(empty, placeholder), "index.html")
	if err != nil || string(body) != "placeholder" {
		t.Fatalf("index.html = %q, %v; want the placeholder", body, err)
	}
}
