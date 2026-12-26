# BlindSwitch: specification

Protocol version **v1** (the path `/v1`). This document describes what the relay does; how to run
it is in [Hosting](docs/hosting.md). Names like `rooms.maxMembers` are fields of `config.json` (all
settings and defaults: [Settings](docs/configuration.md); limits and bans in detail:
[Protection against abuse](docs/protection.md)).

## 1. Purpose and principles

- Browsers in different places exchange data in **rooms**: binary packets and small JSON
  messages (virtual PCs send their Ethernet frames as packets). The relay passes data on between
  the members of one room and nothing else: no application logic, no storage, no internet gateway.
- **The relay is untrusted.** It treats packets and message contents as opaque bytes. Clients that need
  confidentiality encrypt end to end; the relay works the same with encrypted and plain data.
- **The relay knows no passwords.** A room is its name and nothing else: whoever sends the same
  name is in the same room. Clients that want a closed room put a secret into the name, e.g. an
  ID derived from the room name and a password. The relay only compares names.
- **Fail like a network.** Over a limit, data is dropped like a lost packet; the relay never blocks
  a sender. Connections and rooms live in memory only; on disk there is only the ban list
  (kept 24 hours) and the auto-off state.
- **Abuse costs the abuser.** Limits per member and per address, a proof of work for new rooms,
  strikes for misbehaviour and temporary bans (section 6).

## 2. Terms

| Term | Meaning |
|---|---|
| room | a group of up to `rooms.maxMembers` members (default 8), or fewer if its creator asked for that (4.1); exists while somebody is in it, at most `rooms.ttl` (12 h), and only while something is passed on in it (`rooms.idle`, 15 min) |
| room name | what identifies a room: up to 32 characters, compared ignoring case (4.1) |
| member | one control socket in a room |
| peer ID | random positive 31-bit number of a member, unique on the relay |
| host | the member that is longest in the room; when it leaves, the next one in join order |
| num | small number of a member in the room: the smallest free one from 1 (for addresses in virtual networks) |
| address | IPv4 address, or IPv6 /64 network, of a client. With `trustProxy`: the last `X-Forwarded-For` entry, if it is an IP address (a port after it is dropped); otherwise the address of the connection |

## 3. Endpoints

| Path | Kind | Purpose |
|---|---|---|
| `/` | HTTP GET | plain text: name and version |
| `/healthz`, `/health` | HTTP GET | the same on both paths: JSON `{"ok":true,"version","rooms","clients","connections","banned","trafficToday","proofOfWork":{"bits","roomsLastMinute"}}` (6.3, 6.4); `bits`: what a new room costs now for an address that opened none lately (g and f of 4.1) |
| `/v1` | WebSocket | control socket: room handshake, packets, messages |

WebSocket connections check the `Origin` against `origins` (`*`: any). A connection refused by
the limits per address gets HTTP 429, a banned address HTTP 403 (control socket: see 4.2), and
HTTP 503 when the relay has `connections.max` (2000) open connections, is switched off (6.3), has
used up its traffic for the day (6.4) or is shutting down.
Every message is at most `messages.maxSize` (16 KB); a larger one closes the connection. The
relay sends a WebSocket ping every 25 s and closes a connection that does not answer it within
10 s.

## 4. Control socket `/v1`

### 4.1 Handshake

There is one operation, **enter**: it joins the room with this name, or creates it when nobody is
in it. The relay speaks first:

```json
{"type":"welcome","version":"1.0.0"}
```

Then the client sends one JSON text message:

```json
{"type":"enter","room":"3f9a1c0e5b7d2a4886f0c1d2e3a4b5c6","name":"Alice"}
```

- **The room exists:** the client joins it and gets `joined` (below).
- **The room does not exist:** it has to be created, and that needs a proof of work (unless
  `rooms.proofOfWork` is 0). The relay answers, once per connection:

  ```json
  {"type":"proof","challenge":"<32 hex digits>","bits":18}
  ```

  and the client sends `enter` again, with the solution:

  ```json
  {"type":"enter","room":"3f9a1c0e5b7d2a4886f0c1d2e3a4b5c6","name":"Alice","pow":12345}
  ```

  If somebody else has created the room in the meantime, the second `enter` simply joins it (its
  `pow` is not looked at). If the room is still missing and `pow` is missing or wrong, the client
  gets the error `proof-of-work`. The second `enter` must name the same room as the first (error
  `protocol` otherwise), and a connection that ends without answering the proof gives its
  address a strike: "proof" tells that a room does not exist, so asking must not be free.

