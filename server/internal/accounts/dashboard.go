package accounts

import (
	"strings"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// hideDashboard keeps PocketBase's own screens and superusers out of
// the way, unless the server was started with them.
func hideDashboard(app core.App, opts *Options) {
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.BindFunc(func(e *core.RequestEvent) error {
			path := e.Request.URL.Path
			if !opts.Gate.Dashboard && (path == "/_" || strings.HasPrefix(path, "/_/")) {
				return e.NotFoundError("", nil)
			}
			return e.Next()
		})
		return se.Next()
	})
	app.OnRecordAuthRequest(core.CollectionNameSuperusers).BindFunc(func(e *core.RecordAuthRequestEvent) error {
		if !opts.Gate.Dashboard {
			return e.ForbiddenError("Start the server with --dashboard to sign in here.", nil)
		}
		return e.Next()
	})
}
