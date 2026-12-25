package accounts

import (
	"net"
	"testing"
)

func TestChooseAddress(t *testing.T) {
	const lan, tunnel = net.FlagUp | net.FlagBroadcast, net.FlagUp | net.FlagPointToPoint
	card := func(name string, flags net.Flags, ips ...string) networkCard {
		c := networkCard{name: name, flags: flags}
		for _, ip := range ips {
			c.ips = append(c.ips, net.ParseIP(ip))
		}
		return c
	}
	wifi := card("en0", lan, "fe80::1", "192.168.1.20")
	for name, c := range map[string]struct {
		route string
		cards []networkCard
		want  string
	}{
		"plain":                {"192.168.1.20", []networkCard{wifi}, "192.168.1.20"},
		"VPN takes the route":  {"100.64.0.1", []networkCard{card("utun4", tunnel, "100.64.0.1"), wifi}, "192.168.1.20"},
		"VPN on a home range":  {"10.8.0.2", []networkCard{card("utun4", tunnel, "10.8.0.2"), wifi}, "192.168.1.20"},
		"route decides of two": {"10.0.0.5", []networkCard{wifi, card("en1", lan, "10.0.0.5")}, "10.0.0.5"},
		"not a container's":    {"100.64.0.1", []networkCard{card("docker0", lan, "172.17.0.1"), card("bridge100", lan, "192.168.64.1"), wifi}, "192.168.1.20"},
		"not one that is off":  {"100.64.0.1", []networkCard{card("en1", net.FlagBroadcast, "192.168.9.9"), wifi}, "192.168.1.20"},
		"no internet":          {"", []networkCard{wifi}, "192.168.1.20"},
		"only a VPN":           {"100.64.0.1", []networkCard{card("utun4", tunnel, "100.64.0.1")}, "100.64.0.1"},
		"a rented server":      {"203.0.113.7", []networkCard{card("eth0", lan, "203.0.113.7"), card("docker0", lan, "172.17.0.1")}, "203.0.113.7"},
		"nothing":              {"", nil, ""},
	} {
		if got := chooseAddress(net.ParseIP(c.route), c.cards); got != c.want {
			t.Errorf("%s: got %q, want %q", name, got, c.want)
		}
	}
}
