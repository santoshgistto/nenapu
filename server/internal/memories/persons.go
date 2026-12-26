package memories

import (
	"fmt"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/grouping"
	"nenapu/server/internal/memories/pick"
	"nenapu/server/internal/vectors"
)

const (
	kindPerson = "person"

	// years is in how many years somebody has to have photos.
	years = 3

	// perYear is how many photos of a year are compared by what they show.
	// There can be thousands of one person.
	perYear = 24
)

// throughTheYears makes a card of one person with a name. The people take
// turns, a day each; nil when there is nobody.
func (l *library) throughTheYears(today time.Time) (*card, error) {
	people, err := l.known(today)
	if err != nil || len(people) == 0 {
		return nil, err
	}
	turn := int(today.Unix()/(24*60*60)) % len(people)
	if turn < 0 {
		turn += len(people)
	}
	for i := range people {
		// The next one, when too little is left of this one's photos.
		c, err := l.yearsOf(people[(turn+i)%len(people)], today)
		if c != nil || err != nil {
			return c, err
		}
	}
	return nil, nil
}

// known are the people with a name and photos from enough years, who have
// not been sent away.
func (l *library) known(today time.Time) ([]person, error) {
	var rows []struct {
		ID   string `db:"id"`
		Name string `db:"name"`
		Day  string `db:"day"`
	}
	err := l.app.DB().NewQuery(`
		SELECT DISTINCT p.id, p.name, date(a.taken_at, {:clock}) AS day
		FROM people p INNER JOIN spaces s ON s.id = p.space
			INNER JOIN faces f ON f.person = p.id INNER JOIN assets a ON a.id = f.asset
		WHERE s.owner = {:owner} AND p.name != '' AND NOT p.hidden
			AND NOT EXISTS (SELECT 1 FROM hidden_memories h WHERE h.owner = {:owner} AND h.person = p.id)
			AND a.taken_at != '' AND a.taken_at < {:to} AND ` + shown + `
		ORDER BY p.id, day`).
		Bind(dbx.Params{
			"owner": l.owner,
			"clock": fmt.Sprintf("%+d minutes", int(l.offset/time.Minute)),
			"to":    l.stored(today.AddDate(0, 0, 1)),
		}).All(&rows)
	if err != nil {
		return nil, err
	}
	var people []person
	last, count := "", 0
	year := 0
	for _, r := range rows {
		day, err := time.Parse(time.DateOnly, r.Day)
		if err != nil || l.isHidden(day) {
			continue
		}
		if r.ID != last {
			last, count, year = r.ID, 0, 0
		}
		if day.Year() == year {
			continue
		}
		year = day.Year()
		if count++; count == years {
			people = append(people, person{ID: r.ID, Name: r.Name})
		}
	}
	return people, nil
}

// yearsOf returns nil when there is too little to show.
func (l *library) yearsOf(who person, today time.Time) (*card, error) {
	photos, err := l.photosOf(who.ID, today)
	if err != nil {
		return nil, err
	}
	var byYear [][]pick.Photo
	year := 0
	for _, p := range photos {
		if y := l.dayOf(p.At).Year(); len(byYear) == 0 || y != year {
			year = y
			byYear = append(byYear, nil)
		}
		byYear[len(byYear)-1] = append(byYear[len(byYear)-1], p)
	}
	if len(byYear) < years {
		return nil, nil
	}
	for i, year := range byYear {
		byYear[i] = pick.Few(year, perYear)
	}
	if err := l.see(byYear); err != nil {
		return nil, err
	}
	chosen, cover, from := pick.Through(byYear, perCard, l.limits)
	if from < years {
		return nil, nil
	}
	return &card{
		Kind: kindPerson, Person: &who,
		From:  l.dayOf(chosen[0].At).Format(time.DateOnly),
		To:    l.dayOf(chosen[len(chosen)-1].At).Format(time.DateOnly),
		Total: len(photos), Cover: cover, chosen: chosen,
	}, nil
}

// photosOf reads the photos somebody is in, oldest first. How clear a face
// is goes by this person's, not by whoever else is there.
func (l *library) photosOf(who string, today time.Time) ([]pick.Photo, error) {
	var rows []struct {
		ID       string         `db:"id"`
		At       types.DateTime `db:"taken_at"`
		Kind     string         `db:"kind"`
		Favorite bool           `db:"favorite"`
		Pixels   int            `db:"pixels"`
		Score    float64        `db:"score"`
	}
	err := l.app.DB().NewQuery(`
		SELECT a.id, a.taken_at, a.kind, a.favorite, f.pixels, f.score
		FROM faces f INNER JOIN assets a ON a.id = f.asset
		WHERE f.person = {:person} AND a.taken_at != '' AND a.taken_at < {:to} AND ` + shown + `
		ORDER BY a.taken_at, a.id`).
		Bind(dbx.Params{
			"owner": l.owner, "person": who, "to": l.stored(today.AddDate(0, 0, 1)),
		}).All(&rows)
	if err != nil {
		return nil, err
	}
	var photos []pick.Photo
	for _, r := range rows {
		if l.isHidden(l.dayOf(r.At.Time())) {
			continue
		}
		// Twice in one photo, as in a mirror.
		if len(photos) == 0 || photos[len(photos)-1].ID != r.ID {
			photos = append(photos, pick.Photo{ID: r.ID, At: r.At.Time(), Video: r.Kind == "video", Favorite: r.Favorite})
		}
		if p := &photos[len(photos)-1]; grouping.Usable(r.Pixels, r.Score) {
			p.Face = max(p.Face, r.Score)
		}
	}
	return photos, nil
}

// see adds what the search index knows the photos by.
func (l *library) see(groups [][]pick.Photo) error {
	if l.limits == pick.NoLimits {
		return nil
	}
	at := map[string]*pick.Photo{}
	var ids []any
	for _, photos := range groups {
		for i := range photos {
			at[photos[i].ID] = &photos[i]
			ids = append(ids, photos[i].ID)
		}
	}
	const atOnce = 500
	for len(ids) > 0 {
		n := min(len(ids), atOnce)
		var known []struct {
			Asset  string `db:"asset"`
			Vector string `db:"vector"`
		}
		err := l.app.DB().Select("asset", "vector").From("embeddings").
			Where(dbx.HashExp{"model_id": embeddings.CurrentModel, "asset": ids[:n]}).All(&known)
		if err != nil {
			return err
		}
		for _, k := range known {
			// One that is damaged is as good as none.
			at[k.Asset].Vector, _ = vectors.Decode(k.Vector)
		}
		ids = ids[n:]
	}
	return nil
}
