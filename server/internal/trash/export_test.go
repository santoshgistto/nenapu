package trash

import (
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// SetRight corrects dates after a jump of the clock.
func SetRight(app core.App, from time.Time, passed time.Duration, now time.Time) error {
	return setRight(app, from, passed, now)
}

// SetMaxDeleting changes how long one request deletes.
func SetMaxDeleting(d time.Duration) (restore func()) {
	before := maxDeleting
	maxDeleting = d
	return func() { maxDeleting = before }
}
