package migrations

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"
)

// Lets a deleted photo wait in the trash. The rules leave it out of every
// list, whichever app asks. Its owner can still open it by its id, which
// the trash needs to show its picture.
func init() {
	const (
		mine   = "owner = @request.auth.id"
		shared = "space_assets_via_asset.space.space_members_via_space.user ?= @request.auth.id"
		placed = "space.space_members_via_space.user ?= @request.auth.id"
		member = "album.space.space_members_via_space.user ?= @request.auth.id"
	)

	setRules := func(app core.App, list, view, inAlbum, inSpace string) error {
		photos, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		photos.ListRule, photos.ViewRule = types.Pointer(list), types.Pointer(view)
		if err := app.Save(photos); err != nil {
			return err
		}
		links, err := app.FindCollectionByNameOrId("album_assets")
		if err != nil {
			return err
		}
		links.ListRule, links.ViewRule = types.Pointer(inAlbum), types.Pointer(inAlbum)
		if err := app.Save(links); err != nil {
			return err
		}
		places, err := app.FindCollectionByNameOrId("space_assets")
		if err != nil {
			return err
		}
		places.ListRule, places.ViewRule = types.Pointer(inSpace), types.Pointer(inSpace)
		return app.Save(places)
	}

	m.Register(func(app core.App) error {
		photos, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		photos.Fields.Add(&core.DateField{Name: "trashed_at"})
		photos.AddIndex("idx_assets_owner_trashed_at", false, "owner, trashed_at", "")
		if err := app.Save(photos); err != nil {
			return err
		}
		return setRules(app,
			`trashed_at = "" && (`+mine+` || `+shared+`)`,
			mine+` || (trashed_at = "" && `+shared+`)`,
			member+` && asset.trashed_at = ""`,
			placed+` && asset.trashed_at = ""`)
	}, func(app core.App) error {
		if err := setRules(app, mine+" || "+shared, mine+" || "+shared, member, placed); err != nil {
			return err
		}
		photos, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		photos.RemoveIndex("idx_assets_owner_trashed_at")
		photos.Fields.RemoveByName("trashed_at")
		return app.Save(photos)
	})
}
