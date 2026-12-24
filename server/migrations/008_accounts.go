package migrations

import (
	"fmt"
	"path"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/accounts"
)

// Accounts are run from Nenapu itself instead of PocketBase's dashboard:
// some are admins, and any can be turned off. Each asset also knows how
// much room it takes, so that storage can be added up per account.
func init() {
	m.Register(func(app core.App) error {
		users, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}
		users.Fields.Add(
			&core.BoolField{Name: accounts.FieldAdmin},
			&core.BoolField{Name: accounts.FieldDisabled},
			&core.BoolField{Name: accounts.FieldMustChange},
		)
		users.UpdateRule = types.Pointer("id = @request.auth.id" +
			" && @request.body.admin:isset = false" +
			" && @request.body.disabled:isset = false" +
			" && @request.body.must_change_password:isset = false")
		// Only an admin removes an account, through the server's own route.
		users.DeleteRule = nil
		users.AuthRule = types.Pointer("disabled = false")
		if err := app.Save(users); err != nil {
			return err
		}

		assets, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		assets.Fields.Add(&core.NumberField{Name: "bytes", OnlyInt: true, Min: types.Pointer(0.0)})
		if err := app.Save(assets); err != nil {
			return err
		}
		if err := countStorage(app, assets); err != nil {
			return err
		}
		return chooseAdmin(app)
	}, func(app core.App) error {
		users, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}
		users.UpdateRule = types.Pointer("id = @request.auth.id")
		users.DeleteRule = types.Pointer("id = @request.auth.id")
		users.AuthRule = types.Pointer("")
		for _, name := range []string{accounts.FieldAdmin, accounts.FieldDisabled, accounts.FieldMustChange} {
			users.Fields.RemoveByName(name)
		}
		if err := app.Save(users); err != nil {
			return err
		}
		assets, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		assets.Fields.RemoveByName("bytes")
		return app.Save(assets)
	})
}

// countStorage fills in the size of assets that are already stored. It
// writes to the table directly, so that they do not count as changed. A
// file that is missing counts as nothing.
func countStorage(app core.App, assets *core.Collection) error {
	var rows []struct {
		ID       string `db:"id"`
		Original string `db:"original"`
		Preview  string `db:"preview"`
	}
	if err := app.DB().Select("id", "original", "preview").From("assets").All(&rows); err != nil {
		return err
	}
	if len(rows) == 0 {
		return nil
	}
	files, err := app.NewFilesystem()
	if err != nil {
		return err
	}
	defer files.Close()
	for _, row := range rows {
		var size int64
		for _, name := range []string{row.Original, row.Preview} {
			if name == "" {
				continue
			}
			if file, err := files.Attributes(path.Join(assets.Id, row.ID, name)); err == nil {
				size += file.Size
			}
		}
		if _, err := app.DB().Update("assets", dbx.Params{"bytes": size}, dbx.HashExp{"id": row.ID}).Execute(); err != nil {
			return err
		}
	}
	return nil
}

// chooseAdmin makes the oldest account an admin.
func chooseAdmin(app core.App) error {
	oldest, err := app.FindRecordsByFilter("users", "", "created", 1, 0)
	if err != nil || len(oldest) == 0 {
		return err
	}
	oldest[0].Set(accounts.FieldAdmin, true)
	if err := app.Save(oldest[0]); err != nil {
		return err
	}
	fmt.Printf("%s is now the admin of this server. To choose another account: nenapu make-admin EMAIL\n", oldest[0].Email())
	return nil
}
