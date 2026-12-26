// Package pick chooses the photos of a memory. It knows nothing of the
// database, so that the choice can be tried on a copy of a library.
package pick

import (
	"slices"
	"strings"
	"time"

	"nenapu/server/internal/vectors"
)

// Photo is what is known about a photo or video when choosing.
type Photo struct {
	ID       string
	At       time.Time
	Video    bool
	Favorite bool
	// Named says that somebody with a name is in it.
	Named bool
	// Face is how clear its best face is, 0 without one large enough.
	Face float64
	// Vector is what the search index knows it by, nil when it is not in
	// there.
	Vector []float32
}

// Limits say what search vectors are trusted to tell.
type Limits struct {
	// Same is how alike two photos of about the same time are to count as
	// the same shot, up to 1.
	Same float32
	// NotPhoto is how much closer to a screenshot or a document than to a
	// photo something is before it is left out.
	NotPhoto float32
}

// NoLimits goes by time alone, as for photos that are not in the search
// index.
var NoLimits = Limits{Same: 3, NotPhoto: 3}

// DefaultLimits come from a trial on 20 days of a family's photos: the
// second of Tried, which took out every ticket and app screenshot and no
// photo. The strictest took out a wedding, where people sign papers. Those
// pictures come to 0.007 at most, screenshots and tickets to 0.034 or more.
var DefaultLimits = Limits{Same: 0.93, NotPhoto: 0.015}

// Tried are the limits that a trial on real photos compares, from the most
// careful to the strictest. Measured on 400 ordinary photos, 150 phone
// screenshots and 100 receipts, the second leaves out 1, 148 and 100.
// Shots of one thing taken again are mostly above 0.93 alike, other
// photos below 0.91.
var Tried = []Limits{{0.96, 0.03}, {0.93, 0.01}, {0.89, -0.01}}

const (
	// burst is how close in time photos are taken for the same shot, when
	// nothing more is known.
	burst = 10 * time.Second
	// again is how long after a shot it may be taken once more.
	again = time.Hour
)

// score puts a favorite before somebody with a name, and that before the
// clearest face.
func (p Photo) score() float64 {
	score := min(p.Face, 1)
	if p.Named {
		score += 2
	}
	if p.Favorite {
		score += 4
	}
	return score
}

// better puts the photo to keep first. The same photos always give the
// same order.
func better(a, b Photo) int {
	if a.score() != b.score() {
		if a.score() > b.score() {
			return -1
		}
		return 1
	}
	return earlier(a, b)
}

func earlier(a, b Photo) int {
	if c := a.At.Compare(b.At); c != 0 {
		return c
	}
	return strings.Compare(a.ID, b.ID)
}

// Left is a photo that was not chosen, and why.
type Left struct {
	Photo
	Why Reason
	// For is the photo that was kept instead of a repeat.
	For string
	// Measure is what was compared with the limit.
	Measure float32
}

type Reason string

const (
	NotAPhoto Reason = "not a photo"
	Repeat    Reason = "a repeat"
	NoRoom    Reason = "no room"
)

// Pick chooses at most n photos, oldest first, and the one to show for all
// of them.
func Pick(photos []Photo, n int, limits Limits) (chosen []Photo, cover string) {
	chosen, cover, _ = Explain(photos, n, limits)
	return chosen, cover
}

// Explain is Pick, and says what became of the others.
func Explain(photos []Photo, n int, limits Limits) (chosen []Photo, cover string, left []Left) {
	var real []Photo
	for _, p := range photos {
		// Somebody who marked a photo wants to see it, whatever it is.
		if m, ok := notPhoto(p); ok && m > limits.NotPhoto && !p.Favorite {
			left = append(left, Left{Photo: p, Why: NotAPhoto, Measure: m})
		} else {
			real = append(real, p)
		}
	}
	kept, repeats := moments(real, limits.Same)
	left = append(left, repeats...)
	chosen = spread(kept, n)
	taken := make(map[string]bool, len(chosen))
	for _, p := range chosen {
		taken[p.ID] = true
	}
	for _, p := range kept {
		if !taken[p.ID] {
			left = append(left, Left{Photo: p, Why: NoRoom})
		}
	}
	return chosen, coverOf(chosen), left
}

// moments keeps the best of the shots of one thing.
func moments(photos []Photo, same float32) (kept []Photo, repeats []Left) {
	photos = slices.Clone(photos)
	slices.SortFunc(photos, earlier)
	type group struct {
		first  Photo
		last   time.Time
		photos []Left
	}
	var groups []*group
	open := 0
	for _, p := range photos {
		var into *group
		var alike float32
		for open < len(groups) && p.At.Sub(groups[open].last) > again {
			open++
		}
		for _, g := range groups[open:] {
			// With the first and not the last, so that a slow change does
			// not make everything one.
			if m, yes := isRepeat(g.first, p, same); yes && (into == nil || m > alike) {
				into, alike = g, m
			}
		}
		if into == nil {
			into = &group{first: p}
			groups = append(groups, into)
		}
		into.last = p.At
		into.photos = append(into.photos, Left{Photo: p, Why: Repeat, Measure: alike})
	}
	for _, g := range groups {
		best := slices.MinFunc(g.photos, func(a, b Left) int { return better(a.Photo, b.Photo) })
		kept = append(kept, best.Photo)
		for _, p := range g.photos {
			if p.ID != best.ID {
				p.For = best.ID
				repeats = append(repeats, p)
			}
		}
	}
	slices.SortFunc(kept, earlier)
	return kept, repeats
}

// isRepeat tells whether b shows what a does. A photo and a video never
// do.
func isRepeat(a, b Photo, same float32) (alike float32, yes bool) {
	if a.Video != b.Video {
		return 0, false
	}
	if same <= 1 && a.Vector != nil && b.Vector != nil {
		alike = vectors.Dot(a.Vector, b.Vector)
		return alike, alike >= same && b.At.Sub(a.At) <= again
	}
	return 0, b.At.Sub(a.At) <= burst
}

// spread takes the best photos from all over the time that they cover: it
// is cut into n equal parts, and each part gives its best, then its second
// best, until there are n.
func spread(photos []Photo, n int) []Photo {
	if len(photos) <= n {
		return photos
	}
	first := photos[0].At
	span := photos[len(photos)-1].At.Sub(first) + 1
	parts := make([][]Photo, n)
	for _, p := range photos {
		i := int(float64(p.At.Sub(first)) / float64(span) * float64(n))
		i = min(i, n-1)
		parts[i] = append(parts[i], p)
	}
	for _, part := range parts {
		slices.SortFunc(part, better)
	}
	var chosen []Photo
	for round := 0; len(chosen) < n; round++ {
		var next []Photo
		for _, part := range parts {
			if round < len(part) {
				next = append(next, part[round])
			}
		}
		if room := n - len(chosen); len(next) > room {
			slices.SortFunc(next, better)
			next = next[:room]
		}
		chosen = append(chosen, next...)
	}
	slices.SortFunc(chosen, earlier)
	return chosen
}

// coverOf prefers any photo to a video.
func coverOf(chosen []Photo) string {
	if len(chosen) == 0 {
		return ""
	}
	return slices.MinFunc(chosen, func(a, b Photo) int {
		if a.Video != b.Video {
			if b.Video {
				return -1
			}
			return 1
		}
		return better(a, b)
	}).ID
}
