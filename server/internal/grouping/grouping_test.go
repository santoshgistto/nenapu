package grouping

import (
	"fmt"
	"math"
	"math/rand"
	"reflect"
	"testing"
)

// at is a vector whose likeness to at(d', same plane) is cos(d-d').
// Vectors in different planes have a likeness of 0.
func at(plane int, likeness float64) []float32 {
	v := make([]float32, 128)
	v[plane*2] = float32(likeness)
	v[plane*2+1] = float32(math.Sqrt(1 - likeness*likeness))
	return v
}

// testRules stay as they are when DefaultRules are tuned.
var testRules = Rules{Join: 0.50, Ask: 0.363, Margin: 0.05, Start: 3, Best: 3}

func newTest() *Groups {
	n := 0
	return New(testRules, func() string { n++; return fmt.Sprintf("p%d", n) })
}

func face(id, asset string, v []float32) Face {
	return Face{ID: id, Asset: asset, Pixels: 100, Usable: true, Vector: v}
}

// person gives p three faces that are exactly at(plane, 1).
func person(g *Groups, p string, plane int) {
	for i := range 3 {
		id := fmt.Sprintf("%s-%d", p, i)
		f := face(id, "photo-"+id, at(plane, 1))
		f.Person = p
		g.Load([]Face{f})
	}
}

func got(g *Groups, id string) string { return g.faces[id].Person }

func TestThreePhotosMakeAPerson(t *testing.T) {
	g := newTest()
	if c := g.Add([]Face{face("a", "1", at(0, 1))}); len(c) != 0 {
		t.Fatalf("one face changed %v", c)
	}
	// The same photo again does not count.
	g.Add([]Face{face("b", "2", at(0, 1)), face("b2", "2", at(0, 1))})
	if got(g, "a") != "" {
		t.Fatal("two photos made a person")
	}
	c := g.Add([]Face{face("c", "3", at(0, 1))})
	if len(c) != 3 || got(g, "a") == "" || got(g, "a") != got(g, "c") {
		t.Fatalf("changes %v", c)
	}
	if got(g, "b") != "" && got(g, "b2") != "" {
		t.Fatal("one person twice in a photo")
	}
}

func TestAllThreeMustMatchEachOther(t *testing.T) {
	g := newTest()
	// b matches a and c, but a and c are 80 degrees apart.
	for i, deg := range []float64{0, 40, 80} {
		v := make([]float32, 128)
		v[0], v[1] = float32(math.Cos(deg*math.Pi/180)), float32(math.Sin(deg*math.Pi/180))
		if c := g.Add([]Face{face(fmt.Sprint(i), fmt.Sprint(i), v)}); len(c) != 0 {
			t.Fatalf("changes %v", c)
		}
	}
}

func TestJoinsFromTheThreshold(t *testing.T) {
	for likeness, want := range map[float64]string{0.49: "", 0.51: "amma"} {
		g := newTest()
		person(g, "amma", 0)
		g.Add([]Face{face("x", "x", at(0, likeness))})
		if got(g, "x") != want {
			t.Errorf("%v joined %q, want %q", likeness, got(g, "x"), want)
		}
	}
}

func between(a, b float64) []float32 {
	v := make([]float32, 128)
	v[0], v[2] = float32(a), float32(b)
	v[100] = float32(math.Sqrt(1 - a*a - b*b))
	return v
}

func TestTooCloseToCall(t *testing.T) {
	g := newTest()
	person(g, "amma", 0)
	person(g, "akka", 1)
	g.Add([]Face{face("x", "x", between(0.65, 0.62))})
	if got(g, "x") != "" {
		t.Fatalf("x joined %q", got(g, "x"))
	}
	// Once the two are one person, nothing is in doubt.
	c := g.Join("akka", "amma")
	if got(g, "x") != "amma" || !reflect.DeepEqual(c, []Change{{"x", "amma"}}) {
		t.Fatalf("after joining: %q, %v", got(g, "x"), c)
	}
}

func TestFarEnoughAhead(t *testing.T) {
	g := newTest()
	person(g, "amma", 0)
	person(g, "akka", 1)
	g.Add([]Face{face("y", "y", between(0.65, 0.55))})
	if got(g, "y") != "amma" {
		t.Fatalf("y %q", got(g, "y"))
	}
}

func TestOncePerPhotoUnlessByHand(t *testing.T) {
	g := newTest()
	person(g, "amma", 0)
	g.Add([]Face{face("x", "same", at(0, 0.9)), face("y", "same", at(0, 0.95))})
	if got(g, "y") != "amma" || got(g, "x") != "" {
		t.Fatalf("x %q, y %q; want only the closer one", got(g, "x"), got(g, "y"))
	}
	g.Set("x", "amma")
	if got(g, "x") != "amma" {
		t.Fatal("not set by hand")
	}
}

