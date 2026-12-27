// Package spaces owns the rule that every account has a private
// personal space.
package spaces

import (
	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// PersonalName is the name given to every automatically created
// personal space.
const PersonalName = "Personal"

// Register makes every newly created user get a personal space and an
// owner membership, in the same transaction as the user itself.
func Register(app core.App) {
	app.OnRecordCreateExecute("users").BindFunc(func(e *core.RecordEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		return createPersonal(e.App, e.Record.Id)
	})
}

// PersonalSpace returns the personal space of the given user.
func PersonalSpace(app core.App, userID string) (*core.Record, error) {
	return app.FindFirstRecordByFilter("spaces",
		"owner = {:u} && kind = 'personal' && space_members_via_space.user ?= {:u}", dbx.Params{"u": userID})
}

func createPersonal(app core.App, userID string) error {
	spaces, err := app.FindCollectionByNameOrId("spaces")
	if err != nil {
		return err
	}
	members, err := app.FindCollectionByNameOrId("space_members")
	if err != nil {
		return err
	}

	space := core.NewRecord(spaces)
	space.Set("name", PersonalName)
	space.Set("kind", "personal")
	space.Set("owner", userID)
	if err := app.Save(space); err != nil {
		return err
	}

	member := core.NewRecord(members)
	member.Set("space", space.Id)
	member.Set("user", userID)
	member.Set("role", "owner")
	return app.Save(member)
}
