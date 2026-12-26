package assets_test

import (
	"bytes"
	"errors"
	"net/http"
	"os"
	"path/filepath"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/assets"
	"nenapu/server/internal/testutil"
)

func set(t *testing.T, l *library, id string, values dbx.Params) {
	t.Helper()
	if _, err := l.app.DB().Update("assets", values, dbx.HashExp{"id": id}).Execute(); err != nil {
		t.Fatal(err)
	}
}

func (l *library) insert(collection string, values map[string]any) *core.Record {
	l.t.Helper()
	c, err := l.app.FindCollectionByNameOrId(collection)
	if err != nil {
		l.t.Fatal(err)
	}
	r := core.NewRecord(c)
	r.Load(values)
	if err := l.app.Save(r); err != nil {
		l.t.Fatal(err)
	}
	return r
}

// insertPhoto stores one past the check at uploading, as older servers did.
func (l *library) insertPhoto(file, preview []byte) string {
	l.t.Helper()
	other := bytes.Repeat([]byte{9}, 7+len(preview))
	other = append(other, file[:8]...)
	id := l.backUp(other)
	r := l.asset(id)
	dir := filepath.Join(l.app.DataDir(), "storage", r.BaseFilesPath())
	if err := os.WriteFile(filepath.Join(dir, r.GetString("original")), file, 0o644); err != nil {
		l.t.Fatal(err)
	}
	values := dbx.Params{"sha256": fingerprint(file)}
	if preview != nil {
		if err := os.WriteFile(filepath.Join(dir, "p.jpg"), preview, 0o644); err != nil {
			l.t.Fatal(err)
		}
		values["preview"] = "p.jpg"
	}
	set(l.t, l, id, values)
	return id
}

func (l *library) count() int64 {
	l.t.Helper()
	n, err := l.app.CountRecords("assets")
	if err != nil {
		l.t.Fatal(err)
	}
	return n
}

// picture is enough of a JPEG for PocketBase.
var picture = []byte("\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01 the preview")

func quiet(int, int) {}

func TestAWholeFileSentAgainCompletesTheBlankedOne(t *testing.T) {
	l := newLibrary(t)
	photo, at := whole(200_000)
	blanked := blank(photo, at, string(make([]byte, 21)))
	id := l.backUp(blanked)
	set(t, l, id, dbx.Params{"favorite": true, "taken_at": "2026-12-25 10:00:00.000Z"})

	send := func(as *core.Record, file []byte) (int, map[string]any) {
		return l.Send(as, "POST", "collections/assets/records", map[string]string{
			"owner": as.Id, "sha256": fingerprint(file), "kind": "photo",
			"taken_at": "2022-03-19 06:30:00.000Z", "taken_from": "camera", "lat": "12.5", "lon": "77.5",
		}, "original", "photo.jpg", file)
	}
	// Somebody else's photos are not touched.
	you := testutil.CreateUser(t, l.app, "you@example.com")
	if code, answer := send(you, photo); code != http.StatusOK || l.asset(id).GetString("sha256") != fingerprint(blanked) {
		t.Fatal(code, answer)
	}

	for range 2 {
		code, answer := send(l.me, photo)
		if data, _ := answer["data"].(map[string]any); code != 400 || data["sha256"].(map[string]any)["code"] != "validation_not_unique" {
			t.Fatal(code, answer)
		}
		r := l.asset(id)
		if raw, _ := l.stored(id); !bytes.Equal(raw, photo) {
			t.Fatal("not completed")
		}
		if l.count() != 2 || !r.GetBool("favorite") || r.GetFloat("lat") != 12.5 || r.GetString("taken_from") != "camera" ||
			r.GetString("taken_at") != "2022-03-19 06:30:00.000Z" || r.GetString("earlier_sha256") != fingerprint(blanked) {
			t.Error(l.count(), r.FieldsData())
		}
	}

	// Another photo of the same length is one.
	other := bytes.Clone(photo)
	other[10]++
	if code, answer := send(l.me, other); code != http.StatusOK {
		t.Error(code, answer)
	}
}

