package pick

import (
	"fmt"
	"slices"
	"testing"
	"time"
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
	chosen, cover := Pick([]Photo{at("d", time.Minute), c, at("b", 4*time.Second), at("a", 0)}, 12)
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
	if chosen, _ := Pick(photos, 12); len(chosen) != 7 {
		t.Fatal(ids(chosen))
	}
}

func TestOneLunchDoesNotFillADay(t *testing.T) {
	var photos []Photo
	for i := range 40 {
		photos = append(photos, at(fmt.Sprintf("lunch%02d", i), time.Duration(i)*time.Minute))
	}
	photos = append(photos, at("dinner", 8*time.Hour), at("night", 11*time.Hour), at("breakfast", -4*time.Hour))
	chosen, _ := Pick(photos, 12)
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
	if again, _ := Pick(photos, 12); ids(again) != ids(chosen) {
		t.Error("another order gives another choice")
	}
}

func TestTheCover(t *testing.T) {
	video := at("video", 0)
	video.Video, video.Favorite = true, true
	if _, cover := Pick([]Photo{video, at("photo", time.Hour)}, 12); cover != "photo" {
		t.Fatal(cover)
	}
	if _, cover := Pick([]Photo{video}, 12); cover != "video" {
		t.Fatal(cover)
	}
	if chosen, cover := Pick(nil, 12); len(chosen) != 0 || cover != "" {
		t.Fatal(chosen, cover)
	}
}
