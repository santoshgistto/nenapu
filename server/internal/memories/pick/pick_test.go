package pick

import (
	"fmt"
	"math"
	"slices"
	"testing"
	"time"

	"nenapu/server/internal/vectors"
)

var noon = time.Date(2024, 3, 20, 12, 0, 0, 0, time.UTC)

func at(id string, after time.Duration) Photo { return Photo{ID: id, At: noon.Add(after)} }

func ids(photos []Photo) string {
	var all []string
	for _, p := range photos {
		all = append(all, p.ID)
	}
	return fmt.Sprint(all)
}

func TestOneOfEachMoment(t *testing.T) {
	c := at("c", 8*time.Second)
	c.Favorite = true
	chosen, cover := Pick([]Photo{at("d", time.Minute), c, at("b", 4*time.Second), at("a", 0)}, 12, NoLimits)
	if ids(chosen) != "[c d]" || cover != "c" {
		t.Fatal(ids(chosen), cover)
	}
}

// A long burst is not one moment for ever.
func TestAPhotoEveryFewSeconds(t *testing.T) {
	var photos []Photo
	for i := range 20 {
		photos = append(photos, at(fmt.Sprintf("p%02d", i), time.Duration(i)*5*time.Second))
	}
	if chosen, _ := Pick(photos, 12, NoLimits); len(chosen) != 7 {
		t.Fatal(ids(chosen))
	}
}

func TestOneLunchDoesNotFillADay(t *testing.T) {
	var photos []Photo
	for i := range 40 {
		photos = append(photos, at(fmt.Sprintf("lunch%02d", i), time.Duration(i)*time.Minute))
	}
	photos = append(photos, at("dinner", 8*time.Hour), at("night", 11*time.Hour), at("breakfast", -4*time.Hour))
	chosen, _ := Pick(photos, 12, NoLimits)
	if len(chosen) != 12 {
		t.Fatal(ids(chosen))
	}
	for _, id := range []string{"breakfast", "dinner", "night"} {
		if !slices.ContainsFunc(chosen, func(p Photo) bool { return p.ID == id }) {
			t.Errorf("no %s in %s", id, ids(chosen))
		}
	}
	if !slices.IsSortedFunc(chosen, earlier) {
		t.Error("not oldest first")
	}
	slices.Reverse(photos)
	if again, _ := Pick(photos, 12, NoLimits); ids(again) != ids(chosen) {
		t.Error("another order gives another choice")
	}
}

func TestTheCover(t *testing.T) {
	video := at("video", 0)
	video.Video, video.Favorite = true, true
	if _, cover := Pick([]Photo{video, at("photo", time.Hour)}, 12, NoLimits); cover != "photo" {
		t.Fatal(cover)
	}
	if _, cover := Pick([]Photo{video}, 12, NoLimits); cover != "video" {
		t.Fatal(cover)
	}
	if chosen, cover := Pick(nil, 12, NoLimits); len(chosen) != 0 || cover != "" {
		t.Fatal(chosen, cover)
	}
}

// turned is a vector that is alike to the first axis by this much, in a
// direction of its own.
func turned(alike float64, direction int) []float32 {
	v := make([]float32, vectors.Dim)
	v[0], v[direction] = float32(alike), float32(math.Sqrt(1-alike*alike))
	return v
}

func TestRepeatsByLooks(t *testing.T) {
	limits := Limits{Same: 0.93, NotPhoto: 3}
	shot := func(id string, after time.Duration, alike float64, direction int) Photo {
		p := at(id, after)
		p.Vector = turned(alike, direction)
		return p
	}
	a, b, c := shot("a", 0, 1, 1), shot("b", 5*time.Minute, 0.95, 1), shot("c", 9*time.Minute, 0.94, 2)
	other := shot("other", 2*time.Second, 0.5, 3)
	later := shot("later", 3*time.Hour, 0.99, 1)
	c.Face = 0.9
	chosen, _, left := Explain([]Photo{a, b, c, other, later}, 12, limits)
	if ids(chosen) != "[other c later]" {
		t.Error("the clearest face should stay, a different shot of the same second too", ids(chosen))
	}
	if len(left) != 2 || left[0].For != "c" || left[0].Why != Repeat {
		t.Error(left)
	}
	b.Named = true
	if chosen, _ := Pick([]Photo{a, b, c}, 12, limits); ids(chosen) != "[b]" {
		t.Error("somebody with a name goes before a clear face", ids(chosen))
	}
	a.Favorite = true
	if chosen, cover := Pick([]Photo{a, b, c}, 12, limits); ids(chosen) != "[a]" || cover != "a" {
		t.Error("a favorite goes before everybody", ids(chosen))
	}
	// Without a vector only the time can tell.
	b.Vector = nil
	if chosen, _ := Pick([]Photo{a, b}, 12, limits); ids(chosen) != "[a b]" {
		t.Error(ids(chosen))
	}
}

func TestScreenshotsAreLeftOut(t *testing.T) {
	limits := Limits{Same: 0.93, NotPhoto: 0.01}
	screenshot, receipt, child := at("screenshot", 0), at("receipt", time.Hour), at("child", 2*time.Hour)
	screenshot.Vector, receipt.Vector, child.Vector = phrases().notPhotos[0], phrases().notPhotos[5], phrases().photos[3]
	chosen, _, left := Explain([]Photo{screenshot, receipt, child}, 12, limits)
	if ids(chosen) != "[child]" || len(left) != 2 || left[0].Why != NotAPhoto || left[0].Measure <= 0.01 {
		t.Error(ids(chosen), left)
	}
	receipt.Favorite = true
	if chosen, _ := Pick([]Photo{screenshot, receipt, child}, 12, limits); ids(chosen) != "[receipt child]" {
		t.Error("a favorite was left out", ids(chosen))
	}
	if chosen, _ := Pick([]Photo{screenshot, receipt, child}, 12, NoLimits); len(chosen) != 3 {
		t.Error("left out without limits", ids(chosen))
	}
}
