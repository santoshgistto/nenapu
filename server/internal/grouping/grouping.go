// Package grouping sorts faces into people. It works on vectors held in
// memory and knows nothing about the database or the network.
//
// It is careful rather than clever: a face joins somebody only when the
// match is clear, and a face that has a person is never moved except by
// hand. What is unclear becomes a question.
package grouping

import (
	"cmp"
	"maps"
	"slices"

	"nenapu/server/internal/vectors"
)

// Dim is the number of values in a face vector.
const Dim = 128

// Rules are the numbers that decide how strict grouping is.
type Rules struct {
	Join   float32 // likeness from which a face joins a person
	Ask    float32 // likeness from which it is worth asking
	Margin float32 // how far ahead of the next person the best must be
	Start  int     // faces, each from another photo, that start a person
	Best   int     // best matches averaged for the likeness to a person
}

// DefaultRules come from a trial on a family's photos: below 0.60, young
// children who look alike ended up as one person. Below 0.50, all questions
// in another trial were about people who are plainly different.
var DefaultRules = Rules{Join: 0.60, Ask: 0.50, Margin: 0.05, Start: 3, Best: 3}

// MinPixels is how wide a face has to be to be of use.
const MinPixels = 35

const minScore = 0.8

// Usable tells whether a face is clear enough to be grouped, by its width
// in the picture that was read and the detector's score.
func Usable(pixels int, score float64) bool {
	return pixels >= MinPixels && score >= minScore
}

// How much of a very large library Questions looks at.
const (
	sampleFaces   = 10
	samplePeople  = 200
	sampleWaiting = 2000
)

// Face is one face in one photo. Its Vector has length 1.
type Face struct {
	ID, Asset string
	Person    string // empty while it waits
	Pixels    int
	Score     float64 // how sure the detector was
	Usable    bool
	Vector    []float32
}

// Change says that a face now belongs to a person.
type Change struct{ Face, Person string }

// Question asks whether Face, or everyone in Other, is Person. One of
// Face and Other is empty.
type Question struct {
	Face, Person, Other string
	Likeness            float32
}

// Groups holds the faces of one account. It is not safe for concurrent
// use.
type Groups struct {
	rules   Rules
	newID   func() string
	faces   map[string]*Face
	list    []*Face // the same faces, for going through all of them
	pos     map[string]int
	assets  map[string][]*Face
	people  map[string]map[string]*Face
	refused map[string]map[string]bool // face, person
	apart   map[[2]string]bool
	tied    map[string][2]string // waiting faces between two people
}

// New returns empty groups. newID names a new person.
func New(rules Rules, newID func() string) *Groups {
	return &Groups{
		rules:   rules,
		newID:   newID,
		faces:   map[string]*Face{},
		pos:     map[string]int{},
		assets:  map[string][]*Face{},
		people:  map[string]map[string]*Face{},
		refused: map[string]map[string]bool{},
		apart:   map[[2]string]bool{},
		tied:    map[string][2]string{},
	}
}

func pair(a, b string) [2]string {
	if a > b {
		a, b = b, a
	}
	return [2]string{a, b}
}

// Load takes in faces as they were stored, and groups nothing.
func (g *Groups) Load(faces []Face) {
	for _, f := range faces {
		g.insert(f)
	}
}

func (g *Groups) insert(f Face) *Face {
	g.Remove(f.ID)
	person := f.Person
	f.Person = ""
	stored := &f
	g.faces[f.ID] = stored
	g.pos[f.ID] = len(g.list)
	g.list = append(g.list, stored)
	g.assets[f.Asset] = append(g.assets[f.Asset], stored)
	g.assign(stored, person)
	return stored
}

func (g *Groups) assign(f *Face, person string) {
	if f.Person != "" {
		delete(g.people[f.Person], f.ID)
		if len(g.people[f.Person]) == 0 {
			delete(g.people, f.Person)
		}
	}
	f.Person = person
	delete(g.tied, f.ID)
	if person == "" {
		return
	}
	if g.people[person] == nil {
		g.people[person] = map[string]*Face{}
	}
	g.people[person][f.ID] = f
}

