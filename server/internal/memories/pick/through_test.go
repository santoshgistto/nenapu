package pick

import (
	"fmt"
	"testing"
	"time"
)

// in is count photos of a year, a month apart, named such as 2020a.
func in(year, count int) []Photo {
	var photos []Photo
	for i := range count {
		photos = append(photos, Photo{ID: fmt.Sprintf("%d%c", year, 'a'+i), At: time.Date(year, time.Month(i+1), 5, 12, 0, 0, 0, time.UTC)})
	}
	return photos
}

func TestTheBestOfEachYear(t *testing.T) {
	clear, favorite := in(2020, 4), in(2022, 4)
	clear[1].Face, clear[3].Face = 0.95, 0.9
	favorite[2].Favorite = true
	chosen, cover, from := Through([][]Photo{clear, in(2021, 1), favorite}, 12, NoLimits)
	if ids(chosen) != "[2020b 2020d 2021a 2022a 2022c]" || cover != "2022c" || from != 3 {
		t.Fatal(ids(chosen), cover, from)
	}
}

func TestManyYears(t *testing.T) {
	var years [][]Photo
	for y := range 8 {
		years = append(years, in(2010+y, 3))
	}
	years[6][0].Face = 0.9
	years[6][2].Face = 0.8
	chosen, _, from := Through(years, 12, NoLimits)
	if len(chosen) != 12 || from != 8 || ids(chosen[9:]) != "[2016a 2016c 2017a]" {
		t.Fatal(ids(chosen), from)
	}
	for y := range 20 {
		years = append(years, in(2018+y, 3))
	}
	chosen, _, from = Through(years, 12, NoLimits)
	if len(chosen) != 12 || from != 12 || chosen[0].At.Year() != 2010 || chosen[11].At.Year() != 2037 {
		t.Fatal(ids(chosen), from)
	}
}

func TestNoYears(t *testing.T) {
	if chosen, cover, from := Through(nil, 12, NoLimits); len(chosen) != 0 || cover != "" || from != 0 {
		t.Fatal(chosen, cover, from)
	}
}
