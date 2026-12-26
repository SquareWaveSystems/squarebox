package main

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"net/url"
	"os"
	"strings"
	"sync"
	"testing"
)

func mustPolicy(t *testing.T, defaults, operator string) *policy {
	t.Helper()
	p := newPolicy()
	if err := p.load(strings.NewReader(defaults), "default", false); err != nil {
		t.Fatal(err)
	}
	if err := p.load(strings.NewReader(operator), "operator", true); err != nil {
		t.Fatal(err)
	}
	return p
}

func TestShippedListsParse(t *testing.T) {
	p := newPolicy()
	if err := p.loadFile("default-allowlist", false); err != nil {
		t.Fatal(err)
	}
	for _, host := range []string{"github.com", "api.anthropic.com", "registry.npmjs.org", "archive.ubuntu.com"} {
		if !p.allows(host, 443) {
			t.Errorf("%s is missing from the default list", host)
		}
	}
	if err := p.loadFile("allowlist.example", true); err != nil {
		t.Fatal(err)
	}
	if len(p.operator) != 0 {
		t.Error("the example operator list must not allow anything")
	}
}

func TestListMatching(t *testing.T) {
	p := mustPolicy(t, "Example.com # comment\n\n*.suffix.test\nports.test:8443\n", "")
	for _, c := range []struct {
		host string
		port uint16
		want bool
	}{
		{"example.com", 443, true}, {"example.com", 80, true}, {"example.com", 22, false},
		{"www.example.com", 443, false}, {"example.com.evil.test", 443, false}, {"notexample.com", 443, false},
		{"a.suffix.test", 443, true}, {"a.b.suffix.test", 443, true}, {"suffix.test", 443, false},
		{"evilsuffix.test", 443, false}, {"ports.test", 8443, true}, {"ports.test", 443, false}, {"", 443, false},
	} {
		if got := p.allows(c.host, c.port); got != c.want {
			t.Errorf("allows(%q, %d) = %v", c.host, c.port, got)
		}
	}
}

func TestMalformedListsFail(t *testing.T) {
	for _, line := range []string{"*", "*.com", "*.", "a.*.b", "https://example.com", "example.com/path", "exa mple.com",
		"example.com:0", "example.com:99999", "example.com:", "10.0.0.1", "1", "0x7f.1", "foo.0x7f", "[::1]", "-a.com", "a..b"} {
		if err := newPolicy().load(strings.NewReader(line), "list", true); err == nil {
			t.Errorf("accepted %q", line)
		}
	}
}

func TestAddressPolicy(t *testing.T) {
	p := mustPolicy(t, "*.wild.test\npublic.test\n", "registry.lan\n*.corp.test\n")
	for _, c := range []struct {
		host, addrs string
		want        error
	}{
		{"public.test", "93.184.216.34", nil},
		{"public.test", "2606:2800:220:1::1", nil},
		{"public.test", "93.184.216.34 127.0.0.1", errForbidden},
		{"public.test", "93.184.216.34 10.0.0.1", errPrivate},
		{"registry.lan", "192.168.1.5", nil},
		{"registry.lan", "169.254.169.254", errForbidden},
		{"registry.lan", "::ffff:169.254.169.254", errForbidden},
		{"registry.lan", "64:ff9b::a9fe:a9fe", errForbidden},
		{"registry.lan", "2002:a9fe:a9fe::1", errForbidden},
		{"registry.lan", "::1", errForbidden}, {"registry.lan", "::", errForbidden},
		{"registry.lan", "0.0.0.0", errForbidden}, {"registry.lan", "fe80::1%eth0", errForbidden},
		{"registry.lan", "224.0.0.1", errForbidden}, {"registry.lan", "255.255.255.255", errForbidden},
		{"a.corp.test", "10.0.0.1", errPrivate}, {"public.test", "100.100.100.200", errPrivate},
		{"public.test", "fd00:ec2::254", errPrivate}, {"public.test", "::ffff:10.0.0.1", errPrivate},
	} {
		var addrs []netip.Addr
		for _, a := range strings.Fields(c.addrs) {
			addrs = append(addrs, netip.MustParseAddr(a))
		}
		if err := p.checkAddresses(c.host, 443, addrs); !errors.Is(err, c.want) {
			t.Errorf("%s -> %s: got %v, want %v", c.host, c.addrs, err, c.want)
		}
	}
}

type syncBuffer struct {
	sync.Mutex
	bytes.Buffer
}

func (b *syncBuffer) Write(p []byte) (int, error) {
	b.Lock()
	defer b.Unlock()
	return b.Buffer.Write(p)
}
func (b *syncBuffer) String() string { b.Lock(); defer b.Unlock(); return b.Buffer.String() }

const public = "93.184.216.34"

