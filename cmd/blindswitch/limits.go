package main

import (
	"net"
	"sync"
	"time"
)

// Bucket is a token bucket: Rate tokens per second, at most Burst saved up.
type Bucket struct {
	mu     sync.Mutex
	rate   float64
	burst  float64
	tokens float64
	last   time.Time
}

func NewBucket(rate, burst float64) *Bucket {
	return &Bucket{rate: rate, burst: burst, tokens: burst, last: time.Now()}
}

// Take removes n tokens if there are enough.
func (b *Bucket) Take(n float64) bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	now := time.Now()
	b.tokens += now.Sub(b.last).Seconds() * b.rate
	if b.tokens > b.burst {
		b.tokens = b.burst
	}
	b.last = now
	if b.tokens < n {
		return false
	}
	b.tokens -= n
	return true
}

// IPLimiter keeps one bucket per IP address (rooms created, join attempts, new connections).
type IPLimiter struct {
	mu      sync.Mutex
	rate    float64
	burst   float64
	buckets map[string]*Bucket
}

// NewIPLimiter allows perMin per minute and address, all of them at once if need be; 0: no limit.
func NewIPLimiter(perMin float64) *IPLimiter {
	return &IPLimiter{rate: perMin / 60, burst: perMin, buckets: map[string]*Bucket{}}
}

func (l *IPLimiter) Allow(ip string) bool {
	if l.rate <= 0 {
		return true
	}
	l.mu.Lock()
	b := l.buckets[ip]
	if b == nil {
		b = NewBucket(l.rate, l.burst)
		l.buckets[ip] = b
	}
	l.mu.Unlock()
	return b.Take(1)
}

// Forget drops buckets that were not used for a while (they are full again anyway).
func (l *IPLimiter) Forget(idle time.Duration) {
	l.mu.Lock()
	defer l.mu.Unlock()
	for ip, b := range l.buckets {
		b.mu.Lock()
		old := time.Since(b.last) > idle
		b.mu.Unlock()
		if old {
			delete(l.buckets, ip)
		}
	}
}

// limitListener takes at most n TCP connections at the same time, and at most perAddr from one
// address; more are closed at once. The guard limits WebSockets; this limits the connections
// below them, also those that never send a request. Without the limit per address one address
// could hold every place with connections that say nothing (each lives up to the header timeout),
// and nobody else would get through.
type limitListener struct {
	net.Listener
	free    chan struct{}     // one token per connection that may still be opened; nil: no limit
	perAddr int               // connections per address (ipKey); 0: no limit
	exempt  func(string) bool // addresses without a limit per address (bans.exempt); may be nil

	mu    sync.Mutex
	addrs map[string]int // open connections per address, and per IPv6 /48 (wideKey)
}

// newLimitListener: n connections in all (0: no limit), perAddr per address (0: no limit; an
// IPv6 /48 as a whole gets wideFactor times as many).
func newLimitListener(l net.Listener, n, perAddr int, exempt func(string) bool) net.Listener {
	ll := &limitListener{Listener: l, perAddr: perAddr, exempt: exempt, addrs: map[string]int{}}
	if n > 0 {
		ll.free = make(chan struct{}, n)
		for range n {
			ll.free <- struct{}{}
		}
	}
	return ll
}

func (l *limitListener) Accept() (net.Conn, error) {
	for {
		conn, err := l.Listener.Accept()
		if err != nil {
			return nil, err
		}
		key, ok := l.take(conn)
		if !ok {
			conn.Close() // this address has enough connections: not even an answer
			continue
		}
		if l.free == nil {
			return &limitConn{Conn: conn, l: l, key: key}, nil
		}
		select {
		case <-l.free:
			return &limitConn{Conn: conn, l: l, key: key}, nil
		default:
			l.give(key)
			conn.Close() // full: not even an answer, that would cost more than it is worth
		}
	}
}

// take counts the connection for its address. ok false: the address is at its limit. The key
// is what give needs later ("": not counted).
func (l *limitListener) take(conn net.Conn) (key string, ok bool) {
	if l.perAddr <= 0 {
		return "", true
	}
	host, _, err := net.SplitHostPort(conn.RemoteAddr().String())
	if err != nil || (l.exempt != nil && l.exempt(host)) {
		return "", true
	}
	key = ipKey(host)
	wide := wideKey(key)
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.addrs[key] >= l.perAddr || (wide != "" && l.addrs[wide] >= wideFactor*l.perAddr) {
		return "", false
	}
	l.addrs[key]++
	if wide != "" {
		l.addrs[wide]++
	}
	return key, true
}

// give: a connection counted by take is closed.
func (l *limitListener) give(key string) {
	if key == "" {
		return
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	for _, k := range []string{key, wideKey(key)} {
		if k == "" {
			continue
		}
		if l.addrs[k]--; l.addrs[k] <= 0 {
			delete(l.addrs, k)
		}
	}
}

// limitConn gives its place back when it is closed. Once only: the HTTP server and, after the
// upgrade to a WebSocket (the connection is hijacked then), the WebSocket library may both close.
type limitConn struct {
	net.Conn
	l    *limitListener
	key  string
	once sync.Once
}

func (c *limitConn) Close() error {
	err := c.Conn.Close()
	c.once.Do(func() {
		c.l.give(c.key)
		if c.l.free != nil {
			c.l.free <- struct{}{}
		}
	})
	return err
}

// tcpReserve: TCP connections an address may have open on top of its WebSockets
// (perAddress.maxConnections): requests that still have to be answered (HTTP 429, /healthz).
const tcpReserve = 16

// tcpPerAddress: TCP connections one address may have open at the same time; 0: no limit.
// Behind a reverse proxy (trustProxy) every connection comes from the proxy, so there is none:
// the proxy has to limit its clients.
func tcpPerAddress(cfg Config) int {
	if cfg.TrustProxy || cfg.Guard.MaxConnsPerIP <= 0 {
		return 0
	}
	return cfg.Guard.MaxConnsPerIP + tcpReserve
}
