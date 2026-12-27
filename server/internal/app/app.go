// Package app wires the Nenapu server: PocketBase plus Nenapu's own
// migrations, hooks and routes.
package app

import (
	"os"
	"syscall"

	"ganigeorgiev.com/pocketbase/pocketbase"
	"ganigeorgiev.com/pocketbase/pocketbase/cmd"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/accounts"
	"nenapu/server/internal/assets"
	"nenapu/server/internal/backup"
	"nenapu/server/internal/disk"
	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/gate"
	"nenapu/server/internal/memories"
	"nenapu/server/internal/people"
	"nenapu/server/internal/report"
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
	keepWhole()
	pb := pocketbase.New()
	pb.RootCmd.Version = version.Version
	opts := &accounts.Options{}

	serve := cmd.NewServeCommand(pb, true)
	serve.Short = "Starts Nenapu"
	serve.Flags().BoolVar(&opts.Gate.Dashboard, "dashboard", false,
		"also open PocketBase's dashboard at /_/, for maintenance")
	serve.Flags().StringSliceVar(&opts.Gate.Proxies, "trusted-proxy", nil,
		"address of a proxy on another machine, such as 192.168.1.5, that may say for whom it asks")
	// The gallery is at the server's own address, and the apps need no
	// permission. Other websites get none.
	if err := serve.PersistentFlags().Set("origins", "https://none.invalid"); err != nil {
		panic(err)
	}
	pb.RootCmd.AddCommand(serve, cmd.NewSuperuserCommand(pb))
	pb.RootCmd.AddCommand(accounts.Commands(pb)...)
	pb.RootCmd.AddCommand(memories.Commands(pb)...)
	pb.RootCmd.AddCommand(assets.Commands(pb)...)
	pb.RootCmd.AddCommand(backup.Commands(pb)...)
	pb.RootCmd.AddCommand(report.Commands(pb)...)

	Register(pb, opts)
	disk.ArriveInDataFolder(pb)
	version.RefuseNewerData(pb)
	return pb
}

// Register attaches Nenapu's hooks and routes to app. It is shared by the
// real server and by the test app so both behave the same.
func Register(app core.App, opts *accounts.Options) {
	gate.Register(app, &opts.Gate)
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
}

// keepWhole stops the one way a picture could take a small machine down: a
// preview of many more pixels than any app makes.
func keepWhole() {
	// Files are for the account the server runs as.
	syscall.Umask(0o077)
	if os.Getenv("PB_THUMBS_MAX_SOURCE_PIXELS") == "" {
		os.Setenv("PB_THUMBS_MAX_SOURCE_PIXELS", "16000000")
	}
}
