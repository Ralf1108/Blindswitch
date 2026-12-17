# Protection against abuse: limits, bans, auto-off

[Start page](../README.md) · [Hosting](hosting.md) · [Settings](configuration.md) · [Performance](performance.md) · [Development](development.md)

A public relay can be misused: to push data around, to fill it with rooms, to take it down. The
relay defends itself in five steps. Normal players notice none of it.

| Step | What happens |
|---|---|
| 1. [Limits](#limits) | too much traffic is dropped, too many connections are refused |
| 2. [Proof of work](#proof-of-work) | a new room costs the browser about a second of computing |
| 3. [Strikes and bans](#strikes-and-bans) | an address that keeps overdoing it is locked out for a while |
| 4. [Traffic of the day](#traffic-of-the-day) | over the daily budget nobody new gets in until midnight |
| 5. [Auto-off](#auto-off) | bans from many networks within an hour: the relay takes nobody new for an hour |

- Every value is a setting. Names like `traffic.perSecond` are fields of `config.json`:
  [Settings](configuration.md).
- What the relay writes down: [Log](#log).
- What it can be misused for at all, and what not:
  [What the relay can be misused for](#what-the-relay-can-be-misused-for).

## Limits

### How traffic is counted

- As bytes **delivered**: the size of a packet times the members it goes to. A broadcast in a
  room of 8 costs 7 times its size, so nobody can multiply traffic through a room.
- An **address** is an IPv4 address or an IPv6 /64 network (one home or phone connection).

### What games really need

Measured with two players (bytes delivered per player, encrypted):

| Game | Traffic |
|---|---|
| Doom, Heretic (IPX, 35 packets per second to every other player) | 3.3 KB/s; with 4 players ~10 KB/s, ~40 MB per hour |
| NES / SNES lockstep (inputs every frame, the save state once at the start) | 1.2–1.9 KB/s; the SNES state 76 KB in all |
| Duke Nukem 3D | 0.8 KB/s |
| Tiny Core PCs, ping | below 0.1 KB/s |

The defaults that follow from it:

| Limit | Default | Compared with a game |
|---|---|---|
| per member (`traffic.perSecond`) | 64 KB/s | 5 times Doom with 4 players |
| reserve per member (`traffic.burst`) | 8 MB | one-off transfers: a save state, an OpenTTD map |
| per address and hour (`traffic.volume`) | 200 MB | 5 times a Doom player; four Doom players behind one router stay below it |

Copying files between emulated PCs is slowed down to 64 KB/s. That is intended.

### Who is limited

- **A member:** traffic over `messages.perSecond` or `traffic.perSecond` is dropped, like lost
  packets.
- **An address** (`perAddress`): new rooms, open rooms, attempts to enter, new connections, open
  connections, connections still waiting outside a room. Over a limit: HTTP 429.
  - IPv6: all /64 networks of one /48 together get twice the limit for open rooms and open
    connections (a /48 holds 65536 of them).
- **The whole relay:** at most `connections.max` (2000) connections. Over it: HTTP 503.
  - 2000 game members need about 3 CPU cores and 300 Mbit/s ([Performance](performance.md)). On
    a small server with 1–2 cores take 1000.
  - A PC in a room uses two connections: control socket and Ethernet port.
  - Ethernet ports of members still get in when the relay is full: at most 128 over
    `connections.max`, and at most 4 ports per member.

### Raw connections

`connections.max` counts WebSockets. Below them the relay

- takes at most `connections.max` + 256 TCP connections at the same time,
- takes at most `perAddress.maxConnections` + 16 (36) TCP connections from one address, so one
  address cannot hold every place with connections that say nothing,
- reads at most 8 KB of request headers and waits at most 10 seconds for them,
- closes connections that are no WebSocket after 60 idle seconds.

Behind a reverse proxy (`trustProxy`) every connection comes from the proxy. The limit per
address is off then: the proxy has to limit its clients itself.

### Idle rooms

- A room is closed when nothing was passed on in it for `rooms.idle` (15 minutes) and nobody
  entered: a forgotten browser tab, or a player waiting alone.
- The members get a `bye` message that says why (also when a room reaches `rooms.ttl`), so the
  page can tell the player.

## Proof of work

Before a new room is created the browser has to solve a small puzzle.

- **The puzzle:** find a number whose SHA-256 hash with a random challenge starts with 18 zero
  bits. About 260,000 hashes: a second on a computer, a few seconds on a phone.
- **Why:** a bot that wants to open thousands of rooms pays hours of CPU time.
- **Only for new rooms:** entering a room that exists needs no proof.

The puzzle **gets harder** when it has to, by up to 3 bits (8 times the work):

| When | More bits |
|---|---|
| the whole relay created `rooms.proofOfWorkBusy` (30) or more rooms in the last minute | 1; from 60 rooms 2; from 120 rooms 3: for everybody |
| the relay is filling up: half of `rooms.max` open | 1; from three quarters 2; from 90 % 3: for everybody |
| this address created more than 3 rooms in the last 10 minutes | 1 for every room more than 3, up to 3 (not for `bans.exempt`) |

- A wave of new rooms slows itself down that way. Players who open a room or two never notice.
- Keep `rooms.proofOfWork` well below its maximum of 22: with it the hardest puzzle has 25 bits,
  which takes longer than `connections.joinTimeout` on most devices.

## Strikes and bans

Addresses that overdo it collect **strikes**:

| Strike | When |
|---|---|
| rate limit | a new room, an attempt to enter, or a new, open or waiting connection over the `perAddress` limits |
| invalid | a broken handshake (not in a room within `connections.joinTimeout`, garbage, not `enter`, no room name, a second `enter` for another room), a missing, wrong or unanswered proof of work, too many open rooms, an unknown Ethernet token, a fifth Ethernet port |
| flooding | every second's worth of traffic dropped over the limit (`messages.perSecond` messages or `traffic.perSecond` bytes) |
| volume | more than `traffic.volume` within `traffic.volumeWindow`: banned at once, without strikes (up to a second late) |

Normal use collects no strikes: tested with RunThemAll's multiplayer demos, PCs and console games
(`banned: 0` afterwards, no data dropped).

### What a ban does

- **When:** more than `bans.strikes` (20) strikes within `bans.window` (10 minutes).
- **Effect:** all open connections of the address are closed, new ones are refused for
  `bans.time`.
- **Repeat offenders:** every further ban within a day is `bans.factor` times as long: 10 min,
  30 min, 90 min, 4.5 h, 13.5 h, then `bans.max` 24 h.
- **What the client sees:** a control socket gets an error with the end of the ban, e.g. "This
  address is blocked until 15:04 UTC (missing proof of work). Please try again later." Ethernet
  ports and addresses that keep trying get a plain HTTP 403.
- **`bans.always`** blocks addresses for good.
- **`bans.exempt`** never limits them. Members behind one router share an address: a LAN party
  on its own relay can exempt its network.

### IPv6

- An IPv6 /64 network counts as one address. Some providers hand out a whole /48, that is 65536
  such networks: enough to come back from a fresh one after every ban.
- So when `bans.ipv6Wide` (4) networks of one /48 are banned at the same time, the whole /48 is
  banned until the last of these bans ends.
- The ban list gets a line with the /48 and the reason `4 networks of this /48 banned`.
- For [auto-off](#auto-off) the /48 and its networks count as one ban.

### Ban list

Every ban goes to the log and, as one JSON line, to `bans.log` (`bans.jsonl`):

```
guard: 203.0.113.7 banned for 10m0s (invalid requests, ban 1 today), 2 connection(s) closed
```

```json
{"time":"2026-11-28T17:05:12Z","event":"ban","address":"203.0.113.7","until":"2026-11-28T17:15:12Z","ban":1,"reason":"invalid requests"}
```

- **At the start** the relay reads the list again: bans that still run stay in force, and bans
  of the last 24 hours count for the longer bans of repeat offenders.
- **Entries older than `bans.keep`** (24 hours) are removed at the start and every hour, because
  addresses are personal data. Bans that still run stay.
- Nothing else is kept on disk.

## Traffic of the day

A rented server has a traffic allowance. The relay adds up everything it delivers per UTC day
(`trafficToday` in `/healthz`).

- **The budget:** `traffic.perDay`, 1 GB by default. That is about 10 Doom players for 3 hours:
  a small start for testing, raise it for real use.
- **Over it:** no new players until 00:00 UTC (HTTP 503 with a text that says so, `/healthz` 503
  with `"budget":true`).
- **Running games go on,** and their members may still plug in their PCs' network cards.
- **It ends by itself** at midnight. The log gets a line when it starts and when it ends.
- **A restart starts the count at 0:** it is kept in memory only, so restarting several times a
  day lets through more than the budget.

## Auto-off

Normal use causes no bans at all. Bans from more than `autoOff.maxBans` (10) networks within
`autoOff.window` (1 hour) mean an attack with many addresses, and the relay **switches itself
off**.

- **Networks, not addresses:** all bans in one IPv4 /24 or one IPv6 /48 count as one. Whoever
  rents a block of addresses is still one offender.

**What happens**

- Every new connection is refused with HTTP 503, and `/healthz` answers 503, so monitoring
  notices.
- The ban list gets `{"event":"auto-off",…}`, the log
  `guard: AUTO-OFF: 11 networks banned within 1 hour. New connections refused, the 37 open one(s) go on. It ends by itself at 18:05 UTC …`.

**Two modes** (`autoOff.mode`)

- **`"soft"`** (default): running games **go on**, and their members may still plug in their
  PCs' network cards. Only nobody new gets in.
- **`"hard"`**: every connection is closed as well.

**Switch it on again**

- **By itself** after `autoOff.duration` (1 hour). `0`: only you switch it on again.
- **By hand:** look at the ban list, then restart with `-unlock` (or delete `auto-off.json` and
  restart).
- The state file `auto-off.json` keeps the relay off over a restart, until the time is over.

**The price:** this trades availability for safety. Whoever gets addresses from more than 10
networks banned within an hour can stop new games on purpose, for an hour at a time. Raise
`maxBans`, or set it to `0`, if availability matters more.

## What the relay can be misused for

**Not possible**

- **Attacks on other servers:** the relay never opens a connection itself and has no gateway to
  the internet. It only answers its own clients. It is no proxy, no open relay, no amplifier.
- **Hosting or storing files:** nothing is stored; data only flows while both sides are online,
  at most 64 KB/s per member and 1 GB a day for the whole relay.
- **Reading or changing other rooms:** data only reaches members of the same room; a sender
  cannot fake its peer ID.

**Possible, and how it is limited**

- **A hidden channel between programs** (for example a botnet's command channel): whoever knows
  the same room name can exchange small messages, like on any chat service. `origins` only stops
  other web pages; a script can send any `Origin`. Rooms end after 12 hours or 15 minutes without
  traffic, and the limits keep it slow. The data is opaque to the relay, so it cannot tell such use
  from a game.
- **Taking the relay down:** many connections, rooms or bytes. Limits, proof of work, bans and
  auto-off ([above](#limits)) keep it running or switch it off for an hour.
- **Costs on a cloud host:** requests and running time cost money even if the relay refuses them.
  Set a budget with an emergency stop (Azure: [Hosting](hosting.md#on-azure-container-apps)).

**Guessing a room name** is covered under [Proof of work](#proof-of-work) and
[Strikes and bans](#strikes-and-bans): clients derive room names from a secret.

## Log

- **Short by default:** start and end of the relay, bans, auto-off, the traffic budget, warnings.
- **A status line an hour, while it is in use.** An hour in which nobody was in a room gets none.

  ```
  status: up 3h12m, 2 room(s), 5 player(s), 12.3 MB delivered today, at most 7 player(s) at the same time in the last hour
  ```

- **A line when it ends** (SIGINT, SIGTERM, a container that is stopped or scaled down):

  ```
  blindswitch stopping (asked to end): up 3h12m, 2 room(s), 5 player(s), 12.3 MB delivered today. Every connection is closed.
  ```

- **No player addresses:** only bans name an address.
- **Nothing about rooms and players:** who played when is nobody's business, and a busy relay
  would fill the disk.
- **With `log.rooms`** every room and peer is logged too (joined, left, closed, Ethernet port
  opened, DHCP leases), and what a member cost when it leaves. Useful to measure what a game
  needs:

  ```
  peer 1875026791 left (57s, 1473 messages, sent 164.6 KB, delivered 164.3 KB (2.9 KB/s), 0 dropped)
  ```
