// Package web serves the web app that is compiled into the binary.
//
// dist/ receives the Flutter web build when the binary is built with
// scripts/build.sh. The repository itself keeps dist/ empty, and a
// binary built without the web app serves placeholder/ instead.
package web

import (
	"embed"
	"io/fs"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

//go:embed all:dist
var distFiles embed.FS

//go:embed all:placeholder
var placeholderFiles embed.FS

// Site returns what to serve: the web build if it has an index.html,
// otherwise the placeholder.
func Site(build, placeholder fs.FS) fs.FS {
	if _, err := fs.Stat(build, "index.html"); err == nil {
		return build
	}
	return placeholder
}

// HasWebApp reports whether this binary was built with the web gallery.
func HasWebApp() bool {
	_, err := fs.Stat(distFiles, "dist/index.html")
	return err == nil
}

// Register serves the site at "/". Paths that match no file fall back
// to index.html so the app's own routes work on reload. PocketBase's
// more specific /api/ and /_/ routes are unaffected.
func Register(app core.App) {
	// Both directories are embedded at compile time, so these cannot
	// fail at run time.
	build, err := fs.Sub(distFiles, "dist")
	if err != nil {
		panic(err)
	}
	placeholder, err := fs.Sub(placeholderFiles, "placeholder")
	if err != nil {
		panic(err)
	}
	site := Site(build, placeholder)

	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.GET("/{path...}", apis.Static(site, true))
		return se.Next()
	})
}
