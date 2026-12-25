package accounts

import (
	"net"
	"strings"
)

// networkCard is one of this machine's connections.
type networkCard struct {
	name  string
	flags net.Flags
	ips   []net.IP
}

// homeAddress returns the address other devices on the home network
// reach this machine at, or "" when it has none.
func homeAddress() string {
	var cards []networkCard
	found, _ := net.Interfaces()
	for _, f := range found {
		card := networkCard{name: f.Name, flags: f.Flags}
		addresses, _ := f.Addrs()
		for _, address := range addresses {
			if at, ok := address.(*net.IPNet); ok {
				card.ips = append(card.ips, at.IP)
			}
		}
		cards = append(cards, card)
	}
	return chooseAddress(routeAddress(), cards)
}

// routeAddress returns the address this machine uses towards the
// internet. Nothing is sent: asking for a route is enough.
func routeAddress() net.IP {
	conn, err := net.Dial("udp4", "192.0.2.1:9")
	if err != nil {
		return nil
	}
	defer conn.Close()
	if at, ok := conn.LocalAddr().(*net.UDPAddr); ok && !at.IP.IsLoopback() {
		return at.IP
	}
	return nil
}

// chooseAddress prefers a home-network address. The way to the internet
// tells which one when there are several, but not by itself: a VPN takes
// that way over, and phones at home cannot reach a VPN's address.
func chooseAddress(route net.IP, cards []networkCard) string {
	first := ""
	for _, card := range cards {
		if card.flags&net.FlagUp == 0 || card.flags&(net.FlagLoopback|net.FlagPointToPoint) != 0 || isVirtual(card.name) {
			continue
		}
		for _, ip := range card.ips {
			if ip.To4() == nil || !ip.IsPrivate() {
				continue
			}
			if ip.Equal(route) {
				return ip.String()
			}
			if first == "" {
				first = ip.String()
			}
		}
	}
	if first == "" && route != nil {
		return route.String()
	}
	return first
}

// isVirtual reports whether a connection only leads to containers,
// virtual machines or a VPN on this same machine.
func isVirtual(name string) bool {
	for _, prefix := range []string{"docker", "br-", "bridge", "veth", "virbr", "vmnet", "vboxnet", "utun", "tun", "tailscale", "wg"} {
		if strings.HasPrefix(name, prefix) {
			return true
		}
	}
	return false
}
