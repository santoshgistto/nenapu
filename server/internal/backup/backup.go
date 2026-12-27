// Package backup copies a whole library to another folder, while the
// server runs, and checks the copy.
package backup

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/disk"
)

// The copy is a data folder like the server's own: a database and the files
// under storage. Files never change once they are stored, so only new ones
// are copied. None are deleted: what somebody deletes by mistake is still
// here, together with the databases of earlier days.
const (
	database = "data.db"
	storage  = "storage"
	earlier  = "earlier"

	// kept is how many earlier databases stay.
	kept = 14
)

// Options for Run.
type Options struct {
	// Everything also reads what was copied before, not only what is new.
	Everything bool
	Now        func() time.Time
	Progress   func(done, total int)
}

// Result is what a copy holds.
type Result struct {
	Photos int
	// New is how many files were copied now, and Bytes how much that was.
	New   int
	Bytes int64
	// Bad are files that are missing or damaged on the server itself. All
	// the others are copied.
	Bad []error
}

type file struct {
	path string
	// sha is known for originals only.
	sha string
}

// Run copies the library of app to the folder to.
func Run(app core.App, to string, o Options) (Result, error) {
	var r Result
	if _, err := app.FindCollectionByNameOrId("assets"); err != nil {
		return r, fmt.Errorf("there is no library in %s; say where it is with --dir", app.DataDir())
	}
	if app.Settings().S3.Enabled {
		return r, errors.New("the files are in S3 storage; copy them with its own tools")
	}
	to, err := filepath.Abs(to)
	if err != nil {
		return r, err
	}
	from, err := filepath.Abs(app.DataDir())
	if err != nil {
		return r, err
	}
	if inside(to, from) || inside(from, to) {
		return r, errors.New("the copy cannot be inside the server's own data folder, or the other way round")
	}
	if err := os.MkdirAll(filepath.Join(to, storage), 0o700); err != nil {
		return r, err
	}
	// Left there by a server.
	for _, side := range []string{"-wal", "-shm"} {
		if _, err := os.Stat(filepath.Join(to, database+side)); err == nil {
			return r, fmt.Errorf("a server has been started on %s, so it is not a copy any more; use another folder", to)
		}
	}

	// A photo can be deleted for good, or get its whole file, while this is
	// going on. Its old file is then missing, and a newer database knows.
	fresh := filepath.Join(to, "new-"+database)
	defer os.Remove(fresh)
	for try := 1; ; try++ {
		if err := snapshot(app, fresh); err != nil {
			return r, fmt.Errorf("could not copy the database: %w", err)
		}
		files, photos, err := list(fresh)
		if err != nil {
			return r, fmt.Errorf("could not read the copied database: %w", err)
		}
		// What was copied before and has changed is not looked at again.
		r.Photos = photos
		r.Bad = slices.DeleteFunc(r.Bad, func(err error) bool { return errors.Is(err, fs.ErrNotExist) })
		if err := enoughRoom(from, to, files); err != nil {
			return r, err
		}
		if err := r.copyFiles(from, to, files, o); err != nil {
			return r, err
		}
		gone := slices.ContainsFunc(r.Bad, func(err error) bool { return errors.Is(err, fs.ErrNotExist) })
		if !gone || try == 3 {
			break
		}
	}
	return r, replace(fresh, to, o.Now())
}

func inside(path, dir string) bool {
	rel, err := filepath.Rel(dir, path)
	return err == nil && rel != ".." && !strings.HasPrefix(rel, ".."+string(filepath.Separator))
}

// snapshot writes the database as it is at this moment, also while the
// server changes it.
func snapshot(app core.App, path string) error {
	if err := os.Remove(path); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	_, err := app.DB().NewQuery("VACUUM INTO {:path}").Bind(dbx.Params{"path": path}).Execute()
	return err
}

// list reads from a copied database which files belong to it.
func list(path string) (files []file, photos int, err error) {
	db, err := core.DefaultDBConnect(path)
	if err != nil {
		return nil, 0, err
	}
	defer db.Close()
	var check string
	if err := db.NewQuery("PRAGMA integrity_check").Row(&check); err != nil {
		return nil, 0, err
	}
	if check != "ok" {
		return nil, 0, fmt.Errorf("it is damaged: %s", check)
	}
	var collection string
	if err := db.NewQuery("SELECT id FROM _collections WHERE name = 'assets'").Row(&collection); err != nil {
		return nil, 0, err
	}
	var rows []struct {
		ID       string `db:"id"`
		Original string `db:"original"`
		Preview  string `db:"preview"`
		Sha      string `db:"sha256"`
	}
	if err := db.NewQuery("SELECT id, original, preview, sha256 FROM assets ORDER BY id").All(&rows); err != nil {
		return nil, 0, err
	}
	for _, row := range rows {
		dir := filepath.Join(storage, collection, row.ID)
		files = append(files, file{filepath.Join(dir, row.Original), row.Sha})
		if row.Preview != "" {
			files = append(files, file{path: filepath.Join(dir, row.Preview)})
		}
	}
	return files, len(rows), nil
}

