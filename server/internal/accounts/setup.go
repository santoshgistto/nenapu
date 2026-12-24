package accounts

import (
	"crypto/subtle"
	"net/http"
	"strings"
	"sync"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// SetupPath says whether a server still has to be set up, and does it.
const SetupPath = "/api/nenapu/setup"

// After this many wrong codes within the period, no more are looked at
// until some of them are older than that.
const (
	maxWrong    = 10
	wrongPeriod = time.Minute
)

// NewCode returns a setup code: 8 characters, without a dash.
func NewCode() string { return randomText(8) }

// setup holds the code that proves who runs the server. It is only ever
// in memory and in the terminal.
type setup struct {
	opts *Options

	mu    sync.Mutex
	code  string
	wrong []time.Time
}

// needed reports whether nobody can use this server yet.
func needed(app core.App) (bool, error) {
	n, err := app.CountRecords("users")
	return n == 0, err
}

// prepare makes the code when the server starts, if it is needed.
func (s *setup) prepare(app core.App) error {
	missing, err := needed(app)
	if err != nil {
		return err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if missing && s.code == "" {
		s.code = s.opts.newCode()
	}
	return nil
}

// check compares a code as typed: any case, with or without the dash. It
// returns what to refuse it with, if anything.
func (s *setup) check(typed string) (status int, code string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.opts.now()
	recent := s.wrong[:0]
	for _, at := range s.wrong {
		if now.Sub(at) < wrongPeriod {
			recent = append(recent, at)
		}
	}
	s.wrong = recent
	if len(s.wrong) >= maxWrong {
		return http.StatusTooManyRequests, "too_many_tries"
	}
	typed = strings.ToUpper(strings.NewReplacer("-", "", " ", "").Replace(typed))
	if s.code == "" || subtle.ConstantTimeCompare([]byte(typed), []byte(s.code)) != 1 {
		s.wrong = append(s.wrong, now)
		return http.StatusForbidden, "wrong_code"
	}
	return 0, ""
}

func (s *setup) finish() {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.code, s.wrong = "", nil
}

func (s *setup) status(e *core.RequestEvent) error {
	missing, err := needed(e.App)
	if err != nil {
		return e.InternalServerError("Could not look at the accounts.", err)
	}
	name := ""
	if !missing {
		name = serverName(e.App)
	}
	return e.JSON(http.StatusOK, map[string]any{"needed": missing, "name": name})
}

// create makes the first account, an admin, and signs it in.
func (s *setup) create(e *core.RequestEvent) error {
	var form struct {
		Code       string `json:"code"`
		ServerName string `json:"server_name"`
		Name       string `json:"name"`
		Email      string `json:"email"`
		Password   string `json:"password"`
	}
	if err := e.BindBody(&form); err != nil {
		return refuse(e, http.StatusBadRequest, "invalid")
	}
	if missing, err := needed(e.App); err != nil {
		return e.InternalServerError("Could not look at the accounts.", err)
	} else if !missing {
		return refuse(e, http.StatusConflict, "already_set_up")
	}
	if status, code := s.check(form.Code); code != "" {
		return refuse(e, status, code)
	}

	var user *core.Record
	late := false
	err := e.App.RunInTransaction(func(tx core.App) error {
		// Someone else may have been faster.
		missing, err := needed(tx)
		if err != nil {
			return err
		}
		if late = !missing; late {
			return nil
		}
		if user, err = newUser(tx, form.Name, form.Email); err != nil {
			return err
		}
		user.SetPassword(form.Password)
		user.Set(FieldAdmin, true)
		if err := tx.Save(user); err != nil {
			return err
		}
		return setServerName(tx, form.ServerName)
	})
	switch {
	case late:
		return refuse(e, http.StatusConflict, "already_set_up")
	case err != nil:
		return refuseSave(e, err)
	}
	s.finish()
	return apis.RecordAuthResponse(e, user, "", nil)
}
