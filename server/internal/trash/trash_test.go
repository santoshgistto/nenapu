package trash_test

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"

	"nenapu/server/internal/testutil"
	"nenapu/server/internal/trash"
)

type server struct {
	*testutil.Server
	t   *testing.T
	app *tests.TestApp
}

func start(t *testing.T) *server {
	a := testutil.NewTestApp(t)
	t.Cleanup(a.Cleanup)
	return &server{testutil.Serve(t, a), t, a}
}

var number int

func (s *server) photo(owner *core.Record) string {
	s.t.Helper()
	number++
	col, err := s.app.FindCollectionByNameOrId("assets")
	if err != nil {
		s.t.Fatal(err)
	}
	f, err := filesystem.NewFileFromBytes([]byte("0123456789"), "photo.jpg")
	if err != nil {
		s.t.Fatal(err)
	}
	r := core.NewRecord(col)
	r.Load(map[string]any{"owner": owner.Id, "sha256": fmt.Sprintf("%064x", number), "kind": "photo", "favorite": true})
	r.Set("original", f)
	if err := s.app.Save(r); err != nil {
		s.t.Fatal(err)
	}
	return r.Id
}

// trashedAt is "" outside the trash, and "gone" without the photo.
func (s *server) trashedAt(id string) string {
	s.t.Helper()
	r, err := s.app.FindRecordById("assets", id)
	if err != nil {
		return "gone"
	}
	return r.GetDateTime("trashed_at").String()
}

// since moves the time a photo was deleted into the past.
func (s *server) since(id string, days float64) {
	s.t.Helper()
	at := time.Now().UTC().Add(-time.Duration(days * 24 * float64(time.Hour))).Format("2006-01-02 15:04:05.000Z")
	if _, err := s.app.DB().Update("assets", dbx.Params{"trashed_at": at}, dbx.HashExp{"id": id}).Execute(); err != nil {
		s.t.Fatal(err)
	}
}

func assets(ids ...string) map[string]any { return map[string]any{"assets": ids} }

// everything asks to empty the trash as it is now.
func (s *server) everything(as *core.Record) map[string]any {
	s.t.Helper()
	return map[string]any{"all": true, "until": s.Must(as, "GET", "nenapu/trash?summary=1", nil)["until"]}
}

func list(answer map[string]any) []string {
	ids := []string{}
	for _, item := range answer["items"].([]any) {
		ids = append(ids, item.(map[string]any)["id"].(string))
	}
	return ids
}

func TestInAndOut(t *testing.T) {
	s := start(t)
	a, b := testutil.CreateUser(t, s.app, "a@example.com"), testutil.CreateUser(t, s.app, "b@example.com")
	one, two, kept, theirs := s.photo(a), s.photo(a), s.photo(a), s.photo(b)

	got := s.Must(a, "POST", "nenapu/trash", assets(one, two, two, theirs, "nothing"))
	if n := len(got["changed"].([]any)); n != 2 {
		t.Fatal(got)
	}
	if s.trashedAt(theirs) != "" || s.trashedAt(kept) != "" {
		t.Fatal("others were moved")
	}
	s.since(one, 2)
	first := s.trashedAt(one)
	if got := s.Must(a, "POST", "nenapu/trash", assets(one)); len(got["changed"].([]any)) != 0 || s.trashedAt(one) != first {
		t.Fatal("a second time counts again")
	}

	got = s.Must(a, "GET", "nenapu/trash", nil)
	if !slices.Equal(list(got), []string{two, one}) || got["total"] != 2.0 || got["bytes"] != 20.0 || got["more"] != false || got["days"] != 30.0 {
		t.Fatal(got)
	}
	if got := s.Must(a, "GET", "nenapu/trash?summary=1", nil); len(list(got)) != 0 || got["total"] != 2.0 || got["bytes"] != 20.0 {
		t.Fatal(got)
	}
	if got := s.Must(b, "GET", "nenapu/trash", nil); len(list(got)) != 0 || got["bytes"] != 0.0 {
		t.Fatal(got)
	}
	if got := s.Must(b, "POST", "nenapu/trash/restore", assets(one)); len(got["changed"].([]any)) != 0 || s.trashedAt(one) == "" {
		t.Fatal("somebody else restored it")
	}
	if got := s.Must(a, "POST", "nenapu/trash/restore", assets(one, kept)); fmt.Sprint(got["changed"]) != "["+one+"]" {
		t.Fatal(got)
	}
	r, _ := s.app.FindRecordById("assets", one)
	if s.trashedAt(one) != "" || !r.GetBool("favorite") {
		t.Fatal("not as it was")
	}

	for _, path := range []string{"nenapu/trash", "nenapu/trash/restore", "nenapu/trash/delete"} {
		if code, _ := s.Call(nil, "POST", path, assets(one)); code != 401 {
			t.Errorf("a guest, %s: %d", path, code)
		}
		if code, _ := s.Call(a, "POST", path, assets(make([]string, 501)...)); code != 400 {
			t.Errorf("too many, %s: %d", path, code)
		}
	}
	if code, _ := s.Call(a, "GET", "nenapu/trash?page=0", nil); code != 400 {
		t.Error(code)
	}
}

