package gate

import (
	"fmt"
	"net"
	"net/http"
	"net/netip"
	"strings"
	"sync"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

const (
	perMinute = 10
	perHour   = 50
	// perAccount wrong ones in an hour, from anywhere, make every further
	// answer about that account slow. Refusing them would let a stranger
	// lock somebody out.
	perAccount = 100
	slowly     = 2 * time.Second
	// atOnce is how many passwords are compared at the same time. Each takes
	// a processor for a moment.
	atOnce = 2
	// remembered is how many addresses are kept at most.
	remembered = 10_000
)

// guesses remembers wrong passwords.
type guesses struct {
	now   func() time.Time
	turns chan struct{}

	mu    sync.Mutex
	wrong map[string][]time.Time
}

func newGuesses(now func() time.Time) *guesses {
	return &guesses{now: now, turns: make(chan struct{}, atOnce), wrong: map[string][]time.Time{}}
}

// recent returns how many wrong ones there were from who in the last
// minute and hour.
func (g *guesses) recent(who string) (minute, hour int) {
	g.mu.Lock()
	defer g.mu.Unlock()
	now := g.now()
	for _, at := range g.wrong[who] {
		if now.Sub(at) < time.Hour {
			hour++
		}
		if now.Sub(at) < time.Minute {
			minute++
		}
	}
	return minute, hour
}

func (g *guesses) add(who string) {
	g.mu.Lock()
	defer g.mu.Unlock()
	now := g.now()
	if len(g.wrong) >= remembered {
		for key, times := range g.wrong {
			if now.Sub(times[len(times)-1]) >= time.Hour {
				delete(g.wrong, key)
			}
		}
		if len(g.wrong) >= remembered {
			clear(g.wrong)
		}
	}
	times := append(g.wrong[who], now)
	// No more than count.
	g.wrong[who] = times[max(0, len(times)-perAccount):]
}

func (g *guesses) forget(who string) {
	g.mu.Lock()
	defer g.mu.Unlock()
	delete(g.wrong, who)
}

func (g *guesses) signIn(e *core.RequestEvent, client string) error {
	if minute, hour := g.recent(client); minute >= perMinute || hour >= perHour {
		return e.TooManyRequestsError("Too many wrong passwords. Try again later.", nil)
	}
	var form struct {
		Identity string `json:"identity" form:"identity"`
	}
	if err := e.BindBody(&form); err != nil {
		return e.BadRequestError("The request must have an identity and a password.", nil)
	}
	account := fmt.Sprintf("account %.200s", strings.ToLower(strings.TrimSpace(form.Identity)))
	if _, hour := g.recent(account); hour >= perAccount {
		select {
		case <-time.After(slowly):
		case <-e.Request.Context().Done():
			return e.Request.Context().Err()
		}
	}
	select {
	case g.turns <- struct{}{}:
		defer func() { <-g.turns }()
	case <-e.Request.Context().Done():
		return e.Request.Context().Err()
	}
	err := e.Next()
	if err != nil {
		g.add(client)
		g.add(account)
	} else {
		g.forget(account)
	}
	return err
}

// parseProxies reads addresses and ranges. The machine itself is always
// among them: what runs here may say what it likes.
func parseProxies(given []string) ([]netip.Prefix, error) {
	proxies := []netip.Prefix{netip.MustParsePrefix("127.0.0.0/8"), netip.MustParsePrefix("::1/128")}
	for _, text := range given {
		if one, err := netip.ParseAddr(text); err == nil {
			proxies = append(proxies, netip.PrefixFrom(one, one.BitLen()))
			continue
		}
		many, err := netip.ParsePrefix(text)
		if err != nil {
			return nil, fmt.Errorf("--trusted-proxy %s is not an address", text)
		}
		proxies = append(proxies, many)
	}
	return proxies, nil
}

// clientOf names who asks: an address, or for IPv6 the network that one
// household has. A proxy is believed only when it is one of proxies.
func clientOf(r *http.Request, proxies []netip.Prefix) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	at, err := netip.ParseAddr(host)
	if err != nil {
		return host
	}
	at = at.Unmap().WithZone("")
	trusted := func(a netip.Addr) bool {
		for _, p := range proxies {
			if p.Contains(a) {
				return true
			}
		}
		return false
	}
	said := strings.Split(strings.Join(r.Header.Values("X-Forwarded-For"), ","), ",")
	for i := len(said) - 1; i >= 0 && trusted(at); i-- {
		before, err := netip.ParseAddr(strings.TrimSpace(said[i]))
		if err != nil {
			break
		}
		at = before.Unmap().WithZone("")
	}
	if at.Is6() {
		network, _ := at.Prefix(64)
		return network.String()
	}
	return at.String()
}

// Client names who asks, for others that count by it.
func Client(r *http.Request, opts *Options) string {
	proxies, err := parseProxies(opts.Proxies)
	if err != nil {
		proxies = nil
	}
	return clientOf(r, proxies)
}
