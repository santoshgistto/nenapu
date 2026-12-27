package backup

import (
	"fmt"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"github.com/spf13/cobra"
)

// Commands is for whoever runs the machine.
func Commands(app core.App) []*cobra.Command {
	var everything bool
	backup := &cobra.Command{
		Use:   "backup FOLDER",
		Short: "Copies the whole library to another folder and checks the copy",
		Long: "Copies the database and every photo to FOLDER, best on another disk. The server can keep running. " +
			"The next time only what is new is copied. Nothing is ever deleted from the copy.\n\n" +
			"To restore, stop the server and copy FOLDER to where pb_data was.",
		Args:         cobra.ExactArgs(1),
		SilenceUsage: true,
		RunE: func(cmd *cobra.Command, args []string) error {
			out := cmd.OutOrStdout()
			said := time.Now()
			r, err := Run(app, args[0], Options{
				Everything: everything,
				Now:        time.Now,
				Progress: func(done, total int) {
					if time.Since(said) > 10*time.Second {
						said = time.Now()
						fmt.Fprintf(out, "%d of %d files\n", done, total)
					}
				},
			})
			if err != nil {
				return err
			}
			fmt.Fprintf(out, "%d photos and videos are in %s. %d files were new (%d MB), and each was compared after it was copied.\n",
				r.Photos, args[0], r.New, r.Bytes>>20)
			if len(r.Bad) == 0 {
				return nil
			}
			fmt.Fprintln(out, "\nThese are missing or damaged on the server itself:")
			for i, bad := range r.Bad {
				if i == 10 {
					fmt.Fprintf(out, "  and %d more\n", len(r.Bad)-10)
					break
				}
				fmt.Fprintln(out, "  ", bad)
			}
			return fmt.Errorf("%d files need a look; everything else was copied", len(r.Bad))
		},
	}
	backup.Flags().BoolVar(&everything, "check-all", false, "also read everything that was copied before, which takes long")
	return []*cobra.Command{backup}
}
