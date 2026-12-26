// Package app wires the Nenapu server: PocketBase plus Nenapu's own
// migrations, hooks and routes.
package app

import (
	"ganigeorgiev.com/pocketbase/pocketbase"
	"ganigeorgiev.com/pocketbase/pocketbase/cmd"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/assets"
	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/memories"
	"nenapu/server/internal/people"
	"nenapu/server/internal/search"
	"nenapu/server/internal/spaces"
	"nenapu/server/internal/trash"
	"nenapu/server/internal/web"
	_ "nenapu/server/migrations"
)

// New returns a fully wired, not yet started, Nenapu server with its
// commands. Start it with Execute.
func New() *pocketbase.PocketBase {
	pb := pocketbase.New()
	opts := &accounts.Options{}

	serve := cmd.NewServeCommand(pb, true)
	serve.Short = "Starts Nenapu"
	serve.Flags().BoolVar(&opts.Dashboard, "dashboard", false,
		"also open PocketBase's dashboard at /_/, for maintenance")
	pb.RootCmd.AddCommand(serve, cmd.NewSuperuserCommand(pb))
	pb.RootCmd.AddCommand(accounts.Commands(pb)...)
	pb.RootCmd.AddCommand(memories.Commands(pb)...)

	Register(pb, opts)
	return pb
}

// Register attaches Nenapu's hooks and routes to app. It is shared by the
// real server and by the test app so both behave the same.
func Register(app core.App, opts *accounts.Options) {
	accounts.Register(app, opts)
	spaces.Register(app)
	assets.Register(app)
	embeddings.Register(app)
	people.Register(app)
	search.Register(app)
	trash.Register(app)
	memories.Register(app)
	web.Register(app)
}
