package accounts

import (
	"fmt"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"github.com/spf13/cobra"
)

// Commands are for whoever runs the machine, for when no admin can sign
// in. Both work while the server is running.
func Commands(app core.App) []*cobra.Command {
	return []*cobra.Command{
		{
			Use:          "reset-password EMAIL",
			Short:        "Gives an account a temporary password",
			Args:         cobra.ExactArgs(1),
			SilenceUsage: true,
			RunE: func(cmd *cobra.Command, args []string) error {
				user, err := findUser(app, args[0])
				if err != nil {
					return err
				}
				password, err := SetTemporaryPassword(app, user)
				if err != nil {
					return fmt.Errorf("could not change the password: %w", err)
				}
				fmt.Fprintf(cmd.OutOrStdout(), "Temporary password for %s:\n\n    %s\n\nNenapu asks for a new one at the next sign-in.\n", user.Email(), password)
				return nil
			},
		},
		{
			Use:          "make-admin EMAIL",
			Short:        "Makes an account an admin, and turns it on if it was off",
			Args:         cobra.ExactArgs(1),
			SilenceUsage: true,
			RunE: func(cmd *cobra.Command, args []string) error {
				user, err := findUser(app, args[0])
				if err != nil {
					return err
				}
				user.Set(FieldAdmin, true)
				user.Set(FieldDisabled, false)
				if err := app.Save(user); err != nil {
					return fmt.Errorf("could not change the account: %w", err)
				}
				fmt.Fprintf(cmd.OutOrStdout(), "%s is now an admin.\n", user.Email())
				return nil
			},
		},
	}
}

func findUser(app core.App, email string) (*core.Record, error) {
	// The server may not have been started since it was updated.
	if err := app.RunAllMigrations(); err != nil {
		return nil, err
	}
	user, err := app.FindAuthRecordByEmail("users", email)
	if err != nil {
		return nil, fmt.Errorf("there is no account with the email %s", email)
	}
	return user, nil
}
