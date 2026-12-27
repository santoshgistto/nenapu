// Package disk keeps a server whole when its disk fills up: an upload that
// would not fit is refused before it is read, so there is always room left
// for the database.
package disk

import (
	"io"
	"math"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"syscall"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

const (
	// Reserve is what uploads leave free: for the database, thumbnails, and
	// whatever else the machine does.
	Reserve = 500 << 20

	// small requests are never refused: a favorite, a name, or what frees
	// room again.
	small = 1 << 20

	// drained is how much of a refused upload is read.
	drained = 64 << 20

	// tempDir is in the data folder. A file that is arriving is kept in it.
	tempDir = ".nenapu_arriving"
)

// Room is how much a disk holds and how much of that is free, in bytes.
type Room struct {
	Free, Total int64
}

// Of tells how much room there is where dir is.
func Of(dir string) (Room, error) {
	var s syscall.Statfs_t
	if err := syscall.Statfs(dir, &s); err != nil {
		return Room{}, err
	}
	size := int64(s.Bsize)
	return Room{Free: int64(s.Bavail) * size, Total: int64(s.Blocks) * size}, nil
}

// Largest tells how large a file can be to still be taken where dir is.
func Largest(dir string) int64 {
	room, err := Of(dir)
	if err != nil {
		// It is found out when the file arrives.
		return math.MaxInt64
	}
	// Leaves something for the preview and the form around it.
	return max((room.Free-Reserve)/2-small, small/2)
}

// Register attaches the check for room to app.
func Register(app core.App) {
	register(app, Of)
}

// ArriveInDataFolder has files arrive on the disk they will stay on. The
// system's folder for temporary files is in memory on some machines, a
// Raspberry Pi among them, and a long video would fill that.
func ArriveInDataFolder(app core.App) {
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		if err := useOwnTemp(app.DataDir()); err != nil {
			return err
		}
		return se.Next()
	})
}

func register(app core.App, room func(dir string) (Room, error)) {
	// What is arriving now and is not on the disk in full yet.
	var arriving atomic.Int64

	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.BindFunc(func(e *core.RequestEvent) error {
			length := e.Request.ContentLength
			form := strings.HasPrefix(e.Request.Header.Get("Content-Type"), "multipart/")
			if !form || length >= 0 && length <= small {
				return e.Next()
			}
			// Nobody knows yet how long this one is.
			length = max(length, 0)
			// Once as it arrives and once as it is stored.
			need := 2 * length
			defer arriving.Add(-need)
			if now, err := room(app.DataDir()); err == nil && now.Free-arriving.Add(need) < Reserve {
				// A client that is still sending when the connection closes
				// never sees the answer. Phones ask first; see Largest.
				_, _ = io.CopyN(io.Discard, e.Request.Body, drained)
				return e.Error(http.StatusInsufficientStorage, "The server has no room left.", nil)
			} else if err != nil {
				arriving.Add(need)
			}
			return e.Next()
		})
		return se.Next()
	})
}

func useOwnTemp(dataDir string) error {
	dir, err := filepath.Abs(filepath.Join(dataDir, tempDir))
	if err != nil {
		return err
	}
	// Left by a server that was switched off.
	if err := os.RemoveAll(dir); err != nil {
		return err
	}
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	return os.Setenv("TMPDIR", dir)
}
