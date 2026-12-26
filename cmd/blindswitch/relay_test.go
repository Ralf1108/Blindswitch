package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

// startHub starts a relay in this process; base is its WebSocket address ("ws://127.0.0.1:port").
func startHub(t *testing.T, cfg Config) (hub *Hub, base string) {
	t.Helper()
	cfg.Origins = []string{"*"}
	hub = NewHub(cfg)
	srv := httptest.NewServer(hub.Routes())
	t.Cleanup(srv.Close)
	return hub, "ws" + strings.TrimPrefix(srv.URL, "http")
}

func startRelay(t *testing.T, cfg Config) string {
	t.Helper()
	_, base := startHub(t, cfg)
	return base
}

type testClient struct {
	t       *testing.T
	conn    *websocket.Conn
	welcome ctrlOut // the relay's first message
	proof   ctrlOut // the proof of work the relay asked for, if it did (sendJSON)
	pending []ctrlOut
}

// dial connects; on the control socket it reads the relay's welcome (a refused connection has
// none: that message stays for next).
func dial(t *testing.T, url string) *testClient {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	conn, _, err := websocket.Dial(ctx, url, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { conn.CloseNow() })
	c := &testClient{t: t, conn: conn}
	if strings.HasSuffix(url, "/v1") {
		if msg, _ := c.next(); msg.Type == "welcome" {
			c.welcome = msg
		} else {
			c.pending = append(c.pending, msg)
		}
	}
	return c
}

// solvePow finds the proof of work for a "proof" message, like the page does.
func solvePow(t *testing.T, p ctrlOut) uint64 {
	challenge, err := hex.DecodeString(p.Challenge)
	if err != nil || len(challenge) != 16 {
		t.Fatalf("bad challenge %q", p.Challenge)
	}
	for n := uint64(0); ; n++ {
		if powOK(challenge, n, p.Bits) {
			return n
		}
	}
}

// noPow finds a number that is no proof of work for a "proof" message.
func noPow(t *testing.T, p ctrlOut) uint64 {
	challenge, _ := hex.DecodeString(p.Challenge)
	for n := uint64(1); ; n++ {
		if !powOK(challenge, n, p.Bits) {
			return n
		}
	}
}

// write sends a message as it is.
func (c *testClient) write(v any) {
	c.t.Helper()
	b, _ := json.Marshal(v)
	if err := c.conn.Write(context.Background(), websocket.MessageText, b); err != nil {
		c.t.Fatal(err)
	}
}

// sendJSON sends a message. An "enter" without "pow" is done like the page does it: when the
// relay answers with "proof" (the room is new), the proof of work is solved and "enter" is
// sent again with it. The relay's answer to that stays for next.
func (c *testClient) sendJSON(v any) {
	c.t.Helper()
	c.write(v)
	b, _ := json.Marshal(v)
	var m map[string]any
	if json.Unmarshal(b, &m) != nil || m["type"] != "enter" || m["pow"] != nil {
		return
	}
	msg, _ := c.next()
	if msg.Type != "proof" {
		c.pending = append(c.pending, msg)
		return
	}
	c.proof = msg
	m["pow"] = solvePow(c.t, msg)
	c.write(m)
}

