// Package pick chooses the photos of a memory. It knows nothing of the
// database, so that the choice can be tried on a copy of a library.
package pick

import (
	"slices"
	"strings"
	"time"
)

// Photo is what is known about a photo or video when choosing.
type Photo struct {
	ID       string
	At       time.Time
	Video    bool
	Favorite bool
}

// burst is how close in time photos are taken for the same shot.
const burst = 10 * time.Second

func (p Photo) score() float64 {
	if p.Favorite {
		return 1
	}
	return 0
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

// Pick chooses at most n photos, oldest first, and the one to show for all
// of them. Of shots of the same moment one is kept.
func Pick(photos []Photo, n int) (chosen []Photo, cover string) {
	chosen = spread(moments(photos), n)
	return chosen, coverOf(chosen)
}

// moments keeps the best of each burst.
func moments(photos []Photo) []Photo {
	photos = slices.Clone(photos)
	slices.SortFunc(photos, earlier)
	var kept []Photo
	for start := 0; start < len(photos); {
		end := start + 1
		for end < len(photos) && photos[end].At.Sub(photos[start].At) <= burst {
			end++
		}
		kept = append(kept, slices.MinFunc(photos[start:end], better))
		start = end
	}
	return kept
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
