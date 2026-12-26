package memories

import (
	"time"

	"nenapu/server/internal/memories/pick"
)

const (
	kindDay  = "day"
	kindWeek = "week"

	// fewest is how many photos make a card, and around how many days
	// either side are looked at when the day itself has fewer.
	fewest = 3
	around = 3
)

// onThisDay makes a card for each earlier year with photos of today's
// date, newest year first.
func (l *library) onThisDay(today time.Time) ([]*card, error) {
	first, err := l.firstYear()
	if err != nil || first == 0 {
		return []*card{}, err
	}
	cards := []*card{}
	for year := today.Year() - 1; year >= first && len(cards) < perRow; year-- {
		c, err := l.inYear(sameDay(today, year))
		if err != nil {
			return nil, err
		}
		if c != nil {
			cards = append(cards, c)
		}
	}
	return cards, nil
}

// sameDay is today's date in another year; 28 February for the 29th in
// years without one.
func sameDay(today time.Time, year int) time.Time {
	day := time.Date(year, today.Month(), today.Day(), 0, 0, 0, 0, time.UTC)
	if day.Month() != today.Month() {
		day = day.AddDate(0, 0, -1)
	}
	return day
}

// inYear returns nil when there is too little to show.
func (l *library) inYear(day time.Time) (*card, error) {
	if l.isHidden(day) {
		// Its neighbours would bring back the day they surround.
		return nil, nil
	}
	c, err := l.cardFor(kindDay, days{day, day})
	if c != nil || err != nil {
		return c, err
	}
	week := days{day.AddDate(0, 0, -around), day.AddDate(0, 0, around)}
	for d := week.first; !d.After(week.last); d = d.AddDate(0, 0, 1) {
		if l.isHidden(d) {
			return nil, nil
		}
	}
	return l.cardFor(kindWeek, week)
}

func (l *library) cardFor(kind string, span days) (*card, error) {
	photos, err := l.between(span)
	if err != nil || len(photos) < fewest {
		return nil, err
	}
	chosen, cover := pick.Pick(photos, perCard, l.limits)
	if len(chosen) < fewest {
		return nil, nil
	}
	return &card{
		Kind: kind, From: span.first.Format(time.DateOnly), To: span.last.Format(time.DateOnly),
		Total: len(photos), Cover: cover, chosen: chosen,
	}, nil
}
