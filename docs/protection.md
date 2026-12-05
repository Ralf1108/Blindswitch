# Protection against abuse: limits, bans, auto-off

[Start page](../README.md) · [Hosting](hosting.md) · [Settings](configuration.md) · [Performance](performance.md) · [Development](development.md)

A public relay can be misused: to push data around, to fill it with rooms, to take it down. The
relay defends itself in steps. Normal players notice none of it.

| Step | What happens |
|---|---|
| 1. [Limits](#limits) | too much traffic is dropped, too many connections are refused |
| 2. [Proof of work](#proof-of-work) | a new room costs the browser about a second of computing |
| 3. [Strikes and bans](#strikes-and-bans) | an address that keeps overdoing it is locked out for a while |
| 4. [Traffic of the day](#traffic-of-the-day) | over the daily budget nobody new gets in until midnight |
| 5. [Auto-off](#auto-off) | bans from many networks within an hour: the relay takes nobody new for an hour |

All values are settings: [Settings](configuration.md). Names like `traffic.perSecond` are fields
of `config.json`.

## Limits

### How traffic is counted

- As bytes **delivered**: the size of a packet times the members it goes to.
- A broadcast in a room of 8 costs 7 times its size, so nobody can multiply traffic through a room.
- An **address** is an IPv4 address or an IPv6 /64 network (one home or phone connection).

### What games really need

Measured with two players (bytes delivered per player, encrypted):

| Game | Traffic |
|---|---|
| Doom, Heretic (IPX, 35 packets per second to every other player) | 3.3 KB/s; with 4 players ~10 KB/s, ~40 MB per hour |
| NES / SNES lockstep (inputs every frame, the save state once at the start) | 1.2–1.9 KB/s; the SNES state 76 KB in all |
| Duke Nukem 3D | 0.8 KB/s |
| Tiny Core PCs, ping | below 0.1 KB/s |

### The defaults that follow from it

- **64 KB/s per member** (`traffic.perSecond`): 5 times Doom with 4 players.
- **8 MB reserve** (`traffic.burst`) for one-off transfers such as a save state or an OpenTTD map.
- **200 MB per hour per address** (`traffic.volume`): 5 times a Doom player; a LAN party of four
  Doom players behind one router stays below it. An address over it is banned at once.
- Copying files between emulated PCs is slowed down to 64 KB/s; that is intended.

### Per member, per address, whole relay

- **Per member:** traffic over `messages.perSecond` / `traffic.perSecond` is dropped, like lost
  packets.
- **Per address** (`perAddress`): new rooms, open rooms, attempts to enter, new connections, open
  connections and connections still waiting outside a room. Rejected connections get HTTP 429.
  - IPv6: whoever holds a /48 has 65536 /64 networks. For open rooms and open connections all
    networks of a /48 together may have twice the limit of one.
- **Whole relay:** at most `connections.max` (2000) connections, HTTP 503 above.
  - Measured, 2000 game members need about 3 CPU cores and 300 Mbit/s
    ([Performance](performance.md)); on a small server with 1–2 cores 1000 is a better value.
  - A PC in a room uses two connections (control socket and Ethernet port).
  - Ethernet ports of members still get in when the relay is full, but at most 128 over
    `connections.max`, and a member may have at most 4 ports open.

### Raw connections

`connections.max` counts WebSockets. Below them the relay

- takes at most `connections.max` + 256 TCP connections at the same time (more are closed at once),
- takes at most `perAddress.maxConnections` + 16 (36) TCP connections from one address, so that
  one address cannot hold every place with connections that say nothing. Not behind a reverse
  proxy (`trustProxy`): there every connection comes from the proxy,
- reads at most 8 KB of request headers and waits at most 10 seconds for them,
- closes connections that are no WebSocket after 60 idle seconds.

So connections that never ask for anything cannot use up the server. Behind a reverse proxy the
proxy has to limit the connections of its clients itself.

### Idle rooms

- A room in which nothing was passed on for `rooms.idle` (15 minutes) is closed: no packet,
  message or frame went from one member to another, and nobody entered.
- That is a browser tab somebody forgot, or a player waiting alone for more than a quarter of an
  hour.
- The members get a `bye` message that says why (also when a room reaches `rooms.ttl`), so the
  page can tell the player instead of just showing a lost connection.

## Proof of work

Before a new room is created the browser has to solve a small puzzle from the relay.

- **The puzzle:** find a number whose SHA-256 hash with a random challenge starts with 18 zero
  bits. That is about 260,000 hashes: about a second on a computer, a few seconds on a phone, once
  per room.
- **Why:** a bot that wants to open thousands of rooms pays hours of CPU time.
- **Only for new rooms:** entering a room that exists needs no proof. The relay asks for it
  (message `proof`) only when the room has to be created.

The puzzle **gets harder** when it has to, by up to 3 bits (8 times the work):

| When | More bits |
|---|---|
| the whole relay created `rooms.proofOfWorkBusy` (30) or more rooms in the last minute | 1; from 60 rooms 2; from 120 rooms 3: for everybody |
| the relay is filling up: half of `rooms.max` open | 1; from three quarters 2; from 90 % 3: for everybody |
| this address already created more than 3 rooms in the last 10 minutes | 1 for every room more than 3: the fifth room costs 1 bit more, the sixth 2, from the seventh 3 (not for `bans.exempt`) |

- A wave of new rooms slows itself down that way, and players who open a room or two never notice.
- With `rooms.proofOfWork` 22 (the maximum) the hardest puzzle has 25 bits; that takes longer than
  `connections.joinTimeout` on most devices, so keep the base value well below.

## Strikes and bans

Addresses that overdo it collect **strikes** (`cmd/blindswitch/guard.go`):

| Strike | When |
|---|---|
| rate limit | a new room or an attempt to enter, a new, an open or a waiting connection over the `perAddress` limits |
| invalid | a broken handshake (not in a room within `connections.joinTimeout`, garbage, not `enter`, no room name), a missing or wrong proof of work, too many open rooms, an unknown Ethernet token |
| flooding | for every second's worth of traffic dropped over the limit (`messages.perSecond` messages or `traffic.perSecond` bytes) |
| volume | more than `traffic.volume` within `traffic.volumeWindow`: banned at once, without strikes (the relay adds up a member's traffic about once a second, so up to a second late) |

Normal use collects no strikes: tested with RunThemAll's multiplayer demos, PCs and console games
(`banned: 0` afterwards, no data dropped).

### What a ban does

- Strikes run out at `bans.strikes` per `bans.window` (a token bucket). More strikes than that
  **ban** the address.
- All its open connections are closed at once, new ones are refused for `bans.time`.
- Every further ban within a day is `bans.factor` times as long: 10 min, 30 min, 90 min, 4.5 h,
  13.5 h, then `bans.max` 24 h.
- A control socket of a banned address gets an error message with the end of the ban, e.g. "This
  address is blocked until 15:04 UTC (missing proof of work). Please try again later."
- Ethernet ports and addresses that keep trying get a plain HTTP 403.
- `bans.always` blocks addresses for good.
- `bans.exempt` never limits them. Members behind one router share an address: a LAN party on its
  own relay can exempt its network.

### IPv6

- The relay counts an IPv6 /64 network as one address.
- Some providers hand out a whole /48, that is 65536 such networks: enough to get banned again
  and again, each time from a fresh one.
- So when `bans.ipv6Wide` (4) networks of one /48 are banned at the same time, the whole /48 is
  banned until the last of these bans ends: its open connections are closed, every address in it
  is refused.
- The ban list gets one more line with the /48 as address and the reason
  `4 networks of this /48 banned`, so it survives a restart like every ban.
- For [auto-off](#auto-off) the /48 and its networks count as one ban: one offender cannot switch
  the relay off.

### Ban list

Every ban goes to the log
(`guard: 203.0.113.7 banned for 10m0s (invalid requests, ban 1 today), 2 connection(s) closed`) and,
as one JSON line, to `bans.log` (`bans.jsonl`), the list of addresses that misbehaved:

```json
{"time":"2026-11-28T17:05:12Z","event":"ban","address":"203.0.113.7","until":"2026-11-28T17:15:12Z","ban":1,"reason":"invalid requests"}
```

- At the start the relay reads the list again: bans that still run stay in force, and earlier
  bans of the last 24 hours count for the longer bans of repeat offenders.
- Entries older than `bans.keep` (24 hours) are removed at the start and every hour (addresses
  are personal data); bans that still run stay.
- Nothing else is kept on disk.

## Traffic of the day

A rented server has a traffic allowance. The relay adds up everything it delivers per UTC day
(`trafficToday` in `/healthz`).

- **The budget:** `traffic.perDay`, 1 GB by default. That is about 10 Doom players for 3 hours: a
  small start for testing, raise it for real use.
- **Over it:** no new players until 00:00 UTC (HTTP 503 with a text that says so, `/healthz` 503
  with `"budget":true`).
- **Running games go on,** and their members may still plug in their PCs' network cards.
- It ends by itself at midnight; the log gets one line when it starts and one when it ends.
- The count is kept in memory only: **a restart starts it at 0**, so restarting several times a
  day lets through more than the budget.

## Auto-off

Normal use causes no bans at all. If addresses from more than `autoOff.maxBans` (10) networks are
banned within `autoOff.window` (1 hour), something is very wrong (an attack with many addresses),
and the relay **switches itself off**:

- **Networks, not addresses:** all bans in one IPv4 /24 or one IPv6 /48 count as one. Whoever
  rents a block of addresses is still one offender.

What happens then:

- every new connection is refused with HTTP 503,
- the ban list gets `{"event":"auto-off",…}`,
- the log gets
  `guard: AUTO-OFF: 11 networks banned within 1 hour. New connections refused, the 37 open one(s) go on. It ends by itself at 18:05 UTC …`,
- `/healthz` answers 503, so monitoring notices.

Two modes (`autoOff.mode`):

- **`"soft"`** (default): games that already run **go on**. Their members stay connected and may
  still plug in their PCs' network cards; banned addresses are thrown out as always. Only nobody
  new gets in.
- **`"hard"`**: every connection is closed as well.

Switch it on again:

- **By itself** after `autoOff.duration` (1 hour). The log and the ban list say so. `0`: only you
  switch it on again.
- **By hand:** look at the ban list, then delete `auto-off.json` and restart, or restart with
  `-unlock`.
- The state file (`auto-off.json`) keeps the relay off over a restart, until the time is over.

The price: this trades availability for safety. Whoever can get addresses from more than 10
networks banned within an hour can stop new games on purpose, for an hour at a time (the soft
mode at least keeps running games alive). Raise `maxBans`, or set it to `0`, if availability
matters more.

## Log

- **By default the relay logs little:** its start and its end, bans, auto-off, the traffic budget
  and warnings.
- **A status line an hour, while it is in use:**
  `status: up 3h12m, 2 room(s), 5 player(s), 12.3 MB delivered today, at most 7 player(s) at the same time in the last hour`.
  An hour in which nobody was in a room gets no line.
- **A line when it ends** (SIGINT, SIGTERM, a container that is stopped or scaled down):
  `blindswitch stopping (asked to end): up 3h12m, 2 room(s), 5 player(s), 12.3 MB delivered today. Every connection is closed.`
- **Numbers only, no addresses:** who a player is, is never logged; only bans name an address.
- **Nothing about rooms and players:** who played when is nobody's business, and a busy relay
  would fill the disk.
- **With `log.rooms`** it also logs every room and peer (joined, left, closed, Ethernet port
  opened), and when a member leaves, what it cost:
  `peer 1875026791 left (57s, 1473 messages, sent 164.6 KB, delivered 164.3 KB (2.9 KB/s), 0 dropped)`.
  That is useful to measure what a game needs.
