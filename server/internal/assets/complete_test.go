package assets_test

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"net/http"
	"os"
	"path/filepath"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tests"

	"nenapu/server/internal/testutil"
)

func fingerprint(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

type library struct {
	*testutil.Server
	t   *testing.T
	app *tests.TestApp
	me  *core.Record
}

func newLibrary(t *testing.T) *library {
	app := testutil.NewTestApp(t)
	t.Cleanup(app.Cleanup)
	return &library{testutil.Serve(t, app), t, app, testutil.CreateUser(t, app, "me@example.com")}
}

func (l *library) backUp(file []byte) string {
	l.t.Helper()
	code, answer := l.Send(l.me, "POST", "collections/assets/records",
		map[string]string{"owner": l.me.Id, "sha256": fingerprint(file), "kind": "photo"}, "original", "photo.jpg", file)
	if code != http.StatusOK {
		l.t.Fatal(code, answer)
	}
	return answer["id"].(string)
}

func (l *library) complete(as *core.Record, id string, file []byte) (int, map[string]any) {
	l.t.Helper()
	return l.Send(as, "POST", "nenapu/assets/"+id+"/original", map[string]string{"sha256": fingerprint(file)}, "original", "photo.jpg", file)
}

func (l *library) asset(id string) *core.Record {
	l.t.Helper()
	r, err := l.app.FindRecordById("assets", id)
	if err != nil {
		l.t.Fatal(err)
	}
	return r
}

// stored is the file on disk, and how many there are.
func (l *library) stored(id string) ([]byte, int) {
	l.t.Helper()
	r := l.asset(id)
	dir := filepath.Join(l.app.DataDir(), "storage", r.BaseFilesPath())
	raw, err := os.ReadFile(filepath.Join(dir, r.GetString("original")))
	if err != nil {
		l.t.Fatal(err)
	}
	names, err := filepath.Glob(filepath.Join(dir, "photo_*.jpg"))
	if err != nil {
		l.t.Fatal(err)
	}
	return raw, len(names)
}

// whole is a file of some length, with a place in the middle.
func whole(length int) (file []byte, at int) {
	file = make([]byte, length)
	for i := range file {
		file[i] = byte(i%251) + 1
	}
	at = length / 2
	copy(file[at:], "GPS 12.9716N 77.5946E")
	return file, at
}

func blank(file []byte, at int, with string) []byte {
	file = bytes.Clone(file)
	copy(file[at:], with)
	return file
}

func TestTheWholeFileReplacesTheBlankedOne(t *testing.T) {
	l := newLibrary(t)
	photo, at := whole(200_000)
	video, atVideo := whole(131_072 + 4)
	for name, c := range map[string]struct{ whole, blanked []byte }{
		"photo": {photo, blank(photo, at, string(make([]byte, 21)))},
		// Across the border of two chunks that are compared.
		"video": {video, blank(video, atVideo-4, "free"+string(make([]byte, 17)))},
		"tiny":  {[]byte("a place b"), []byte("a \x00\x00\x00\x00\x00 b")},
	} {
		id := l.backUp(c.blanked)
		l.Must(l.me, "PATCH", "collections/assets/records/"+id, map[string]any{"favorite": true})
		before := l.asset(id)
		if code, answer := l.complete(l.me, id, c.whole); code != 200 || answer["replaced"] != true {
			t.Fatal(name, code, answer)
		}
		r := l.asset(id)
		if r.GetString("sha256") != fingerprint(c.whole) || r.GetString("earlier_sha256") != fingerprint(c.blanked) ||
			!r.GetBool("favorite") || r.GetInt("bytes") != before.GetInt("bytes") {
			t.Error(name, r.FieldsData())
		}
		// PocketBase deletes the earlier file in the background.
		for i := 0; ; i++ {
			raw, files := l.stored(id)
			if !bytes.Equal(raw, c.whole) {
				t.Fatal(name, "another file is stored")
			}
			if files == 1 {
				break
			}
			if i == 100 {
				t.Fatal(name, files, "files are left")
			}
			time.Sleep(20 * time.Millisecond)
		}

		// Sent again, because the answer was lost.
		if code, _ := l.complete(l.me, id, c.whole); code != 200 || l.asset(id).GetString("earlier_sha256") != fingerprint(c.blanked) {
			t.Error(name, code)
		}
		// Whichever a phone has, it is here.
		for _, file := range [][]byte{c.whole, c.blanked} {
			if got := l.Must(l.me, "GET", "nenapu/assets/exists?sha256="+fingerprint(file), nil); got["id"] != id || got["sha256"] != fingerprint(c.whole) {
				t.Error(name, got)
			}
			code, answer := l.Send(l.me, "POST", "collections/assets/records",
				map[string]string{"owner": l.me.Id, "sha256": fingerprint(file), "kind": "photo"}, "original", "photo.jpg", file)
			if data, _ := answer["data"].(map[string]any); code != 400 || data["sha256"].(map[string]any)["code"] != "validation_not_unique" {
				t.Error(name, code, answer)
			}
		}
	}
}

func TestAnythingElseIsRefused(t *testing.T) {
	l := newLibrary(t)
	photo, at := whole(200_000)
	blanked := blank(photo, at, string(make([]byte, 21)))
	id := l.backUp(blanked)
	edited := bytes.Clone(photo)
	edited[150_000]++
	for name, file := range map[string][]byte{
		"one other byte": edited,
		"longer":         append(bytes.Clone(photo), 1),
		"shorter":        photo[:len(photo)-1],
		"another photo":  bytes.Repeat([]byte("x"), len(photo)),
	} {
		if code, answer := l.complete(l.me, id, file); code != 409 || answer["reason"] != "different" {
			t.Error(name, code, answer)
		}
	}
	if raw, files := l.stored(id); !bytes.Equal(raw, blanked) || files != 1 || l.asset(id).GetString("sha256") != fingerprint(blanked) {
		t.Fatal("the stored file changed")
	}

	if code, _ := l.complete(testutil.CreateUser(t, l.app, "you@example.com"), id, photo); code != 404 {
		t.Error("somebody else", code)
	}
	if code, _ := l.complete(nil, id, photo); code != 401 {
		t.Error("a guest", code)
	}
	if code, _ := l.complete(l.me, "nothing", photo); code != 404 {
		t.Error("gone", code)
	}
	// What arrives is not what was sent.
	code, _ := l.Send(l.me, "POST", "nenapu/assets/"+id+"/original", map[string]string{"sha256": fingerprint(photo)}, "original", "photo.jpg", photo[:1000])
	if code != 400 {
		t.Error("cut off", code)
	}
	if code, _ := l.Call(l.me, "POST", "nenapu/assets/"+id+"/original", map[string]any{}); code != 400 {
		t.Error("no file", code)
	}

	// A whole file is not replaced by a blanked one.
	if code, _ := l.complete(l.me, id, photo); code != 200 {
		t.Fatal(code)
	}
	other := blank(photo, at+5, "\x00\x00")
	if code, answer := l.complete(l.me, id, other); code != 409 || answer["reason"] != "different" {
		t.Error("less complete", code, answer)
	}
	if raw, _ := l.stored(id); !bytes.Equal(raw, photo) {
		t.Error("the whole file was lost")
	}
}

func TestTheWholeFileIsHereAlready(t *testing.T) {
	l := newLibrary(t)
	photo, at := whole(5000)
	id := l.backUp(blank(photo, at, string(make([]byte, 21))))
	l.insertPhoto(photo, nil)
	if code, answer := l.complete(l.me, id, photo); code != 409 || answer["reason"] != "known" {
		t.Error(code, answer)
	}
}

func TestAPhotoInTheTrashIsCompletedToo(t *testing.T) {
	l := newLibrary(t)
	photo, at := whole(5000)
	id := l.backUp(blank(photo, at, string(make([]byte, 21))))
	if _, err := l.app.DB().Update("assets", dbx.Params{"trashed_at": "2026-12-01 10:00:00.000Z"}, dbx.HashExp{"id": id}).Execute(); err != nil {
		t.Fatal(err)
	}
	if code, _ := l.complete(l.me, id, photo); code != 200 || l.asset(id).GetDateTime("trashed_at").IsZero() {
		t.Error(code)
	}
}

// The phone asks for these before it corrects them, in the trash too.
func TestAPhoneCorrectsWhatItKnowsBetter(t *testing.T) {
	l := newLibrary(t)
	photo, _ := whole(5000)
	id := l.backUp(photo)
	if _, err := l.app.DB().Update("assets", dbx.Params{"trashed_at": "2026-12-01 10:00:00.000Z"}, dbx.HashExp{"id": id}).Execute(); err != nil {
		t.Fatal(err)
	}
	look := func() map[string]any {
		return l.Must(l.me, "GET", "nenapu/assets/exists?sha256="+fingerprint(photo), nil)
	}
	if got := look(); got["taken_from"] != "" || got["taken_at"] != "" || got["lat"] != 0.0 || got["trashed"] != true {
		t.Error(got)
	}
	l.Must(l.me, "PATCH", "collections/assets/records/"+id, map[string]any{
		"taken_at": "2022-03-19 06:30:00.000Z", "taken_from": "name", "lat": 12.5, "lon": 77.5})
	if got := look(); got["taken_from"] != "name" || got["taken_at"] != "2022-03-19 06:30:00.000Z" ||
		got["lat"] != 12.5 || got["lon"] != 77.5 || got["trashed"] != true {
		t.Error(got)
	}
	// What an older server does not answer tells the app not to offer it.
	if got := l.Must(l.me, "GET", "nenapu/assets/exists?sha256="+fingerprint([]byte("none")), nil); got["taken_from"] != "" {
		t.Error(got)
	}
}

func TestFilesStayAsTheyAre(t *testing.T) {
	l := newLibrary(t)
	photo, _ := whole(5000)
	id := l.backUp(photo)
	path := "collections/assets/records/" + id
	jpeg := []byte("\xff\xd8\xff\xe0\x00\x10JFIF\x00")

	if got := l.Must(l.me, "GET", "nenapu/assets/exists?sha256="+fingerprint(photo), nil); got["preview"] != false {
		t.Error(got)
	}
	if code, answer := l.Send(l.me, "PATCH", path, nil, "preview", "p.jpg", jpeg); code != 200 {
		t.Fatal("a missing preview cannot be added", code, answer)
	}
	if got := l.Must(l.me, "GET", "nenapu/assets/exists?sha256="+fingerprint(photo), nil); got["preview"] != true {
		t.Error(got)
	}
	for _, field := range []string{"original", "preview"} {
		if code, _ := l.Send(l.me, "PATCH", path, nil, field, "p.jpg", jpeg); code != 400 {
			t.Error(field, code)
		}
	}
	if code, _ := l.Call(l.me, "PATCH", path, map[string]any{"preview": nil}); code != 400 {
		t.Error("the preview was removed", code)
	}
	l.Must(l.me, "PATCH", path, map[string]any{"earlier_sha256": fingerprint(jpeg), "taken_from": "name", "lat": 12.5})
	if r := l.asset(id); r.GetString("earlier_sha256") != "" || r.GetString("taken_from") != "name" || r.GetFloat("lat") != 12.5 {
		t.Error(r.FieldsData())
	}
}