The whole handshake, the proof of work included, must be done within `connections.joinTimeout`
(1 min) of connecting, else the connection is closed (and the address gets a strike).

- **Proof of work:** `pow` is a number n (0 to 2^53) such that SHA-256(challenge as 16 bytes ‖ n
  as 8 bytes big endian) starts with `bits` zero bits. That takes about 2^`bits` hashes: with the
  default `rooms.proofOfWork` 18 about a second in a browser, a few on a phone. A player pays it
  once per new room; a bot that opens thousands of rooms pays hours. The challenge is new for
  every connection, so a proof cannot be reused. A `pow` in the first `enter` proves nothing
  (there was no challenge yet) and is ignored.
- **It gets harder** when it has to: `bits` = `rooms.proofOfWork` + g + f + a, at most 3 more
  than `rooms.proofOfWork` (8 times the work).
  - g, for everybody: with n rooms created on the whole relay in the last 60 seconds and busy =
    `rooms.proofOfWorkBusy` (30): g = 0 while n < busy, 1 from busy, 2 from 2 × busy, 3 from
    4 × busy (g = floor(log2(n / busy)) + 1). `proofOfWorkBusy` 0: never.
  - f, for everybody: with o rooms open of `rooms.max`: f = 1 from half, 2 from three quarters,
    3 from 90 %.
  - a, for this address: with m rooms this address created in the last 10 minutes: a = m − 3,
    at least 0. So the first four rooms cost the normal price, the fifth 1 bit more, the sixth 2.
    Addresses in `bans.exempt` pay no a.

  The bits are fixed when the `proof` message is sent. Clients must take `bits` from the message.
- `room`: the room name. Up to 32 printable characters (more are cut off; control characters,
  line separators and marks that turn the direction of text are dropped), whitespace collapsed
  to single spaces, compared ignoring case; the room keeps the spelling of its creator. An empty
  name is the error `protocol`. BlindSwitchClient sends 32 hex digits derived from room name and
  password; any other text works the same.
- `name`: the member's name, up to 32 printable characters, trimmed; empty becomes `"Player"`.
- `maxMembers` (optional, since 1.2.0): how many members the room may have, a whole number. It
  counts only from the `enter` that creates the room, so send it with every `enter`. The relay
  takes the smaller one of it and `rooms.maxMembers`; missing, 0 or less: `rooms.maxMembers`. The
  limit stays as long as the room exists, also when its creator leaves, and nobody can change it.
  Members are connections, not players: several players at one device are one member.
- Unknown fields are ignored (so an older relay ignores `maxMembers`).

Answer on success:

```json
{"type":"joined","room":"3f9a1c0e5b7d2a4886f0c1d2e3a4b5c6","peer":123,"host":123,"num":1,"maxMembers":8,"version":"1.2.0"}
```

followed by a `members` message (4.3) to everybody in the room. `host` equal to `peer` tells the
client that it created the room. `maxMembers` (since 1.2.0) is the limit of this room.

### 4.2 Errors

`{"type":"error","code":"…","message":"…"}`, then the relay closes the connection. `message` is
English text that can be shown to the user.

| Code | Reason |
|---|---|
| `full` | the room has as many members as it takes: `rooms.maxMembers`, or what its creator asked for |
| `busy` | the room does not exist and the relay has `rooms.max` rooms (sent at once, before any proof of work) |
| `rate-limited` | too many attempts to enter (`perAddress.joinsPerMinute`) or new rooms (`perAddress.roomsPerMinute`) from this address, or `perAddress.maxRooms` (20) rooms of this address still open (IPv6: twice that for a whole /48, 6.1) |
| `proof-of-work` | the second `enter` for a new room without a valid `pow` |
| `banned` | the address is banned; the message says until when (sent only while the address does not hammer the relay, otherwise HTTP 403) |
| `protocol` | no valid handshake: the first message is not `enter`, the room name is empty, or the second `enter` names another room than the first |

### 4.3 In the room

