package migrations

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"
)

// Whoever owned a space could hand it to somebody else, stay a member, and
// then see what that person uploads. No app changes a space, so nobody may
// until there are shared ones.
//
// Pictures of accounts were open to everybody and are used nowhere, and
// Nenapu sends no mail.
func init() {
	m.Register(func(app core.App) error {
		spaces, err := app.FindCollectionByNameOrId("spaces")
		if err != nil {
			return err
		}
		spaces.UpdateRule = nil
		if err := app.Save(spaces); err != nil {
			return err
		}
		users, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}
		users.Fields.RemoveByName("avatar")
		users.AuthAlert.Enabled = false
		return app.Save(users)
	}, func(app core.App) error {
		spaces, err := app.FindCollectionByNameOrId("spaces")
		if err != nil {
			return err
		}
		spaces.UpdateRule = types.Pointer("owner = @request.auth.id")
		return app.Save(spaces)
	})
}
