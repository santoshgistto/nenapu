package trial_test

import (
	"math"
	"reflect"
	"testing"

	"nenapu/server/internal/grouping"
	"nenapu/server/internal/trial"
)

// at is a clear face of somebody, this much like their clearest.
func at(somebody int, likeness float64) trial.Face {
	v := make([]float32, grouping.Dim)
	v[somebody*2] = float32(likeness)
	v[somebody*2+1] = float32(math.Sqrt(1 - likeness*likeness))
	return trial.Face{Pixels: 100, Score: 0.9, Vector: v}
}

func TestLevels(t *testing.T) {
	small := at(0, 1)
	small.Pixels = 20
	levels := trial.Run([][]trial.Face{
		{at(1, 1), at(0, 1)}, // 0, 1
		{},
		{at(0, 1), small}, // 2, 3
		{at(0, 1)},        // 4
		{at(1, 0.99)},     // 5
		{at(0, 0.58)},     // 6: joins below 0.60 only
	})
	if len(levels) != 4 {
		t.Fatal(levels)
	}
	for i, want := range [][]int{{1, 2, 4, 6}, {1, 2, 4, 6}, {1, 2, 4}, {1, 2, 4}} {
		l := levels[i]
		if len(l.People) != 1 || !reflect.DeepEqual(l.People[0], want) {
			t.Errorf("%.2f: people %v, want %v", l.Join, l.People, want)
		}
		if l.Unusable != 1 || l.Chosen != (i == 2) {
			t.Errorf("%.2f: %+v", l.Join, l)
		}
	}
	if !reflect.DeepEqual(levels[2].Waiting, []int{0, 5, 6}) {
		t.Errorf("waiting %v", levels[2].Waiting)
	}
}

func TestNothing(t *testing.T) {
	for _, l := range trial.Run(nil) {
		if l.People == nil || l.Waiting == nil || l.Questions == nil {
			t.Errorf("%+v would be null in JSON", l)
		}
	}
}
