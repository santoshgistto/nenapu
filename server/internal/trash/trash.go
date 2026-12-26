// Package trash keeps deleted photos for a while, so that they can be
// brought back. A photo in the trash stays where it is, with its files
// and all that belongs to it; assets.FieldTrashed marks it, and whatever
// lists photos leaves it out.
package trash

import (
	"database/sql"
	"errors"
	"slices"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/assets"
)

// Register attaches the trash to app: its routes, the clean-up, and that
// deleting a photo the ordinary way only puts it in the trash. The last
// also protects the photos of apps that do not know about it.
func Register(app core.App) {
	app.OnRecordDeleteRequest("assets").BindFunc(func(e *core.RecordRequestEvent) error {
		if _, err := move(e.App, e.Record.GetString("owner"), []string{e.Record.Id}, true); err != nil {
			return e.InternalServerError("Could not move it to the trash.", err)
		}
		return e.NoContent(204)
	})
	registerRoutes(app)
	registerCleanup(app)
}

// move puts those of owner's photos in the trash, or takes them out, and
// returns which were changed.
func move(app core.App, owner string, ids []string, in bool) ([]string, error) {
	changed := []string{}
	err := app.RunInTransaction(func(tx core.App) error {
		for _, id := range ids {
			photo, err := own(tx, owner, id)
			if err != nil {
				return err
			}
			if photo == nil || assets.InTrash(photo) == in {
				continue
			}
			if in {
				photo.Set(assets.FieldTrashed, types.NowDateTime())
			} else {
				photo.Set(assets.FieldTrashed, "")
			}
			if err := tx.Save(photo); err != nil {
				return err
			}
			changed = append(changed, id)
		}
		return nil
	})
	return changed, err
}

// own returns nil for a photo that is gone or somebody else's.
func own(app core.App, owner, id string) (*core.Record, error) {
	photo, err := app.FindRecordById("assets", id)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if photo.GetString("owner") != owner {
		return nil, nil
	}
	return photo, nil
}

// remove deletes a photo for good, unless it has left the trash or, with
// before, was put there later. Looking and deleting are one transaction,
// so that a photo restored at that moment is either back or gone.
func remove(app core.App, owner, id string, before types.DateTime) (bool, error) {
	removed := false
	err := app.RunInTransaction(func(tx core.App) error {
		photo, err := own(tx, owner, id)
		if err != nil || photo == nil || !assets.InTrash(photo) {
			return err
		}
		if !before.IsZero() && !photo.GetDateTime(assets.FieldTrashed).Before(before) {
			return nil
		}
		removed = true
		return tx.Delete(photo)
	})
	return removed && err == nil, err
}

// batch is how many photos are looked up at a time when many are deleted.
const batch = 100

// removeMany deletes everything in the trash that where matches, or what
// it can until the deadline when there is one; more tells whether any may
// be left then. One that cannot be deleted is reported and does not stop
// the others.
func removeMany(app core.App, where dbx.Expression, before types.DateTime, deadline time.Time) (removed int, more bool, err error) {
	last := ""
	var failed []error
	for {
		var rows []struct {
			ID    string `db:"id"`
			Owner string `db:"owner"`
		}
		err := app.DB().Select("id", "owner").From("assets").
			Where(dbx.And(dbx.NewExp("trashed_at != ''"), dbx.NewExp("id > {:last}", dbx.Params{"last": last}), where)).
			OrderBy("id").Limit(batch).All(&rows)
		if err != nil {
			return removed, true, errors.Join(append(failed, err)...)
		}
		if len(rows) == 0 {
			return removed, false, errors.Join(failed...)
		}
		for _, row := range rows {
			if !deadline.IsZero() && time.Now().After(deadline) {
				return removed, true, errors.Join(failed...)
			}
			done, err := remove(app, row.Owner, row.ID, before)
			if err != nil {
				failed = append(failed, err)
			} else if done {
				removed++
			}
		}
		last = rows[len(rows)-1].ID
	}
}

func unique(ids []string) []string {
	ids = slices.Clone(ids)
	slices.Sort(ids)
	return slices.Compact(ids)
}