// Add takes in the new faces of one photo and groups them, together with
// waiting faces that belong with them.
func (g *Groups) Add(faces []Face) []Change {
	added := make([]*Face, len(faces))
	for i, f := range faces {
		added[i] = g.insert(f)
	}
	return g.settle(added)
}

// Set puts a face with a person by hand. An empty person takes it out;
// refuse it first, or it may go straight back.
func (g *Groups) Set(face, person string) []Change {
	f := g.faces[face]
	if f == nil {
		return nil
	}
	g.assign(f, person)
	if person == "" {
		return g.settle([]*Face{f})
	}
	delete(g.refused[face], person)
	return g.settle(g.near(f))
}

// Join makes two people one. What was answered about from now holds for
// into.
func (g *Groups) Join(from, into string) []Change {
	if from == into {
		return nil
	}
	for _, f := range slices.Collect(maps.Values(g.people[from])) {
		g.assign(f, into)
	}
	for _, people := range g.refused {
		if people[from] {
			delete(people, from)
			people[into] = true
		}
	}
	for _, p := range slices.Collect(maps.Keys(g.apart)) {
		if p[0] != from && p[1] != from {
			continue
		}
		delete(g.apart, p)
		other := p[0]
		if other == from {
			other = p[1]
		}
		g.keepApart(other, into)
	}
	var again []*Face
	for id, between := range g.tied {
		if slices.Contains(between[:], from) || slices.Contains(between[:], into) {
			again = append(again, g.faces[id])
		}
	}
	return g.settle(again)
}

func (g *Groups) keepApart(a, b string) {
	if a != b {
		g.apart[pair(a, b)] = true
	}
}

// Refuse remembers that a face is not a person.
func (g *Groups) Refuse(face, person string) {
	if g.refused[face] == nil {
		g.refused[face] = map[string]bool{}
	}
	g.refused[face][person] = true
}

// Apart remembers that two people are not the same.
func (g *Groups) Apart(a, b string) { g.keepApart(a, b) }

// Remove forgets a face.
func (g *Groups) Remove(face string) {
	f := g.faces[face]
	if f == nil {
		return
	}
	g.assign(f, "")
	i, last := g.pos[face], len(g.list)-1
	g.list[i] = g.list[last]
	g.pos[g.list[i].ID] = i
	g.list[last] = nil
	g.list = g.list[:last]
	delete(g.pos, face)
	delete(g.faces, face)
	delete(g.refused, face)
	g.assets[f.Asset] = slices.DeleteFunc(g.assets[f.Asset], func(o *Face) bool { return o == f })
	if len(g.assets[f.Asset]) == 0 {
		delete(g.assets, f.Asset)
	}
}

// settle places faces, and then the waiting ones that a placed face
// brings within reach, until nothing changes. Each round gives a face a
// person, so it ends.
func (g *Groups) settle(faces []*Face) []Change {
	var changes []Change
	for len(faces) > 0 {
		// The clearest first: of two alike faces in one photo, only one
		// can be the person.
		clarity := make(map[string]float32, len(faces))
		for _, f := range faces {
			clarity[f.ID] = g.clearest(f)
		}
		slices.SortFunc(faces, func(a, b *Face) int {
			return cmp.Or(cmp.Compare(clarity[b.ID], clarity[a.ID]), cmp.Compare(a.ID, b.ID))
		})
		var placed []*Face
		for _, f := range slices.Compact(faces) {
			placed = append(placed, g.place(f)...)
		}
		next := map[string]*Face{}
		for _, f := range placed {
			changes = append(changes, Change{f.ID, f.Person})
			for _, w := range g.near(f) {
				next[w.ID] = w
			}
		}
		faces = slices.Collect(maps.Values(next))
	}
	return changes
}

// near lists the waiting faces that match f.
func (g *Groups) near(f *Face) []*Face {
	if !f.Usable {
		return nil
	}
	var near []*Face
	for _, w := range g.list {
		if w != f && w.Person == "" && w.Usable && vectors.Dot(f.Vector, w.Vector) >= g.rules.Join {
			near = append(near, w)
		}
	}
	return near
}

type match struct {
	face     *Face
	person   string
	likeness float32
}

func byLikeness(a, b match) int {
	return cmp.Or(cmp.Compare(b.likeness, a.likeness), cmp.Compare(a.person, b.person))
}