func TestRefusedStaysOut(t *testing.T) {
	g := newTest()
	person(g, "amma", 0)
	g.Add([]Face{face("x", "x", at(0, 0.9))})
	g.Refuse("x", "amma")
	g.Set("x", "")
	g.Add([]Face{face("y", "y", at(0, 0.9))})
	if got(g, "x") != "" {
		t.Fatalf("came back to %q", got(g, "x"))
	}
	// Set by hand, it is theirs after all.
	g.Set("x", "amma")
	if g.refused["x"]["amma"] {
		t.Fatal("still refused")
	}
}

func TestUnusableNeitherJoinsNorAttracts(t *testing.T) {
	g := newTest()
	person(g, "amma", 0)
	blurry := face("x", "x", at(0, 1))
	blurry.Usable = false
	g.Add([]Face{blurry})
	if got(g, "x") != "" {
		t.Fatal("joined")
	}
	other := face("z", "z", at(5, 1))
	other.Usable = false
	g.Load([]Face{other})
	g.Set("z", "blurry person")
	g.Add([]Face{face("y", "y", at(5, 1))})
	if got(g, "y") != "" {
		t.Fatal("attracted")
	}
}

func TestOneNameTwoAges(t *testing.T) {
	g := newTest()
	person(g, "baby", 0)
	person(g, "ravi", 1)
	g.Join("baby", "ravi")
	g.Add([]Face{face("x", "x", at(0, 0.8)), face("y", "y", at(1, 0.8))})
	if got(g, "x") != "ravi" || got(g, "y") != "ravi" {
		t.Fatalf("x %q, y %q", got(g, "x"), got(g, "y"))
	}
}

func TestAWaitingFaceFollows(t *testing.T) {
	g := newTest()
	g.Load([]Face{{ID: "p", Asset: "p", Person: "amma", Pixels: 100, Usable: true, Vector: at(0, 1)}})
	deg := func(d float64) []float32 { return at(0, math.Cos(d*math.Pi/180)) }
	g.Add([]Face{face("far", "far", deg(75))})
	if got(g, "far") != "" {
		t.Fatal("too far to join yet")
	}
	c := g.Add([]Face{face("mid", "mid", deg(50))})
	// Likeness of far is now the average of cos 75 and cos 25: 0.58.
	if got(g, "far") != "amma" || len(c) != 2 {
		t.Fatalf("far %q, %v", got(g, "far"), c)
	}
}

func TestJoinCarriesAnswers(t *testing.T) {
	g := newTest()
	person(g, "a", 0)
	person(g, "b", 1)
	person(g, "c", 2)
	g.Add([]Face{face("x", "x", at(1, 0.4))})
	g.Refuse("x", "a")
	g.Apart("a", "c")
	g.Apart("a", "b")
	g.Join("a", "b")
	if !g.refused["x"]["b"] || !g.apart[pair("b", "c")] || len(g.apart) != 1 {
		t.Fatalf("refused %v apart %v", g.refused, g.apart)
	}
	if len(g.people["a"]) != 0 || len(g.people["b"]) != 6 {
		t.Fatal("faces not moved")
	}
}

func TestHandSetIsNeverMoved(t *testing.T) {
	g := newTest()
	person(g, "amma", 0)
	person(g, "akka", 1)
	g.Add([]Face{face("x", "x", at(0, 0.9))})
	g.Set("x", "akka")
	for i := range 10 {
		for _, c := range g.Add([]Face{face(fmt.Sprint(i), fmt.Sprint(i), at(0, 0.95))}) {
			if c.Face == "x" {
				t.Fatal("moved")
			}
		}
	}
	if got(g, "x") != "akka" {
		t.Fatal("moved")
	}
}

func TestRemove(t *testing.T) {
	g := newTest()
	person(g, "amma", 0)
	for i := range 3 {
		g.Remove(fmt.Sprintf("amma-%d", i))
	}
	g.Remove("unknown")
	g.Add([]Face{face("x", "x", at(0, 1))})
	if got(g, "x") != "" || len(g.people) != 0 || len(g.list) != 1 {
		t.Fatal("something is left")
	}
}

func TestQuestions(t *testing.T) {
	g := newTest()
	person(g, "amma", 0)
	person(g, "akka", 1)
	// A second group of amma, 0.45 alike.
	for i := range 3 {
		f := face(fmt.Sprint("two", i), fmt.Sprint("two", i), at(0, 0.45))
		f.Person = "two"
		g.Load([]Face{f})
	}
	g.Add([]Face{face("x", "x", at(1, 0.4)), face("no", "no", at(1, 0.3))})
	named := map[string]bool{"amma": true, "akka": true}

	q := g.Questions(named, nil, nil, 20)
	if len(q) != 2 || q[0].Person != "amma" || q[0].Other != "two" || q[1].Face != "x" || q[1].Person != "akka" {
		t.Fatalf("questions %+v", q)
	}
	if q := g.Questions(named, nil, nil, 1); len(q) != 1 {
		t.Fatalf("limit: %+v", q)
	}
	if q := g.Questions(named, map[string]bool{"akka": true}, nil, 20); len(q) != 1 {
		t.Fatalf("hidden: %+v", q)
	}
	if q := g.Questions(map[string]bool{"amma": true, "akka": true, "two": true}, nil, nil, 20); len(q) != 1 {
		t.Fatalf("both named: %+v", q)
	}
	g.Refuse("x", "akka")
	g.Apart("two", "amma")
	if q := g.Questions(named, nil, nil, 20); len(q) != 0 {
		t.Fatalf("answered: %+v", q)
	}
}

