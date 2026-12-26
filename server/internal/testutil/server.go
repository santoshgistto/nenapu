package testutil

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// Server answers requests to app, for tests that make many of them.
type Server struct {
	t   testing.TB
	mux http.Handler
}

func Serve(t testing.TB, app core.App) *Server {
	t.Helper()
	r, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	s := &Server{t: t}
	if err := app.OnServe().Trigger(&core.ServeEvent{App: app, Router: r}, func(e *core.ServeEvent) error {
		s.mux, err = e.Router.BuildMux()
		return err
	}); err != nil {
		t.Fatal(err)
	}
	return s
}

// Call sends body as JSON to a path under /api/, and returns the answer.
func (s *Server) Call(as *core.Record, method, path string, body any) (int, map[string]any) {
	s.t.Helper()
	var b bytes.Buffer
	if body != nil {
		if err := json.NewEncoder(&b).Encode(body); err != nil {
			s.t.Fatal(err)
		}
	}
	req := httptest.NewRequest(method, "/api/"+path, &b)
	req.Header.Set("Content-Type", "application/json")
	if as != nil {
		req.Header.Set("Authorization", AuthToken(s.t, as))
	}
	res := httptest.NewRecorder()
	s.mux.ServeHTTP(res, req)
	var answer map[string]any
	if res.Body.Len() > 0 {
		if err := json.Unmarshal(res.Body.Bytes(), &answer); err != nil {
			s.t.Fatalf("%s %s: %d %s", method, path, res.Code, res.Body)
		}
	}
	return res.Code, answer
}

// Must is Call for a request that has to succeed.
func (s *Server) Must(as *core.Record, method, path string, body any) map[string]any {
	s.t.Helper()
	code, answer := s.Call(as, method, path, body)
	if code != http.StatusOK && code != http.StatusNoContent {
		s.t.Fatalf("%s %s: %d %v", method, path, code, answer)
	}
	return answer
}
