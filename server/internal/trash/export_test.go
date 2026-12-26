package trash

import "time"

// SetMaxDeleting changes how long one request deletes.
func SetMaxDeleting(d time.Duration) (restore func()) {
	before := maxDeleting
	maxDeleting = d
	return func() { maxDeleting = before }
}
