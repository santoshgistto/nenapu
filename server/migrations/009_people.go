package migrations

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/assets"
	"nenapu/server/internal/people"
)

// Faces that phones find in photos, and the people they belong to. All
// rules stay empty: they are reached only through Nenapu's own routes,
// which check the account and never hand out a vector.
func init() {
	m.Register(func(app core.App) error {
		photos, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		spaces, err := app.FindCollectionByNameOrId("spaces")
		if err != nil {
			return err
		}
		// Empty on photos stored before this, which counts as pending.
		photos.Fields.Add(&core.SelectField{Name: "face_state", MaxSelect: 1, Values: []string{assets.IndexPending, assets.IndexDone}})
		if err := app.Save(photos); err != nil {
			return err
		}

		persons := core.NewBaseCollection("people")
		persons.Fields.Add(
			&core.RelationField{Name: "space", Required: true, MaxSelect: 1, CollectionId: spaces.Id, CascadeDelete: true},
			&core.TextField{Name: "name", Max: people.MaxName},
			&core.BoolField{Name: "hidden"},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		persons.AddIndex("idx_people_space", false, "space", "")
		if err := app.Save(persons); err != nil {
			return err
		}

		faces := core.NewBaseCollection("faces")
		faces.Fields.Add(
			&core.RelationField{Name: "asset", Required: true, MaxSelect: 1, CollectionId: photos.Id, CascadeDelete: true},
			// Left, top, width and height as fractions of the upright photo.
			&core.JSONField{Name: "box", Required: true, MaxSize: 200},
			// Width in the copy that was read.
			&core.NumberField{Name: "pixels", OnlyInt: true, Min: types.Pointer(0.0)},
			&core.NumberField{Name: "score"},
			&core.TextField{Name: "model_id", Required: true, Max: 100},
			&core.TextField{Name: "vector", Required: true, Min: people.EncodedLen, Max: people.EncodedLen, Hidden: true},
			&core.RelationField{Name: "person", MaxSelect: 1, CollectionId: persons.Id},
			&core.AutodateField{Name: "created", OnCreate: true},
		)
		faces.AddIndex("idx_faces_asset", false, "asset", "")
		faces.AddIndex("idx_faces_person", false, "person", "")
		if err := app.Save(faces); err != nil {
			return err
		}

		persons.Fields.Add(&core.RelationField{Name: "cover", MaxSelect: 1, CollectionId: faces.Id})
		if err := app.Save(persons); err != nil {
			return err
		}

		// What was answered with No: a face that is not the person, or
		// two people who are not the same.
		answers := core.NewBaseCollection("people_answers")
		answers.Fields.Add(
			&core.RelationField{Name: "person", Required: true, MaxSelect: 1, CollectionId: persons.Id, CascadeDelete: true},
			&core.RelationField{Name: "face", MaxSelect: 1, CollectionId: faces.Id, CascadeDelete: true},
			&core.RelationField{Name: "other", MaxSelect: 1, CollectionId: persons.Id, CascadeDelete: true},
		)
		answers.AddIndex("idx_people_answers", true, "person, face, other", "")
		answers.AddIndex("idx_people_answers_face", false, "face", "")
		answers.AddIndex("idx_people_answers_other", false, "other", "")
		return app.Save(answers)
	}, func(app core.App) error {
		if persons, err := app.FindCollectionByNameOrId("people"); err == nil {
			persons.Fields.RemoveByName("cover")
			if err := app.Save(persons); err != nil {
				return err
			}
		}
		for _, name := range []string{"people_answers", "faces", "people"} {
			c, err := app.FindCollectionByNameOrId(name)
			if err != nil {
				continue
			}
			if err := app.Delete(c); err != nil {
				return err
			}
		}
		photos, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}
		photos.Fields.RemoveByName("face_state")
		return app.Save(photos)
	})
}
