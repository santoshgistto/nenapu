package disk

import (
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
)

func post(t *testing.T, free int64, kind string, size int, status int) {
	t.Helper()
	(&tests.ApiScenario{
		Name:    kind,
		Method:  http.MethodPost,
		URL:     "/there",
		Body:    strings.NewReader(strings.Repeat("x", size)),
		Headers: map[string]string{"Content-Type": kind},
		TestAppFactory: func(t testing.TB) *tests.TestApp {
			app, err := tests.NewTestApp()
			if err != nil {
				t.Fatal(err)
			}
			register(app, func(string) (Room, error) { return Room{Free: free}, nil })
			app.OnServe().BindFunc(func(se *core.ServeEvent) error {
				se.Router.POST("/there", func(e *core.RequestEvent) error {
					return e.JSON(200, map[string]bool{"taken": true})
				}).Bind(apis.BodyLimit(10 << 20))
				return se.Next()
			})
			return app
		},
		ExpectedStatus:  status,
		ExpectedContent: []string{"{"},
	}).Test(t)
}

func TestAnUploadThatDoesNotFitIsRefused(t *testing.T) {
	const form = "multipart/form-data; boundary=x"
	const size = 2 << 20
	post(t, Reserve+2*size, form, size, 200)
	post(t, Reserve+2*size-1, form, size, http.StatusInsufficientStorage)
	// What frees room again, or is only a word.
	post(t, 0, form, 1000, 200)
	post(t, 0, "application/json", size, 200)
}

func TestThereIsRoomHere(t *testing.T) {
	room, err := Of(t.TempDir())
	if err != nil || room.Total <= 0 || room.Free > room.Total {
		t.Fatalf("got %+v, %v", room, err)
	}
}

func TestFilesArriveInTheDataFolder(t *testing.T) {
	data := t.TempDir()
	t.Setenv("TMPDIR", os.TempDir())
	left := filepath.Join(data, tempDir, "left")
	if err := os.MkdirAll(left, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := useOwnTemp(data); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(left); !os.IsNotExist(err) {
		t.Fatal("what a server left behind is still there")
	}
	if got := os.TempDir(); filepath.Dir(got) != data {
		t.Fatalf("files arrive in %s", got)
	}
}
