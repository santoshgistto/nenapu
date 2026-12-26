package migrations

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// earlier_sha256 is the fingerprint an original had before it was replaced
// by the whole file, and taken_from where its date comes from.
func init() {
	m.Register(func(app core.App) error {
		photos, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		photos.Fields.Add(
			&core.TextField{Name: "earlier_sha256", Pattern: `^[a-f0-9]{64}$`, Hidden: true},
			// Empty for photos whose phone has not looked again yet.
			&core.SelectField{Name: "taken_from", MaxSelect: 1, Values: []string{"camera", "name", "file", "added"}},
		)
		photos.AddIndex("idx_assets_owner_earlier_sha256", false, "owner, earlier_sha256", "earlier_sha256 != ''")
		return app.Save(photos)
	}, func(app core.App) error {
		photos, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		photos.RemoveIndex("idx_assets_owner_earlier_sha256")
		photos.Fields.RemoveByName("earlier_sha256")
		photos.Fields.RemoveByName("taken_from")
		return app.Save(photos)
	})
}