// look compares f with every other usable face: the people it could be,
// most alike first, and the waiting faces that match it.
func (g *Groups) look(f *Face) (people, waiting []match) {
	taken := map[string]bool{}
	for _, other := range g.assets[f.Asset] {
		if other != f && other.Person != "" {
			taken[other.Person] = true
		}
	}
	best := map[string][]float32{}
	for _, other := range g.list {
		if other == f || !other.Usable {
			continue
		}
		likeness := vectors.Dot(f.Vector, other.Vector)
		switch {
		case other.Person != "":
			best[other.Person] = keepBest(best[other.Person], likeness, g.rules.Best)
		case likeness >= g.rules.Join && other.Asset != f.Asset:
			waiting = append(waiting, match{face: other, likeness: likeness})
		}
	}
	for person, likenesses := range best {
		if !taken[person] && !g.refused[f.ID][person] {
			people = append(people, match{person: person, likeness: average(likenesses)})
		}
	}
	slices.SortFunc(people, byLikeness)
	slices.SortFunc(waiting, func(a, b match) int {
		return cmp.Or(cmp.Compare(b.likeness, a.likeness), cmp.Compare(a.face.ID, b.face.ID))
	})
	return people, waiting
}

func (g *Groups) clearest(f *Face) float32 {
	if !f.Usable || len(g.assets[f.Asset]) < 2 {
		return 0
	}
	people, waiting := g.look(f)
	var likeness float32
	if len(people) > 0 {
		likeness = people[0].likeness
	}
	if len(waiting) > 0 {
		likeness = max(likeness, waiting[0].likeness)
	}
	return likeness
}

// place finds the person for a waiting face, and returns the faces that
// got one.
func (g *Groups) place(f *Face) []*Face {
	if f.Person != "" || !f.Usable {
		return nil
	}
	delete(g.tied, f.ID)
	people, waiting := g.look(f)
	if len(people) > 0 && people[0].likeness >= g.rules.Join {
		if len(people) > 1 && people[0].likeness-people[1].likeness <= g.rules.Margin {
			g.tied[f.ID] = [2]string{people[0].person, people[1].person}
			return nil
		}
		g.assign(f, people[0].person)
		return []*Face{f}
	}

	together := []*Face{f}
	for _, w := range waiting {
		fits := !slices.ContainsFunc(together, func(o *Face) bool {
			return o.Asset == w.face.Asset || vectors.Dot(o.Vector, w.face.Vector) < g.rules.Join
		})
		if fits {
			together = append(together, w.face)
		}
	}
	if len(together) < g.rules.Start {
		return nil
	}
	person := g.newID()
	for _, member := range together {
		g.assign(member, person)
	}
	return together
}

