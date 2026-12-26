package migrations

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// A session lasts 90 days from when it was last used, instead of a week.
// A phone renews it only when it reaches the server, and people travel for
// longer than a week. Another password, or an admin, ends it at once.
func init() {
	const day = 24 * 60 * 60
	set := func(app core.App, seconds int64) error {
		users, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}
		users.AuthToken.Duration = seconds
		return app.Save(users)
	}
	m.Register(
		func(app core.App) error { return set(app, 90*day) },
		func(app core.App) error { return set(app, 7*day) },
	)
}
