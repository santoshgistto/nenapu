package migrations

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// Lets the owner mark a photo as a favorite. Photos already stored start
// unmarked. The rules on assets already allow the owner, and nobody
// else, to change it.
func init() {
	m.Register(func(app core.App) error {
		assets, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		assets.Fields.Add(&core.BoolField{Name: "favorite"})
		return app.Save(assets)
	}, func(app core.App) error {
		assets, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		assets.Fields.RemoveByName("favorite")
		return app.Save(assets)
	})
}
