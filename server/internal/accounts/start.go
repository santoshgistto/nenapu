package accounts

import (
	"net"
	"net/url"
	"strings"
)

// Start is what the terminal says once the server runs.
type Start struct {
	// URL is where it listens, as PocketBase gives it.
	URL string
	// Address is this machine's own on the home network, if it has one.
	Address string
	// Program is how the server was started.
	Program string
	// Code is for setting up. Empty when that is done.
	Code string
	// Dashboard is whether PocketBase's dashboard is open.
	Dashboard bool
}

func (s Start) String() string {
	at, onlyHere := s.reachable()
	var b strings.Builder
	b.WriteString("\n")
	if s.Code == "" {
		b.WriteString("Nenapu is running: " + at + "\n")
	} else {
		code := s.Code[:4] + "-" + s.Code[4:]
		b.WriteString("Nenapu is running. Set it up here:\n" + at + "/#/setup?code=" + code + "\n\n" +
			"Setting up from the phone app? The code is " + code + "\n")
	}
	if onlyHere {
		b.WriteString("\nOnly this machine can reach it. To let phones in, stop it and start it with:\n" +
			s.Program + " serve --http 0.0.0.0:8090\n")
	}
	if s.Dashboard {
		b.WriteString("\nPocketBase's dashboard is open: " + at + "/_/\n")
	}
	b.WriteString("\n")
	return b.String()
}

// reachable returns the address to open, and whether it only works on
// this machine.
func (s Start) reachable() (string, bool) {
	u, err := url.Parse(s.URL)
	if err != nil {
		return s.URL, false
	}
	host := u.Hostname()
	ip := net.ParseIP(host)
	switch {
	case host == "" || ip != nil && ip.IsUnspecified():
		address := s.Address
		if address == "" {
			address = "127.0.0.1"
		}
		u.Host = address
		if port := portOf(s.URL); port != "" {
			u.Host = net.JoinHostPort(address, port)
		}
		return u.String(), false
	case host == "localhost" || ip != nil && ip.IsLoopback():
		return s.URL, true
	}
	return s.URL, false
}

func portOf(raw string) string {
	u, err := url.Parse(raw)
	if err != nil {
		return ""
	}
	return u.Port()
}

// homeAddress returns the address other devices on the network reach
// this machine at. Nothing is sent: asking for a route is enough.
func homeAddress() string {
	conn, err := net.Dial("udp4", "192.0.2.1:9")
	if err != nil {
		return ""
	}
	defer conn.Close()
	if at, ok := conn.LocalAddr().(*net.UDPAddr); ok && !at.IP.IsLoopback() {
		return at.IP.String()
	}
	return ""
}
