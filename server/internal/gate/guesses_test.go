package gate

import (
	"testing"
	"time"
)

func TestWrongPasswordsAreForgottenWithTime(t *testing.T) {
	now := time.Now()
	g := newGuesses(func() time.Time { return now })
	for range 12 {
		g.add("a")
	}
	if minute, hour := g.recent("a"); minute != 12 || hour != 12 {
		t.Fatal(minute, hour)
	}
	if minute, _ := g.recent("b"); minute != 0 {
		t.Fatal("somebody else pays for it")
	}
	now = now.Add(2 * time.Minute)
	if minute, hour := g.recent("a"); minute != 0 || hour != 12 {
		t.Fatal(minute, hour)
	}
	now = now.Add(time.Hour)
	if _, hour := g.recent("a"); hour != 0 {
		t.Fatal(hour)
	}
	for i := range 3 * remembered {
		g.add(string(rune(i)) + "x")
	}
	if len(g.wrong) > remembered {
		t.Fatal("it grows without end")
	}
}
