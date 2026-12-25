// Package people keeps the faces that phones find in photos, and the
// people they belong to. The server runs no model: it stores the vectors
// it is sent and compares them (see package grouping).
package people

import (
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

const (
	// CurrentModel names the pair of models whose vectors are grouped.
	// Vectors from others cannot be compared with them.
	CurrentModel = "yunet-2026may+sface-2021dec-v1"

	// EncodedLen is the length of an encoded face vector: base64 of 128
	// float32 values.
	EncodedLen = 684

	// MaxName is the longest name a person can have.
	MaxName = 100

	maxFaces = 100

	// maxTried is how many faces are grouped for a test report.
	maxTried = 3000
)

// Register attaches people to app: the routes, and the hooks that keep
// them in step with the photos.
func Register(app core.App) {
	s := newStore()

	// Whether a photo was looked at is decided here, whatever a client
	// says.
	app.OnRecordCreateRequest("assets").BindFunc(func(e *core.RecordRequestEvent) error {
		e.Record.Set("face_state", "")
		return e.Next()
	})
	app.OnRecordUpdateRequest("assets").BindFunc(func(e *core.RecordRequestEvent) error {
		e.Record.Set("face_state", e.Record.Original().GetString("face_state"))
		return e.Next()
	})

	// A photo takes its faces along; a person without any goes too.
	app.OnRecordDeleteExecute("faces").BindFunc(func(e *core.RecordEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		return removeIfEmpty(e.App, e.Record.GetString("person"))
	})
	app.OnRecordAfterDeleteSuccess("faces").BindFunc(func(e *core.RecordEvent) error {
		s.removed(e.Record.Id)
		return e.Next()
	})
	app.OnRecordAfterDeleteSuccess("users").BindFunc(func(e *core.RecordEvent) error {
		s.forget(e.Record.Id)
		return e.Next()
	})

	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		s.routes(se)
		return se.Next()
	})
}