// Questions lists what is worth asking, most alike first: whether a
// waiting face is somebody named, and whether two people are the same.
// Hidden people are left out, and so are waiting faces in the assets to
// skip.
func (g *Groups) Questions(named, hidden, skip map[string]bool, limit int) []Question {
	type sampled struct {
		id     string
		size   int
		faces  []*Face
		photos map[string]bool
	}
	var people []sampled
	for id, faces := range g.people {
		if hidden[id] {
			continue
		}
		people = append(people, sampled{id: id, size: len(faces)})
	}
	slices.SortFunc(people, func(a, b sampled) int {
		if named[a.id] != named[b.id] {
			if named[a.id] {
				return -1
			}
			return 1
		}
		return cmp.Or(cmp.Compare(b.size, a.size), cmp.Compare(a.id, b.id))
	})
	people = people[:min(len(people), samplePeople)]
	for i, p := range people {
		people[i].photos = make(map[string]bool, p.size)
		var usable []*Face
		for _, f := range g.people[p.id] {
			people[i].photos[f.Asset] = true
			if f.Usable {
				usable = append(usable, f)
			}
		}
		people[i].faces = largest(usable, sampleFaces)
	}

	// Somebody with a face that is not a person cannot be that person.
	denied := map[[2]string]bool{}
	for face, refused := range g.refused {
		if f := g.faces[face]; f != nil && f.Person != "" {
			for person := range refused {
				denied[pair(f.Person, person)] = true
			}
		}
	}

	var questions []Question
	for i, a := range people {
		for _, b := range people[i+1:] {
			if named[a.id] && named[b.id] || g.apart[pair(a.id, b.id)] || denied[pair(a.id, b.id)] || meet(a.photos, b.photos) {
				continue
			}
			var best []float32
			for _, x := range a.faces {
				for _, y := range b.faces {
					best = keepBest(best, vectors.Dot(x.Vector, y.Vector), g.rules.Best)
				}
			}
			if likeness := average(best); likeness >= g.rules.Ask {
				questions = append(questions, Question{Person: a.id, Other: b.id, Likeness: likeness})
			}
		}
	}

	var waiting []*Face
	for _, f := range g.list {
		if f.Person == "" && f.Usable && !skip[f.Asset] {
			waiting = append(waiting, f)
		}
	}
	for _, f := range largest(waiting, sampleWaiting) {
		top := Question{Face: f.ID}
		for _, p := range people {
			if !named[p.id] || g.refused[f.ID][p.id] || p.photos[f.Asset] {
				continue
			}
			var best []float32
			for _, x := range p.faces {
				best = keepBest(best, vectors.Dot(f.Vector, x.Vector), g.rules.Best)
			}
			if likeness := average(best); likeness >= g.rules.Ask && likeness > top.Likeness {
				top.Person, top.Likeness = p.id, likeness
			}
		}
		if top.Person != "" {
			questions = append(questions, top)
		}
	}
	slices.SortFunc(questions, func(a, b Question) int {
		return cmp.Or(cmp.Compare(b.Likeness, a.Likeness), cmp.Compare(a.Person, b.Person),
			cmp.Compare(a.Other, b.Other), cmp.Compare(a.Face, b.Face))
	})
	return questions[:min(len(questions), limit)]
}

// People returns everybody's id, in no order.
func (g *Groups) People() []string { return slices.Collect(maps.Keys(g.people)) }

func meet(a, b map[string]bool) bool {
	if len(a) > len(b) {
		a, b = b, a
	}
	for asset := range a {
		if b[asset] {
			return true
		}
	}
	return false
}

// Cover returns the face that shows a person best, among those that are
// not in the assets to skip. Empty when there is none.
//
// The largest face is often blurred or seen from the side. Such a face is
// found with a lower score, and is less like the person's other faces, so
// both count. The weights were compared on 60 people from Santosh's
// photos: the score alone took a side view, the likeness alone dark faces.
func (g *Groups) Cover(person string, skip map[string]bool) string {
	faces := g.people[person]
	var sum [Dim]float32
	for _, f := range faces {
		for i, v := range f.Vector {
			sum[i] += v
		}
	}
	var best *Face
	var top float64
	for _, f := range faces {
		if skip[f.Asset] {
			continue
		}
		value := 4 * f.Score
		if len(faces) > 1 {
			// The average likeness to the others.
			value += float64(vectors.Dot(f.Vector, sum[:])-1) / float64(len(faces)-1)
		}
		// Narrower than this it looks soft as a cover.
		value -= 0.3 * max(0, 1-float64(f.Pixels)/120)
		if !f.Usable {
			value--
		}
		if best == nil || cmp.Or(cmp.Compare(value, top), cmp.Compare(f.Pixels, best.Pixels), cmp.Compare(best.ID, f.ID)) > 0 {
			best, top = f, value
		}
	}
	if best == nil {
		return ""
	}
	return best.ID
}

func largest(faces []*Face, n int) []*Face {
	slices.SortFunc(faces, func(a, b *Face) int {
		return cmp.Or(cmp.Compare(b.Pixels, a.Pixels), cmp.Compare(a.ID, b.ID))
	})
	return faces[:min(len(faces), n)]
}

// keepBest adds x to the n highest values, highest first.
func keepBest(best []float32, x float32, n int) []float32 {
	if len(best) == n && x <= best[n-1] {
		return best
	}
	if len(best) < n {
		best = append(best, x)
	} else {
		best[n-1] = x
	}
	for i := len(best) - 1; i > 0 && best[i] > best[i-1]; i-- {
		best[i], best[i-1] = best[i-1], best[i]
	}
	return best
}

func average(values []float32) float32 {
	if len(values) == 0 {
		return 0
	}
	var sum float32
	for _, v := range values {
		sum += v
	}
	return sum / float32(len(values))
}
