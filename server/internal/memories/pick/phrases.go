package pick

import (
	_ "embed"
	"encoding/json"
	"sync"

	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/vectors"
)

// Made by scripts/ai/make_memory_phrases.py.
//
//go:embed phrases.json
var phrasesJSON []byte

var phrases = sync.OnceValue(func() (p struct{ notPhotos, photos [][]float32 }) {
	type list []struct {
		Vector string `json:"vector"`
	}
	var file struct {
		ModelID   string `json:"model_id"`
		NotPhotos list   `json:"not_photos"`
		Photos    list   `json:"photos"`
	}
	if err := json.Unmarshal(phrasesJSON, &file); err != nil {
		panic("phrases.json: " + err.Error())
	}
	if file.ModelID != embeddings.CurrentModel {
		panic("phrases.json is for another model than the search index")
	}
	read := func(l list) (all [][]float32) {
		for _, item := range l {
			v, err := vectors.Decode(item.Vector)
			if err != nil {
				panic("phrases.json: " + err.Error())
			}
			all = append(all, v)
		}
		return all
	}
	p.notPhotos, p.photos = read(file.NotPhotos), read(file.Photos)
	return p
})

// notPhoto measures how much closer p is to a screenshot or a document
// than to a photo. Not ok when that is not known.
func notPhoto(p Photo) (measure float32, ok bool) {
	if p.Vector == nil {
		return 0, false
	}
	return closest(p.Vector, phrases().notPhotos) - closest(p.Vector, phrases().photos), true
}

func closest(v []float32, among [][]float32) float32 {
	best := float32(-1)
	for _, other := range among {
		best = max(best, vectors.Dot(v, other))
	}
	return best
}
