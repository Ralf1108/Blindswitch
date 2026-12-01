# BlindSwitch

**A network switch in software: it puts browsers into shared virtual networks and passes their
traffic on, without being able to read it.**

- **Browsers cannot connect to each other directly:** no open ports, no raw TCP or UDP.
  BlindSwitch is the switch they plug into instead. Every page connects over a WebSocket, and
  the pages in the same **room** share one virtual network segment.
- **It forwards, it does not interpret:** Ethernet frames through a learning switch (by MAC
  address, like a real one), binary packets to one member or to everybody, small JSON messages.
  It knows nothing about the applications on top.
- **It is blind:** the clients encrypt everything before it leaves the browser. The relay only
  moves sealed data it cannot open.
- **It stays inside the room:** no gateway to the internet, no game logic, no protocol knowledge
  beyond MAC addresses.

## Use cases

- **Emulators that find each other: [RunThemAll](https://github.com/Ralf1108/RunThemAll).** The
  reason BlindSwitch exists. DOS, Windows, console and PC emulators run in the browser, and
  BlindSwitch connects them like a network cable would: DOS games over IPX (Doom, Duke Nukem 3D),
  console emulators playing in lockstep, virtual PCs (v86) with a network card in one LAN.
- **A LAN party over the internet.** Friends in different places play old LAN games together, as
  if their computers stood in one room on one switch: open the same room, and the emulated
  machines see each other.
- **Your own application.** Anything in the browser that needs a shared network segment or a
  packet relay between a few peers can use it. The protocol is in
  [SPECIFICATION.md](SPECIFICATION.md).

## How it works

<a href="docs/how-it-works.svg"><img src="docs/how-it-works.svg" width="640" alt="Alice's browser encrypts; BlindSwitch passes the sealed packets and Ethernet frames on to Bob and Carol, whose browsers decrypt them"></a>

*Click the picture to see it in full size.*

1. Every page connects to the relay (over a WebSocket).
2. The page enters a room: a virtual network segment. Whoever enters a room ID first creates the
   room, the others join it.
3. From then on the relay passes everything on to the other members of that room, as a switch
   passes frames between the ports of one network.

The picture shows the example of a game: Alice's emulator sends, Bob's and Carol's receive.

## What the relay sees

| BlindSwitch sees | BlindSwitch does not see |
|---|---|
| IP addresses, times, how much each member sends | the data itself: game state, chat, the payload of Ethernet frames (sealed) |
| a room ID chosen by the clients (e.g. a hash of name and password) | room names, passwords, user names |
| receiver of a packet (one member or everybody), MAC addresses of frames | anything inside a packet or frame |

The relay is built to be **untrusted**: even whoever runs it cannot read along. The encryption is
the job of the clients; RunThemAll's is described in
[multiplayer-encryption.md](https://github.com/Ralf1108/RunThemAll/blob/main/docs/multiplayer-encryption.md).

## Features

- **Rooms without passwords on the server.** A room is its ID; up to 8 members by default, the
  first one is the host. Clients that want a closed room derive the ID from a secret (RunThemAll:
  from room name and password), so a wrong password is simply another room.
- **Three ways to send:**
  - Ethernet frames, through a virtual learning switch: the "network cable" of an emulated or
    virtual PC (an optional DHCP server hands out addresses to clients that send plain frames),
  - binary packets, to one member or to everybody,
  - small JSON messages.
- **Simple to run.** One program, no database, everything in memory.
- **A pure switch.** No application logic and **no gateway to the internet**: data only goes
  between the members of a room.
- **Protected against abuse.** Limits, a small computing puzzle for new rooms, temporary bans, a
  traffic budget per day and an emergency stop: [Protection against abuse](docs/protection.md).
- **Polite.** Before it closes a connection itself (restart, idle room) it tells the client why.

## Quick start

With Docker:

```sh
docker run -p 8090:8090 ghcr.io/ralf1108/blindswitch
```

The relay now listens on `ws://localhost:8090`. To try it with RunThemAll: click **Multiplayer**
at the top right and enter this address under *Server*.

Without Docker: download the program for your system from the
[releases](https://github.com/Ralf1108/Blindswitch/releases) and start it, or from source
(Go 1.27.4 or newer): `go run ./cmd/blindswitch -config config.dev.json`.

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
