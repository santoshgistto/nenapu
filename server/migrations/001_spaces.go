// Package migrations defines Nenapu's collections. Import it for its
// side effect of registering the migrations with PocketBase.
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

		spaces := core.NewBaseCollection("spaces")
		spaces.Fields.Add(
			&core.TextField{Name: "name", Required: true, Max: 100},
			&core.SelectField{Name: "kind", Required: true, MaxSelect: 1, Values: []string{"personal", "shared"}},
			&core.RelationField{Name: "owner", Required: true, MaxSelect: 1, CollectionId: users.Id, CascadeDelete: true},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		spaces.AddIndex("idx_spaces_owner", false, "owner", "")
		if err := app.Save(spaces); err != nil {
			return err
		}

		members := core.NewBaseCollection("space_members")
		members.Fields.Add(
			&core.RelationField{Name: "space", Required: true, MaxSelect: 1, CollectionId: spaces.Id, CascadeDelete: true},
			&core.RelationField{Name: "user", Required: true, MaxSelect: 1, CollectionId: users.Id, CascadeDelete: true},
			&core.SelectField{Name: "role", Required: true, MaxSelect: 1, Values: []string{"owner", "member"}},
			&core.AutodateField{Name: "created", OnCreate: true},
		)
		members.AddIndex("idx_space_members_unique", true, "space, user", "")
		members.AddIndex("idx_space_members_user", false, "user", "")
		// Members see their own memberships; a space owner sees all of
		// the space's memberships. Only the server writes memberships.
		members.ListRule = types.Pointer("user = @request.auth.id || space.owner = @request.auth.id")
		members.ViewRule = members.ListRule
		if err := app.Save(members); err != nil {
			return err
		}

		// The spaces rules reference space_members, so they are set only
		// once that collection exists. Create and delete stay nil
		// (server only).
		spaces.ListRule = types.Pointer("space_members_via_space.user ?= @request.auth.id")
		spaces.ViewRule = spaces.ListRule
		spaces.UpdateRule = types.Pointer("owner = @request.auth.id")
		return app.Save(spaces)
	}, func(app core.App) error {
		for _, name := range []string{"space_members", "spaces"} {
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