func TestSeenTogetherIsNoQuestion(t *testing.T) {
	g := newTest()
	for i := range 3 {
		a, b := face(fmt.Sprint("a", i), fmt.Sprint(i), at(0, 1)), face(fmt.Sprint("b", i), fmt.Sprint(i), at(0, 0.45))
		a.Person, b.Person = "a", "b"
		g.Load([]Face{a, b})
	}
	if q := g.Questions(nil, nil, nil, 20); len(q) != 0 {
		t.Fatalf("questions %+v", q)
	}
}

func crowd(people, photos int) []Face {
	r := rand.New(rand.NewSource(1))
	random := func(base []float32, noise float64) []float32 {
		v := make([]float32, 128)
		var sum float64
		for i := range v {
			x := r.NormFloat64() * noise
			if base != nil {
				x += float64(base[i])
			}
			v[i] = float32(x)
			sum += x * x
		}
		for i := range v {
			v[i] /= float32(math.Sqrt(sum))
		}
		return v
	}
	bases := make([][]float32, people)
	for i := range bases {
		bases[i] = random(nil, 1)
	}
	faces := make([]Face, photos)
	for i := range faces {
		faces[i] = face(fmt.Sprintf("f%06d", i), fmt.Sprint(i), random(bases[i%people], 0.06))
	}
	return faces
}

func TestSameFacesSameGroups(t *testing.T) {
	run := func() (all []Change) {
		g := newTest()
		for _, f := range crowd(12, 400) {
			all = append(all, g.Add([]Face{f})...)
		}
		if len(g.people) != 12 {
			t.Fatalf("%d people, want 12", len(g.people))
		}
		return all
	}
	if !reflect.DeepEqual(run(), run()) {
		t.Fatal("two runs differ")
	}
}

func benchGroups() *Groups {
	g := newTest()
	for i, f := range crowd(300, 100_000) {
		if i%2 == 0 {
			f.Person = fmt.Sprint("person", i%300)
		}
		g.Load([]Face{f})
	}
	return g
}

func BenchmarkAddTo100000(b *testing.B) {
	g := benchGroups()
	f := face("new", "new", crowd(300, 1)[0].Vector)
	for b.Loop() {
		g.Add([]Face{f})
		g.Remove("new")
	}
}

func BenchmarkQuestionsAmong100000(b *testing.B) {
	g := benchGroups()
	named := map[string]bool{"person0": true, "person2": true, "person4": true}
	for b.Loop() {
		g.Questions(named, nil, nil, 20)
	}
}

func TestARefusedGroupIsNoQuestion(t *testing.T) {
	g := newTest()
	person(g, "amma", 0)
	// A sister, close enough to have been taken for her.
	for i := range 3 {
		f := face(fmt.Sprint("s", i), fmt.Sprint("s", i), at(0, 0.45))
		f.Person = "sister"
		g.Load([]Face{f})
	}
	named := map[string]bool{"amma": true}
	if q := g.Questions(named, nil, nil, 20); len(q) != 1 {
		t.Fatalf("questions %+v", q)
	}
	g.Refuse("s1", "amma")
	if q := g.Questions(named, nil, nil, 20); len(q) != 0 {
		t.Fatalf("asked although one of them is not her: %+v", q)
	}
}

func TestCover(t *testing.T) {
	for name, c := range map[string]struct {
		odd  Face // beside three clear, typical faces
		want bool
	}{
		"blurry and large": {Face{Pixels: 600, Score: 0.82, Vector: at(0, 1)}, false},
		"from the side":    {Face{Pixels: 600, Score: 0.94, Vector: at(0, 0.6)}, false},
		"tiny":             {Face{Pixels: 36, Score: 0.94, Vector: at(0, 1)}, false},
		"clear and larger": {Face{Pixels: 300, Score: 0.94, Vector: at(0, 1)}, true},
	} {
		g := newTest()
		for i := range 3 {
			f := face(fmt.Sprint("a", i), fmt.Sprint(i), at(0, 1))
			f.Person, f.Score = "amma", 0.92
			g.Load([]Face{f})
		}
		c.odd.ID, c.odd.Asset, c.odd.Person, c.odd.Usable = "odd", "odd", "amma", true
		g.Load([]Face{c.odd})
		if got := g.Cover("amma", nil); (got == "odd") != c.want {
			t.Errorf("%s: %q", name, got)
		}
	}

	g := newTest()
	if got := g.Cover("nobody", nil); got != "" {
		t.Error(got)
	}
	// All they have, put there by hand.
	g.Load([]Face{{ID: "one", Asset: "1", Person: "ravi", Pixels: 20, Score: 0.7, Vector: at(1, 1)}})
	if got := g.Cover("ravi", nil); got != "one" {
		t.Error(got)
	}
}
