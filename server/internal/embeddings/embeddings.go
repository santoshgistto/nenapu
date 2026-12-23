// Package embeddings owns the vectors that devices compute for photos:
// checking them on the way in and keeping each asset's index state in
// step with whether it has one.
package embeddings

const (
	// CurrentModel names the model whose vectors search uses. Half and
	// full precision files of the model give the same vectors and share
	// this id; a file that gives different vectors needs a new one.
	CurrentModel = "siglip2-base-p16-224-v1"

	// IndexThumb is the preview rendition a device downloads to index
	// a photo it does not hold itself: at most 448 on either side, the
	// whole picture, nothing cropped.
	IndexThumb = "448x448f"
)
