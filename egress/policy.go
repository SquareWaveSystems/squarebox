package main

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"net/netip"
	"os"
	"regexp"
	"strconv"
	"strings"
)

// One DNS name of at least one label, already lower-cased. A numeric final
// label is rejected separately because resolvers can read it as an IPv4 address.
var hostnamePattern = regexp.MustCompile(`^[a-z0-9_]([a-z0-9_-]{0,61}[a-z0-9_])?(\.[a-z0-9_]([a-z0-9_-]{0,61}[a-z0-9_])?)*$`)

type portSet map[uint16]bool

// policy is the effective allowlist. Entries without a port cover 80 and 443.
type policy struct {
	exact    map[string]portSet
	suffix   map[string]portSet
	operator map[string]portSet // exact operator entries; these may be private
}

func newPolicy() *policy {
	return &policy{exact: map[string]portSet{}, suffix: map[string]portSet{}, operator: map[string]portSet{}}
}

func validHostname(host string) bool {
	if len(host) > 253 || !hostnamePattern.MatchString(host) {
		return false
	}
	last := host[strings.LastIndexByte(host, '.')+1:]
	return strings.Trim(last, "0123456789") != "" && !strings.HasPrefix(last, "0x")
}

func normalizeHost(host string) string {
	return strings.TrimSuffix(strings.ToLower(host), ".")
}

func add(set map[string]portSet, host string, ports []uint16) {
	if set[host] == nil {
		set[host] = portSet{}
	}
	for _, port := range ports {
		set[host][port] = true
	}
}

// load reads one list: a hostname or *.suffix per line, each with an optional
// :port. Any malformed line is an error, so a typo stops the proxy instead of
// silently changing the policy.
func (p *policy) load(r io.Reader, name string, operator bool) error {
	scanner := bufio.NewScanner(r)
	for line := 1; scanner.Scan(); line++ {
		entry, _, _ := strings.Cut(scanner.Text(), "#")
		entry = strings.TrimSpace(entry)
		if entry == "" {
			continue
		}
		ports := []uint16{80, 443}
		host := entry
		if h, rawPort, found := strings.Cut(entry, ":"); found {
			port, err := strconv.ParseUint(rawPort, 10, 16)
			if err != nil || port == 0 {
				return fmt.Errorf("%s:%d: invalid port in %q", name, line, entry)
			}
			host, ports = h, []uint16{uint16(port)}
		}
		wildcard := strings.HasPrefix(host, "*.")
		host = normalizeHost(strings.TrimPrefix(host, "*."))
		if !validHostname(host) || (wildcard && !strings.Contains(host, ".")) {
			return fmt.Errorf("%s:%d: %q is not a hostname or *.suffix pattern", name, line, entry)
		}
		if wildcard {
			add(p.suffix, host, ports)
			continue
		}
		add(p.exact, host, ports)
		if operator {
			add(p.operator, host, ports)
		}
	}
	return scanner.Err()
}

func (p *policy) loadFile(path string, operator bool) error {
	file, err := os.Open(path)
	if err != nil {
		return err
	}
	defer file.Close()
	return p.load(file, path, operator)
}

// allows reports whether host:port is listed. *.example.com covers names below
// example.com but not example.com itself.
func (p *policy) allows(host string, port uint16) bool {
	if p.exact[host][port] {
		return true
	}
	for rest := host; ; {
		_, parent, found := strings.Cut(rest, ".")
		if !found {
			return false
		}
		if p.suffix[parent][port] {
			return true
		}
		rest = parent
	}
}

func prefixes(values ...string) []netip.Prefix {
	out := make([]netip.Prefix, len(values))
	for i, value := range values {
		out[i] = netip.MustParsePrefix(value)
	}
	return out
}

var (
	// Never reachable, whatever the allowlist or mode says. The IPv6
	// translation and tunnel ranges can embed any of the IPv4 ones.
	forbiddenRanges = prefixes("0.0.0.0/8", "127.0.0.0/8", "169.254.0.0/16", "192.0.0.0/24", "224.0.0.0/3",
		"::/96", "64:ff9b::/96", "64:ff9b:1::/48", "2001::/32", "2002::/16", "fe80::/10", "fec0::/10", "ff00::/8")
	// Reachable only through an exact operator hostname.
	privateRanges = prefixes("10.0.0.0/8", "100.64.0.0/10", "172.16.0.0/12", "192.168.0.0/16", "198.18.0.0/15", "fc00::/7")
)

func within(addr netip.Addr, ranges []netip.Prefix) bool {
	for _, prefix := range ranges {
		if prefix.Contains(addr) {
			return true
		}
	}
	return false
}

var (
	errForbidden = errors.New("address is loopback, link-local, or reserved")
	errPrivate   = errors.New("private address without an exact operator entry")
)

// checkAddresses refuses the whole answer when any address is out of bounds,
// so a name cannot mix a public address with an internal one.
func (p *policy) checkAddresses(host string, port uint16, addrs []netip.Addr) error {
	for _, addr := range addrs {
		addr = addr.Unmap().WithZone("")
		if within(addr, forbiddenRanges) {
			return errForbidden
		}
		if within(addr, privateRanges) && !p.operator[host][port] {
			return errPrivate
		}
	}
	return nil
}
