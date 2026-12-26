package assets

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"
)

// A photo can be there twice: once blanked and once whole, when a phone
// has lost its list of what it backed up. See CompletePath for blanked.

// sureness is how much the source of a date is worth.
var sureness = map[string]int{"": 0, "added": 1, "file": 2, "name": 3, "camera": 4}

// complete gives kept the whole file, which other came with, and what else
// other knows better. It saves kept. Run it in a transaction.
func complete(tx core.App, kept, other *core.Record, whole *filesystem.File) error {
	kept.Set("earlier_sha256", kept.GetString("sha256"))
	kept.Set("sha256", other.GetString("sha256"))
	kept.Set("original", whole)
	if from := other.GetString("taken_from"); sureness[from] > sureness[kept.GetString("taken_from")] &&
		!other.GetDateTime("taken_at").IsZero() {
		kept.Set("taken_from", from)
		kept.Set("taken_at", other.GetDateTime("taken_at"))
	}
	if kept.GetFloat("lat") == 0 && kept.GetFloat("lon") == 0 {
		kept.Set("lat", other.GetFloat("lat"))
		kept.Set("lon", other.GetFloat("lon"))
	}
	return tx.Save(kept)
}

// completeByUpload looks for a blanked copy of a photo that is being
// uploaded, and completes it. False when there is none, and the upload is
// a new photo.
func completeByUpload(app core.App, sent *core.Record) (bool, error) {
	originals, previews := sent.GetUnsavedFiles("original"), sent.GetUnsavedFiles("preview")
	if len(originals) != 1 {
		return false, nil
	}
	whole := originals[0]
	// The preview does not change with the place, or was missing.
	sizes := []any{whole.Size}
	if len(previews) == 1 {
		sizes = append(sizes, whole.Size+previews[0].Size)
	}
	var similar []*core.Record
	err := app.RecordQuery("assets").AndWhere(dbx.HashExp{
		"owner":          sent.GetString("owner"),
		"kind":           sent.GetString("kind"),
		"earlier_sha256": "",
		"bytes":          sizes,
	}).All(&similar)
	if err != nil {
		return false, err
	}
	for _, photo := range similar {
		file, err := whole.Reader.Open()
		if err != nil {
			return false, err
		}
		same, err := isWholeOf(app, photo, file, whole.Size)
		file.Close()
		// A file that is missing on the disk is no reason to refuse.
		if err != nil && !errors.Is(err, filesystem.ErrNotFound) {
			return false, err
		}
		if err != nil || !same {
			continue
		}
		return true, app.RunInTransaction(func(tx core.App) error {
			if photo.GetString("preview") == "" && len(previews) == 1 {
				photo.Set("preview", previews[0])
			}
			if err := complete(tx, photo, sent, whole); err != nil {
				return err
			}
			return checkStored(tx, photo)
		})
	}
	return false, nil
}

// checkStored fails unless the stored file is the one its fingerprint is
// of.
func checkStored(app core.App, asset *core.Record) error {
	files, err := app.NewFilesystem()
	if err != nil {
		return err
	}
	defer files.Close()
	file, err := files.GetReader(originalOf(asset))
	if err != nil {
		return err
	}
	defer file.Close()
	hash := sha256.New()
	if _, err := io.Copy(hash, file); err != nil {
		return err
	}
	if hex.EncodeToString(hash.Sum(nil)) != asset.GetString("sha256") {
		return errors.New("the file is not the one its fingerprint is of")
	}
	return nil
}

func originalOf(asset *core.Record) string {
	return asset.BaseFilesPath() + "/" + asset.GetString("original")
}

// Copies is what JoinCopies found.
type Copies struct {
	Photos int
	Joined int
	// Unlike are files as long as another one and with the same preview,
	// but different in more than what Android blanks. They are left alone.
	Unlike []Unlike
	Failed []error
}

// Unlike says how two files differ, without anything of what they show.
type Unlike struct {
	Kind         string
	Size         int64
	Bytes, Zeros int
	First, Last  int64
}

// JoinCopies makes one photo of a blanked and a whole copy of it. The
// older record stays, with its albums, people and search, and gets the
// whole file; the other one is deleted. Without really it only counts.
//
// The server must not be running: it would not learn of it.
func JoinCopies(app core.App, really bool, progress func(done, total int)) (Copies, error) {
	var found Copies
	files, err := app.NewFilesystem()
	if err != nil {
		return found, err
	}
	defer files.Close()

	var all []*core.Record
	if err := app.RecordQuery("assets").OrderBy("created", "id").All(&all); err != nil {
		return found, err
	}
	found.Photos = len(all)
	type key struct {
		owner, kind string
		size        int64
	}
	alike := map[key][]*core.Record{}
	var keys []key
	for _, photo := range all {
		file, err := files.Attributes(originalOf(photo))
		if errors.Is(err, filesystem.ErrNotFound) {
			continue
		}
		if err != nil {
			return found, err
		}
		k := key{photo.GetString("owner"), photo.GetString("kind"), file.Size}
		if len(alike[k]) == 1 {
			keys = append(keys, k)
		}
		alike[k] = append(alike[k], photo)
	}

	for i, k := range keys {
		progress(i, len(keys))
		group := alike[k]
		// Both of two that were joined: one is gone, the other has changed.
		joined := map[string]bool{}
		for _, blanked := range group {
			for _, whole := range group {
				if blanked.Id == whole.Id || joined[blanked.Id] || joined[whole.Id] ||
					blanked.GetString("earlier_sha256") != "" || whole.GetString("earlier_sha256") != "" {
					continue
				}
				same, err := compareStored(files, blanked, whole)
				if err != nil {
					found.Failed = append(found.Failed, fmt.Errorf("%s and %s: %w", blanked.Id, whole.Id, err))
					continue
				}
				if !same {
					// Each two are looked at both ways round.
					if blanked.Id < whole.Id {
						if other, err := unlike(files, blanked, whole, k.size); err != nil {
							found.Failed = append(found.Failed, err)
						} else if other != nil {
							found.Unlike = append(found.Unlike, *other)
						}
					}
					continue
				}
				if really {
					if err := join(app, files, blanked, whole); err != nil {
						found.Failed = append(found.Failed, fmt.Errorf("%s and %s: %w", blanked.Id, whole.Id, err))
						continue
					}
				}
				joined[blanked.Id], joined[whole.Id] = true, true
				found.Joined++
				break
			}
		}
	}
	progress(len(keys), len(keys))
	return found, nil
}

