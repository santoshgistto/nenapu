package people

import (
	"database/sql"
	"errors"
	"fmt"
	"net/http"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/router"

	"nenapu/server/internal/assets"
	"nenapu/server/internal/grouping"
	"nenapu/server/internal/trial"
	"nenapu/server/internal/vectors"
)

func (s *store) routes(se *core.ServeEvent) {
	api := se.Router.Group("/api/nenapu")
	api.Bind(apis.RequireAuth("users"))
	s.faceRoutes(api)
	s.peopleRoutes(api)
	s.questionRoutes(api)
}

func (s *store) faceRoutes(api *router.RouterGroup[*core.RequestEvent]) {
	api.POST("/faces", s.storeFaces)
	api.POST("/faces/try", s.tryFaces)
	api.DELETE("/faces", func(e *core.RequestEvent) error {
		if err := s.deleteAll(e.App, e.Auth.Id); err != nil {
			return e.InternalServerError("Could not delete the face data.", err)
		}
		return e.NoContent(http.StatusNoContent)
	})
}

type foundFace struct {
	Box    []float64 `json:"box"`
	Pixels int       `json:"pixels"`
	Score  float64   `json:"score"`
	Vector string    `json:"vector"`

	vector []float32
}

func (f *foundFace) check() error {
	if len(f.Box) != 4 {
		return errors.New("a box is left, top, width and height")
	}
	// A little over is rounding.
	const over = 1.0001
	left, top, width, height := f.Box[0], f.Box[1], f.Box[2], f.Box[3]
	if left < 0 || top < 0 || width <= 0 || height <= 0 || left+width > over || top+height > over {
		return errors.New("a box must lie within 0 and 1")
	}
	if f.Pixels < 0 || f.Score < 0 || f.Score > 1 {
		return errors.New("pixels must not be negative, and score must be from 0 to 1")
	}
	v, err := vectors.DecodeDim(f.Vector, grouping.Dim)
	f.vector = v
	return err
}

// tryFaces shows how the faces in some photos would be grouped at
// different levels, for the test report of the phone app. It stores
// nothing and leaves the account's own people alone.
func (s *store) tryFaces(e *core.RequestEvent) error {
	var form struct {
		ModelID string `json:"model_id"`
		Photos  [][]struct {
			Pixels int     `json:"pixels"`
			Score  float64 `json:"score"`
			Vector string  `json:"vector"`
		} `json:"photos"`
	}
	if err := e.BindBody(&form); err != nil {
		return e.BadRequestError("The request must be JSON with model_id and photos.", err)
	}
	if form.ModelID != CurrentModel {
		return e.BadRequestError("This server groups faces from "+CurrentModel+".", nil)
	}
	total := 0
	photos := make([][]trial.Face, len(form.Photos))
	for i, photo := range form.Photos {
		if total += len(photo); total > maxTried {
			return e.BadRequestError(fmt.Sprintf("At most %d faces can be tried at once.", maxTried), nil)
		}
		for _, f := range photo {
			v, err := vectors.DecodeDim(f.Vector, grouping.Dim)
			if err != nil {
				return e.BadRequestError(err.Error(), nil)
			}
			photos[i] = append(photos[i], trial.Face{Pixels: f.Pixels, Score: f.Score, Vector: v})
		}
	}
	return e.JSON(http.StatusOK, map[string]any{"levels": trial.Run(photos)})
}

// storeFaces takes in what a phone found in one photo, which can be
// nothing. The first phone to send a photo wins.
func (s *store) storeFaces(e *core.RequestEvent) error {
	var form struct {
		Asset   string       `json:"asset"`
		ModelID string       `json:"model_id"`
		Faces   []*foundFace `json:"faces"`
	}
	if err := e.BindBody(&form); err != nil {
		return e.BadRequestError("The request must be JSON with asset, model_id and faces.", err)
	}
	if form.ModelID != CurrentModel {
		return e.BadRequestError("This server groups faces from "+CurrentModel+".", nil)
	}
	if len(form.Faces) > maxFaces {
		return e.BadRequestError(fmt.Sprintf("At most %d faces are kept for a photo.", maxFaces), nil)
	}
	for _, f := range form.Faces {
		if f == nil {
			return e.BadRequestError("A face is missing.", nil)
		}
		if err := f.check(); err != nil {
			return e.BadRequestError(err.Error(), nil)
		}
	}
	photo, err := ownAsset(e.App, e.Auth.Id, form.Asset)
	if err != nil {
		return failed(e, err)
	}
	if photo.GetString("kind") != "photo" {
		return e.BadRequestError("Only photos are looked at for faces.", nil)
	}

	stored := 0
	err = s.change(e.App, e.Auth.Id, func(tx core.App, g *grouping.Groups) ([]grouping.Change, error) {
		// Read again: another phone may have been first, or the photo is
		// gone by now.
		photo, err := ownAsset(tx, e.Auth.Id, form.Asset)
		if err != nil {
			return nil, err
		}
		already, err := tx.CountRecords("faces", dbx.HashExp{"asset": photo.Id})
		if err != nil {
			return nil, err
		}
		if photo.GetString("face_state") == assets.IndexDone && already == 0 {
			return nil, nil
		}
		// Written to the table directly: the photo itself did not change.
		if _, err := tx.DB().Update("assets", dbx.Params{"face_state": assets.IndexDone}, dbx.HashExp{"id": photo.Id}).Execute(); err != nil {
			return nil, err
		}
		if already > 0 {
			return nil, nil
		}

		col, err := tx.FindCollectionByNameOrId("faces")
		if err != nil {
			return nil, err
		}
		added := make([]grouping.Face, 0, len(form.Faces))
		for _, f := range form.Faces {
			record := core.NewRecord(col)
			record.Set("asset", photo.Id)
			record.Set("box", f.Box)
			record.Set("pixels", f.Pixels)
			record.Set("score", f.Score)
			record.Set("model_id", CurrentModel)
			record.Set("vector", vectors.Encode(f.vector))
			if err := tx.Save(record); err != nil {
				return nil, err
			}
			added = append(added, grouping.Face{
				ID: record.Id, Asset: photo.Id, Pixels: f.Pixels, Score: f.Score,
				Usable: grouping.Usable(f.Pixels, f.Score), Vector: f.vector,
			})
		}
		s.remember(e.Auth.Id, added)
		stored = len(added)
		return g.Add(added), nil
	})
	if err != nil {
		return failed(e, err)
	}
	return e.JSON(http.StatusOK, map[string]int{"stored": stored})
}

// ownAsset finds one of the caller's photos; any other is not found.
func ownAsset(app core.App, owner, id string) (*core.Record, error) {
	asset, err := app.FindRecordById("assets", id)
	if err != nil {
		return nil, err
	}
	if asset.GetString("owner") != owner {
		return nil, sql.ErrNoRows
	}
	return asset, nil
}

// failed answers with what went wrong in the database.
func failed(e *core.RequestEvent, err error) error {
	if errors.Is(err, sql.ErrNoRows) {
		return e.NotFoundError("", nil)
	}
	if errors.Is(err, errInvalid) {
		return e.BadRequestError("", nil)
	}
	return e.InternalServerError("Something went wrong.", err)
}
