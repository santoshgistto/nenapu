package version

import (
	"fmt"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// RefuseNewerData keeps an older server from starting on the data of a
// newer one, which it would not understand and could damage.
func RefuseNewerData(app core.App) {
	app.OnBootstrap().BindFunc(func(e *core.BootstrapEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		known := map[string]bool{}
		for _, list := range []core.MigrationsList{core.SystemMigrations, core.AppMigrations} {
			for _, step := range list.Items() {
				known[step.File] = true
			}
		}
		var done []string
		err := e.App.DB().Select("file").From(core.DefaultMigrationsTable).OrderBy("applied", "file").Column(&done)
		if err != nil {
			return err
		}
		for _, file := range done {
			if !known[file] {
				return fmt.Errorf("the data in %s belongs to a newer Nenapu than this one (%s). "+
					"Nothing has been changed. Start the newer one again, or put back a copy of the data from before the update",
					e.App.DataDir(), Version)
			}
		}
		return nil
	})
}
