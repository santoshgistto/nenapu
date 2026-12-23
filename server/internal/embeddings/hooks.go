package embeddings

import (
	"database/sql"
	"errors"

	validation "ganigeorgiev.com/pocketbase/ozzo-validation/v4"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/assets"
	"nenapu/server/internal/vectors"
)

// Register attaches the vector behaviour to app:
//   - a vector is checked and stored at length 1, whatever length the
//     device sent;
//   - storing a vector for CurrentModel marks its asset as indexed,
//     in the same transaction;
//   - deleting that vector marks the asset as waiting again.
func Register(app core.App) {
	app.OnRecordCreate("embeddings").BindFunc(func(e *core.RecordEvent) error {
		v, err := vectors.Decode(e.Record.GetString("vector"))
		if err != nil {
			return validation.Errors{
				"vector": validation.NewError("validation_invalid_vector", err.Error()),
			}
		}
		e.Record.Set("vector", vectors.Encode(v))
		return e.Next()
	})

	app.OnRecordCreateExecute("embeddings").BindFunc(func(e *core.RecordEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		return setIndexState(e.App, e.Record, assets.IndexDone)
	})

	app.OnRecordDeleteExecute("embeddings").BindFunc(func(e *core.RecordEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		return setIndexState(e.App, e.Record, assets.IndexPending)
	})
}

// setIndexState records on the asset whether it has a vector for the
// current model. Vectors for other models do not affect it.
func setIndexState(app core.App, embedding *core.Record, state string) error {
	if embedding.GetString("model_id") != CurrentModel {
		return nil
	}
	asset, err := app.FindRecordById("assets", embedding.GetString("asset"))
	if errors.Is(err, sql.ErrNoRows) {
		// The asset itself is being deleted and took its vector along.
		return nil
	}
	if err != nil {
		return err
	}
	if asset.GetString("index_state") == state {
		return nil
	}
	asset.Set("index_state", state)
	return app.Save(asset)
}