func TestCopiesAreJoined(t *testing.T) {
	l := newLibrary(t)
	photo, at := whole(150_000)
	blanked := blank(photo, at, string(make([]byte, 21)))
	old := l.insertPhoto(blanked, nil)
	set(t, l, old, dbx.Params{"taken_at": "2026-12-25 10:00:00.000Z", "index_state": "done"})
	copied := l.insertPhoto(photo, picture)
	set(t, l, copied, dbx.Params{"favorite": true, "taken_at": "2022-03-19 06:30:00.000Z", "taken_from": "name", "lat": 12.5, "lon": 77.5})

	space, err := l.app.FindFirstRecordByData("spaces", "owner", l.me.Id)
	if err != nil {
		t.Fatal(err)
	}
	album := func(name string, photos ...string) string {
		a := l.insert("albums", map[string]any{"name": name, "title": name, "space": space.Id, "created_by": l.me.Id, "cover": photos[0]})
		for _, id := range photos {
			l.insert("album_assets", map[string]any{"album": a.Id, "asset": id})
		}
		return a.Id
	}
	both, one := album("both", copied, old), album("one", copied)

	// Alike in length only, and one that differs in something else.
	other := bytes.Clone(photo)
	other[10]++
	stranger := l.insertPhoto(other, picture)

	found, err := assets.JoinCopies(l.app, false, quiet)
	if err != nil || found.Photos != 3 || found.Joined != 1 || len(found.Failed) != 0 || l.count() != 3 {
		t.Fatal(found, err)
	}
	if raw, _ := l.stored(old); !bytes.Equal(raw, blanked) {
		t.Fatal("counting changed something")
	}

	found, err = assets.JoinCopies(l.app, true, quiet)
	if err != nil || found.Joined != 1 || len(found.Failed) != 0 || l.count() != 2 {
		t.Fatal(found, err)
	}
	r := l.asset(old)
	if raw, _ := l.stored(old); !bytes.Equal(raw, photo) {
		t.Error("not the whole file")
	}
	if r.GetString("sha256") != fingerprint(photo) || r.GetString("earlier_sha256") != fingerprint(blanked) ||
		!r.GetBool("favorite") || r.GetFloat("lat") != 12.5 || r.GetString("taken_from") != "name" ||
		r.GetString("taken_at") != "2022-03-19 06:30:00.000Z" || r.GetString("index_state") != "done" || r.GetString("preview") == "" {
		t.Error(r.FieldsData())
	}
	preview, err := os.ReadFile(filepath.Join(l.app.DataDir(), "storage", r.BaseFilesPath(), r.GetString("preview")))
	if err != nil || !bytes.Equal(preview, picture) {
		t.Error("preview", err)
	}
	for _, id := range []string{both, one} {
		a, err := l.app.FindRecordById("albums", id)
		if err != nil || a.GetString("cover") != old {
			t.Error("cover", err)
		}
		if n, err := l.app.CountRecords("album_assets", dbx.HashExp{"album": id}); err != nil || n != 1 {
			t.Error("album", n, err)
		}
	}
	if raw, _ := l.stored(stranger); !bytes.Equal(raw, other) {
		t.Error("another photo changed")
	}
	// Its files go once everything is stored.
	dir := filepath.Join(l.app.DataDir(), "storage", r.Collection().Id, copied)
	for i := 0; ; i++ {
		if _, err := os.Stat(dir); errors.Is(err, os.ErrNotExist) {
			break
		}
		if i == 100 {
			t.Fatal("the files of the other one are left")
		}
		time.Sleep(20 * time.Millisecond)
	}
	if again, err := assets.JoinCopies(l.app, true, quiet); err != nil || again.Joined != 0 {
		t.Error(again, err)
	}
}

func TestCopiesThatDifferOtherwiseAreReported(t *testing.T) {
	l := newLibrary(t)
	photo, at := whole(5000)
	l.insertPhoto(blank(photo, at, "xx\x00"), []byte("same"))
	l.insertPhoto(photo, []byte("same"))
	// As long, but another picture.
	l.insertPhoto(bytes.Repeat([]byte("z"), 5000), []byte("else"))
	found, err := assets.JoinCopies(l.app, true, quiet)
	if err != nil || found.Joined != 0 || l.count() != 3 || len(found.Unlike) != 1 {
		t.Fatal(found, err)
	}
	if u := found.Unlike[0]; u.Bytes != 3 || u.Zeros != 1 || u.First != int64(at) || u.Last != int64(at)+2 {
		t.Error(u)
	}
}

// Whatever goes wrong, both stay with their files.
func TestAFailedJoinChangesNothing(t *testing.T) {
	l := newLibrary(t)
	photo, at := whole(5000)
	blanked := blank(photo, at, string(make([]byte, 21)))
	old, copied := l.insertPhoto(blanked, nil), l.insertPhoto(photo, nil)
	// Its file is damaged: not what the phone sent.
	set(t, l, copied, dbx.Params{"sha256": fingerprint([]byte("else"))})
	found, err := assets.JoinCopies(l.app, true, quiet)
	if err != nil || found.Joined != 0 || len(found.Failed) != 1 {
		t.Fatal(found, err)
	}
	time.Sleep(200 * time.Millisecond)
	for id, file := range map[string][]byte{old: blanked, copied: photo} {
		if raw, files := l.stored(id); !bytes.Equal(raw, file) || files != 1 {
			t.Error("changed", files)
		}
	}
	if l.asset(old).GetString("sha256") != fingerprint(blanked) {
		t.Error("changed")
	}
}

func TestOnlyTwoInTheTrashStayThere(t *testing.T) {
	const day = "2026-12-20 10:00:00.000Z"
	for _, c := range []struct{ old, copied, after string }{{day, "", ""}, {"", day, ""}, {day, day, day}} {
		l := newLibrary(t)
		photo, at := whole(5000)
		old, copied := l.insertPhoto(blank(photo, at, string(make([]byte, 21))), nil), l.insertPhoto(photo, nil)
		set(t, l, old, dbx.Params{"trashed_at": c.old})
		set(t, l, copied, dbx.Params{"trashed_at": c.copied})
		if _, err := assets.JoinCopies(l.app, true, quiet); err != nil {
			t.Fatal(err)
		}
		if got := l.asset(old).GetString("trashed_at"); got != c.after {
			t.Errorf("%+v: %s", c, got)
		}
	}
}