func TestAnOlderAppDeletes(t *testing.T) {
	s := start(t)
	a, b := testutil.CreateUser(t, s.app, "a@example.com"), testutil.CreateUser(t, s.app, "b@example.com")
	p := s.photo(a)
	path := "collections/assets/records/" + p
	if code, _ := s.Call(b, "DELETE", path, nil); code != 404 || s.trashedAt(p) != "" {
		t.Fatal(code)
	}
	for range 2 {
		if code, _ := s.Call(a, "DELETE", path, nil); code != 204 {
			t.Fatal(code)
		}
	}
	if at := s.trashedAt(p); at == "" || at == "gone" {
		t.Fatal(at)
	}
	if got := s.Must(a, "GET", "collections/assets/records", nil); len(list(got)) != 0 {
		t.Fatal("the app still lists it")
	}
}

func TestDeletingForGood(t *testing.T) {
	s := start(t)
	a, b := testutil.CreateUser(t, s.app, "a@example.com"), testutil.CreateUser(t, s.app, "b@example.com")
	gone, stays, kept, theirs := s.photo(a), s.photo(a), s.photo(a), s.photo(b)
	s.Must(a, "POST", "nenapu/trash", assets(gone, stays))
	s.Must(b, "POST", "nenapu/trash", assets(theirs))
	r, _ := s.app.FindRecordById("assets", gone)
	file := filepath.Join(s.app.DataDir(), "storage", r.BaseFilesPath(), r.GetString("original"))
	if _, err := os.Stat(file); err != nil {
		t.Fatal(err)
	}

	if got := s.Must(a, "POST", "nenapu/trash/delete", assets(gone, kept, theirs)); got["deleted"] != 1.0 {
		t.Fatal(got)
	}
	if s.trashedAt(gone) != "gone" || s.trashedAt(kept) != "" || s.trashedAt(theirs) == "gone" {
		t.Fatal("deleted the wrong ones")
	}
	if n, _ := s.app.CountRecords("space_assets", dbx.HashExp{"asset": gone}); n != 0 {
		t.Fatal("it left something behind")
	}
	// PocketBase deletes files in the background.
	for i := 0; ; i++ {
		if _, err := os.Stat(file); errors.Is(err, os.ErrNotExist) {
			break
		}
		if i == 100 {
			t.Fatal("the file is still there")
		}
		time.Sleep(20 * time.Millisecond)
	}

	for _, body := range []map[string]any{{}, {"all": true}, {"assets": []string{stays}, "all": true, "until": "2099-01-01 00:00:00.000Z"}} {
		if code, _ := s.Call(a, "POST", "nenapu/trash/delete", body); code != 400 {
			t.Errorf("%v: %d", body, code)
		}
	}
	if s.trashedAt(stays) == "gone" {
		t.Fatal("deleted all the same")
	}
}

func TestEmptyingAFullTrash(t *testing.T) {
	s := start(t)
	a, b := testutil.CreateUser(t, s.app, "a@example.com"), testutil.CreateUser(t, s.app, "b@example.com")
	var ids []string
	for range 250 {
		ids = append(ids, s.photo(a))
	}
	kept, theirs := s.photo(a), s.photo(b)
	s.Must(a, "POST", "nenapu/trash", assets(ids...))
	s.Must(b, "POST", "nenapu/trash", assets(theirs))
	one, two := s.Must(a, "GET", "nenapu/trash", nil), s.Must(a, "GET", "nenapu/trash?page=2", nil)
	if len(list(one)) != 200 || one["more"] != true || len(list(two)) != 50 || two["more"] != false || one["total"] != 250.0 {
		t.Fatal(len(list(one)), len(list(two)))
	}
	if got := s.Must(a, "POST", "nenapu/trash/delete", s.everything(a)); got["deleted"] != 250.0 {
		t.Fatal(got)
	}
	if s.trashedAt(kept) != "" || s.trashedAt(theirs) == "gone" {
		t.Fatal("deleted too much")
	}
}

