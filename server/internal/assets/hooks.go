package assets

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/spaces"
)

// Register attaches the asset behaviour to app:
//   - a new asset always starts unindexed, whatever the client sent;
//   - a new asset is placed in its owner's personal space, in the same
//     transaction as the asset itself;
//   - clients can ask whether they already hold a file (see ExistsPath).
func Register(app core.App) {
	registerExists(app)
	registerMonths(app)

	app.OnRecordCreateRequest("assets").BindFunc(func(e *core.RecordRequestEvent) error {
		e.Record.Set("index_state", IndexPending)
		return e.Next()
	})

	app.OnRecordCreate("assets").BindFunc(func(e *core.RecordEvent) error {
		if e.Record.GetString("index_state") == "" {
			e.Record.Set("index_state", IndexPending)
		}
		return e.Next()
	})

	app.OnRecordCreateExecute("assets").BindFunc(func(e *core.RecordEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		return linkToPersonalSpace(e.App, e.Record)
	})
}

func linkToPersonalSpace(app core.App, asset *core.Record) error {
	owner := asset.GetString("owner")
	personal, err := spaces.PersonalSpace(app, owner)
	if err != nil {
		return err
	}
	links, err := app.FindCollectionByNameOrId("space_assets")
	if err != nil {
		return err
	}
	link := core.NewRecord(links)
	link.Set("space", personal.Id)
	link.Set("asset", asset.Id)
	link.Set("added_by", owner)
	return app.Save(link)
}
