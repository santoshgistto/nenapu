// Package gate decides what may come in at all, before anything reads a
// request: how much and for how long, how often somebody may guess a
// password, and which of PocketBase's own doors stay shut.
package gate

import (
	"io"
	"math"
	"net/http"
	"regexp"
	"strings"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/hook"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/router"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/security"
)

const (
	// guestBody is for setting up and signing in.
	guestBody = 64 << 10
	// wordsBody is for everything that is not a file. Trying a grouping of
	// faces is the largest that an app sends, with about 2 MB.
	wordsBody = 8 << 20

	// general is how long a request may take. A file may take as long as it
	// needs, as long as something arrives within quiet.
	general   = 5 * time.Minute
	guestTime = 30 * time.Second
	quiet     = 2 * time.Minute
	// working is for the server, after a file has arrived.
	working = 30 * time.Minute
)

// Options are chosen when the server starts.
type Options struct {
	// Dashboard leaves PocketBase's own routes open, for maintenance.
	Dashboard bool
	// Proxies are the addresses of machines in front of this server, that
	// are believed when they say for whom they ask.
	Proxies []string

	// Now is replaced in tests.
	Now func() time.Time
}

func (o *Options) now() time.Time {
	if o.Now != nil {
		return o.Now()
	}
	return time.Now()
}

var (
	// Nenapu sends no mail, and asks for a password in one way only.
	unused = regexp.MustCompile(`^/api/(realtime|batch)(/|$)|^/api/collections/[^/]+/` +
		`(request-|confirm-|auth-with-oauth2|auth-with-otp)`)
	maintenance = regexp.MustCompile(`^/api/(settings|logs|backups|crons|sql)(/|$)|^/api/collections/_superusers/`)
	upload      = regexp.MustCompile(`^/api/collections/assets/records/?$|^/api/nenapu/assets/[^/]+/original$`)
	signIn      = regexp.MustCompile(`^/api/collections/[^/]+/auth-with-password/?$`)
	// ownPassword is all that a temporary password is good for.
	ownPassword = regexp.MustCompile(`^/api/(collections/users/(auth-|records/)|nenapu/(version|setup)$|health$)`)
)

// Register attaches the gate to app.
func Register(app core.App, opts *Options) {
	guesses := newGuesses(opts.now)
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		if se.Server != nil {
			se.Server.ReadTimeout, se.Server.WriteTimeout = general, general
		}
		proxies, err := parseProxies(opts.Proxies)
		if err != nil {
			return err
		}
		se.Router.Bind(&hook.Handler[*core.RequestEvent]{
			Id: "nenapuGate",
			// Once it is known who asks, and before anything is read.
			Priority: apis.DefaultLoadAuthTokenMiddlewarePriority + 6,
			Func: func(e *core.RequestEvent) error {
				path := e.Request.URL.Path
				if unused.MatchString(path) || !opts.Dashboard && maintenance.MatchString(path) {
					return e.NotFoundError("", nil)
				}
				if !opts.Dashboard && (e.HasSuperuserAuth() || superuserLink(e)) {
					// From a time when the dashboard was open.
					return e.ForbiddenError("", nil)
				}
				if e.Auth != nil && e.Auth.GetBool("must_change_password") && !ownPassword.MatchString(path) {
					return e.ForbiddenError("Choose your own password first.", nil)
				}
				if err := limitBody(e); err != nil {
					return err
				}
				if e.Request.Method == http.MethodPost && signIn.MatchString(path) {
					return guesses.signIn(e, clientOf(e.Request, proxies))
				}
				return e.Next()
			},
		})
		return se.Next()
	})
}

// superuserLink tells whether a file is asked for with a superuser's link.
func superuserLink(e *core.RequestEvent) bool {
	token := e.Request.URL.Query().Get("token")
	if token == "" {
		return false
	}
	claims, err := security.ParseUnverifiedJWT(token)
	if err != nil {
		return false
	}
	superusers, err := e.App.FindCachedCollectionByNameOrId(core.CollectionNameSuperusers)
	return err != nil || claims[core.TokenClaimCollectionId] == superusers.Id
}

func limitBody(e *core.RequestEvent) error {
	r := e.Request
	control := http.NewResponseController(e.Response)
	if strings.HasPrefix(r.URL.Path, "/api/files/") {
		e.Response = &sending{ResponseWriter: e.Response, control: control}
		return nil
	}
	if r.Body == nil || r.Body == http.NoBody {
		return nil
	}
	if e.Auth == nil {
		if r.ContentLength > guestBody {
			// Also for a phone whose session has just ended.
			return e.UnauthorizedError("Sign in first.", nil)
		}
		_ = control.SetReadDeadline(time.Now().Add(guestTime))
		return limit(e, guestBody)
	}
	if !strings.HasPrefix(r.Header.Get("Content-Type"), "multipart/") {
		return limit(e, wordsBody)
	}
	// PocketBase keeps every body once more on the disk, to read it again.
	// A form is read once.
	if kept, ok := r.Body.(*router.RereadableReadCloser); ok {
		r.Body = kept.ReadCloser
	}
	if !upload.MatchString(r.URL.Path) && r.Method != http.MethodPatch {
		return limit(e, wordsBody)
	}
	r.Body = &arriving{ReadCloser: r.Body, control: control}
	return nil
}

func limit(e *core.RequestEvent, n int64) error {
	if e.Request.ContentLength > n {
		return apis.ErrRequestEntityTooLarge
	}
	e.Request.Body = &limited{ReadCloser: e.Request.Body, left: n}
	return nil
}

// limited is a body of at most so many bytes. It can be read again, as
// PocketBase does.
type limited struct {
	io.ReadCloser
	left int64
}

func (l *limited) Read(b []byte) (int, error) {
	n, err := l.ReadCloser.Read(b)
	if l.left -= int64(n); l.left < 0 {
		return 0, apis.ErrRequestEntityTooLarge
	}
	return n, err
}

func (l *limited) Reread() {
	if again, ok := l.ReadCloser.(router.Rereader); ok {
		again.Reread()
	}
	// It has been counted once.
	l.left = math.MaxInt64
}

// arriving gives a file more time with everything that arrives of it.
type arriving struct {
	io.ReadCloser
	control *http.ResponseController
	next    time.Time
}

func (a *arriving) Read(b []byte) (int, error) {
	if now := time.Now(); now.After(a.next) {
		a.next = now.Add(quiet / 10)
		_ = a.control.SetReadDeadline(now.Add(quiet))
		_ = a.control.SetWriteDeadline(now.Add(working))
	}
	return a.ReadCloser.Read(b)
}

// sending gives a file more time with everything that is taken of it.
type sending struct {
	http.ResponseWriter
	control *http.ResponseController
	next    time.Time
}

func (s *sending) Write(b []byte) (int, error) {
	if now := time.Now(); now.After(s.next) {
		s.next = now.Add(quiet / 10)
		_ = s.control.SetWriteDeadline(now.Add(quiet))
	}
	return s.ResponseWriter.Write(b)
}

func (s *sending) Unwrap() http.ResponseWriter { return s.ResponseWriter }
