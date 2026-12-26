package memories

import (
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/memories/pick"
)

// library reads one account's photos, with days as they are on its
// owner's clock. Days are written as midnight UTC.
type library struct {
	app    core.App
	owner  string
	offset time.Duration
	hidden []days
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

// between reads what was taken on these days and may be shown: nothing
// from the trash, from days that were sent away, or with somebody hidden.
func (l *library) between(span days) ([]pick.Photo, error) {
	var rows []struct {
		ID       string         `db:"id"`
		At       types.DateTime `db:"taken_at"`
		Kind     string         `db:"kind"`
		Favorite bool           `db:"favorite"`
	}
	err := l.app.DB().NewQuery(`
		SELECT a.id, a.taken_at, a.kind, a.favorite FROM assets a
		WHERE a.owner = {:owner} AND a.taken_at >= {:from} AND a.taken_at < {:to} AND a.trashed_at = ''
			AND NOT EXISTS (SELECT 1 FROM faces f INNER JOIN people p ON p.id = f.person
				WHERE f.asset = a.id AND p.hidden)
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
	return photos, nil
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
