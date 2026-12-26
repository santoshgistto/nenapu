package migrations

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// What somebody does not want to be reminded of: days, or a person. All
// rules stay empty: it is reached only through Nenapu's own routes.
func init() {
	m.Register(func(app core.App) error {
		users, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}
		persons, err := app.FindCollectionByNameOrId("people")
		if err != nil {
			return err
		}
		const day = `^\d{4}-\d{2}-\d{2}$`
		hidden := core.NewBaseCollection("hidden_memories")
		hidden.Fields.Add(
			&core.RelationField{Name: "owner", Required: true, MaxSelect: 1, CollectionId: users.Id, CascadeDelete: true},
			// The first and the last day, as they were on the owner's clock.
			&core.TextField{Name: "from", Pattern: day},
			&core.TextField{Name: "to", Pattern: day},
			&core.RelationField{Name: "person", MaxSelect: 1, CollectionId: persons.Id, CascadeDelete: true},
			&core.AutodateField{Name: "created", OnCreate: true},
		)
		hidden.AddIndex("idx_hidden_memories", true, "`owner`, `from`, `to`, `person`", "")
		hidden.AddIndex("idx_hidden_memories_person", false, "person", "")
		return app.Save(hidden)
	}, func(app core.App) error {
		hidden, err := app.FindCollectionByNameOrId("hidden_memories")
		if err != nil {
			return err
		}
		return app.Delete(hidden)
	})
}
