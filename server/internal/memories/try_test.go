package memories_test

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"nenapu/server/internal/memories"
	"nenapu/server/internal/testutil"
)

func (s *server) try(args ...string) (page string, err error) {
	s.t.Helper()
	file := filepath.Join(s.t.TempDir(), "page.html")
	cmd := memories.Commands(s.app)[0]
	cmd.SetArgs(append([]string{file}, args...))
	cmd.SetOut(&bytes.Buffer{})
	cmd.SetErr(&bytes.Buffer{})
	if err := cmd.Execute(); err != nil {
		return "", err
	}
	raw, err := os.ReadFile(file)
	if err != nil {
		s.t.Fatal(err)
	}
	return string(raw), nil
}

func TestTryingIt(t *testing.T) {
	s := start(t)
	if _, err := s.try(); err == nil {
		t.Error("a page without photos")
	}
	b := testutil.CreateUser(t, s.app, "b@example.com")
	s.add(b, "2024-05-05 12:00:00", "2024-05-06 12:00:00")
	if page, err := s.try(); err != nil || !strings.Contains(page, "no day with at least 3") {
		t.Error(err)
	}
	s.add(s.a, day("2024-12-25")...)
	s.add(s.a, day("2023-12-24")...)
	page, err := s.try()
	if err != nil || !strings.Contains(page, "2. 25 December 2024") || !strings.Contains(page, "6 photos and videos") {
		t.Error("not the account with the most photos", err)
	}
	if page, err := s.try("--email", "b@example.com"); err != nil || !strings.Contains(page, "2 photos and videos") {
		t.Error(err)
	}
	if _, err := s.try("--email", "c@example.com"); err == nil {
		t.Error("an account that does not exist")
	}
}