// next returns the next message; text messages are decoded.
func (c *testClient) next() (ctrlOut, []byte) {
	c.t.Helper()
	if len(c.pending) > 0 {
		msg := c.pending[0]
		c.pending = c.pending[1:]
		return msg, nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	typ, data, err := c.conn.Read(ctx)
	if err != nil {
		c.t.Fatal(err)
	}
	if typ == websocket.MessageBinary {
		return ctrlOut{Type: "binary"}, data
	}
	var msg ctrlOut
	if err := json.Unmarshal(data, &msg); err != nil {
		c.t.Fatal(err)
	}
	return msg, nil
}

// expect skips "members" updates until a message of the given type arrives.
func (c *testClient) expect(typ string) (ctrlOut, []byte) {
	c.t.Helper()
	for {
		msg, data := c.next()
		if msg.Type == typ {
			return msg, data
		}
		if msg.Type != "members" {
			c.t.Fatalf("expected %s, got %+v", typ, msg)
		}
	}
}

func packet(to uint32, payload string) []byte {
	b := make([]byte, 4+len(payload))
	binary.BigEndian.PutUint32(b, to)
	copy(b[4:], payload)
	return b
}

// A room ID as RunThemAll derives it from room name and password: 32 hex digits.
const roomID = "3f9a1c0e5b7d2a4886f0c1d2e3a4b5c6"

func TestRoomAndPackets(t *testing.T) {
	url := startRelay(t, DefaultConfig()) + "/v1"
	host := dial(t, url)
	if host.welcome.Version == "" || host.welcome.Challenge != "" || host.welcome.Bits != 0 {
		t.Fatalf("welcome: %+v, want the version and nothing about a proof of work", host.welcome)
	}
	host.sendJSON(map[string]string{"type": "enter", "room": roomID, "name": "Host"})
	joined, _ := host.expect("joined")
	if joined.Host != joined.Peer || joined.Room != roomID || joined.Num != 1 || joined.Version == "" {
		t.Fatalf("unexpected joined message %+v", joined)
	}
	if host.proof.Bits != DefaultConfig().PowBits || len(host.proof.Challenge) != 32 {
		t.Fatalf("a new room needs a proof of work, the relay asked for %+v", host.proof)
	}

	// The same ID in other letters is the same room; entering a room that exists needs no proof.
	guest := dial(t, url)
	guest.sendJSON(map[string]string{"type": "enter", "room": strings.ToUpper(roomID), "name": "Guest"})
	gj, _ := guest.expect("joined")
	if gj.Host != joined.Peer || gj.Room != roomID || gj.Num != 2 {
		t.Fatalf("the guest is not in the host's room: %+v", gj)
	}
	if guest.proof.Type != "" {
		t.Fatalf("proof of work asked for a room that exists: %+v", guest.proof)
	}
	members, _ := host.expect("members")
	for len(members.Members) < 2 {
		members, _ = host.expect("members")
	}
	if members.Members[1].Name != "Guest" || members.Members[0].Name != "Host" || !members.Members[0].Host {
		t.Fatalf("members: %+v", members)
	}

	// Unicast host -> guest arrives with the sender's peer ID in front.
	if err := host.conn.Write(context.Background(), websocket.MessageBinary, packet(gj.Peer, "hello")); err != nil {
		t.Fatal(err)
	}
	_, data := guest.expect("binary")
	if binary.BigEndian.Uint32(data) != joined.Peer || string(data[4:]) != "hello" {
		t.Fatalf("unexpected packet %q", data)
	}
	// Broadcast guest -> everybody else.
	if err := guest.conn.Write(context.Background(), websocket.MessageBinary, packet(0, "all")); err != nil {
		t.Fatal(err)
	}
	_, data = host.expect("binary")
	if binary.BigEndian.Uint32(data) != gj.Peer || string(data[4:]) != "all" {
		t.Fatalf("unexpected broadcast %q", data)
	}
	// JSON messages.
	guest.sendJSON(map[string]any{"type": "msg", "data": map[string]string{"hi": "there"}})
	msg, _ := host.expect("msg")
	if msg.From != gj.Peer || !bytes.Contains(msg.Data, []byte("there")) {
		t.Fatalf("unexpected msg %+v", msg)
	}

	// The host leaves: the guest becomes host.
	host.conn.Close(websocket.StatusNormalClosure, "")
	for {
		m, _ := guest.expect("members")
		if len(m.Members) == 1 {
			if m.Host != gj.Peer {
				t.Fatalf("guest should be host now: %+v", m)
			}
			break
		}
	}
}

// What is not "enter" with a room is refused: the old "create" and "join" too.
func TestHandshakeErrors(t *testing.T) {
	url := startRelay(t, DefaultConfig()) + "/v1"
	for name, hello := range map[string]map[string]string{
		"create":     {"type": "create"},
		"join":       {"type": "join", "room": "AAAAA-BBBBB"},
		"no room":    {"type": "enter"},
		"empty room": {"type": "enter", "room": "   "},
	} {
		c := dial(t, url)
		c.sendJSON(hello)
		if msg, _ := c.next(); msg.Type != "error" || msg.Code != "protocol" {
			t.Errorf("%s: expected the error protocol, got %+v", name, msg)
		}
		if !closedSoon(c.conn) {
			t.Errorf("%s: connection not closed after the error", name)
		}
	}
}

func TestRoomFull(t *testing.T) {
	cfg := DefaultConfig()
	cfg.MaxMembers = 1
	url := startRelay(t, cfg) + "/v1"
	host := dial(t, url)
	host.sendJSON(map[string]string{"type": "enter", "room": roomID})
	host.expect("joined")
	second := dial(t, url)
	second.sendJSON(map[string]string{"type": "enter", "room": roomID})
	if msg, _ := second.next(); msg.Code != "full" {
		t.Fatalf("expected full, got %+v", msg)
	}
}

// The creator of a room may ask for fewer members than the relay allows, never for more, and
// nobody who comes later can change it.
func TestRoomLimitOfItsCreator(t *testing.T) {
	cfg := DefaultConfig()
	cfg.MaxMembers = 3
	url := startRelay(t, cfg) + "/v1"
	for name, tc := range map[string]struct{ wanted, limit int }{
		"fewer": {2, 2}, "more": {50, 3}, "none": {0, 3}, "negative": {-1, 3},
	} {
		for i := 1; i <= tc.limit+1; i++ {
			c := dial(t, url)
			wanted := tc.wanted
			if i > 1 {
				wanted = 3 // means nothing: the room exists
			}
			c.sendJSON(map[string]any{"type": "enter", "room": name, "maxMembers": wanted})
			msg, _ := c.next()
			if i > tc.limit {
				if msg.Code != "full" {
					t.Errorf("%s: member %d: expected full, got %+v", name, i, msg)
				}
			} else if msg.Type != "joined" || msg.MaxMembers != tc.limit {
				t.Errorf("%s: member %d: expected joined with maxMembers %d, got %+v", name, i, tc.limit, msg)
			}
		}
	}
}

// The limit stays when the creator leaves, and ends with the room.
func TestRoomLimitStaysWithTheRoom(t *testing.T) {
	url := startRelay(t, DefaultConfig()) + "/v1"
	enter := func(wanted int) (*testClient, ctrlOut) {
		c := dial(t, url)
		c.sendJSON(map[string]any{"type": "enter", "room": "small", "maxMembers": wanted})
		msg, _ := c.next()
		return c, msg
	}
	a, _ := enter(2)
	b, _ := enter(0)
	a.conn.CloseNow()
	for { // until a is gone
		if msg, _ := b.expect("members"); len(msg.Members) == 1 {
			break
		}
	}
	c, msg := enter(8)
	if msg.MaxMembers != 2 {
		t.Fatalf("the limit changed after the creator left: %+v", msg)
	}
	if _, msg := enter(8); msg.Code != "full" {
		t.Fatalf("expected full, got %+v", msg)
	}
	b.conn.CloseNow()
	c.conn.CloseNow()
	for end := time.Now().Add(3 * time.Second); ; time.Sleep(20 * time.Millisecond) {
		d, msg := enter(5)
		if msg.MaxMembers == 5 {
			return // a new room, a new limit
		}
		d.conn.CloseNow() // the old room was still there
		if time.Now().After(end) {
			t.Fatalf("expected a new room with 5, got %+v", msg)
		}
	}
}

func TestRelayFullOfRooms(t *testing.T) {
	cfg := DefaultConfig()
	cfg.MaxRooms = 1
	url := startRelay(t, cfg) + "/v1"
	host := dial(t, url)
	host.sendJSON(map[string]string{"type": "enter", "room": "one"})
	host.expect("joined")
	// "busy" comes at once: nobody is asked for a proof of work for a room there is no place for.
	second := dial(t, url)
	second.write(map[string]string{"type": "enter", "room": "two"})
	if msg, _ := second.next(); msg.Code != "busy" {
		t.Fatalf("expected busy, got %+v", msg)
	}
	// The room that exists can still be entered.
	guest := dial(t, url)
	guest.sendJSON(map[string]string{"type": "enter", "room": "one"})
	guest.expect("joined")
}

func TestCreateRateLimit(t *testing.T) {
	cfg := DefaultConfig()
	cfg.CreatePerMin = 2
	url := startRelay(t, cfg) + "/v1"
	var last ctrlOut
	for _, room := range []string{"a", "b", "c"} {
		c := dial(t, url)
		c.sendJSON(map[string]string{"type": "enter", "room": room})
		last, _ = c.next()
	}
	if last.Code != "rate-limited" {
		t.Fatalf("third room should be refused, got %+v", last)
	}
	// Entering a room that exists is no new room.
	c := dial(t, url)
	c.sendJSON(map[string]string{"type": "enter", "room": "a"})
	c.expect("joined")
}

// Room names: spaces collapsed, compared ignoring case, the room keeps its creator's spelling.
func TestRoomNames(t *testing.T) {
	url := startRelay(t, DefaultConfig()) + "/v1"
	a := dial(t, url)
	a.sendJSON(map[string]string{"type": "enter", "room": "  Doom   Night ", "name": "Alice"})
	ja, _ := a.expect("joined")
	if ja.Room != "Doom Night" || ja.Host != ja.Peer {
		t.Fatalf("unexpected joined message %+v", ja)
	}
	b := dial(t, url)
	b.sendJSON(map[string]string{"type": "enter", "room": "DOOM NIGHT", "name": "Bob"})
	jb, _ := b.expect("joined")
	if jb.Room != "Doom Night" || jb.Host != ja.Peer || jb.Num != 2 {
		t.Fatalf("Bob did not land in Alice's room: %+v", jb)
	}
	// The relay knows no passwords: a "password" field is ignored, like every unknown field.
	c := dial(t, url)
	c.sendJSON(map[string]string{"type": "enter", "room": "doom night", "password": "x"})
	if jc, _ := c.expect("joined"); jc.Host != ja.Peer {
		t.Fatalf("third member: %+v", jc)
	}
	// Control characters (also C1, which terminals take as commands), line separators and marks
	// that turn the direction of text are dropped, from room names and player names.
	for _, s := range []string{"a\u009bb", "a\u202eb", "a\u2066b", "a\x00b\x7f", "a\xffb"} {
		if got := cleanRoomName(s); got != "ab" {
			t.Errorf("cleanRoomName(%q) = %q", s, got)
		}
		if got := cleanName(s); got != "ab" {
			t.Errorf("cleanName(%q) = %q", s, got)
		}
	}
	if got := cleanName("a\u2028b"); got != "ab" {
		t.Errorf("cleanName kept a line separator: %q", got)
	}
	if got := cleanName("Zoë 🎮"); got != "Zoë 🎮" {
		t.Errorf("cleanName dropped letters: %q", got)
	}
	// Up to 32 characters, not bytes; nothing but hidden characters is no name.
	if got := cleanName(strings.Repeat("ä", 40)); got != strings.Repeat("ä", 32) {
		t.Errorf("cleanName cut to %q", got)
	}
	if got := cleanName("\u202e \u202e"); got != "Player" {
		t.Errorf("cleanName of hidden characters: %q", got)
	}
	if got := cleanRoomName("a \u202e b"); got != "a b" {
		t.Errorf("cleanRoomName left two spaces: %q", got)
	}
	long := dial(t, url)
	long.sendJSON(map[string]string{"type": "enter", "room": strings.Repeat("x", 40)})
	if jl, _ := long.expect("joined"); jl.Room != strings.Repeat("x", 32) {
		t.Fatalf("room name not cut to 32 characters: %+v", jl)
	}
}

func TestClientIPBehindProxy(t *testing.T) {
	h := NewHub(Config{TrustProxy: true})
	r := httptest.NewRequest("GET", "/v1", nil)
	r.RemoteAddr = "127.0.0.1:5000"
	r.Header.Set("X-Forwarded-For", "6.6.6.6, 203.0.113.7") // first entry made up by the client
	if got := h.clientIP(r); got != "203.0.113.7" {
		t.Fatalf("clientIP = %s, want the entry of the proxy", got)
	}
	h = NewHub(Config{})
	if got := h.clientIP(r); got != "127.0.0.1" {
		t.Fatalf("without trustProxy: %s", got)
	}

	// A port after the address is dropped, so every connection is not an address of its own;
	// what is no address at all falls back to the address of the connection.
	h = NewHub(Config{TrustProxy: true})
	for fwd, want := range map[string]string{
		"203.0.113.7:5000":                "203.0.113.7",
		"[2001:db8::1]:443":               "2001:db8::1",
		"6.6.6.6, 2001:db8::1":            "2001:db8::1",
		"::ffff:203.0.113.7":              "203.0.113.7",
		"203.0.113.7, unknown":            "127.0.0.1",
		"203.0.113.7, ":                   "127.0.0.1",
		"fe80::1%eth0":                    "127.0.0.1",
		"203.0.113.7, 198.51.100.1:12345": "198.51.100.1",
	} {
		r.Header.Set("X-Forwarded-For", fwd)
		if got := h.clientIP(r); got != want {
			t.Errorf("X-Forwarded-For %q: clientIP = %s, want %s", fwd, got, want)
		}
	}
}

// The Ethernet port /v1/eth is gone (clients switch in the browser): no endpoint, no token in "joined".
func TestNoEthernetPort(t *testing.T) {
	base := startRelay(t, DefaultConfig())
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	if c, _, err := websocket.Dial(ctx, base+"/v1/eth", nil); err == nil {
		c.CloseNow()
		t.Fatal("/v1/eth still takes WebSockets")
	} else if !strings.Contains(err.Error(), "404") {
		t.Fatalf("/v1/eth: %v, want HTTP 404", err)
	}
	c := dial(t, base+"/v1")
	c.sendJSON(map[string]any{"type": "enter", "room": "no-eth"})
	for {
		_, raw, err := c.conn.Read(ctx)
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(string(raw), `"joined"`) {
			if strings.Contains(string(raw), "token") {
				t.Fatalf("joined still has a token: %s", raw)
			}
			return
		}
	}
}
