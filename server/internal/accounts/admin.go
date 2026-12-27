package accounts

import (
	"database/sql"
	"errors"
	"net/http"
	"strings"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/disk"
)

// AdminPath is where admins manage the accounts. Nothing under it ever
// returns a photo.
const AdminPath = "/api/nenapu/admin"

// removeBatch is how many photos are read at a time while removing.
const removeBatch = 200

// account is what an admin sees of a person.
type account struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Email    string `json:"email"`
	Admin    bool   `json:"admin"`
	Disabled bool   `json:"disabled"`
	Created  string `json:"created"`
	Photos   int64  `json:"photos"`
	Bytes    int64  `json:"bytes"`
}

func newAccount(user *core.Record) account {
	return account{
		ID:       user.Id,
		Name:     user.GetString("name"),
		Email:    user.Email(),
		Admin:    user.GetBool(FieldAdmin),
		Disabled: user.GetBool(FieldDisabled),
		Created:  user.GetString("created"),
	}
}

func registerAdmin(se *core.ServeEvent) {
	admin := se.Router.Group(AdminPath)
	admin.Bind(apis.RequireAuth("users"))
	admin.BindFunc(func(e *core.RequestEvent) error {
		// Read from the database with every request.
		if !e.Auth.GetBool(FieldAdmin) {
			return e.ForbiddenError("", nil)
		}
		return e.Next()
	})
	admin.GET("/users", listAccounts)
	admin.POST("/users", addAccount)
	admin.PATCH("/users/{id}", changeAccount)
	admin.POST("/users/{id}/reset-password", resetPassword)
	admin.DELETE("/users/{id}", removeAccount)
	admin.PATCH("/server", renameServer)
}

func listAccounts(e *core.RequestEvent) error {
	users, err := e.App.FindRecordsByFilter("users", "", "created", 0, 0)
	if err != nil {
		return e.InternalServerError("Could not read the accounts.", err)
	}
	var rows []struct {
		Owner  string `db:"owner"`
		Photos int64  `db:"photos"`
		Bytes  int64  `db:"bytes"`
	}
	err = e.App.DB().Select("owner", "COUNT(*) AS photos", "SUM(bytes) AS bytes").
		From("assets").GroupBy("owner").All(&rows)
	if err != nil {
		return e.InternalServerError("Could not add up the storage.", err)
	}
	items := make([]account, len(users))
	for i, user := range users {
		items[i] = newAccount(user)
		for _, row := range rows {
			if row.Owner == user.Id {
				items[i].Photos, items[i].Bytes = row.Photos, row.Bytes
			}
		}
	}
	answer := map[string]any{"items": items}
	if room, err := disk.Of(e.App.DataDir()); err == nil {
		answer["free"], answer["size"] = room.Free, room.Total
	}
	return e.JSON(http.StatusOK, answer)
}

func addAccount(e *core.RequestEvent) error {
	var form struct {
		Name  string `json:"name"`
		Email string `json:"email"`
	}
	if err := e.BindBody(&form); err != nil {
		return refuse(e, http.StatusBadRequest, "invalid")
	}
	user, err := newUser(e.App, form.Name, form.Email)
	if err != nil {
		return refuseSave(e, err)
	}
	password, err := SetTemporaryPassword(e.App, user)
	if err != nil {
		return refuseSave(e, err)
	}
	return e.JSON(http.StatusOK, map[string]any{"account": newAccount(user), "password": password})
}

// refusal is an answer decided inside a transaction.
type refusal struct {
	status int
	code   string
}

func (r *refusal) Error() string { return r.code }

// change runs do on the account in the address, in one transaction in
// which the caller is still an admin. So two admins who demote each other
// at the same moment cannot leave a server without one.
func change(e *core.RequestEvent, do func(tx core.App, user *core.Record, own bool) error) error {
	err := e.App.RunInTransaction(func(tx core.App) error {
		caller, err := tx.FindRecordById("users", e.Auth.Id)
		if err != nil || !caller.GetBool(FieldAdmin) || caller.GetBool(FieldDisabled) {
			return &refusal{http.StatusForbidden, "not_admin"}
		}
		user, err := tx.FindRecordById("users", e.Request.PathValue("id"))
		if errors.Is(err, sql.ErrNoRows) {
			return &refusal{http.StatusNotFound, "not_found"}
		}
		if err != nil {
			return err
		}
		return do(tx, user, user.Id == caller.Id)
	})
	var refused *refusal
	if errors.As(err, &refused) {
		return refuse(e, refused.status, refused.code)
	}
	if err != nil {
		return refuseSave(e, err)
	}
	return nil
}