func enoughRoom(from, to string, files []file) error {
	var need int64
	for _, f := range files {
		if source, err := os.Stat(filepath.Join(from, f.path)); err == nil && !sameSize(filepath.Join(to, f.path), source) {
			need += source.Size()
		}
	}
	room, err := disk.Of(to)
	if err != nil {
		// It is found out on the way.
		return nil
	}
	if need > room.Free {
		return fmt.Errorf("there is no room for it: %d MB are missing", (need-room.Free)>>20+1)
	}
	return nil
}

func sameSize(path string, as fs.FileInfo) bool {
	info, err := os.Stat(path)
	return err == nil && info.Size() == as.Size()
}

// copyFiles brings over what is missing. An error is a folder that cannot
// be written to; what is wrong with single files is added to Bad.
func (r *Result) copyFiles(from, to string, files []file, o Options) error {
	for i, f := range files {
		if o.Progress != nil {
			o.Progress(i, len(files))
		}
		source, target := filepath.Join(from, f.path), filepath.Join(to, f.path)
		info, err := os.Stat(source)
		if err != nil {
			r.Bad = append(r.Bad, err)
			continue
		}
		if sameSize(target, info) {
			if !o.Everything || f.sha == "" {
				continue
			}
			if sha, err := hashOf(target); err == nil && sha == f.sha {
				continue
			}
			// It went bad since. It is copied anew.
		}
		if err := os.MkdirAll(filepath.Dir(target), 0o700); err != nil {
			return err
		}
		n, sha, err := copyFile(source, target)
		if errors.Is(err, fs.ErrNotExist) {
			r.Bad = append(r.Bad, err)
			continue
		}
		if err != nil {
			return err
		}
		if f.sha != "" && sha != f.sha {
			// Better than nothing.
			r.Bad = append(r.Bad, fmt.Errorf("%s has changed since it was stored", source))
		}
		// What kind of file it is.
		if _, err := os.Stat(source + ".attrs"); err == nil {
			if _, _, err := copyFile(source+".attrs", target+".attrs"); err != nil {
				return err
			}
		}
		r.New++
		r.Bytes += n
	}
	if o.Progress != nil {
		o.Progress(len(files), len(files))
	}
	return nil
}

// copyFile copies source to target and reads back what was written. It
// returns the length and the fingerprint.
func copyFile(source, target string) (int64, string, error) {
	in, err := os.Open(source)
	if err != nil {
		return 0, "", err
	}
	defer in.Close()
	part := target + ".part"
	defer os.Remove(part)
	out, err := os.OpenFile(part, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o600)
	if err != nil {
		return 0, "", err
	}
	hash := sha256.New()
	n, err := io.Copy(io.MultiWriter(out, hash), in)
	if err == nil {
		err = out.Sync()
	}
	if closed := out.Close(); err == nil {
		err = closed
	}
	if err != nil {
		return 0, "", err
	}
	read := hex.EncodeToString(hash.Sum(nil))
	written, err := hashOf(part)
	if err != nil {
		return 0, "", err
	}
	if written != read {
		return 0, "", fmt.Errorf("%s was not written as it was read; is the disk all right?", target)
	}
	return n, read, os.Rename(part, target)
}

func hashOf(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	hash := sha256.New()
	if _, err := io.Copy(hash, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(hash.Sum(nil)), nil
}

// replace puts the new database in its place and keeps the last ones.
func replace(fresh, to string, now time.Time) error {
	current := filepath.Join(to, database)
	old := filepath.Join(to, earlier)
	if info, err := os.Stat(current); err == nil {
		if err := os.MkdirAll(old, 0o700); err != nil {
			return err
		}
		name := "data-" + info.ModTime().Format("2006-01-02-150405") + ".db"
		if err := os.Rename(current, filepath.Join(old, name)); err != nil {
			return err
		}
	}
	if err := os.Rename(fresh, current); err != nil {
		return err
	}
	if err := os.Chtimes(current, now, now); err != nil {
		return err
	}
	names, err := filepath.Glob(filepath.Join(old, "data-*.db"))
	if err != nil {
		return err
	}
	slices.Sort(names)
	for len(names) > kept {
		if err := os.Remove(names[0]); err != nil {
			return err
		}
		names = names[1:]
	}
	return nil
}
