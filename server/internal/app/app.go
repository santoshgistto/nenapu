// Package app wires the Nenapu server: PocketBase plus Nenapu's own
// migrations, hooks and routes.
package app

import (
	"ganigeorgiev.com/pocketbase/pocketbase"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/assets"
	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/search"
	"nenapu/server/internal/spaces"
	"nenapu/server/internal/web"
	_ "nenapu/server/migrations"
)

// New returns a fully wired, not yet started, Nenapu server.
func New() *pocketbase.PocketBase {
	pb := pocketbase.New()
	pb.RootCmd.AddCommand(accounts.Commands(pb)...)
	Register(pb)
	return pb
}

// Register attaches Nenapu's hooks and routes to app. It is shared by the
// real server and by the test app so both behave the same.
func Register(app core.App) {
	accounts.Register(app)
	spaces.Register(app)
	assets.Register(app)
	embeddings.Register(app)
	search.Register(app)
	web.Register(app)
}