| Direction | Message | Meaning |
|---|---|---|
| relay → all | `{"type":"members","room":…,"host":123,"members":[{"peer":123,"name":"Alice","host":true,"num":1}, …]}` | after every join and leave, in join order |
| client → relay | binary `[4 bytes target peer, big endian][payload]` | packet to one member, target 0: to all others |
| relay → client | binary `[4 bytes sender peer, big endian][payload]` | packet from a member |
| client → relay | `{"type":"msg","to":123,"data":<any JSON>}` | JSON message to one member, `to` 0: to all others |
| relay → client | `{"type":"msg","from":123,"data":<the same JSON>}` | JSON message from a member |
| client → relay | `{"type":"leave"}` | leaves the room (closing the socket does the same) |
| relay → client | `{"type":"bye","code":"…","message":"…"}` | the relay closes this connection now (4.4) |

- A packet or message to an unknown peer, or to the sender itself, is dropped. So is a binary
  message shorter than 4 bytes; like every message that is not passed on, it still counts
  against the limits of the sender (6.1).
- Packets and messages of one sender arrive in the order sent (one WebSocket per member); there is
  no order between different senders.
- Every member has a send queue of at most 256 messages and
  `connections.queue` (1 MB); when a receiver reads too slowly, the newest data for it is
  dropped. The same happens when all queues of the relay together hold `connections.queueTotal`
  (256 MB).
- `data` of messages is passed on unchanged and not interpreted; clients can put sealed data
  (e.g. base64) there.

### 4.4 Bye

Before the relay closes a control socket on its own account, it says why:

```json
{"type":"bye","code":"idle","message":"The room was closed because nothing happened in it for a long time."}
```

and then closes the WebSocket. `message` is one English sentence that can be shown to the player.

| Code | Reason | What a client can do |
|---|---|---|
| `idle` | nothing was passed on in the room for `rooms.idle` (15 min) | enter again when the player comes back |
| `expired` | the room is older than `rooms.ttl` (12 h) | enter again: the room is created anew |
| `restart` | the relay is shutting down (it sends this to every control socket, also to those not in a room yet) | connect again after a moment |

Data still waiting in the send queue of the connection is dropped. There is no `bye` when an
address is banned or the relay switches itself off hard (6.3): those connections just close. A
client without a `bye` and without an `error` lost the connection for another reason (network).

## 5. Ethernet frames

The relay has no Ethernet port and no switch of its own (up to 1.0.6 it had: `/v1/eth`, see 8).
Virtual PCs send their Ethernet frames as packets (4.3), to one member or to everybody:

- **The browser is the switch.** It learns which MAC address belongs to which member and sends a
  frame for a known address as a packet to that member, broadcasts to everybody.
- **DHCP and ARP** of a virtual server are answered in the browser; every browser gives its own PC
  an address from its `num`.
- The frames are sealed whole, so the relay sees neither MAC nor IP addresses.

BlindSwitchClient does all of this in `ethernet.js`; RunThemAll uses it for its v86 PCs.

## 6. Limits and abuse protection

### 6.1 Limits

| Limit | Default | Over the limit |
|---|---|---|
| messages per member | 600/s, bursts up to twice | dropped |
| bytes per member, counted as delivered (size × recipients: a broadcast to 7 costs 7 times) | 64 KB/s, reserve 8 MB | dropped |
| bytes per address, counted as delivered | 200 MB per hour | address banned at once |
| bytes of the whole relay, counted as delivered | 1 GB per UTC day | nobody new until 00:00 UTC (6.4) |
| message size | 16 KB | connection closed |
| members per room | 8 (its creator can ask for fewer) | `full` |
| rooms | 1000 | `busy` |
| room lifetime | 12 h | room closed, members get `bye` `expired` |
| time in a room without anything passed on | 15 min | room closed, members get `bye` `idle` |
| new rooms per address | 10/min | `rate-limited` |
| open rooms per address (created by it and not closed) | 20 | `rate-limited` |
| attempts to enter per address (one per connection) | 30/min | `rate-limited` |
| open connections of the whole relay | 2000 | HTTP 503 |
| TCP connections of the whole relay, WebSocket or not | `connections.max` + 256 | closed at once, without an answer |
| TCP connections per address, WebSocket or not (not with `trustProxy`, not for `bans.exempt`; IPv6: twice that for a whole /48) | `perAddress.maxConnections` + 16 | closed at once, without an answer |
| connections per address not in a room yet | 10 | HTTP 429 |
| time from connecting to being in a room | 1 min | connection closed |
| data waiting for one slow receiver | 1 MB | dropped |
| data waiting for all receivers together | 256 MB | dropped |
| new connections per address | 60/min | HTTP 429 |
| open connections per address | 20 | HTTP 429 |
| HTTP request header | 8 KB, sent within 10 s | connection closed |

