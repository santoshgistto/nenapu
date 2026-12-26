// Package trial shows how faces would be grouped at different levels of
// strictness. Nothing is stored: it is for choosing the level, and for
// checking it on somebody's own photos.
package trial

import (
	"cmp"
	"fmt"
	"slices"

	"nenapu/server/internal/grouping"
)

// Joins are the levels that are compared: the likeness from which a face
// joins a person.
var Joins = []float32{0.50, 0.55, 0.60, 0.65}

// Face is a face found in a photo.
type Face struct {
	Pixels int
	Score  float64
	Vector []float32
}

// Question asks whether two of a level's people are the same person.
type Question struct {
	A        int     `json:"a"`
	B        int     `json:"b"`
	Likeness float32 `json:"likeness"`
}

// Level is the outcome at one level. A face is known by its number,
// counting through all the photos in turn; a person by the place in
// People.
type Level struct {
	Join      float32    `json:"join"`
	Chosen    bool       `json:"chosen"`
	People    [][]int    `json:"people"` // most faces first
	Waiting   []int      `json:"waiting"`
	Unusable  int        `json:"unusable"` // too small or unclear
	Questions []Question `json:"questions"`
}

// Run groups the faces of each photo, in the order given, at every level.
func Run(photos [][]Face) []Level {
	levels := make([]Level, 0, len(Joins))
	for _, join := range Joins {
		levels = append(levels, run(photos, join))
	}
	return levels
}

func run(photos [][]Face, join float32) Level {
	rules := grouping.DefaultRules
	rules.Join = join
	started := 0
	g := grouping.New(rules, func() string { started++; return fmt.Sprintf("%06d", started) })

	l := Level{
		Join: join, Chosen: join == grouping.DefaultRules.Join,
		People: [][]int{}, Waiting: []int{}, Questions: []Question{},
	}
	person := map[string]string{}
	id := func(n int) string { return fmt.Sprintf("%06d", n) }
	var usable []int
	n := 0
	for p, photo := range photos {
		added := make([]grouping.Face, 0, len(photo))
		for _, f := range photo {
			ok := grouping.Usable(f.Pixels, f.Score)
			if ok {
				usable = append(usable, n)
			} else {
				l.Unusable++
			}
			added = append(added, grouping.Face{ID: id(n), Asset: id(p), Pixels: f.Pixels, Usable: ok, Vector: f.Vector})
			n++
		}
		for _, c := range g.Add(added) {
			person[c.Face] = c.Person
		}
	}

	faces := map[string][]int{}
	for _, n := range usable {
		if p := person[id(n)]; p != "" {
			faces[p] = append(faces[p], n)
		} else {
			l.Waiting = append(l.Waiting, n)
		}
	}
	ids := make([]string, 0, len(faces))
	for p := range faces {
		ids = append(ids, p)
	}
	slices.SortFunc(ids, func(a, b string) int {
		return cmp.Or(len(faces[b])-len(faces[a]), cmp.Compare(a, b))
	})
	place := map[string]int{}
	for i, p := range ids {
		place[p] = i
		l.People = append(l.People, faces[p])
	}
	for _, q := range g.Questions(nil, nil, nil, 60) {
		l.Questions = append(l.Questions, Question{place[q.Person], place[q.Other], q.Likeness})
	}
	return l
}
