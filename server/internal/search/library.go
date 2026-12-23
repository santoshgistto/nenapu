package search

import (
	"cmp"
	"slices"

	"nenapu/server/internal/vectors"
)

// Hit is one search result: an asset and how well it matches (cosine
// similarity, higher is better).
type Hit struct {
	Asset string  `json:"asset"`
	Score float32 `json:"score"`
}

// library is one account's vectors, held in memory side by side so a
// search is a single pass over one block of numbers.
type library struct {
	ids  []string
	vecs []float32 // len(ids) * vectors.Dim
	pos  map[string]int
}

func newLibrary() *library {
	return &library{pos: map[string]int{}}
}

func (l *library) len() int { return len(l.ids) }

// add stores the vector for asset, replacing any it already had. v
// must have length 1 (see vectors.Decode).
func (l *library) add(asset string, v []float32) {
	if i, ok := l.pos[asset]; ok {
		copy(l.vecs[i*vectors.Dim:], v)
		return
	}
	l.pos[asset] = len(l.ids)
	l.ids = append(l.ids, asset)
	l.vecs = append(l.vecs, v...)
}

// remove forgets asset. The last vector moves into its place, so the
// block stays without gaps.
func (l *library) remove(asset string) {
	i, ok := l.pos[asset]
	if !ok {
		return
	}
	last := len(l.ids) - 1
	if i != last {
		l.ids[i] = l.ids[last]
		copy(l.vecs[i*vectors.Dim:(i+1)*vectors.Dim], l.vecs[last*vectors.Dim:])
		l.pos[l.ids[i]] = i
	}
	l.ids = l.ids[:last]
	l.vecs = l.vecs[:last*vectors.Dim]
	delete(l.pos, asset)
}

// top returns the limit best matches for query, best first. Equal
// scores are ordered by asset id so results are stable.
func (l *library) top(query []float32, limit int) []Hit {
	hits := make([]Hit, len(l.ids))
	for i, id := range l.ids {
		hits[i] = Hit{Asset: id, Score: vectors.Dot(query, l.vecs[i*vectors.Dim:(i+1)*vectors.Dim])}
	}
	slices.SortFunc(hits, func(a, b Hit) int {
		if c := cmp.Compare(b.Score, a.Score); c != 0 {
			return c
		}
		return cmp.Compare(a.Asset, b.Asset)
	})
	if len(hits) > limit {
		hits = hits[:limit]
	}
	return hits
}
