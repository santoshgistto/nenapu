// Package accounts owns who may use a server: its admins, the state of
// each account, and temporary passwords.
package accounts

import (
	"crypto/rand"
	"fmt"
	"math/big"
	"os"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/gate"
)

// Fields of a user that only the server and its admins change.
const (
	FieldAdmin      = "admin"
	FieldDisabled   = "disabled"
	FieldMustChange = "must_change_password"
)

// alphabet has no characters that look alike when read from a screen.
const alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

// Options are chosen when the server starts.
type Options struct {
	// Gate also says whether PocketBase's own dashboard is open.
	Gate gate.Options

	// NewCode and Now are replaced in tests.
	NewCode func() string
	Now     func() time.Time
}

func (o *Options) newCode() string {
	if o.NewCode != nil {
		return o.NewCode()
	}
	return NewCode()
}

func (o *Options) now() time.Time {
	if o.Now != nil {
		return o.Now()
	}
	return time.Now()
}

// Register attaches the account rules, setting up, and the start-up text
// to app.
func Register(app core.App, opts *Options) {
	app.OnRecordUpdateRequest("users").BindFunc(ownPassword)
	hideDashboard(app, opts)

	s := &setup{opts: opts}
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		if err := s.prepare(se.App); err != nil {
			return err
		}
		se.Router.GET(SetupPath, s.status)
		se.Router.POST(SetupPath, s.create)
		registerAdmin(se)

		// Nenapu has its own way of setting up.
		se.InstallerFunc = nil
		if se.StartBannerFunc != nil {
			se.StartBannerFunc = func(url string) {
				fmt.Print(Start{
					URL:       url,
					Address:   homeAddress(),
					Program:   os.Args[0],
					Code:      s.code,
					Dashboard: opts.Gate.Dashboard,
				})
			}
		}
		return se.Next()
	})
}

// ownPassword lets go of a temporary password once its owner has chosen
// another one.
func ownPassword(e *core.RecordRequestEvent) error {
	info, err := e.RequestInfo()
	if err != nil {
		return err
	}
	chosen, _ := info.Body["password"].(string)
	own := e.Auth != nil && e.Auth.Id == e.Record.Id && e.Auth.Collection().Id == e.Record.Collection().Id
	if chosen == "" || !own || !e.Record.GetBool(FieldMustChange) {
		return e.Next()
	}
	if e.Record.Original().ValidatePassword(chosen) {
		return apis.NewBadRequestError("Choose a password other than the temporary one.", nil)
	}
	e.Record.Set(FieldMustChange, false)
	return e.Next()
}

// SetTemporaryPassword gives user a new password, returns it, and ends
// all their sessions. They have to choose their own at the next sign-in.
func SetTemporaryPassword(app core.App, user *core.Record) (string, error) {
	password := randomText(12)
	user.SetPassword(password)
	user.Set(FieldMustChange, true)
	return password, app.Save(user)
}

// SetDisabled turns an account off or on. Turning it off ends all its
// sessions.
func SetDisabled(app core.App, user *core.Record, disabled bool) error {
	if disabled {
		user.RefreshTokenKey()
	}
	user.Set(FieldDisabled, disabled)
	return app.Save(user)
}

// randomText returns n characters that are easy to read out and type.
func randomText(n int) string {
	text := make([]byte, n)
	for i := range text {
		// Never fails: crypto/rand ends the program instead.
		at, _ := rand.Int(rand.Reader, big.NewInt(int64(len(alphabet))))
		text[i] = alphabet[at.Int64()]
	}
	return string(text)
}
