// Package assets owns photo and video records: how a new one is
// initialised and how it lands in its owner's personal space.
package assets

// SHA256Pattern is the only accepted form of a content fingerprint:
// 64 lowercase hex characters.
const SHA256Pattern = `^[a-f0-9]{64}$`

// File size ceilings. They are ordinary PocketBase field settings and
// can be changed later from the admin UI.
const (
	MaxOriginalBytes int64 = 20 << 30 // 20 GB
	MaxPreviewBytes  int64 = 20 << 20 // 20 MB
)

// Index states of an asset.
const (
	IndexPending = "pending"
	IndexDone    = "done"
)
