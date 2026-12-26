// Package assets owns photo and video records: how a new one is
// initialised and how it lands in its owner's personal space.
package assets

import "ganigeorgiev.com/pocketbase/pocketbase/core"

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

// FieldTrashed is when an asset was put in the trash, empty while it is
// not. Whatever reads assets has to leave those in the trash out.
const FieldTrashed = "trashed_at"

// InTrash tells whether an asset waits to be deleted.
func InTrash(asset *core.Record) bool { return !asset.GetDateTime(FieldTrashed).IsZero() }
