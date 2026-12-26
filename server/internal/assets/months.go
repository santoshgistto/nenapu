package assets

import (
	"fmt"
	"net/http"
	"strconv"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// MonthsPath is the route that says which months the caller has photos
// from, so that an app can offer old ones without loading all between.
const MonthsPath = "/api/nenapu/timeline/months"

// maxOffset is the furthest any clock is from UTC, in minutes.
const maxOffset = 14 * 60

type monthItem struct {
	Month string       `json:"month"` // "2024-03"
	Count int          `json:"count"`
	Cover *core.Record `json:"cover"`
}

func registerMonths(app core.App) {
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.GET(MonthsPath, handleMonths).Bind(apis.RequireAuth("users"))
		return se.Next()
	})
}

// handleMonths counts the caller's own assets by month, newest first.
//
// A month is one on the caller's clock, which is "offset" minutes ahead
// of UTC. Assets without a date count as taken when they were uploaded,
// as they do in the app's timeline. The cover is the month's newest.
func handleMonths(e *core.RequestEvent) error {
	offset := 0
	if raw := e.Request.URL.Query().Get("offset"); raw != "" {
		var err error
		if offset, err = strconv.Atoi(raw); err != nil || offset < -maxOffset || offset > maxOffset {
			return e.BadRequestError("offset must be minutes from UTC, from -840 to 840.", nil)
		}
	}

	var rows []struct {
		Month string `db:"month"`
		Count int    `db:"count"`
		Cover string `db:"cover"`
	}
	// SQLite takes "id" from the row that MAX picked.
	err := e.App.DB().
		NewQuery(`SELECT strftime('%Y-%m', [[at]], {:offset}) AS [[month]],
				COUNT(*) AS [[count]], [[id]] AS [[cover]], MAX([[at]])
			FROM (SELECT [[id]], COALESCE(NULLIF([[taken_at]], ''), [[created]]) AS [[at]]
				FROM {{assets}} WHERE [[owner]] = {:owner} AND [[trashed_at]] = '')
			GROUP BY 1 HAVING [[month]] IS NOT NULL ORDER BY 1 DESC`).
		Bind(dbx.Params{"owner": e.Auth.Id, "offset": fmt.Sprintf("%+d minutes", offset)}).
		All(&rows)
	if err != nil {
		return e.InternalServerError("Could not count the photos.", err)
	}

	ids := make([]string, len(rows))
	for i, row := range rows {
		ids[i] = row.Cover
	}
	records, err := e.App.FindRecordsByIds("assets", ids)
	if err != nil {
		return e.InternalServerError("Could not load the covers.", err)
	}
	covers := make(map[string]*core.Record, len(records))
	for _, record := range records {
		covers[record.Id] = record
	}

	items := make([]monthItem, 0, len(rows))
	for _, row := range rows {
		// Gone when it was deleted just now.
		if cover := covers[row.Cover]; cover != nil {
			items = append(items, monthItem{Month: row.Month, Count: row.Count, Cover: cover})
		}
	}
	return e.JSON(http.StatusOK, map[string]any{"items": items})
}
