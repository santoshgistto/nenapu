// Package memories brings back photos from earlier years. Nothing is
// stored: the cards are worked out when an app asks, so they never show
// what has been deleted since.
package memories

import (
	"database/sql"
	"errors"
	"net/http"
	"strconv"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/memories/pick"
)

// Path is where the cards for a day are read.
const Path = "/api/nenapu/memories"

const (
	perCard = 12
	perRow  = 8

	// maxOffset is the furthest any clock is from UTC, in minutes.
	maxOffset = 14 * 60
)

// card is one memory. Apps write its title.
type card struct {
	Kind string `json:"kind"`
	// The first and the last day, on the caller's clock.
	From   string  `json:"from"`
	To     string  `json:"to"`
	Person *person `json:"person"`
	// Total is how many photos these were chosen from.
	Total  int            `json:"total"`
	Cover  string         `json:"cover"`
	Assets []*core.Record `json:"assets"`

	chosen []pick.Photo
}

type person struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

func Register(app core.App) {
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		api := se.Router.Group(Path).Bind(apis.RequireAuth("users"))
		api.GET("", list)
		api.POST("/hidden", hide)
		api.GET("/hidden", countHidden)
		api.DELETE("/hidden", showAll)
		api.DELETE("/hidden/{id}", show)
		return se.Next()
	})
}

// list sends the cards for a day on the caller's clock.
func list(e *core.RequestEvent) error {
	query := e.Request.URL.Query()
	today, err := time.Parse(time.DateOnly, query.Get("date"))
	if err != nil {
		return e.BadRequestError("date must be a day such as 2026-12-25.", nil)
	}
	offset, err := strconv.Atoi(query.Get("offset"))
	if err != nil || offset < -maxOffset || offset > maxOffset {
		return e.BadRequestError("offset must be minutes from UTC, from -840 to 840.", nil)
	}
	cards, err := forDay(e.App, e.Auth.Id, today, time.Duration(offset)*time.Minute)
	if err == nil {
		err = fill(e.App, cards)
	}
	if err != nil {
		return e.InternalServerError("Could not look for memories.", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"items": cards})
}

func forDay(app core.App, owner string, today time.Time, offset time.Duration) ([]*card, error) {
	hidden, err := hiddenDays(app, owner)
	if err != nil {
		return nil, err
	}
	l := library{app: app, owner: owner, offset: offset, hidden: hidden, limits: pick.DefaultLimits}
	cards, err := l.onThisDay(today)
	if err != nil {
		return nil, err
	}
	someone, err := l.throughTheYears(today)
	if err != nil {
		return nil, err
	}
	if someone != nil {
		// The last place in the row, however many years there are.
		cards = append(cards[:min(len(cards), perRow-1)], someone)
	}
	return cards, nil
}

// fill puts the records of the chosen photos in the cards.
func fill(app core.App, cards []*card) error {
	var ids []string
	for _, c := range cards {
		for _, p := range c.chosen {
			ids = append(ids, p.ID)
		}
	}
	records, err := app.FindRecordsByIds("assets", ids)
	if err != nil {
		return err
	}
	byID := make(map[string]*core.Record, len(records))
	for _, r := range records {
		byID[r.Id] = r
	}
	for _, c := range cards {
		c.Assets = []*core.Record{}
		for _, p := range c.chosen {
			// Gone when it was deleted just now.
			if r := byID[p.ID]; r != nil {
				c.Assets = append(c.Assets, r)
			}
		}
	}
	return nil
}

func gone(err error) bool { return errors.Is(err, sql.ErrNoRows) }
