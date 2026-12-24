package accounts

import (
	"errors"
	"net/http"
	"strings"

	"ganigeorgiev.com/pocketbase/dbx"
	validation "ganigeorgiev.com/pocketbase/ozzo-validation/v4"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// errBlank is for a name that was left empty.
var errBlank = validation.NewError("validation_required", "Cannot be blank.")

// errTaken is for an email that another account has.
var errTaken = validation.NewError("validation_not_unique", "Already in use.")

// refuse answers with a short code. The app has the words for it.
func refuse(e *core.RequestEvent, status int, code string) error {
	return e.JSON(status, map[string]string{"code": code})
}

// refuseSave answers for an account that could not be saved, because of
// what was typed or because something is wrong here.
func refuseSave(e *core.RequestEvent, err error) error {
	var fields validation.Errors
	if !errors.As(err, &fields) {
		return e.InternalServerError("Could not save.", err)
	}
	var email validation.Error
	if errors.As(fields["email"], &email) && email.Code() == "validation_not_unique" {
		return refuse(e, http.StatusConflict, "email_in_use")
	}
	return refuse(e, http.StatusBadRequest, "invalid")
}

// newUser returns an account that is not saved yet.
func newUser(app core.App, name, email string) (*core.Record, error) {
	if name = strings.TrimSpace(name); name == "" {
		return nil, validation.Errors{"name": errBlank}
	}
	users, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		return nil, err
	}
	// One person, however they write their address.
	email = strings.ToLower(strings.TrimSpace(email))
	taken, err := app.CountRecords("users", dbx.NewExp("LOWER([[email]]) = {:email}", dbx.Params{"email": email}))
	if err != nil {
		return nil, err
	}
	if taken > 0 {
		return nil, validation.Errors{"email": errTaken}
	}
	user := core.NewRecord(users)
	user.Set("name", name)
	user.SetEmail(email)
	// Nenapu sends no mail, so there is nothing to confirm.
	user.SetVerified(true)
	return user, nil
}

// serverName is what the owner calls this server.
func serverName(app core.App) string {
	name := app.Settings().Meta.AppName
	// PocketBase's own placeholder.
	if name == "" || name == "Acme" {
		return "Nenapu"
	}
	return name
}

func setServerName(app core.App, name string) error {
	if name = strings.TrimSpace(name); name == "" {
		return validation.Errors{"server_name": errBlank}
	}
	settings, err := app.Settings().Clone()
	if err != nil {
		return err
	}
	settings.Meta.AppName = name
	return app.Save(settings)
}