"Passed on" for `rooms.idle` means: a packet or message that went to at least one other
member. A member that is alone in a room passes nothing on, so a room
with one member closes after `rooms.idle`. Somebody entering the room also counts. Clients that
move their traffic to direct links (WebRTC) must still send something through the relay now and
then, e.g. a tiny packet to everybody every few minutes (BlindSwitchClient does it every 4).

An address is an IPv4 address or an IPv6 /64 network. For open rooms and open connections an
IPv6 /48 also counts as a whole: all its /64 networks together may have twice the limit of one.

The relay hands the traffic of a member to the limit per address and to the budget of the day
about once a second (or every 256 KB), not for every packet. So a ban for too much traffic can
come up to a second late.

### 6.2 Strikes and bans

An address gets a strike for: a rate limit hit (rooms, attempts to enter, connections), a broken
handshake (timeout, not JSON, not `enter`, empty room name, a second `enter` for another room), a
missing or wrong proof of work, a proof of work asked for and not answered (the connection ends
first), too many open rooms, too many connections waiting outside a room, and every `messages.perSecond` messages or
`traffic.perSecond` bytes dropped over the traffic limit (one second's worth of flooding).

Strikes are a token bucket of `bans.strikes` (20) refilled over `bans.window` (10 min). When it is
empty the address is **banned**: its open connections are closed, new ones refused, for
`bans.time` (10 min); every further ban within 24 hours is `bans.factor` (3) times as long:
10 min, 30 min, 90 min, 4.5 h, 13.5 h, then `bans.max` (24 h). An address that causes more than
`traffic.volume` (200 MB) of delivered traffic within `traffic.volumeWindow` (1 h, a token bucket)
is banned the same way at once. `bans.always` lists addresses that are always refused,
`bans.exempt` addresses that are never banned and have no limits per address. The limits per
member, per room and of the whole relay still hold for them.

**IPv6.** An address is a /64 network, but some users have a whole /48: 65536 networks. When
`bans.ipv6Wide` (4) different /64 networks of the same /48 are banned at the same time, the whole
/48 is banned until the last of these bans ends: its open connections are closed and every
address in it is refused. In the ban list it is one more line, with the /48 as address and the
reason `4 networks of this /48 banned`. For auto-off (6.3) the /48 and its networks together
count as one ban. `ipv6Wide` 0 switches this off.

Every ban is appended as a JSON line to `bans.log` (default `bans.jsonl`):
`{"time","event":"ban","address","until","ban","reason"}` (`ban`: number of the ban of this address
within a day; missing for a /48). At the start the relay reads it again: running bans stay, and
bans of the last 24 hours count for longer bans. Entries older than `bans.keep` (24 h) are removed
(at the start and every hour), except bans that still run: addresses are personal data.

### 6.3 Auto-off

More than `autoOff.maxBans` (10) bans within `autoOff.window` (1 h) switch the relay off. Bans
count by network: all bans in one IPv4 /24 or one IPv6 /48 are one. With
`autoOff.mode` `"soft"` (default) running rooms go on, but nobody new gets in; with `"hard"` all connections are closed as well. New
connections are refused with HTTP 503, `/healthz` answers 503 with
`{"ok":false,"off":{"since","until","reason"}}`, the ban list gets `{"event":"auto-off","reason"}`,
and `autoOff.stateFile` (`auto-off.json`, the same `since`, `until` and `reason`) keeps it off over
restarts. It ends by itself after `autoOff.duration` (1 h; the ban list gets
`{"event":"auto-off-ended"}`), or when the operator deletes the state file and restarts, or starts
with `-unlock`. `autoOff.duration` 0: only the operator ends it. `maxBans` 0 disables auto-off.

### 6.4 Traffic of the day

The relay adds up all bytes it delivers (the same count as the limits per member: size ×
recipients) per UTC day; `/healthz` shows them as `trafficToday`. Over `traffic.perDay` (1 GB)
it takes no new control sockets until 00:00 UTC: they get HTTP 503 with a text that says so.
Running rooms go on, like after a soft auto-off; but it ends by itself at midnight. Meanwhile `/healthz` answers 503 with
`{"ok":false,"budget":true}`. The count is kept in memory only: after a restart it starts at 0.
`perDay` 0: no limit.

## 7. Security model

- **What the relay sees:** connection addresses and times, room names as sent, member names as
  sent, who is in which room, sizes and timing of all data, packet contents and message data as
  sent. Clients decide how much of it is meaningful: BlindSwitchClient with a password sends a
  room ID derived from room name and password, the name "Player", and only sealed data (the
  scheme: [RunThemAll docs/multiplayer-encryption.md](https://github.com/Ralf1108/RunThemAll/blob/main/docs/multiplayer-encryption.md)).
- **Who gets into a room:** everybody who knows its name. The relay checks nothing else. A room
  name that can be guessed is an open room; a derived ID is as hard to guess as the secret in it.
  The relay limits guessing by the attempts to enter per address (30 a minute, one per
  connection) and by strikes: a wrong guess is answered with "proof" (the room is missing), and
  leaving without solving it is a strike, so an address is banned after about 20 wrong guesses
  within 10 minutes. Solving the proof instead costs a second of computing per guess and creates
  a room.
  Clients that need more than that authenticate each other end to end.
- **What the relay stores:** on disk only the ban list (address, time, reason; removed after
  `bans.keep`) and the auto-off state. In memory: rooms, members, rate limit and ban state, the
  traffic of the day. Logs: start and end of the relay (with its running time), bans with
  addresses, auto-off, the traffic budget, warnings, a status line an hour while in use (numbers
  of rooms and players, traffic); lines about rooms and peers (room names, peer IDs, traffic of a
  member) only with `log.rooms`. Player addresses are never logged, only banned ones.
- **What the relay guarantees:** data only reaches members of the same room; a sender cannot fake its peer ID (the relay sets `from` and the
  first 4 bytes). It does **not** guarantee delivery, confidentiality or integrity: a malicious
  relay can read plain data, drop, delay, replay or forge anything. Clients that need protection
  must encrypt and authenticate end to end, and protect against replays.
- **Transport:** use `wss://` (TLS) so that networks in between see nothing.
- **What the relay cannot be misused for:** it never opens a connection itself and has no
  gateway, so it is no proxy and cannot carry attacks to other servers. It stores nothing, so it
  is no file store. What remains: a hidden channel between clients that know the same room name
  (like any chat service; `Origin` stops other web pages, not scripts), and attacks on the relay
  itself (limits, bans, auto-off; on a cloud host also a cost limit). Details:
  [Protection against abuse](docs/protection.md#what-the-relay-can-be-misused-for).

## 8. Compatibility

- `/v1` stays compatible: new fields in JSON messages may be added, clients ignore unknown fields
  and message types. Incompatible changes get a new path (`/v2`) while `/v1` keeps working.
- `welcome.version` and `joined.version` are the version of the relay build, for diagnostics only.
- Before the first public release the handshake was different: `create` and `join` with room
  codes made by the relay, a `password` field checked by the relay, the proof of work challenge
  in `welcome`, and the Ethernet token in the URL (`?token=`). None of that exists any more:
  `create` and `join` get the error `protocol`, `password` is ignored like any unknown field.
- **The Ethernet port `/v1/eth` was removed in 1.1.0** (with its switch, the DHCP server, the
  `token` in `joined` and the setting `dhcp`), although it was part of `/v1`. No client used it
  any more: BlindSwitchClient switches in the browser (section 5), and RunThemAll moved to that in
  December 2026. `/v1/eth` now answers HTTP 404; a `config.json` with `dhcp` is refused like any
  unknown field.

## 9. Outlook: WebTransport (an option, not planned yet)

The relay speaks WebSocket only. WebTransport (HTTP/3 over QUIC) could be added later as a
**second transport** next to it, never instead of it. Not decided; written down so the reasons
are not lost.

**What it would bring**

- **No stalls on packet loss.** WebSocket runs over TCP: one lost packet holds back everything
  after it until it is sent again (head-of-line blocking, short stalls of about 100–300 ms).
  WebTransport *datagrams* are not repeated: a lost one is simply missing, the rest arrives at
  once. Mostly noticeable in Wi-Fi and mobile networks.
- **No TCP in TCP for emulated PCs.** Today the TCP/IP of a v86 PC runs inside the TCP of the
  WebSocket, so on loss both layers repeat and slow each other down. Over datagrams only the
  PC's own TCP repeats, as in a real LAN.
- IPX games (Doom and others) are made for lost packets and gain directly.

**What speaks against it**

- **Hosting gets much harder.** It needs HTTP/3 and UDP/443; common reverse proxies hardly pass
  WebTransport through, so the relay would have to terminate TLS itself. Today any proxy with
  Let's Encrypt is enough, which keeps the relay easy to host for others.
- **UDP is often blocked** (companies, schools, hotels), so WebSocket stays necessary as fallback:
  two transports, every limit, ban, proof of work and test twice, more attack surface.
- **Datagrams carry about 1200 bytes**, an Ethernet frame up to 1514 bytes plus the client's
  header and encryption: large frames need fragmenting or a stream.
- **Clients must accept loss and reordering.** Replay protection with sequence numbers needs a
  window instead of "only higher numbers" (BlindSwitchClient: `secure.js`).
- **Lockstep gains nothing:** every input must arrive anyway, a loss means waiting either way.
- Browser support (Safari only recently) must be checked before use.
- **No measured problem so far:** the relay adds below 1 ms, IPX games need a few KB/s.

**When to do it**

Only when players notice stalls. Test first, before building anything: Doom (IPX) and two v86 PCs
with 1–3 % artificial packet loss (`tc netem` on Linux, `clumsy` on Windows). If that stalls
noticeably, add WebTransport for game packets and Ethernet frames (datagrams), keep the control
messages on a reliable channel, and keep WebSocket as fallback. The message format of `/v1`
already allows a second transport with the same rooms, packets and messages.

## 10. Design decisions

Decisions that shape the relay, with their reasons, so that they are not undone by accident.

| Decision | Why |
|---|---|
| The relay knows no passwords; a room is its name | the relay is untrusted: it must not be able to read or check secrets. Clients derive the name from a secret (BlindSwitchClient: from room name and password) |
| WebSocket only, no WebTransport for now | runs behind every reverse proxy on port 443/TCP, simple to host; WebTransport only as a second transport when packet loss is measured to hurt (section 9) |
| No game or application logic, no internet gateway | the relay is a switch: rooms are network segments, data stays inside |
| Not a TURN server | TURN forwards to any internet address (an open relay if misconfigured), needs UDP port ranges and credentials. A WebSocket relay runs behind any reverse proxy on 443/TCP and only connects members of a room. Clients may link directly over WebRTC (STUN only) and fall back to the relay (BlindSwitchClient does) |
| One relay per room, relays do not talk to each other | rooms live in the memory of one relay process; a second relay knows nothing of them. So a relay runs as one instance (Azure: at most 1 replica), and all members of a room must use the same address. Clients that offer several relays pick one and share it with the room (BlindSwitchClient takes exactly one `url`) |
| The operator limits the members of a room, its creator can only lower that | the operator pays for the traffic, the game knows how many it can take. The relay checks it, not the game: only the relay sees who comes first when two take the last place |
| No Ethernet port, no switch or DHCP in the relay | a switch in the relay must read MAC addresses, a DHCP server whole frames: both need plain data. In the browser (BlindSwitchClient's `ethernet.js`) the frames are sealed whole and go directly where the players are linked directly; one kind of data (packets) means fewer limits, ports and tests |
| Auto-off ends by itself after `autoOff.duration` (1 h) and counts bans by network | before, about 11 addresses with a few hundred cheap requests switched the relay off until the operator stepped in |
| Limits per IPv6 /64, plus twice the limit for a whole /48 | a /64 is one home or phone; a /48 holder has 65536 of them |
| A room stays alive by any traffic, also between members of one address | members behind one router (a LAN party) share an address; counting only traffic between addresses would close their room after `rooms.idle` |
| `/healthz` and `/health` are public | monitoring needs them; they show numbers only, no names or addresses |
| Player addresses are not logged, only bans | addresses are personal data; who played when is nobody's business |
| Release only after the tests pass | binaries and Docker image both wait for the test job |
| Go: the newest maintained release (`go.mod`: `go 1.27`, `toolchain go1.27.5`) | the relay's HTTP server and TLS come from Go's standard library; CI and release take the newest 1.27.x |
