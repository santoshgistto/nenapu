package pick

import "slices"

// perYear is how many photos show a year, where there is room.
const perYear = 2

// Few takes at most n photos to look at more closely, the best from all over
// their time.
func Few(photos []Photo, n int) []Photo { return spread(photos, n) }

// Through chooses at most n photos from years, which are in order: the
// best of each, and as far as there is room a second one of the years
// with the best to show. Of more than n years it takes n from first to
// last. It also tells how many years are in the choice.
func Through(years [][]Photo, n int, limits Limits) (chosen []Photo, cover string, from int) {
	var best [][]Photo
	for _, photos := range years {
		if picked, _ := Pick(photos, perYear, limits); len(picked) > 0 {
			slices.SortFunc(picked, better)
			best = append(best, picked)
		}
	}
	if len(best) > n {
		some := make([][]Photo, n)
		for i := range some {
			some[i] = best[i*(len(best)-1)/max(n-1, 1)]
		}
		best = some
	}
	var second []Photo
	for _, picked := range best {
		chosen = append(chosen, picked[0])
		second = append(second, picked[1:]...)
	}
	slices.SortFunc(second, better)
	chosen = append(chosen, second[:min(len(second), n-len(chosen))]...)
	slices.SortFunc(chosen, earlier)
	return chosen, coverOf(chosen), len(best)
}
