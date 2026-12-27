// Package app wires the Nenapu server: PocketBase plus Nenapu's own
// migrations, hooks and routes.
package app

import (
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase"
	"ganigeorgiev.com/pocketbase/pocketbase/cmd"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/assets"
	"nenapu/server/internal/backup"
	"nenapu/server/internal/disk"
	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/memories"
	"nenapu/server/internal/people"
	"nenapu/server/internal/search"
	"nenapu/server/internal/spaces"
	"nenapu/server/internal/trash"
	"nenapu/server/internal/version"
	"nenapu/server/internal/web"
	_ "nenapu/server/migrations"
)

// New returns a fully wired, not yet started, Nenapu server with its
// commands. Start it with Execute.
func New() *pocketbase.PocketBase {
	pb := pocketbase.New()
	pb.RootCmd.Version = version.Version
	opts := &accounts.Options{}

	serve := cmd.NewServeCommand(pb, true)
	serve.Short = "Starts Nenapu"
	serve.Flags().BoolVar(&opts.Dashboard, "dashboard", false,
		"also open PocketBase's dashboard at /_/, for maintenance")
	pb.RootCmd.AddCommand(serve, cmd.NewSuperuserCommand(pb))
	pb.RootCmd.AddCommand(accounts.Commands(pb)...)
	pb.RootCmd.AddCommand(memories.Commands(pb)...)
	pb.RootCmd.AddCommand(assets.Commands(pb)...)
	pb.RootCmd.AddCommand(backup.Commands(pb)...)

	Register(pb, opts)
	disk.ArriveInDataFolder(pb)
	version.RefuseNewerData(pb)
	return pb
}

// Register attaches Nenapu's hooks and routes to app. It is shared by the
// real server and by the test app so both behave the same.
func Register(app core.App, opts *accounts.Options) {
	disk.Register(app)
	accounts.Register(app, opts)
	spaces.Register(app)
	assets.Register(app)
	embeddings.Register(app)
	people.Register(app)
	search.Register(app)
	trash.Register(app)
	memories.Register(app)
	version.Register(app)
	web.Register(app)
	allowLargeFiles(app)
}

// allowLargeFiles gives a file as long as it needs. PocketBase ends every
// request after five minutes, which cuts off a large video over Wi-Fi, in
// either direction, and the phone then starts it anew each time.
func allowLargeFiles(app core.App) {
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		if se.Server != nil {
			// A connection that carries nothing still ends as before.
			se.Server.IdleTimeout = 5 * time.Minute
			se.Server.ReadTimeout = 24 * time.Hour
			se.Server.WriteTimeout = 24 * time.Hour
		}
		return se.Next()
	})
}
