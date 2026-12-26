# Settings (config.json)

[Start page](../README.md) · [Hosting](hosting.md) · [Protection against abuse](protection.md) · [Performance](performance.md) · [Development](development.md)

- The relay runs without a settings file. A `config.json` only holds what you want to change.
- `./blindswitch -print-config > config.json` writes all settings with their defaults;
  [config.example.json](../config.example.json) is the same as a file.
- Missing fields keep their default. Unknown fields are an error, so typos do not go unnoticed.
- Durations: `"90s"`, `"10m"`, `"12h"` (or a number of seconds).
- Sizes: `"64KB"`, `"200MB"` (1024-based, or a number of bytes).

## The settings most people need

| Field | What for |
|---|---|
| `origins` | which web pages may use your relay, e.g. `["ralf1108.github.io"]` |
| `trustProxy` | `true` behind a reverse proxy, see [Hosting](hosting.md#behind-a-reverse-proxy) |
| `rooms.maxMembers` | most clients per room (default 8); a game can ask for fewer |
| `traffic.perDay` | traffic budget of the whole relay per day (default 1 GB, a small start: raise it for real use) |
| `connections.max` | connections of the whole relay (default 2000; 1000 on a small server) |

## All settings

| Field | Default | Meaning |
|---|---|---|
| `listen` | `":8090"` | listen address |
| `tls.cert`, `tls.key` | `""` | certificate and key files for TLS without a reverse proxy |
| `origins` | `["*"]` | pages allowed to connect (host patterns, e.g. `"ralf1108.github.io"`, `"localhost:*"`); `"*"`: any |
| `trustProxy` | `false` | client IP from `X-Forwarded-For` (last entry) |
| `rooms.max` | `1000` | rooms at the same time |
| `rooms.maxMembers` | `8` | members per room, at least 2; one more gets the error `full`. It holds for every room of the relay; whoever creates a room can ask for fewer (`maxMembers` in `enter`), never for more. Tested with 16. A message to everybody costs its size times the other members, so bigger rooms reach the traffic limits sooner |
| `rooms.ttl` | `"12h"` | a room is closed after this time |
| `rooms.idle` | `"15m"` | a room in which nothing was passed on for this time is closed (a forgotten browser tab); at least `"1m"`; `0`: never |
| `rooms.proofOfWork` | `18` | proof of work for a new room in bits: about 2^bits SHA-256 hashes, 18 ≈ 1 s in a browser (each bit more doubles it); it gets harder by up to 3 bits, see [Proof of work](protection.md#proof-of-work); `0`: off |
| `rooms.proofOfWorkBusy` | `30` | from this many new rooms per minute on the whole relay the proof of work gets harder for everybody; `0`: never |
| `connections.max` | `2000` | open connections of the whole relay; more get HTTP 503; also limits the TCP connections (to 256 more); `0`: no limit |
| `connections.joinTimeout` | `"1m"` | a connection that is not in a room after this time is closed (the proof of work included) |
| `connections.queue` | `"1MB"` | data waiting for one slow receiver (per connection); more is dropped like lost packets |
| `connections.queueTotal` | `"256MB"` | data waiting for all receivers together; more is dropped; at least `connections.queue`; `0`: no limit |
| `messages.maxSize` | `"16KB"` | largest message; a larger one closes the connection |
| `messages.perSecond` | `600` | messages per second per member (bursts up to twice; more is dropped like lost packets) |
| `traffic.perSecond` | `"64KB"` | bytes per second per member, counted as delivered (size times recipients) |
| `traffic.burst` | `"8MB"` | reserve per member above `perSecond`, for one-off transfers (a save state) |
| `traffic.volume` | `"200MB"` | traffic an address may cause within `volumeWindow` (delivered); more bans it at once; `0`: no limit |
| `traffic.volumeWindow` | `"1h"` | time window of `volume` |
| `traffic.perDay` | `"1GB"` | traffic of the whole relay per UTC day (delivered); over it nobody new gets in until 00:00 UTC, running games go on; `0`: no limit |
| `perAddress.roomsPerMinute` | `10` | new rooms per minute per address; 1 or more, `0`: no limit |
| `perAddress.joinsPerMinute` | `30` | attempts to enter a room per minute per address (one per connection, new room or not); 1 or more, `0`: no limit |
| `perAddress.connectionsPerMinute` | `60` | new connections per minute per address; 1 or more, `0`: no limit |
| `perAddress.maxConnections` | `20` | open connections per address; `0`: no limit |
| `perAddress.maxRooms` | `20` | rooms created by an address that are still open; `0`: no limit |
| `perAddress.maxWaiting` | `10` | connections of an address that are not in a room yet (so that a few addresses cannot fill `connections.max` with idle connections); `0`: no limit |
| `bans.strikes` | `20` | strikes within `bans.window` that ban an address; `0`: never ban for strikes |
| `bans.window` | `"10m"` | strikes are forgotten at this pace |
| `bans.time` | `"10m"` | first ban |
| `bans.factor` | `3` | every further ban of an address within a day this many times as long; at least `1` |
| `bans.max` | `"24h"` | longest ban; at least `bans.time` |
| `bans.ipv6Wide` | `4` | IPv6: this many banned /64 networks of one /48 at the same time ban the whole /48; `0`: off |
| `bans.always` | `[]` | always refused: addresses or networks, e.g. `["203.0.113.7", "198.51.100.0/24"]` |
| `bans.exempt` | `[]` | never banned and without the limits per address, e.g. your own network (the limits per member and of the whole relay stay) |
| `bans.log` | `"bans.jsonl"` | ban list: every ban as a JSON line, read again at the start; `""`: none |
| `bans.keep` | `"24h"` | entries of the ban list are removed after this time (bans that still run stay); `0`: kept for ever |
| `autoOff.maxBans` | `10` | bans from more networks than this (IPv4 /24, IPv6 /48) within `autoOff.window` switch the relay off; `0`: never |
| `autoOff.window` | `"1h"` | time window of `maxBans` |
| `autoOff.duration` | `"1h"` | an auto-off ends by itself after this time; `0`: only the operator ends it |
| `autoOff.mode` | `"soft"` | `"soft"`: running games go on, nobody new gets in; `"hard"`: every connection is closed |
| `autoOff.stateFile` | `"auto-off.json"` | records an auto-off, so it lasts over a restart; `""`: not kept |
| `log.rooms` | `false` | log lines about rooms and peers (joined, left with its traffic, closed); off: only the start, bans, auto-off and warnings are logged |

## Monitoring: `/healthz`

`GET /healthz` (or the same under `/health`) answers with JSON, for monitoring:

```json
{"ok":true,"version":…,"rooms":…,"clients":…,"connections":…,"banned":…,"trafficToday":…,"proofOfWork":{"bits":18,"roomsLastMinute":…}}
```

- `trafficToday`: bytes delivered since 00:00 UTC.
- `proofOfWork.bits`: what a new room costs now; more than `rooms.proofOfWork` means the relay is busy.
- After an [auto-off](protection.md#auto-off): HTTP 503 with `"ok":false` and `"off":{"since":…,"until":…,"reason":…}`.
- Over the [traffic budget of the day](protection.md#traffic-of-the-day): HTTP 503 with `"ok":false` and `"budget":true`.
