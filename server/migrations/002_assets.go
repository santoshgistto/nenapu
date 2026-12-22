package migrations

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/assets"
)

func init() {
	m.Register(func(app core.App) error {
		users, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}
		spaces, err := app.FindCollectionByNameOrId("spaces")
		if err != nil {
			return err
		}

		col := core.NewBaseCollection("assets")
		col.Fields.Add(
			&core.RelationField{Name: "owner", Required: true, MaxSelect: 1, CollectionId: users.Id, CascadeDelete: true},
			&core.TextField{Name: "sha256", Required: true, Pattern: assets.SHA256Pattern},
			&core.SelectField{Name: "kind", Required: true, MaxSelect: 1, Values: []string{"photo", "video"}},
			&core.DateField{Name: "taken_at"},
			&core.NumberField{Name: "width", OnlyInt: true, Min: types.Pointer(0.0)},
			&core.NumberField{Name: "height", OnlyInt: true, Min: types.Pointer(0.0)},
			&core.NumberField{Name: "duration", Min: types.Pointer(0.0)},
			&core.NumberField{Name: "lat", Min: types.Pointer(-90.0), Max: types.Pointer(90.0)},
			&core.NumberField{Name: "lon", Min: types.Pointer(-180.0), Max: types.Pointer(180.0)},
			&core.FileField{Name: "original", Required: true, MaxSelect: 1, MaxSize: assets.MaxOriginalBytes, Protected: true},
			&core.FileField{Name: "preview", MaxSelect: 1, MaxSize: assets.MaxPreviewBytes, MimeTypes: []string{"image/jpeg"}, Thumbs: []string{"300x300"}, Protected: true},
			&core.SelectField{Name: "index_state", MaxSelect: 1, Values: []string{assets.IndexPending, assets.IndexDone}},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		// One copy of a given file per account.
		col.AddIndex("idx_assets_owner_sha256", true, "owner, sha256", "")
		col.AddIndex("idx_assets_owner_taken_at", false, "owner, taken_at", "")
		if err := app.Save(col); err != nil {
			return err
		}

		links := core.NewBaseCollection("space_assets")
		links.Fields.Add(
			&core.RelationField{Name: "space", Required: true, MaxSelect: 1, CollectionId: spaces.Id, CascadeDelete: true},
			&core.RelationField{Name: "asset", Required: true, MaxSelect: 1, CollectionId: col.Id, CascadeDelete: true},
			&core.RelationField{Name: "added_by", Required: true, MaxSelect: 1, CollectionId: users.Id},
			&core.AutodateField{Name: "created", OnCreate: true},
		)
		links.AddIndex("idx_space_assets_unique", true, "space, asset", "")
		links.AddIndex("idx_space_assets_asset", false, "asset", "")
		const member = "space.space_members_via_space.user ?= @request.auth.id"
		links.ListRule = types.Pointer(member)
		links.ViewRule = links.ListRule
		// You may only place your own assets, as yourself, into a space
		// you belong to.
		links.CreateRule = types.Pointer(member + " && asset.owner = @request.auth.id && @request.body.added_by = @request.auth.id")
		links.DeleteRule = types.Pointer("added_by = @request.auth.id || space.owner = @request.auth.id")
		if err := app.Save(links); err != nil {
			return err
		}

		// The asset read rules reference space_assets, so they are set
		// only once that collection exists.
		col.ListRule = types.Pointer("owner = @request.auth.id || space_assets_via_asset.space.space_members_via_space.user ?= @request.auth.id")
		col.ViewRule = col.ListRule
		col.CreateRule = types.Pointer(`@request.auth.id != "" && @request.body.owner = @request.auth.id`)
		col.UpdateRule = types.Pointer("owner = @request.auth.id")
		col.DeleteRule = col.UpdateRule
		return app.Save(col)
	}, func(app core.App) error {
		for _, name := range []string{"space_assets", "assets"} {
			c, err := app.FindCollectionByNameOrId(name)
			if err != nil {
				continue
			}
			if err := app.Delete(c); err != nil {
				return err
			}
		}
		return nil
	})
}
