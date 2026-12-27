package assets

import (
	"net/http"
	"regexp"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/disk"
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
	// Preview says whether there is a picture to show for it.
	Preview bool `json:"preview"`
	// What is stored now. Sha256 is another one than was asked for when the
	// file has been replaced by the whole one. The phone corrects the rest
	// where it knows better.
	Sha256    string  `json:"sha256"`
	TakenAt   string  `json:"taken_at"`
	TakenFrom string  `json:"taken_from"`
	Lat       float64 `json:"lat"`
	Lon       float64 `json:"lon"`
	// Largest is how many bytes there is room for, when it is not there.
	Largest int64 `json:"largest"`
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

	asset, err := findBySha(e.App, e.Auth.Id, sha)
	if err != nil {
		return e.InternalServerError("Could not check for the file.", err)
	}
	if asset == nil {
		return e.JSON(http.StatusOK, existsResponse{Largest: disk.Largest(e.App.DataDir())})
	}
	return e.JSON(http.StatusOK, existsResponse{
		Exists:    true,
		ID:        asset.Id,
		Trashed:   InTrash(asset),
		Preview:   asset.GetString("preview") != "",
		Sha256:    asset.GetString("sha256"),
		TakenAt:   asset.GetString("taken_at"),
		TakenFrom: asset.GetString("taken_from"),
		Lat:       asset.GetFloat("lat"),
		Lon:       asset.GetFloat("lon"),
	})
}
