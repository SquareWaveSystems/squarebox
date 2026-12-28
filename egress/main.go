// Command egress-proxy is squarebox's egress filter (ADR 0013). It is the only
// route out of a container attached to an internal network. It filters CONNECT
// and plain HTTP by destination hostname and port, never terminates TLS, and
// connects only to the addresses it vetted, so DNS cannot change between the
// check and the connection.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"
)

type resolver func(ctx context.Context, host string) ([]netip.Addr, error)

type proxy struct {
	policy  *policy
	audit   bool
	resolve resolver
	dial    func(ctx context.Context, network, address string) (net.Conn, error)
	log     *log.Logger
	slots   chan struct{}
}

func newProxy(p *policy, audit bool, out io.Writer) *proxy {
	dialer := &net.Dialer{Timeout: 15 * time.Second, KeepAlive: 30 * time.Second}
	return &proxy{
		policy: p,
		audit:  audit,
		resolve: func(ctx context.Context, host string) ([]netip.Addr, error) {
			return net.DefaultResolver.LookupNetIP(ctx, "ip", host)
		},
		dial:  dialer.DialContext,
		log:   log.New(out, "", 0),
		slots: make(chan struct{}, 1024),
	}
}

// record writes one line per decision. The host comes from the client, so it
// is quoted unless it is a plain hostname or address.
func (p *proxy) record(verdict, method, host string, port uint16, reason string) {
	if !validHostname(host) {
		if _, err := netip.ParseAddr(host); err != nil {
			host = strconv.Quote(host)
		}
	}
	p.log.Printf("%s %s %s %s port=%d %s", time.Now().UTC().Format(time.RFC3339), verdict, method, host, port, reason)
}

// authorize applies the policy and returns the vetted addresses.
func (p *proxy) authorize(ctx context.Context, method, rawHost string, port uint16) ([]netip.Addr, int, error) {
	host := normalizeHost(rawHost)
	listed := p.policy.allows(host, port)
	if !listed && !p.audit {
		p.record("DENY", method, host, port, "not on the allowlist")
		return nil, http.StatusForbidden, fmt.Errorf("%s port %d is not on the allowlist", host, port)
	}
	var addrs []netip.Addr
	if literal, err := netip.ParseAddr(host); err == nil {
		addrs = []netip.Addr{literal}
	} else if !validHostname(host) {
		p.record("DENY", method, host, port, "invalid hostname")
		return nil, http.StatusBadRequest, errors.New("invalid hostname")
	} else {
		lookup, cancel := context.WithTimeout(ctx, 10*time.Second)
		defer cancel()
		// The trailing dot stops resolv.conf search domains from redirecting
		// the name. Single-label names need the runtime's or host's search list.
		query := host
		if strings.Contains(host, ".") {
			query += "."
		}
		addrs, err = p.resolve(lookup, query)
		if err != nil || len(addrs) == 0 {
			p.record("ERROR", method, host, port, "name resolution failed")
			return nil, http.StatusBadGateway, fmt.Errorf("could not resolve %s", host)
		}
	}
	if err := p.policy.checkAddresses(host, port, addrs); err != nil {
		p.record("DENY", method, host, port, err.Error())
		return nil, http.StatusForbidden, fmt.Errorf("%s: %w", host, err)
	}
	if listed {
		p.record("ALLOW", method, host, port, "listed")
	} else {
		p.record("WOULD-DENY", method, host, port, "not on the allowlist")
	}
	return addrs, 0, nil
}

func (p *proxy) connect(ctx context.Context, addrs []netip.Addr, port uint16) (net.Conn, error) {
	var last error
	for _, addr := range addrs {
		conn, err := p.dial(ctx, "tcp", netip.AddrPortFrom(addr.Unmap(), port).String())
		if err == nil {
			return conn, nil
		}
		last = err
	}
	return nil, last
}

func (p *proxy) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	select {
	case p.slots <- struct{}{}:
		defer func() { <-p.slots }()
	default:
		http.Error(w, "squarebox egress: too many connections", http.StatusServiceUnavailable)
		return
	}
	if r.Method == http.MethodConnect {
		p.serveConnect(w, r)
		return
	}
	p.serveHTTP(w, r)
}

func refuse(w http.ResponseWriter, status int, err error) {
	w.Header().Set("X-Squarebox-Egress", "denied")
	http.Error(w, "squarebox egress: "+err.Error(), status)
}

func splitTarget(hostport string, fallback uint16) (string, uint16, error) {
	u := url.URL{Host: hostport}
	host, rawPort := u.Hostname(), u.Port()
	if host == "" {
		return "", 0, errors.New("missing host")
	}
	if rawPort == "" {
		if fallback == 0 {
			return "", 0, errors.New("missing port")
		}
		return host, fallback, nil
	}
	port, err := strconv.ParseUint(rawPort, 10, 16)
	if err != nil || port == 0 {
		return "", 0, errors.New("invalid port")
	}
	return host, uint16(port), nil
}

