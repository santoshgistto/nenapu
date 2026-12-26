package trash

import (
	"net/http"
	"strconv"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"
)

// Path is where the caller's own trash is listed and changed.
const Path = "/api/nenapu/trash"

const (
	pageSize = 200
	maxIDs   = 500
)

// maxDeleting is how long one request deletes at most. Changed in tests.
var maxDeleting = 20 * time.Second

func registerRoutes(app core.App) {
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		api := se.Router.Group(Path).Bind(apis.RequireAuth("users"))
		api.GET("", list)
		api.POST("", func(e *core.RequestEvent) error { return change(e, true) })
		api.POST("/restore", func(e *core.RequestEvent) error { return change(e, false) })
		api.POST("/delete", removeForGood)
		return se.Next()
	})
}

// list sends what is in the trash, last deleted first. With summary set
// it sends only how much there is.
func list(e *core.RequestEvent) error {
	query := e.Request.URL.Query()
	page := 1
	if raw := query.Get("page"); raw != "" {
		var err error
		if page, err = strconv.Atoi(raw); err != nil || page < 1 || page > 1_000_000 {
			return e.BadRequestError("page must be a number from 1.", nil)
		}
	}
	var sum struct {
		Total int64          `db:"total"`
		Bytes int64          `db:"bytes"`
		Until types.DateTime `db:"until"`
	}
	mine := dbx.NewExp("owner = {:owner} AND trashed_at != ''", dbx.Params{"owner": e.Auth.Id})
	if err := e.App.DB().Select("COUNT(*) AS total", "COALESCE(SUM(bytes), 0) AS bytes",
		"COALESCE(MAX(trashed_at), '') AS until").
		From("assets").Where(mine).One(&sum); err != nil {
		return e.InternalServerError("Could not read the trash.", err)
	}
	items := []*core.Record{}
	if query.Get("summary") == "" {
		if err := e.App.RecordQuery("assets").AndWhere(mine).OrderBy("trashed_at DESC", "id").
			Limit(pageSize + 1).Offset(int64(page-1) * pageSize).All(&items); err != nil {
			return e.InternalServerError("Could not read the trash.", err)
		}
	}
	more := len(items) > pageSize
	return e.JSON(http.StatusOK, map[string]any{
		"items": items[:min(len(items), pageSize)], "more": more,
		"total": sum.Total, "bytes": sum.Bytes, "days": Days,
		// To empty no more than what the caller was told about.
		"until": sum.Until,
	})
}

type form struct {
	Assets []string `json:"assets"`
	All    bool     `json:"all"`
	// Until is what the list said, and comes with All.
	Until types.DateTime `json:"until"`
}

func read(e *core.RequestEvent) (form, error) {
	var f form
	if err := e.BindBody(&f); err != nil {
		return f, e.BadRequestError("The request must be JSON with assets.", err)
	}
	if len(f.Assets) > maxIDs {
		return f, e.BadRequestError("At most 500 photos at once.", nil)
	}
	return f, nil
}

func change(e *core.RequestEvent, in bool) error {
	f, err := read(e)
	if err != nil {
		return err
	}
	changed, err := move(e.App, e.Auth.Id, unique(f.Assets), in)
	if err != nil {
		return e.InternalServerError("Could not change the photos.", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"changed": changed})
}

func removeForGood(e *core.RequestEvent) error {
	f, err := read(e)
	if err != nil {
		return err
	}
	if f.All == (len(f.Assets) > 0) || f.All == f.Until.IsZero() {
		return e.BadRequestError("The request must have either assets, or all and until.", nil)
	}
	where := dbx.HashExp{"owner": e.Auth.Id}
	var before types.DateTime
	if f.All {
		// Not what was deleted, trusting that it can be brought back,
		// while somebody was asked whether to empty the trash.
		before = f.Until.Add(time.Millisecond)
	} else {
		among := make([]any, len(f.Assets))
		for i, id := range f.Assets {
			among[i] = id
		}
		where["id"] = among
	}
	// A full trash can take a small machine minutes, longer than some
	// proxies wait. The app asks again while there is more.
	removed, more, err := removeMany(e.App, where, before, time.Now().Add(maxDeleting))
	if err != nil {
		return e.InternalServerError("Could not delete everything.", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"deleted": removed, "more": more})
}
