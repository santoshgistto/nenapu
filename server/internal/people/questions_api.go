package people

import (
	"net/http"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/router"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/grouping"
)

const maxQuestions = 20

func (s *store) questionRoutes(api *router.RouterGroup[*core.RequestEvent]) {
	api.GET("/people/questions", s.questions)
	api.POST("/people/questions", s.answer)
}

type question struct {
	Face   *face   `json:"face"`
	Person *person `json:"person"`
	Other  *person `json:"other"`
}

// questions lists what the caller could settle: "Same person?".
func (s *store) questions(e *core.RequestEvent) error {
	items := []question{}
	err := s.read(e.App, e.Auth.Id, func(g *grouping.Groups) error {
		all, err := list(e.App, g, e.Auth.Id, "")
		if err != nil {
			return err
		}
		people := make(map[string]*person, len(all))
		named, hidden := map[string]bool{}, map[string]bool{}
		for _, p := range all {
			people[p.ID] = p
			named[p.ID] = p.Name != ""
			hidden[p.ID] = p.Hidden
		}
		// Somebody whose photos are all in the trash is not listed.
		for _, id := range g.People() {
			hidden[id] = hidden[id] || people[id] == nil
		}
		trashed, err := inTrash(e.App, e.Auth.Id)
		if err != nil {
			return err
		}
		for _, q := range g.Questions(named, hidden, trashed, maxQuestions) {
			item := question{Person: people[q.Person], Other: people[q.Other]}
			if q.Face != "" {
				if item.Face, err = loadFace(e.App, q.Face); err != nil {
					return err
				}
			}
			// A photo deleted this moment can still be in memory.
			if item.Person != nil && (item.Face != nil || item.Other != nil) {
				items = append(items, item)
			}
		}
		return nil
	})
	if err != nil {
		return failed(e, err)
	}
	return e.JSON(http.StatusOK, map[string]any{"items": items})
}

// loadFace returns nil for a face that is no longer there.
func loadFace(app core.App, id string) (*face, error) {
	records, err := app.FindRecordsByIds("faces", []string{id})
	if err != nil || len(records) == 0 {
		return nil, err
	}
	photos, err := assetsByID(app, []string{records[0].GetString("asset")})
	if err != nil || len(photos) == 0 {
		return nil, err
	}
	f := &face{ID: id, Asset: photos[records[0].GetString("asset")]}
	var box types.JSONRaw
	if err := records[0].UnmarshalJSONField("box", &box); err != nil {
		return nil, err
	}
	f.Box = box
	return f, nil
}

func (s *store) answer(e *core.RequestEvent) error {
	var form struct {
		Face   string `json:"face"`
		Other  string `json:"other"`
		Person string `json:"person"`
		Same   bool   `json:"same"`
	}
	if err := e.BindBody(&form); err != nil {
		return e.BadRequestError("The request must be JSON with person, same, and face or other.", err)
	}
	if form.Person == "" || (form.Face == "") == (form.Other == "") || form.Other == form.Person {
		return failed(e, errInvalid)
	}
	err := s.change(e.App, e.Auth.Id, func(tx core.App, g *grouping.Groups) ([]grouping.Change, error) {
		if _, err := ownPerson(tx, e.Auth.Id, form.Person); err != nil {
			return nil, err
		}
		if form.Other != "" {
			if form.Same {
				return joinPeople(tx, g, e.Auth.Id, form.Other, form.Person)
			}
			if _, err := ownPerson(tx, e.Auth.Id, form.Other); err != nil {
				return nil, err
			}
			g.Apart(form.Person, form.Other)
			return nil, remember(tx, form.Person, "", form.Other)
		}
		f, err := ownFace(tx, e.Auth.Id, form.Face)
		if err != nil {
			return nil, err
		}
		if form.Same {
			return putFace(tx, g, e.Auth.Id, f, form.Person)
		}
		if f.GetString("person") == form.Person {
			return takeOut(tx, g, []string{f.Id}, form.Person)
		}
		return nil, refuse(tx, g, f.Id, form.Person)
	})
	if err != nil {
		return failed(e, err)
	}
	return e.NoContent(http.StatusNoContent)
}