func compareStored(files *filesystem.System, blanked, whole *core.Record) (bool, error) {
	a, err := files.GetReader(originalOf(blanked))
	if err != nil {
		return false, err
	}
	defer a.Close()
	b, err := files.GetReader(originalOf(whole))
	if err != nil {
		return false, err
	}
	defer b.Close()
	return onlyBlanked(a, b)
}

func join(app core.App, files *filesystem.System, blanked, whole *core.Record) error {
	original, err := files.GetReuploadableFile(originalOf(whole), false)
	if err != nil {
		return err
	}
	return app.RunInTransaction(func(tx core.App) error {
		kept, err := tx.FindRecordById("assets", blanked.Id)
		if err != nil {
			return err
		}
		if kept.GetString("preview") == "" && whole.GetString("preview") != "" {
			preview, err := files.GetReuploadableFile(whole.BaseFilesPath()+"/"+whole.GetString("preview"), false)
			if err != nil {
				return err
			}
			kept.Set("preview", preview)
		}
		if whole.GetBool("favorite") {
			kept.Set("favorite", true)
		}
		// It is in the trash only if both are.
		if !InTrash(whole) {
			kept.Set(FieldTrashed, "")
		}
		if err := moveLinks(tx, whole.Id, kept.Id); err != nil {
			return err
		}
		// First, as no two photos may have the same fingerprint. Its files
		// are deleted only when all of this has been stored.
		if err := tx.Delete(whole); err != nil {
			return err
		}
		if err := complete(tx, kept, whole, original); err != nil {
			return err
		}
		return checkStored(tx, kept)
	})
}

// moveLinks puts one photo where another is: in albums, on their covers,
// and in spaces.
func moveLinks(tx core.App, from, to string) error {
	for table, place := range map[string]string{"album_assets": "album", "space_assets": "space"} {
		var links []*core.Record
		if err := tx.RecordQuery(table).AndWhere(dbx.HashExp{"asset": from}).All(&links); err != nil {
			return err
		}
		for _, link := range links {
			there, err := tx.CountRecords(table, dbx.HashExp{"asset": to, place: link.GetString(place)})
			if err != nil {
				return err
			}
			if there > 0 {
				continue
			}
			link.Set("asset", to)
			if err := tx.Save(link); err != nil {
				return err
			}
		}
	}
	var covers []*core.Record
	if err := tx.RecordQuery("albums").AndWhere(dbx.HashExp{"cover": from}).All(&covers); err != nil {
		return err
	}
	for _, album := range covers {
		album.Set("cover", to)
		if err := tx.Save(album); err != nil {
			return err
		}
	}
	return nil
}

// unlike tells how two files of the same length differ when their previews
// say that they are the same photo; nil when they do not.
func unlike(files *filesystem.System, a, b *core.Record, size int64) (*Unlike, error) {
	if a.GetString("preview") == "" || b.GetString("preview") == "" {
		return nil, nil
	}
	same := true
	err := eachByte(files, a.BaseFilesPath()+"/"+a.GetString("preview"), b.BaseFilesPath()+"/"+b.GetString("preview"),
		func(_ int64, x, y byte) { same = same && x == y })
	if errors.Is(err, errLength) || errors.Is(err, filesystem.ErrNotFound) {
		return nil, nil
	}
	if err != nil || !same {
		return nil, err
	}
	out := &Unlike{Kind: a.GetString("kind"), Size: size, First: -1}
	err = eachByte(files, originalOf(a), originalOf(b), func(at int64, x, y byte) {
		if x == y {
			return
		}
		out.Bytes++
		if x == 0 || y == 0 {
			out.Zeros++
		}
		if out.First < 0 {
			out.First = at
		}
		out.Last = at
	})
	return out, err
}

var errLength = errors.New("one file is longer")

func eachByte(files *filesystem.System, a, b string, do func(at int64, x, y byte)) error {
	x, err := files.GetReader(a)
	if err != nil {
		return err
	}
	defer x.Close()
	y, err := files.GetReader(b)
	if err != nil {
		return err
	}
	defer y.Close()
	if x.Size() != y.Size() {
		return errLength
	}
	one, two := make([]byte, 64<<10), make([]byte, 64<<10)
	for at := int64(0); at < x.Size(); {
		n := min(int64(len(one)), x.Size()-at)
		if _, err := io.ReadFull(x, one[:n]); err != nil {
			return err
		}
		if _, err := io.ReadFull(y, two[:n]); err != nil {
			return err
		}
		for i := range n {
			do(at+i, one[i], two[i])
		}
		at += n
	}
	return nil
}
