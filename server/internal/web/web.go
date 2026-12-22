// Package web serves the web app that is compiled into the binary.
//
// dist/ holds a placeholder page for now; the Flutter web build
// replaces its contents at build time.
package web

import (
	"embed"
	"io/fs"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

//go:embed all:dist
var embedded embed.FS

// Register serves the embedded web app at "/". Paths that match no file
// fall back to index.html so the app's own routes work on reload.
// PocketBase's more specific /api/ and /_/ routes are unaffected.
func Register(app core.App) {
	dist, err := fs.Sub(embedded, "dist")
	if err != nil {
		panic(err) // dist is embedded at compile time; this cannot fail at run time
	}
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.GET("/{path...}", apis.Static(dist, true))
		return se.Next()
	})
}
