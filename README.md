# BlindSwitch

**A meeting point for browser games: it passes data between players and cannot read it.**

- Two browsers cannot connect to each other directly. BlindSwitch is the server in between.
- Players meet in a **room**. Whatever one sends, the relay passes on to the others in the room.
- Everything is **encrypted in the browser** before it leaves. The relay only moves sealed boxes
  it cannot open: hence "blind".
- That is enough for a LAN party of DOS games, two console emulators playing together, or two
  virtual PCs in one network, all in the browser.

Made for [RunThemAll](https://github.com/Ralf1108/RunThemAll) (DOS, Windows, console and PC
emulators in the browser), but any browser application that needs rooms and a packet relay can
use it.

## How it works

```mermaid
flowchart LR
    subgraph A["Browser of Alice"]
        GA["game / emulator"] --> EA["encrypts<br/>(keys stay in the browser)"]
    end
    subgraph B["Browser of Bob"]
        EB["decrypts"] --> GB["game / emulator"]
    end
    subgraph C["Browser of Carol"]
        EC["decrypts"] --> GC["game / emulator"]
    end
    subgraph S["BlindSwitch (relay server)"]
        R["room 3f9a…<br/>(an ID, not a name)"]
        SW["virtual Ethernet switch<br/>(by MAC address)"]
    end
    EA -- "WebSocket: sealed packets 🔒" --> R
    R -- "🔒" --> EB
    R -- "🔒" --> EC
    EA -. "sealed Ethernet frames 🔒" .-> SW
    SW -.-> EB
```

1. Every player's page connects to the relay (over a WebSocket).
2. The page enters a room. Whoever enters a room ID first creates the room, the others join it.
3. From then on the relay passes everything on to the other members of that room.

## What the relay sees

| BlindSwitch sees | BlindSwitch does not see |
|---|---|
| IP addresses, times, how much each member sends | game data, chat, Ethernet payload (sealed) |
| a room ID chosen by the clients (e.g. a hash of name and password) | room names, passwords, player names |
| receiver of a packet (one member or everybody), MAC addresses of frames | anything inside a packet or frame |

The relay is built to be **untrusted**: even whoever runs it cannot read along. The encryption is
the job of the clients; RunThemAll's is described in
[multiplayer-encryption.md](https://github.com/Ralf1108/RunThemAll/blob/main/docs/multiplayer-encryption.md).

## Features

- **Rooms without passwords on the server.** A room is its ID; up to 8 members by default, the
  first one is the host. Clients that want a closed room derive the ID from a secret (RunThemAll:
  from room name and password), so a wrong password is simply another room.
- **Three ways to send:**
  - binary packets, to one member or to everybody,
  - small JSON messages,
  - Ethernet frames of an emulated PC, through a virtual switch (the "network cable" of the PC).
- **Simple to run.** One program, no database, everything in memory.
- **A pure switch.** No game logic and **no gateway to the internet**: data only goes between the
  members of a room.
- **Protected against abuse.** Limits, a small computing puzzle for new rooms, temporary bans, a
  traffic budget per day and an emergency stop: [Protection against abuse](docs/protection.md).
- **Polite.** Before it closes a connection itself (restart, idle room) it tells the client why.

## Quick start

With Docker:

```sh
docker run -p 8090:8090 ghcr.io/ralf1108/blindswitch
```

The relay now listens on `ws://localhost:8090`. In RunThemAll: click **Multiplayer** at the top
right and enter this address under *Server*.

Without Docker: download the program for your system from the
[releases](https://github.com/Ralf1108/Blindswitch/releases) and start it, or from source
(Go 1.24): `go run . -config config.dev.json`.

## Run it

For a relay on the internet you also need TLS (`wss://`) and a few settings. Step by step:
**[Hosting](docs/hosting.md)**.

## Documentation

| Page | What is in it | For whom |
|---|---|---|
| [Hosting](docs/hosting.md) | start the relay with Docker or as a program, TLS, reverse proxy, stop and restart | whoever runs a relay |
| [Settings](docs/configuration.md) | every field of `config.json` with its default, monitoring with `/healthz` | whoever runs a relay |
| [Protection against abuse](docs/protection.md) | limits, proof of work, strikes and bans, traffic of the day, auto-off, log | whoever runs a public relay |
| [Performance](docs/performance.md) | how many players a server carries, measurements, load test | whoever plans a server |
| [Specification](SPECIFICATION.md) | the protocol, the security model, outlook | whoever writes a client |
| [Development](docs/development.md) | build, tests, source files, releases | whoever changes the code |

## Status

**Beta.**

- Tested with two to three browsers per room.
- A load test with 3000 simulated players.
- A malicious-relay test of RunThemAll's end-to-end encryption.
- No long public operation yet.

## Licence

MIT, see [LICENSE](LICENSE). Dependency: [coder/websocket](https://github.com/coder/websocket) (ISC).
