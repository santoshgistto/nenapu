package trash

import (
	"sync"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/assets"
)

// farAhead is a jump of the clock that matters to photos kept for weeks.
// It is also far longer than the time between two looks at the clock.
const farAhead = 24 * time.Hour

// clock notices when the machine's clock is put right. A Raspberry Pi has
// none that runs while it is off, so it can start weeks in the past. What
// is deleted before it has asked the network for the time would seem to
// have been in the trash for weeks, and be deleted for good the same day.
type clock struct {
	mu   sync.Mutex
	last time.Time
}

func newClock() *clock { return &clock{last: time.Now()} }

// check corrects the photos put in the trash since the last look, when the
// clock has jumped ahead since then.
func (c *clock) check(app core.App) error {
	c.mu.Lock()
	defer c.mu.Unlock()
	now := time.Now()
	// Go measures time that has passed apart from the time of day.
	err := setRight(app, c.last, now.Sub(c.last), now)
	if err == nil {
		c.last = now
	}
	return err
}

// setRight moves on the photos put in the trash in the time passed since
// from, by as much as the clock is further ahead at now than that.
func setRight(app core.App, from time.Time, passed time.Duration, now time.Time) error {
	jump := now.Round(0).Sub(from.Round(0)) - passed
	if jump < farAhead {
		return nil
	}
	first, err := types.ParseDateTime(from.UTC())
	if err != nil {
		return err
	}
	last, err := types.ParseDateTime(from.Add(passed + time.Minute).UTC())
	if err != nil {
		return err
	}
	return app.RunInTransaction(func(tx core.App) error {
		var rows []struct {
			ID      string         `db:"id"`
			Trashed types.DateTime `db:"trashed_at"`
		}
		err := tx.DB().Select("id", assets.FieldTrashed).From("assets").
			Where(dbx.Between(assets.FieldTrashed, first.String(), last.String())).All(&rows)
		if err != nil {
			return err
		}
		for _, row := range rows {
			_, err := tx.DB().Update("assets",
				dbx.Params{assets.FieldTrashed: row.Trashed.Add(jump).String()}, dbx.HashExp{"id": row.ID}).Execute()
			if err != nil {
				return err
			}
		}
		return nil
	})
}