func (p *proxy) serveConnect(w http.ResponseWriter, r *http.Request) {
	host, port, err := splitTarget(r.Host, 0)
	if err != nil {
		refuse(w, http.StatusBadRequest, err)
		return
	}
	addrs, status, err := p.authorize(r.Context(), r.Method, host, port)
	if err != nil {
		refuse(w, status, err)
		return
	}
	upstream, err := p.connect(r.Context(), addrs, port)
	if err != nil {
		refuse(w, http.StatusBadGateway, fmt.Errorf("could not connect to %s", host))
		return
	}
	defer upstream.Close()
	client, buffered, err := http.NewResponseController(w).Hijack()
	if err != nil {
		refuse(w, http.StatusInternalServerError, errors.New("connection cannot be tunneled"))
		return
	}
	defer client.Close()
	client.SetDeadline(time.Time{})
	if _, err := io.WriteString(client, "HTTP/1.1 200 Connection established\r\n\r\n"); err != nil {
		return
	}
	done := make(chan struct{})
	go func() {
		defer close(done)
		io.Copy(upstream, buffered) // includes bytes the client sent early
		closeWrite(upstream)
	}()
	io.Copy(client, upstream)
	// The server has finished, so nothing can answer the client any more.
	client.Close()
	<-done
}

func closeWrite(conn net.Conn) {
	if half, ok := conn.(interface{ CloseWrite() error }); ok {
		half.CloseWrite()
		return
	}
	conn.Close()
}

var hopByHop = []string{"Connection", "Proxy-Connection", "Keep-Alive", "Proxy-Authenticate",
	"Proxy-Authorization", "Te", "Trailer", "Transfer-Encoding", "Upgrade"}

func stripHopByHop(h http.Header) {
	for _, value := range h.Values("Connection") {
		for _, name := range strings.Split(value, ",") {
			h.Del(strings.TrimSpace(name))
		}
	}
	for _, name := range hopByHop {
		h.Del(name)
	}
}

func (p *proxy) serveHTTP(w http.ResponseWriter, r *http.Request) {
	if r.URL.Scheme != "http" || r.URL.Host == "" {
		refuse(w, http.StatusBadRequest, errors.New("this is an HTTP proxy; send CONNECT or an absolute http:// URL"))
		return
	}
	host, port, err := splitTarget(r.URL.Host, 80)
	if err != nil {
		refuse(w, http.StatusBadRequest, err)
		return
	}
	addrs, status, err := p.authorize(r.Context(), r.Method, host, port)
	if err != nil {
		refuse(w, status, err)
		return
	}
	// One transport per request: its dialer is bound to this request's vetted
	// addresses, so a pooled connection can never serve another destination.
	transport := &http.Transport{
		DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
			return p.connect(ctx, addrs, port)
		},
		DisableKeepAlives:  true,
		DisableCompression: true,
	}
	out := r.Clone(r.Context())
	out.RequestURI = ""
	// The Host header must match the vetted destination.
	out.Host = r.URL.Host
	stripHopByHop(out.Header)
	response, err := transport.RoundTrip(out)
	if err != nil {
		refuse(w, http.StatusBadGateway, fmt.Errorf("request to %s failed", host))
		return
	}
	defer response.Body.Close()
	stripHopByHop(response.Header)
	for name, values := range response.Header {
		w.Header()[name] = values
	}
	w.WriteHeader(response.StatusCode)
	io.Copy(w, response.Body)
}

func check(address string) error {
	_, port, err := net.SplitHostPort(address)
	if err != nil {
		return err
	}
	conn, err := net.DialTimeout("tcp", net.JoinHostPort("127.0.0.1", port), 2*time.Second)
	if err != nil {
		return err
	}
	return conn.Close()
}

func run() error {
	mode := flag.String("mode", "", "allowlist or audit")
	defaults := flag.String("default-list", "/usr/local/lib/squarebox/egress/default-allowlist", "allowlist shipped with this image")
	operator := flag.String("operator-list", "", "operator allowlist")
	listen := flag.String("listen", ":3128", "listen address")
	healthcheck := flag.Bool("check", false, "exit 0 when a proxy in this container accepts connections")
	flag.Parse()
	if *healthcheck {
		return check(*listen)
	}
	if *mode != "allowlist" && *mode != "audit" {
		return fmt.Errorf("-mode must be allowlist or audit (got %q)", *mode)
	}
	p := newPolicy()
	if err := p.loadFile(*defaults, false); err != nil {
		return err
	}
	if *operator != "" {
		if err := p.loadFile(*operator, true); err != nil {
			return err
		}
	}
	handler := newProxy(p, *mode == "audit", os.Stdout)
	server := &http.Server{
		Addr: *listen, Handler: handler,
		ReadHeaderTimeout: 30 * time.Second, IdleTimeout: 2 * time.Minute, MaxHeaderBytes: 64 << 10,
		ErrorLog: log.New(io.Discard, "", 0),
	}
	fmt.Printf("squarebox egress proxy: mode=%s, %d names and %d suffixes allowed\n", *mode, len(p.exact), len(p.suffix))
	return server.ListenAndServe()
}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "squarebox egress proxy:", err)
		os.Exit(1)
	}
}
