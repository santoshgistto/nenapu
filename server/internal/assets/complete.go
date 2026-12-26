package assets

import (
	"bufio"
	"bytes"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"errors"
	"io"
	"net/http"
	"sync"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// CompletePath is where the whole file of a photo is sent whose location
// was blanked before it was backed up.
//
// Android does that for apps that may not see where photos were taken. It
// writes zeros over the place, or the word "free" where a video keeps it,
// and leaves everything else and the length as they are. So whether a file
// is the whole one can be told from the two alone.
const CompletePath = "/api/nenapu/assets/{id}/original"

// Why a file was not taken.
const (
	reasonDifferent = "different"
	reasonKnown     = "known"
)

func registerComplete(app core.App) {
	// One at a time for each photo, so that no file is left behind.
	var busy sync.Map
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.POST(CompletePath, func(e *core.RequestEvent) error {
			lock, _ := busy.LoadOrStore(e.Request.PathValue("id"), &sync.Mutex{})
			lock.(*sync.Mutex).Lock()
			defer lock.(*sync.Mutex).Unlock()
			return handleComplete(e)
		}).Bind(apis.RequireAuth("users"), apis.BodyLimit(MaxOriginalBytes+1<<20))
		return se.Next()
	})
}

func handleComplete(e *core.RequestEvent) error {
	// Before the file is read, and again when it is stored.
	if _, err := ownAsset(e); err != nil {
		return err
	}
	sent, err := e.FindUploadedFiles("original")
	if err != nil || len(sent) != 1 {
		return e.BadRequestError("The request must have one file, original.", err)
	}
	sha := e.Request.FormValue("sha256")
	file, err := sent[0].Reader.Open()
	if err != nil {
		return e.InternalServerError("Could not read the file.", err)
	}
	defer file.Close()
	hash := sha256.New()
	if _, err := io.Copy(hash, file); err != nil {
		return e.BadRequestError("The file did not arrive whole.", err)
	}
	if hex.EncodeToString(hash.Sum(nil)) != sha {
		return e.BadRequestError("The file does not match sha256.", nil)
	}

	asset, err := ownAsset(e)
	if err != nil {
		return err
	}
	replaced := map[string]any{"replaced": true}
	if asset.GetString("sha256") == sha {
		// Sent again, because the first answer was lost.
		return e.JSON(http.StatusOK, replaced)
	}
	refuse := func(reason string) error {
		return e.JSON(http.StatusConflict, map[string]any{"replaced": false, "reason": reason})
	}
	if other, err := findBySha(e.App, e.Auth.Id, sha); err != nil {
		return e.InternalServerError("Could not check for the file.", err)
	} else if other != nil {
		return refuse(reasonKnown)
	}

	if _, err := file.Seek(0, io.SeekStart); err != nil {
		return e.InternalServerError("Could not read the file.", err)
	}
	whole, err := isWholeOf(e.App, asset, file, sent[0].Size)
	if err != nil {
		return e.InternalServerError("Could not compare the files.", err)
	}
	if !whole {
		return refuse(reasonDifferent)
	}

	asset.Set("earlier_sha256", asset.GetString("sha256"))
	asset.Set("sha256", sha)
	asset.Set("original", sent[0])
	if err := e.App.Save(asset); err != nil {
		return e.InternalServerError("Could not store the file.", err)
	}
	return e.JSON(http.StatusOK, replaced)
}

func ownAsset(e *core.RequestEvent) (*core.Record, error) {
	asset, err := e.App.FindRecordById("assets", e.Request.PathValue("id"))
	if errors.Is(err, sql.ErrNoRows) || err == nil && asset.GetString("owner") != e.Auth.Id {
		return nil, e.NotFoundError("", nil)
	}
	if err != nil {
		return nil, e.InternalServerError("Could not find the photo.", err)
	}
	return asset, nil
}

// findBySha returns the account's asset with a file of this fingerprint,
// now or before it was replaced by the whole one; nil when there is none.
func findBySha(app core.App, owner, sha string) (*core.Record, error) {
	for _, field := range []string{"sha256", "earlier_sha256"} {
		asset, err := app.FindFirstRecordByFilter("assets", "owner = {:o} && "+field+" = {:s}",
			dbx.Params{"o": owner, "s": sha})
		if err == nil {
			return asset, nil
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return nil, err
		}
	}
	return nil, nil
}

func isWholeOf(app core.App, asset *core.Record, whole io.Reader, size int64) (bool, error) {
	files, err := app.NewFilesystem()
	if err != nil {
		return false, err
	}
	defer files.Close()
	stored, err := files.GetReader(asset.BaseFilesPath() + "/" + asset.GetString("original"))
	if err != nil {
		return false, err
	}
	defer stored.Close()
	if stored.Size() != size {
		return false, nil
	}
	return onlyBlanked(stored, whole)
}

var free = []byte("free")

// onlyBlanked tells whether stored is whole with parts of it blanked: they
// are as long, and wherever they differ stored has a zero or is within the
// word "free".
func onlyBlanked(stored, whole io.Reader) (bool, error) {
	const chunk = 64 << 10
	a, b := bufio.NewReaderSize(stored, 2*chunk), bufio.NewReaderSize(whole, 2*chunk)
	// The three bytes of stored before this chunk, for a word that began
	// there.
	var before []byte
	for {
		// Three more than a chunk, for a word that ends behind it.
		x, err := a.Peek(chunk + len(free) - 1)
		if err != nil && err != io.EOF {
			return false, err
		}
		n := min(len(x), chunk)
		y, err := b.Peek(max(n, 1))
		if err != nil && err != io.EOF {
			return false, err
		}
		if len(y) != n {
			return false, nil
		}
		if n == 0 {
			return true, nil
		}
		if !bytes.Equal(x[:n], y) {
			around := append(bytes.Clone(before), x...)
			for i := range n {
				if x[i] != y[i] && x[i] != 0 && !withinFree(around, len(before)+i) {
					return false, nil
				}
			}
		}
		before = append(before[:0:0], x[max(0, n-len(free)+1):n]...)
		if _, err := a.Discard(n); err != nil {
			return false, err
		}
		if _, err := b.Discard(n); err != nil {
			return false, err
		}
	}
}

func withinFree(text []byte, at int) bool {
	for start := max(0, at-len(free)+1); start <= at; start++ {
		if bytes.HasPrefix(text[start:], free) {
			return true
		}
	}
	return false
}
