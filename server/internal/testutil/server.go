package testutil

import (
	"bytes"
	"encoding/json"
	"io"
	"mime/multipart"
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
	return s.send(as, method, path, "application/json", &b)
}

func (s *Server) send(as *core.Record, method, path, kind string, body io.Reader) (int, map[string]any) {
	s.t.Helper()
	req := httptest.NewRequest(method, "/api/"+path, body)
	req.Header.Set("Content-Type", kind)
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

// Send sends a form with a file, and returns the answer.
func (s *Server) Send(as *core.Record, method, path string, fields map[string]string, field, name string, file []byte) (int, map[string]any) {
	s.t.Helper()
	var b bytes.Buffer
	form := multipart.NewWriter(&b)
	for key, value := range fields {
		if err := form.WriteField(key, value); err != nil {
			s.t.Fatal(err)
		}
	}
	part, err := form.CreateFormFile(field, name)
	if err != nil {
		s.t.Fatal(err)
	}
	if _, err := part.Write(file); err != nil {
		s.t.Fatal(err)
	}
	if err := form.Close(); err != nil {
		s.t.Fatal(err)
	}
	return s.send(as, method, path, form.FormDataContentType(), &b)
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
