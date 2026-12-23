package migrations

import (
	"slices"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/vectors"
)

// Vectors that devices compute for photos, one per asset and model.
func init() {
	m.Register(func(app core.App) error {
		assets, err := app.FindCollectionByNameOrId("assets")
		if err != nil {
			return err
		}

		col := core.NewBaseCollection("embeddings")
		col.Fields.Add(
			&core.RelationField{Name: "asset", Required: true, MaxSelect: 1, CollectionId: assets.Id, CascadeDelete: true},
			// Which model produced the vector, so a later model can
			// re-index gradually next to the old one.
			&core.TextField{Name: "model_id", Required: true, Max: 100},
			&core.TextField{Name: "vector", Required: true, Min: vectors.EncodedLen, Max: vectors.EncodedLen},
			&core.AutodateField{Name: "created", OnCreate: true},
		)
		col.AddIndex("idx_embeddings_asset_model", true, "asset, model_id", "")
		// A vector describes what is in a photo, so it is exactly as
		// private as the photo: its owner and nobody else.
		const owner = "asset.owner = @request.auth.id"
		col.ListRule = types.Pointer(owner)
		col.ViewRule = col.ListRule
		col.CreateRule = col.ListRule
		col.UpdateRule = nil
		col.DeleteRule = col.ListRule
		if err := app.Save(col); err != nil {
			return err
		}

		preview, ok := assets.Fields.GetByName("preview").(*core.FileField)
		if !ok {
			return nil
		}
		if !slices.Contains(preview.Thumbs, embeddings.IndexThumb) {
			preview.Thumbs = append(preview.Thumbs, embeddings.IndexThumb)
		}
		return app.Save(assets)
	}, func(app core.App) error {
		if assets, err := app.FindCollectionByNameOrId("assets"); err == nil {
			if preview, ok := assets.Fields.GetByName("preview").(*core.FileField); ok {
				preview.Thumbs = slices.DeleteFunc(preview.Thumbs, func(t string) bool { return t == embeddings.IndexThumb })
				if err := app.Save(assets); err != nil {
					return err
				}
			}
		}
		col, err := app.FindCollectionByNameOrId("embeddings")
		if err != nil {
			return nil
		}
		return app.Delete(col)
	})
}
