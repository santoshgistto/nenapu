package search

import (
	"net/http"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/assets"
	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/vectors"
)

// Path is the route a device calls with the vector of a typed query.
const Path = "/api/nenapu/search"

const (
	defaultLimit = 60
	maxLimit     = 200
)

type request struct {
	ModelID string `json:"model_id"`
	Vector  string `json:"vector"`
	Limit   *int   `json:"limit"`
}

type response struct {
	Items []Hit `json:"items"`
	// Indexed is how many of the caller's photos search covered.
	Indexed int `json:"indexed"`
}

// Register attaches search to app: the route, and the hooks that keep
// the in-memory vectors current.
func Register(app core.App) {
	ix := newIndex()

	app.OnRecordAfterCreateSuccess("embeddings").BindFunc(func(e *core.RecordEvent) error {
		if e.Record.GetString("model_id") == embeddings.CurrentModel {
			asset, err := e.App.FindRecordById("assets", e.Record.GetString("asset"))
			if err != nil {
				return err
			}
			// Stored vectors are already checked and at length 1.
			if v, err := vectors.Decode(e.Record.GetString("vector")); err == nil && !assets.InTrash(asset) {
				ix.stored(asset.GetString("owner"), asset.Id, v)
			}
		}
		return e.Next()
	})

	app.OnRecordAfterDeleteSuccess("embeddings").BindFunc(func(e *core.RecordEvent) error {
		if e.Record.GetString("model_id") == embeddings.CurrentModel {
			ix.deleted(e.Record.GetString("asset"))
		}
		return e.Next()
	})

	// What is in the trash is not found; restored, it is again.
	app.OnRecordAfterUpdateSuccess("assets").BindFunc(func(e *core.RecordEvent) error {
		if assets.InTrash(e.Record) {
			ix.deleted(e.Record.Id)
		} else if owner := e.Record.GetString("owner"); ix.lacks(owner, e.Record.Id) {
			if err := ix.restore(e.App, owner, e.Record.Id); err != nil {
				return err
			}
		}
		return e.Next()
	})

	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.POST(Path, func(e *core.RequestEvent) error {
			return handle(ix, e)
		}).Bind(apis.RequireAuth("users"))
		return se.Next()
	})
}

// handle only ever searches the caller's own photos.
func handle(ix *index, e *core.RequestEvent) error {
	var req request
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("The request must be JSON with model_id and vector.", err)
	}
	if req.ModelID != embeddings.CurrentModel {
		return e.BadRequestError("This server searches with the model "+embeddings.CurrentModel+".", nil)
	}
	query, err := vectors.Decode(req.Vector)
	if err != nil {
		return e.BadRequestError(err.Error(), nil)
	}
	limit := defaultLimit
	if req.Limit != nil {
		limit = *req.Limit
	}
	if limit < 1 || limit > maxLimit {
		return e.BadRequestError("limit must be between 1 and 200.", nil)
	}

	items, indexed, err := ix.search(e.App, e.Auth.Id, query, limit)
	if err != nil {
		return e.InternalServerError("Could not search.", err)
	}
	if items == nil {
		items = []Hit{}
	}
	return e.JSON(http.StatusOK, response{Items: items, Indexed: indexed})
}