var errOwnAccount = &refusal{http.StatusConflict, "own_account"}

func changeAccount(e *core.RequestEvent) error {
	var form struct {
		Name     *string `json:"name"`
		Admin    *bool   `json:"admin"`
		Disabled *bool   `json:"disabled"`
	}
	if err := e.BindBody(&form); err != nil {
		return refuse(e, http.StatusBadRequest, "invalid")
	}
	var changed account
	err := change(e, func(tx core.App, user *core.Record, own bool) error {
		if own && (form.Admin != nil && !*form.Admin || form.Disabled != nil && *form.Disabled) {
			return errOwnAccount
		}
		if form.Name != nil {
			name := strings.TrimSpace(*form.Name)
			if name == "" {
				return &refusal{http.StatusBadRequest, "invalid"}
			}
			user.Set("name", name)
		}
		if form.Admin != nil {
			user.Set(FieldAdmin, *form.Admin)
		}
		disabled := user.GetBool(FieldDisabled)
		if form.Disabled != nil {
			disabled = *form.Disabled
		}
		if err := SetDisabled(tx, user, disabled); err != nil {
			return err
		}
		changed = newAccount(user)
		return nil
	})
	if err != nil || e.Written() {
		return err
	}
	return e.JSON(http.StatusOK, map[string]any{"account": changed})
}

func resetPassword(e *core.RequestEvent) error {
	var password string
	err := change(e, func(tx core.App, user *core.Record, own bool) error {
		if own {
			return errOwnAccount
		}
		var err error
		password, err = SetTemporaryPassword(tx, user)
		return err
	})
	if err != nil || e.Written() {
		return err
	}
	return e.JSON(http.StatusOK, map[string]string{"password": password})
}

func removeAccount(e *core.RequestEvent) error {
	var form struct {
		Email string `json:"email"`
	}
	if err := e.BindBody(&form); err != nil {
		return refuse(e, http.StatusBadRequest, "invalid")
	}
	check := func(_ core.App, user *core.Record, own bool) error {
		switch {
		case own:
			return errOwnAccount
		case !user.GetBool(FieldDisabled):
			return &refusal{http.StatusConflict, "not_turned_off"}
		case !strings.EqualFold(strings.TrimSpace(form.Email), user.Email()):
			return &refusal{http.StatusBadRequest, "email_does_not_match"}
		}
		return nil
	}
	if err := change(e, check); err != nil || e.Written() {
		return err
	}

	// Photos first, a batch at a time, so that a large library does not
	// hold up everyone else. If this is cut off, the account is still
	// whole and removing it again finishes the job.
	if err := removePhotos(e.App, e.Request.PathValue("id")); err != nil {
		return e.InternalServerError("Could not remove all the photos.", err)
	}
	err := change(e, func(tx core.App, user *core.Record, own bool) error {
		// It may have been turned on again meanwhile.
		if err := check(tx, user, own); err != nil {
			return err
		}
		owned, err := tx.FindAllRecords("spaces", dbx.HashExp{"owner": user.Id})
		if err != nil {
			return err
		}
		for _, space := range owned {
			if err := tx.Delete(space); err != nil {
				return err
			}
		}
		return tx.Delete(user)
	})
	if err != nil || e.Written() {
		return err
	}
	return e.NoContent(http.StatusNoContent)
}

func removePhotos(app core.App, owner string) error {
	for {
		// Stop when the account has been turned on again.
		user, err := app.FindRecordById("users", owner)
		if err != nil || !user.GetBool(FieldDisabled) {
			return err
		}
		batch, err := app.FindRecordsByFilter("assets", "owner = {:owner}", "", removeBatch, 0, dbx.Params{"owner": owner})
		if err != nil || len(batch) == 0 {
			return err
		}
		for _, asset := range batch {
			if err := app.Delete(asset); err != nil {
				return err
			}
		}
	}
}

func renameServer(e *core.RequestEvent) error {
	var form struct {
		Name string `json:"name"`
	}
	if err := e.BindBody(&form); err != nil {
		return refuse(e, http.StatusBadRequest, "invalid")
	}
	if err := setServerName(e.App, form.Name); err != nil {
		return refuseSave(e, err)
	}
	return e.JSON(http.StatusOK, map[string]string{"name": serverName(e.App)})
}
