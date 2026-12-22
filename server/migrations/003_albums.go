package migrations

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"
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
		assets, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}

		albums := core.NewBaseCollection("albums")
		albums.Fields.Add(
			&core.RelationField{Name: "space", Required: true, MaxSelect: 1, CollectionId: spaces.Id, CascadeDelete: true},
			&core.TextField{Name: "name", Required: true, Max: 200},
			&core.RelationField{Name: "cover", MaxSelect: 1, CollectionId: assets.Id},
			&core.RelationField{Name: "created_by", Required: true, MaxSelect: 1, CollectionId: users.Id},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		albums.AddIndex("idx_albums_space", false, "space", "")
		// An album is open to the members of its space, and to nobody else.
		const member = "space.space_members_via_space.user ?= @request.auth.id"
		albums.ListRule = types.Pointer(member)
		albums.ViewRule = albums.ListRule
		albums.CreateRule = types.Pointer(member + " && @request.body.created_by = @request.auth.id")
		albums.UpdateRule = albums.ListRule
		albums.DeleteRule = albums.ListRule
		if err := app.Save(albums); err != nil {
			return err
		}

		items := core.NewBaseCollection("album_assets")
		items.Fields.Add(
			&core.RelationField{Name: "album", Required: true, MaxSelect: 1, CollectionId: albums.Id, CascadeDelete: true},
			&core.RelationField{Name: "asset", Required: true, MaxSelect: 1, CollectionId: assets.Id, CascadeDelete: true},
			&core.AutodateField{Name: "created", OnCreate: true},
		)
		items.AddIndex("idx_album_assets_unique", true, "album, asset", "")
		items.AddIndex("idx_album_assets_asset", false, "asset", "")
		const albumMember = "album.space.space_members_via_space.user ?= @request.auth.id"
		items.ListRule = types.Pointer(albumMember)
		items.ViewRule = items.ListRule
		// You may only add your own assets to an album.
		items.CreateRule = types.Pointer(albumMember + " && asset.owner = @request.auth.id")
		items.DeleteRule = items.ListRule
		return app.Save(items)
	}, func(app core.App) error {
		for _, name := range []string{"album_assets", "albums"} {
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
