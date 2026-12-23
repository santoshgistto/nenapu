package search

import (
	"math/rand"
	"testing"

	"nenapu/server/internal/vectors"
)

// A library of 100,000 photos must answer a search quickly on a small
// machine. Run with: go test -bench=. ./internal/search/
func BenchmarkSearch100k(b *testing.B) {
	rng := rand.New(rand.NewSource(1))
	random := func() []float32 {
		v := make([]float32, vectors.Dim)
		for i := range v {
			v[i] = rng.Float32()*2 - 1
		}
		return v
	}
	lib := newLibrary()
	for i := 0; i < 100_000; i++ {
		lib.add(string(rune('a'+i%26))+string(rune(i)), random())
	}
	q := random()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		lib.top(q, 60)
	}
}

func TestLibraryAddReplaceRemove(t *testing.T) {
	lib := newLibrary()
	x := make([]float32, vectors.Dim)
	x[0] = 1
	y := make([]float32, vectors.Dim)
	y[1] = 1

	lib.add("a", x)
	lib.add("b", y)
	lib.add("a", y) // the same asset again replaces its vector
	if lib.len() != 2 {
		t.Fatalf("len = %d, want 2", lib.len())
	}
	hits := lib.top(y, 10)
	if len(hits) != 2 || hits[0].Score != 1 || hits[1].Score != 1 {
		t.Fatalf("hits = %+v", hits)
	}

	lib.remove("a")
	lib.remove("missing")
	hits = lib.top(y, 10)
	if lib.len() != 1 || len(hits) != 1 || hits[0].Asset != "b" {
		t.Fatalf("after remove: len %d hits %+v", lib.len(), hits)
	}
	lib.remove("b")
	if got := lib.top(y, 10); len(got) != 0 {
		t.Fatalf("empty library returned %+v", got)
	}
}
