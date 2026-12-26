package memories

import (
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/grouping"
	"nenapu/server/internal/memories/pick"
	"nenapu/server/internal/vectors"
)

// library reads one account's photos, with days as they are on its
// owner's clock. Days are written as midnight UTC.
type library struct {
	app    core.App
	owner  string
	offset time.Duration
	hidden []days
	limits pick.Limits
}

// days is a span of whole days.
type days struct{ first, last time.Time }

func (d days) has(day time.Time) bool { return !day.Before(d.first) && !day.After(d.last) }

func (l *library) isHidden(day time.Time) bool {
	for _, d := range l.hidden {
		if d.has(day) {
			return true
		}
	}
	return false
}

func (l *library) dayOf(at time.Time) time.Time {
	return at.UTC().Add(l.offset).Truncate(24 * time.Hour)
}

// shown is what of the assets a may be in a memory: nothing from the trash,
// without a picture to show, with a date that is only a guess, or with
// somebody hidden. Days that were sent away are left out by isHidden.
const shown = `a.owner = {:owner} AND a.trashed_at = '' AND a.preview != ''
	AND a.taken_from NOT IN ('file', 'added')
	AND a.id NOT IN (SELECT hf.asset FROM people hp INNER JOIN faces hf ON hf.person = hp.id
		WHERE hp.hidden)`

// between reads what was taken on these days and may be shown.
func (l *library) between(span days) ([]pick.Photo, error) {
	var rows []struct {
		ID       string         `db:"id"`
		At       types.DateTime `db:"taken_at"`
		Kind     string         `db:"kind"`
		Favorite bool           `db:"favorite"`
	}
	err := l.app.DB().NewQuery(`
		SELECT a.id, a.taken_at, a.kind, a.favorite FROM assets a
		WHERE ` + shown + ` AND a.taken_at >= {:from} AND a.taken_at < {:to}
		ORDER BY a.taken_at, a.id`).
		Bind(dbx.Params{
			"owner": l.owner,
			"from":  l.stored(span.first),
			"to":    l.stored(span.last.AddDate(0, 0, 1)),
		}).All(&rows)
	if err != nil {
		return nil, err
	}
	photos := make([]pick.Photo, 0, len(rows))
	for _, r := range rows {
		if !l.isHidden(l.dayOf(r.At.Time())) {
			photos = append(photos, pick.Photo{ID: r.ID, At: r.At.Time(), Video: r.Kind == "video", Favorite: r.Favorite})
		}
	}
	return photos, l.describe(photos, span)
}

// describe adds who is in the photos of these days, and what the search
// index knows them by.
func (l *library) describe(photos []pick.Photo, span days) error {
	if len(photos) == 0 {
		return nil
	}
	at := make(map[string]int, len(photos))
	for i, p := range photos {
		at[p.ID] = i
	}
	during := dbx.Params{
		"owner": l.owner,
		"from":  l.stored(span.first),
		"to":    l.stored(span.last.AddDate(0, 0, 1)),
		"model": embeddings.CurrentModel,
	}
	var faces []struct {
		Asset  string  `db:"asset"`
		Pixels int     `db:"pixels"`
		Score  float64 `db:"score"`
		Named  bool    `db:"named"`
	}
	err := l.app.DB().NewQuery(`
		SELECT f.asset, f.pixels, f.score, COALESCE(p.name, '') != '' AS named
		FROM assets a INNER JOIN faces f ON f.asset = a.id LEFT JOIN people p ON p.id = f.person
		WHERE a.owner = {:owner} AND a.taken_at >= {:from} AND a.taken_at < {:to}`).
		Bind(during).All(&faces)
	if err != nil {
		return err
	}
	for _, f := range faces {
		i, ok := at[f.Asset]
		if !ok {
			continue
		}
		photos[i].Named = photos[i].Named || f.Named
		if grouping.Usable(f.Pixels, f.Score) {
			photos[i].Face = max(photos[i].Face, f.Score)
		}
	}
	if l.limits == pick.NoLimits {
		return nil
	}
	var known []struct {
		Asset  string `db:"asset"`
		Vector string `db:"vector"`
	}
	err = l.app.DB().NewQuery(`
		SELECT e.asset, e.vector FROM assets a INNER JOIN embeddings e ON e.asset = a.id AND e.model_id = {:model}
		WHERE a.owner = {:owner} AND a.taken_at >= {:from} AND a.taken_at < {:to}`).
		Bind(during).All(&known)
	if err != nil {
		return err
	}
	for _, k := range known {
		if i, ok := at[k.Asset]; ok {
			// One that is damaged is as good as none.
			photos[i].Vector, _ = vectors.Decode(k.Vector)
		}
	}
	return nil
}

// stored is when a day begins, as dates are written in the database.
func (l *library) stored(day time.Time) string {
	return day.Add(-l.offset).Format(types.DefaultDateLayout)
}

// firstYear is the year of the oldest photo, 0 without any.
func (l *library) firstYear() (int, error) {
	var at types.DateTime
	err := l.app.DB().NewQuery(`SELECT COALESCE(MIN(taken_at), '') FROM assets
		WHERE owner = {:owner} AND taken_at >= '1826' AND trashed_at = ''`).
		Bind(dbx.Params{"owner": l.owner}).Row(&at)
	if err != nil || at.IsZero() {
		return 0, err
	}
	return l.dayOf(at.Time()).Year(), nil
}
