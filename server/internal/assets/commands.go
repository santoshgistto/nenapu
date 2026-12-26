package assets

import (
	"errors"
	"fmt"
	"net"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"github.com/spf13/cobra"
)

// Commands is for putting a library in order.
func Commands(app core.App) []*cobra.Command {
	var really bool
	var address string
	join := &cobra.Command{
		Use:   "join-copies",
		Short: "Joins photos that were backed up twice, with and without their location",
		Long: "Looks for photos that are there twice, once as Android hands them out without their location and once whole. " +
			"Without --yes it only counts them. With --yes the older one gets the whole file and keeps its albums, people and search, " +
			"and the other one is deleted.\n\nStop the server and copy the data folder first.",
		Args:         cobra.NoArgs,
		SilenceUsage: true,
		RunE: func(cmd *cobra.Command, args []string) error {
			if _, err := app.FindFirstRecordByFilter("assets", "earlier_sha256 = ''"); err != nil {
				return errors.New("there are no photos, or this version of the server has not been started yet")
			}
			// It keeps lists in memory, which would no longer be right.
			if connection, err := net.DialTimeout("tcp", address, time.Second); really && err == nil {
				connection.Close()
				return fmt.Errorf("something answers at %s: stop the server first, or give its address with --server", address)
			}
			out := cmd.OutOrStdout()
			found, err := JoinCopies(app, really, func(done, total int) {
				if done%50 == 0 || done == total {
					fmt.Fprintf(out, "%d of %d compared\n", done, total)
				}
			})
			if err != nil {
				return err
			}
			fmt.Fprintf(out, "\n%d photos and videos.\n", found.Photos)
			if really {
				fmt.Fprintf(out, "%d were there twice and have been joined. %d are left.\n", found.Joined, found.Photos-found.Joined)
			} else {
				fmt.Fprintf(out, "%d are there twice. Nothing has been changed; run it again with --yes to join them.\n", found.Joined)
			}
			if n := len(found.Unlike); n > 0 {
				fmt.Fprintf(out, "%d more look the same but their files differ in another way. They are left alone:\n", n)
				for _, u := range found.Unlike[:min(n, 10)] {
					fmt.Fprintf(out, "  %s of %d bytes: %d differ, %d of them zero in one, between %d and %d\n",
						u.Kind, u.Size, u.Bytes, u.Zeros, u.First, u.Last)
				}
			}
			for _, err := range found.Failed {
				fmt.Fprintln(out, "  not joined:", err)
			}
			if really {
				// Files are deleted in the background.
				time.Sleep(3 * time.Second)
			}
			return nil
		},
	}
	join.Flags().BoolVar(&really, "yes", false, "join them")
	join.Flags().StringVar(&address, "server", "127.0.0.1:8090", "where the server would answer if it were running")
	return []*cobra.Command{join}
}
