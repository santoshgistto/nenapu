package memories

import (
	"net/http"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

const hiddenCollection = "hidden_memories"

// longest is how many days can be sent away at once. No card is longer.
const longest = 366

func hiddenDays(app core.App, owner string) ([]days, error) {
	var rows []struct {
		From string `db:"from"`
		To   string `db:"to"`
	}
	err := app.DB().Select("from", "to").From(hiddenCollection).
		Where(dbx.HashExp{"owner": owner, "person": ""}).All(&rows)
	if err != nil {
		return nil, err
	}
	hidden := make([]days, 0, len(rows))
	for _, r := range rows {
		span, ok := parse(r.From, r.To)
		if ok {
			hidden = append(hidden, span)
		}
	}
	return hidden, nil
}

func parse(from, to string) (days, bool) {
	first, err1 := time.Parse(time.DateOnly, from)
	last, err2 := time.Parse(time.DateOnly, to)
	return days{first, last}, err1 == nil && err2 == nil && !last.Before(first)
}

// hide sends days, or a person, away from every later memory.
func hide(e *core.RequestEvent) error {
	var f struct {
		From   string `json:"from"`
		To     string `json:"to"`
		Person string `json:"person"`
	}
	if err := e.BindBody(&f); err != nil {
		return e.BadRequestError("The request must be JSON with from and to, or person.", err)
	}
	if f.Person == "" {
		span, ok := parse(f.From, f.To)
		if !ok || span.last.Sub(span.first) > longest*24*time.Hour {
			return e.BadRequestError("from and to must be days such as 2026-12-25, in order and at most a year apart.", nil)
		}
	} else {
		if f.From != "" || f.To != "" {
			return e.BadRequestError("The request must have either from and to, or person.", nil)
		}
		mine, err := isMine(e.App, e.Auth.Id, f.Person)
		if err != nil {
			return e.InternalServerError("Could not look for the person.", err)
		}
		if !mine {
			return e.NotFoundError("", nil)
		}
	}

	var id string
	err := e.App.RunInTransaction(func(tx core.App) error {
		same := dbx.HashExp{"owner": e.Auth.Id, "from": f.From, "to": f.To, "person": f.Person}
		known := &core.Record{}
		err := tx.RecordQuery(hiddenCollection).AndWhere(same).Limit(1).One(known)
		if err == nil {
			id = known.Id
			return nil
		}
		if !gone(err) {
			return err
		}
		col, err := tx.FindCollectionByNameOrId(hiddenCollection)
		if err != nil {
			return err
		}
		r := core.NewRecord(col)
		r.Load(map[string]any{"owner": e.Auth.Id, "from": f.From, "to": f.To, "person": f.Person})
		if err := tx.Save(r); err != nil {
			return err
		}
		id = r.Id
		return nil
	})
	if err != nil {
		return e.InternalServerError("Could not send the memory away.", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"id": id})
}

func isMine(app core.App, owner, person string) (bool, error) {
	var n int
	err := app.DB().NewQuery(`SELECT COUNT(*) FROM people p INNER JOIN spaces s ON s.id = p.space
		WHERE p.id = {:person} AND s.owner = {:owner}`).
		Bind(dbx.Params{"person": person, "owner": owner}).Row(&n)
	return n > 0, err
}

// show brings back what was sent away with one request.
func show(e *core.RequestEvent) error {
	r, err := e.App.FindRecordById(hiddenCollection, e.Request.PathValue("id"))
	if gone(err) || err == nil && r.GetString("owner") != e.Auth.Id {
		return e.NotFoundError("", nil)
	}
	if err == nil {
		err = e.App.Delete(r)
	}
	if err != nil {
		return e.InternalServerError("Could not bring the memory back.", err)
	}
	return e.NoContent(http.StatusNoContent)
}

// countHidden tells how much was sent away.
func countHidden(e *core.RequestEvent) error {
	n, err := e.App.CountRecords(hiddenCollection, dbx.HashExp{"owner": e.Auth.Id})
	if err != nil {
		return e.InternalServerError("Could not count what was sent away.", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"count": n})
}

// showAll brings back everything that was sent away.
func showAll(e *core.RequestEvent) error {
	_, err := e.App.DB().Delete(hiddenCollection, dbx.HashExp{"owner": e.Auth.Id}).Execute()
	if err != nil {
		return e.InternalServerError("Could not bring the memories back.", err)
	}
	return e.NoContent(http.StatusNoContent)
}
