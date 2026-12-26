package assets

import (
	"database/sql"
	"errors"
	"net/http"
	"regexp"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// ExistsPath is the route a client calls before uploading, to learn
// whether its account already holds a file with a given fingerprint.
const ExistsPath = "/api/nenapu/assets/exists"

var sha256Re = regexp.MustCompile(SHA256Pattern)

type existsResponse struct {
	Exists bool   `json:"exists"`
	ID     string `json:"id"`
	// Trashed says that it is in the trash. It is not wanted again then.
	Trashed bool `json:"trashed"`
}

func registerExists(app core.App) {
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.GET(ExistsPath, handleExists).Bind(apis.RequireAuth("users"))
		return se.Next()
	})
}

// handleExists only ever looks at the caller's own assets, so it cannot
// be used to probe what other accounts hold.
func handleExists(e *core.RequestEvent) error {
	sha := e.Request.URL.Query().Get("sha256")
	if !sha256Re.MatchString(sha) {
		return e.BadRequestError("sha256 must be 64 lowercase hex characters.", nil)
	}

	asset, err := e.App.FindFirstRecordByFilter("assets",
		"owner = {:o} && sha256 = {:s}", dbx.Params{"o": e.Auth.Id, "s": sha})
	if errors.Is(err, sql.ErrNoRows) {
		return e.JSON(http.StatusOK, existsResponse{})
	}
	if err != nil {
		return e.InternalServerError("Could not check for the file.", err)
	}
	return e.JSON(http.StatusOK, existsResponse{Exists: true, ID: asset.Id, Trashed: InTrash(asset)})
}
