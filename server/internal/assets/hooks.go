package assets

import (
	"crypto/sha256"
	"encoding/hex"
	"io"

	validation "ganigeorgiev.com/pocketbase/ozzo-validation/v4"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/spaces"
)

// Register attaches the asset behaviour to app:
//   - a new asset always starts unindexed, whatever the client sent;
//   - a new asset is placed in its owner's personal space, in the same
//     transaction as the asset itself;
//   - only the server says whether an asset is in the trash;
//   - the files of an asset stay as they are, except that a missing preview
//     can be added, and see CompletePath;
//   - clients can ask whether they already hold a file (see ExistsPath).
func Register(app core.App) {
	registerExists(app)
	registerMonths(app)
	registerComplete(app)

	app.OnRecordCreateRequest("assets").BindFunc(func(e *core.RecordRequestEvent) error {
		e.Record.Set("index_state", IndexPending)
		e.Record.Set(FieldTrashed, "")
		e.Record.Set("earlier_sha256", "")
		if ok, err := matches(e.Record); err != nil {
			return e.InternalServerError("Could not read the file.", err)
		} else if !ok {
			return e.BadRequestError("Failed to create record.", validation.Errors{
				"sha256": validation.NewError("validation_other_file", "The file is not the one this is the fingerprint of."),
			})
		}
		// The same file, as it was before it was replaced by the whole one.
		known, err := findBySha(e.App, e.Record.GetString("owner"), e.Record.GetString("sha256"))
		if err != nil {
			return e.InternalServerError("Could not check for the file.", err)
		}
		completed := false
		if known == nil && e.Auth != nil && e.Auth.Id == e.Record.GetString("owner") {
			// A phone that has lost its list sends everything again, now
			// with the places. It has to hear that these are here already.
			if completed, err = completeByUpload(e.App, e.Record); err != nil {
				return e.InternalServerError("Could not complete the photo.", err)
			}
		}
		if known != nil || completed {
			return e.BadRequestError("Failed to create record.", validation.Errors{
				"sha256": validation.NewError("validation_not_unique", "Value must be unique."),
			})
		}
		return e.Next()
	})

	app.OnRecordCreate("assets").BindFunc(func(e *core.RecordEvent) error {
		if e.Record.GetString("index_state") == "" {
			e.Record.Set("index_state", IndexPending)
		}
		return e.Next()
	})

	// How much room an asset takes is counted here, whatever a client says.
	app.OnRecordUpdateRequest("assets").BindFunc(func(e *core.RecordRequestEvent) error {
		e.Record.Set("bytes", e.Record.Original().GetInt("bytes"))
		before := e.Record.Original()
		e.Record.Set(FieldTrashed, before.GetDateTime(FieldTrashed))
		e.Record.Set("earlier_sha256", before.GetString("earlier_sha256"))
		for _, field := range []string{"original", "preview"} {
			changed := len(e.Record.GetUnsavedFiles(field)) > 0 || e.Record.GetString(field) != before.GetString(field)
			if changed && before.GetString(field) != "" {
				return e.BadRequestError("The files of a photo cannot be changed.", nil)
			}
		}
		return e.Next()
	})
	// Saving would otherwise write every field as it was when the asset was
	// read, and so could take an asset out of the trash again that was put
	// there in the meantime.
	app.OnRecordUpdate("assets").BindFunc(func(e *core.RecordEvent) error {
		e.Record.IgnoreUnchangedFields(true)
		return e.Next()
	})

	// An album does not show a cover that is in the trash.
	app.OnRecordEnrich("albums").BindFunc(func(e *core.RecordEnrichEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		if cover := e.Record.ExpandedOne("cover"); cover != nil && InTrash(cover) {
			expand := e.Record.Expand()
			delete(expand, "cover")
			e.Record.SetExpand(expand)
		}
		return nil
	})

	app.OnRecordCreate("assets").BindFunc(countBytes)
	app.OnRecordUpdate("assets").BindFunc(countBytes)

	app.OnRecordCreateExecute("assets").BindFunc(func(e *core.RecordEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		return linkToPersonalSpace(e.App, e.Record)
	})
}

// matches tells whether the file that arrived is the one that was
// announced. A photo can be edited on the phone while it is being sent. A
// missing file or fingerprint is for the rules of the collection to refuse.
func matches(asset *core.Record) (bool, error) {
	files := asset.GetUnsavedFiles("original")
	if len(files) != 1 || !sha256Re.MatchString(asset.GetString("sha256")) {
		return true, nil
	}
	file, err := files[0].Reader.Open()
	if err != nil {
		return false, err
	}
	defer file.Close()
	hash := sha256.New()
	if _, err := io.Copy(hash, file); err != nil {
		return false, err
	}
	return hex.EncodeToString(hash.Sum(nil)) == asset.GetString("sha256"), nil
}

// countBytes stores the size of an asset's files whenever they change.
// The small thumbnails the server makes from the preview are not
// included.
func countBytes(e *core.RecordEvent) error {
	fields := []string{"original", "preview"}
	changed := e.Record.IsNew()
	for _, field := range fields {
		changed = changed || len(e.Record.GetUnsavedFiles(field)) > 0 ||
			e.Record.GetString(field) != e.Record.Original().GetString(field)
	}
	if !changed {
		return e.Next()
	}

	files, err := e.App.NewFilesystem()
	if err != nil {
		return err
	}
	defer files.Close()
	var size int64
	for _, field := range fields {
		if added := e.Record.GetUnsavedFiles(field); len(added) > 0 {
			size += added[0].Size
		} else if name := e.Record.GetString(field); name != "" {
			// A file that is missing counts as nothing.
			if file, err := files.Attributes(e.Record.BaseFilesPath() + "/" + name); err == nil {
				size += file.Size
			}
		}
	}
	e.Record.Set("bytes", size)
	return e.Next()
}

func linkToPersonalSpace(app core.App, asset *core.Record) error {
	owner := asset.GetString("owner")
	personal, err := spaces.PersonalSpace(app, owner)
	if err != nil {
		return err
	}
	links, err := app.FindCollectionByNameOrId("space_assets")
	if err != nil {
		return err
	}
	link := core.NewRecord(links)
	link.Set("space", personal.Id)
	link.Set("asset", asset.Id)
	link.Set("added_by", owner)
	return app.Save(link)
}
