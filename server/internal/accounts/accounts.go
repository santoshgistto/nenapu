// Package accounts owns who may use a server: its admins, the state of
// each account, and temporary passwords.
package accounts

import (
	"crypto/rand"
	"math/big"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// Fields of a user that only the server and its admins change.
const (
	FieldAdmin      = "admin"
	FieldDisabled   = "disabled"
	FieldMustChange = "must_change_password"
)

// alphabet has no characters that look alike when read from a screen.
const alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

// Register attaches the account rules to app.
func Register(app core.App) {
	app.OnRecordUpdateRequest("users").BindFunc(ownPassword)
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