// A request that runs out of time says so, and can be repeated.
func TestEmptyingInParts(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	s.Must(a, "POST", "nenapu/trash", assets(s.photo(a), s.photo(a)))
	restore := trash.SetMaxDeleting(-time.Second)
	got := s.Must(a, "POST", "nenapu/trash/delete", s.everything(a))
	restore()
	if got["deleted"] != 0.0 || got["more"] != true {
		t.Fatal(got)
	}
	got = s.Must(a, "POST", "nenapu/trash/delete", s.everything(a))
	if got["deleted"] != 2.0 || got["more"] != false {
		t.Fatal(got)
	}
}

func TestCleanup(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	old, stuck, recent, kept := s.photo(a), s.photo(a), s.photo(a), s.photo(a)
	s.Must(a, "POST", "nenapu/trash", assets(old, stuck, recent))
	s.since(old, 31)
	s.since(stuck, 31)
	s.since(recent, 29)
	refuse := true
	s.app.OnRecordDelete("assets").BindFunc(func(e *core.RecordEvent) error {
		if e.Record.Id == stuck && refuse {
			return errors.New("stuck")
		}
		return e.Next()
	})
	if n, err := trash.Cleanup(s.app, time.Now()); n != 1 || err == nil || !strings.Contains(err.Error(), "stuck") {
		t.Fatal(n, err)
	}
	if s.trashedAt(old) != "gone" || s.trashedAt(stuck) == "gone" || s.trashedAt(recent) == "gone" || s.trashedAt(kept) != "" {
		t.Fatal("the wrong ones")
	}
	refuse = false
	if n, err := trash.Cleanup(s.app, time.Now()); n != 1 || err != nil {
		t.Fatal(n, err)
	}
}

// Whoever comes first, a photo is either back whole or gone.
func TestRestoringDuringTheCleanup(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	var ids []string
	for range 40 {
		id := s.photo(a)
		ids = append(ids, id)
	}
	s.Must(a, "POST", "nenapu/trash", assets(ids...))
	for _, id := range ids {
		s.since(id, 31)
	}
	restored := make([]map[string]any, len(ids))
	var wg sync.WaitGroup
	wg.Go(func() { _, _ = trash.Cleanup(s.app, time.Now()) })
	wg.Go(func() {
		for i := len(ids) - 1; i >= 0; i-- {
			_, restored[i] = s.Call(a, "POST", "nenapu/trash/restore", assets(ids[i]))
		}
	})
	wg.Wait()
	for i, id := range ids {
		said := len(restored[i]["changed"].([]any)) == 1
		links, _ := s.app.CountRecords("space_assets", dbx.HashExp{"asset": id})
		if at := s.trashedAt(id); said && (at != "" || links != 1) || !said && at != "gone" {
			t.Errorf("said %v, is %q with %d links", said, at, links)
		}
	}
}

// What is deleted while somebody is asked whether to empty the trash was
// not part of the question.
func TestEmptyingSparesWhatCameLater(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	one, later := s.photo(a), s.photo(a)
	s.Must(a, "POST", "nenapu/trash", assets(one))
	asked := s.everything(a)
	time.Sleep(5 * time.Millisecond)
	s.Must(a, "POST", "nenapu/trash", assets(later))
	if got := s.Must(a, "POST", "nenapu/trash/delete", asked); got["deleted"] != 1.0 || got["more"] != false {
		t.Fatal(got)
	}
	if s.trashedAt(one) != "gone" || s.trashedAt(later) == "gone" {
		t.Fatal("the wrong one")
	}
}

// A machine without a clock of its own started 40 days in the past.
func TestAClockThatIsPutRight(t *testing.T) {
	s := start(t)
	a := testutil.CreateUser(t, s.app, "a@example.com")
	old, fresh, before := s.photo(a), s.photo(a), s.photo(a)
	s.Must(a, "POST", "nenapu/trash", assets(old, fresh, before))
	s.since(old, 45)
	s.since(fresh, 40)
	s.since(before, 3)
	kept := s.trashedAt(before)

	now := time.Now()
	started := now.Add(-40*24*time.Hour - 10*time.Minute)
	if err := trash.SetRight(s.app, started, 20*time.Minute, now); err != nil {
		t.Fatal(err)
	}
	if n, err := trash.Cleanup(s.app, now); n != 1 || err != nil {
		t.Fatal(n, err)
	}
	if s.trashedAt(old) != "gone" || s.trashedAt(fresh) == "gone" || s.trashedAt(before) != kept {
		t.Fatal(s.trashedAt(old), s.trashedAt(fresh), s.trashedAt(before))
	}
	// Without a jump nothing moves.
	at := s.trashedAt(fresh)
	if err := trash.SetRight(s.app, now.Add(-time.Hour), time.Hour, now); err != nil || s.trashedAt(fresh) != at {
		t.Fatal(err)
	}
}
