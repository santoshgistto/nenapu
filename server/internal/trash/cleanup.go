package trash

import (
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"
)

// Days is how long a photo stays in the trash.
const Days = 30

// registerCleanup empties the trash of what is too old: when the server
// starts, because a small machine may not be on at any set time, and
// every six hours.
func registerCleanup(app core.App) {
	clock := newClock()
	look := func() bool {
		err := clock.check(app)
		if err != nil {
			app.Logger().Error("Could not correct the dates in the trash", "error", err)
		}
		return err == nil
	}
	run := func() {
		if !look() {
			return
		}
		removed, err := Cleanup(app, time.Now())
		if err != nil {
			app.Logger().Error("Could not delete everything that was due from the trash", "error", err)
		}
		if removed > 0 {
			app.Logger().Info("Deleted from the trash for good", "photos", removed)
		}
	}
	// Often, so that little is lost if the server stops soon after.
	app.Cron().MustAdd("nenapuTrashClock", "* * * * *", func() { look() })
	app.Cron().MustAdd("nenapuTrash", "17 */6 * * *", run)
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		// Tests build the routes without a server.
		if se.Server != nil {
			go run()
		}
		return se.Next()
	})
}

// Cleanup deletes for good what has been in the trash for Days at now,
// and returns how many that were.
func Cleanup(app core.App, now time.Time) (int, error) {
	before, err := types.ParseDateTime(now.UTC().AddDate(0, 0, -Days))
	if err != nil {
		return 0, err
	}
	due := dbx.NewExp("trashed_at < {:before}", dbx.Params{"before": before.String()})
	removed, _, err := removeMany(app, due, before, time.Time{})
	return removed, err
}