// harness runs a proxy whose resolver maps every name to answer, and whose
// dialer sends the vetted address to origin.
func harness(t *testing.T, p *policy, audit bool, origin, answer string) (*httptest.Server, *syncBuffer, *[]string) {
	t.Helper()
	logs, dialed := &syncBuffer{}, &[]string{}
	handler := newProxy(p, audit, logs)
	handler.resolve = func(context.Context, string) ([]netip.Addr, error) {
		return []netip.Addr{netip.MustParseAddr(answer)}, nil
	}
	handler.dial = func(ctx context.Context, network, address string) (net.Conn, error) {
		*dialed = append(*dialed, address)
		return (&net.Dialer{}).DialContext(ctx, network, origin)
	}
	server := httptest.NewServer(handler)
	t.Cleanup(server.Close)
	return server, logs, dialed
}

func proxied(server *httptest.Server) *http.Client {
	target, _ := url.Parse(server.URL)
	return &http.Client{Transport: &http.Transport{Proxy: http.ProxyURL(target), DisableKeepAlives: true}}
}

func TestPlainHTTP(t *testing.T) {
	origin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, "host=%s auth=%q", r.Host, r.Header.Get("Proxy-Authorization"))
	}))
	defer origin.Close()
	server, logs, dialed := harness(t, mustPolicy(t, "ok.test\n", ""), false, origin.Listener.Addr().String(), public)

	conn, err := net.Dial("tcp", server.Listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	io.WriteString(conn, "GET http://ok.test/ HTTP/1.1\r\nHost: fronted.test\r\nProxy-Authorization: secret\r\n\r\n")
	response, err := http.ReadResponse(bufio.NewReader(conn), nil)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(response.Body)
	if string(body) != `host=ok.test auth=""` {
		t.Errorf("origin saw %s", body)
	}
	if len(*dialed) != 1 || (*dialed)[0] != public+":80" {
		t.Errorf("dialed %v, want only the vetted address", *dialed)
	}
	response, err = proxied(server).Get("http://no.test/")
	if err != nil || response.StatusCode != http.StatusForbidden {
		t.Errorf("unlisted host: %v %v", response, err)
	}
	if len(*dialed) != 1 {
		t.Error("a denied request reached the dialer")
	}
	if got := logs.String(); !strings.Contains(got, "ALLOW GET ok.test") || !strings.Contains(got, "DENY GET no.test") {
		t.Errorf("log: %s", got)
	}
}

func TestConnectTunnel(t *testing.T) {
	origin := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { io.WriteString(w, "tls-ok") }))
	defer origin.Close()
	server, _, _ := harness(t, mustPolicy(t, "example.com\n", ""), false, origin.Listener.Addr().String(), public)
	client := origin.Client() // trusts the origin's certificate for example.com
	target, _ := url.Parse(server.URL)
	client.Transport.(*http.Transport).Proxy = http.ProxyURL(target)
	response, err := client.Get("https://example.com/")
	if err != nil {
		t.Fatal(err)
	}
	if body, _ := io.ReadAll(response.Body); string(body) != "tls-ok" {
		t.Errorf("got %q", body)
	}
	if _, err := client.Get("https://denied.test/"); err == nil {
		t.Error("CONNECT to an unlisted host succeeded")
	}
}

func connectStatus(t *testing.T, server *httptest.Server, target string) int {
	t.Helper()
	conn, err := net.Dial("tcp", server.Listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	fmt.Fprintf(conn, "CONNECT %s HTTP/1.1\r\nHost: github.com:443\r\n\r\n", target)
	response, err := http.ReadResponse(bufio.NewReader(conn), nil)
	if err != nil {
		t.Fatal(err)
	}
	return response.StatusCode
}

func TestAuditMode(t *testing.T) {
	origin := httptest.NewServer(http.NotFoundHandler())
	defer origin.Close()
	server, logs, _ := harness(t, mustPolicy(t, "ok.test\n", ""), true, origin.Listener.Addr().String(), public)
	if status := connectStatus(t, server, "other.test:22"); status != http.StatusOK {
		t.Errorf("audit mode refused an unlisted host: %d", status)
	}
	if !strings.Contains(logs.String(), "WOULD-DENY CONNECT other.test port=22") {
		t.Errorf("log: %s", logs.String())
	}
	for _, literal := range []string{"169.254.169.254:80", "127.0.0.1:3128", "[::1]:80", "[::ffff:169.254.169.254]:80", "10.0.0.1:80"} {
		if status := connectStatus(t, server, literal); status != http.StatusForbidden {
			t.Errorf("audit mode: %s returned %d", literal, status)
		}
	}
}

func TestAllowlistModeRefusals(t *testing.T) {
	origin := httptest.NewServer(http.NotFoundHandler())
	defer origin.Close()
	server, _, dialed := harness(t, mustPolicy(t, "ok.test\n", ""), false, origin.Listener.Addr().String(), "169.254.169.254")
	// ok.test is listed but resolves to the metadata address; the rest are not listed.
	for _, target := range []string{"ok.test:443", "OK.test.:443", public + ":443", "2130706433:80", "github.com:443", "ok.test:22"} {
		if status := connectStatus(t, server, target); status != http.StatusForbidden {
			t.Errorf("%s returned %d", target, status)
		}
	}
	if len(*dialed) != 0 {
		t.Errorf("dialed %v", *dialed)
	}
}

func TestUnreadableListFails(t *testing.T) {
	if err := newPolicy().loadFile(t.TempDir()+"/missing", true); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("got %v", err)
	}
}
