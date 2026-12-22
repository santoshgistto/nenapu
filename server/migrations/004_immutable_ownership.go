package migrations

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"
)

// An update rule is checked against the record as it was before the
// change, so "owner = me" alone lets the owner hand a record to someone
// else. These rules also refuse any update that changes who or what a
// record belongs to.
func init() {
	const (
		assetsUpdate = "owner = @request.auth.id" +
			" && @request.body.owner:changed = false" +
			" && @request.body.sha256:changed = false"
		albumsUpdate = "space.space_members_via_space.user ?= @request.auth.id" +
			" && @request.body.space:changed = false" +
			" && @request.body.created_by:changed = false"
	)

	setUpdateRule := func(app core.App, collection, rule string) error {
		c, err := app.FindCollectionByNameOrId(collection)
		if err != nil {
			return err
		}
		c.UpdateRule = types.Pointer(rule)
		return app.Save(c)
	}

	m.Register(func(app core.App) error {
		if err := setUpdateRule(app, "assets", assetsUpdate); err != nil {
			return err
		}
		return setUpdateRule(app, "albums", albumsUpdate)
	}, func(app core.App) error {
		if err := setUpdateRule(app, "assets", "owner = @request.auth.id"); err != nil {
			return err
		}
		return setUpdateRule(app, "albums", "space.space_members_via_space.user ?= @request.auth.id")
	})
}
