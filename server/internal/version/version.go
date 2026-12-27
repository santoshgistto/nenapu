// Package version says which Nenapu this is, and which apps fit it.
package version

import (
	"net/http"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// Version is set when a binary is built; see scripts/build.sh.
var Version = "development"

// Fit goes up by one with every change after which an app and a server of
// before and after do not work together. The app has the same number in
// lib/src/version/version.dart, and refuses a server with another one.
const Fit = 1

// Path tells an app whether it fits, before anybody has signed in.
const Path = "/api/nenapu/version"

type answer struct {
	Fit int `json:"fit"`
	// Version is only for people with an account.
	Version string `json:"version,omitempty"`
}

// Register adds the route.
func Register(app core.App) {
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.GET(Path, func(e *core.RequestEvent) error {
			a := answer{Fit: Fit}
			if e.Auth != nil {
				a.Version = Version
			}
			return e.JSON(http.StatusOK, a)
		})
		return se.Next()
	})
}
