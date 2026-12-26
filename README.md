# BlindSwitch

**A network switch in software for browsers.** It puts web pages into shared virtual networks and
passes their traffic on, without being able to read it.

- **Why:** browsers in different networks cannot simply connect to each other. BlindSwitch is the
  switch they all can plug into.
- **Rooms:** the pages in one room share a virtual network, like computers on one switch.
- **Blind:** the pages encrypt everything themselves. The relay only moves sealed data.
- **Closed:** data stays inside the room. There is no gateway to the internet.

## Use cases

- **Emulators that find each other.** [RunThemAll](https://github.com/Ralf1108/RunThemAll) runs
  DOS, Windows, console and PC emulators in the browser. BlindSwitch is their network cable: DOS
  games over IPX (Doom, Duke Nukem 3D), consoles in lockstep, virtual PCs in one LAN.
- **Browser games with multiplayer.** [CouchFight](https://github.com/Ralf1108/CouchFight), an
  action game for up to four players on one device, online or mixed, and
  [Sandbox War](https://github.com/Ralf1108/SandboxWar), a 3D action game with vehicles for up to
  16 players in one world. Both use BlindSwitch for their online games.
- **A LAN party over the internet.** Friends in different places open the same room and play old
  LAN games as if their computers stood on one switch.
- **Your own application.** Anything in a browser that needs a shared network or a packet relay
  between a few peers. A ready client library for JavaScript:
  [BlindSwitchClient](https://github.com/Ralf1108/BlindSwitchClient) (encryption, direct WebRTC
  links with the relay as fallback). The protocol: [SPECIFICATION.md](SPECIFICATION.md).

## How it works

<a href="docs/how-it-works.svg"><picture><source media="(max-width: 600px)" srcset="docs/how-it-works-mobile.svg"><img src="docs/how-it-works.svg" width="640" alt="Alice (WiFi at home), Bob (another WiFi) and Carol (mobile network) cannot simply connect to each other; each connects out to BlindSwitch on the internet. Alice's game sends packets and messages over WebSocket /v1 to her room; the relay passes them on to Bob and Carol, reading only who gets a packet"></picture></a>

*Click the picture to see it in full size. It shows a game as an example. The encryption is left out: it happens in the
browsers, see [the same picture with encryption](https://github.com/Ralf1108/BlindSwitchClient#encryption) in BlindSwitchClient.*

The players sit in different networks (WiFi at home, mobile network, …). Their routers let nothing
in that was not asked for from inside, so the browsers cannot simply connect to each other. But every
one of them can reach the relay: the connection goes out, like opening any web page.
(BlindSwitchClient then tries a direct WebRTC link next to it and keeps the relay where that fails.)

1. Every page connects to the relay over a WebSocket (`/v1`).
2. It enters a room. Whoever comes first creates the room, the others join it.
3. The relay passes packets and messages on to the other members of the room: to one member or
   to everybody. It reads only the receiver, not the data.

A virtual PC's network card works the same way: the browser is the switch (by MAC address) and
sends the Ethernet frames as packets, sealed whole
([BlindSwitchClient's `ethernet.js`](https://github.com/Ralf1108/BlindSwitchClient#virtual-ethernet-ethernetjs)).

## What the relay sees

With clients that encrypt, like BlindSwitchClient with a password (all three games above use it):

| BlindSwitch sees | BlindSwitch does not see |
|---|---|
| IP addresses, times, how much each member sends | the data itself: game state, chat, Ethernet frames of virtual PCs |
| a room ID chosen by the clients (e.g. a hash of name and password) | room names, passwords, player names (the clients send a placeholder) |
| the receiver of a packet (a member or everybody) | anything inside a packet, MAC or IP addresses of virtual PCs |

- The relay is built to be **untrusted**: even whoever runs it cannot read along.
- The encryption is the job of the clients:
  [BlindSwitchClient](https://github.com/Ralf1108/BlindSwitchClient#encryption) does it for you, the design comes from
  RunThemAll's [multiplayer-encryption.md](https://github.com/Ralf1108/RunThemAll/blob/main/docs/multiplayer-encryption.md).

## Features

- **Two ways to send:** binary packets and small JSON messages, each to one member or to
  everybody. Virtual PCs send their Ethernet frames as packets; the switch runs in the browser.
- **Rooms without passwords on the server.** A room is its ID, with up to 8 members (a setting; a game can ask for fewer). For a closed
  room the clients derive the ID from a secret, so a wrong password is simply another room.
- **Simple to run.** One program, no database, everything in memory.
- **Protected against abuse.** Limits, a small computing puzzle for new rooms, temporary bans, a
  traffic budget per day and an emergency stop: [Protection against abuse](docs/protection.md).
- **Polite.** Before it closes a connection itself (restart, idle room) it tells the client why.
- **Not a TURN server.** TURN forwards traffic to any address on the internet and needs UDP ports
  and user accounts. BlindSwitch only connects the members of a room, over one WebSocket port
  behind any web server. Clients that can reach each other directly (WebRTC) may do so and use the
  relay only to meet and as fallback.

## Quick start

```sh
docker run -p 8090:8090 ghcr.io/ralf1108/blindswitch
```

- The relay now listens on `ws://localhost:8090`.
- Try it with RunThemAll: click **Multiplayer** at the top right and enter this address under
  *Server*.
- Without Docker: take the program for your system from the
  [releases](https://github.com/Ralf1108/Blindswitch/releases), or run it from source (Go 1.27.5
  or newer): `go run ./cmd/blindswitch -config config.dev.json`.

## Run it

A relay on the internet also needs TLS (`wss://`) and a few settings. Step by step:
**[Hosting](docs/hosting.md)**, also for Azure.

## Documentation

| Page | What is in it | For whom |
|---|---|---|
| [Hosting](docs/hosting.md) | start the relay, TLS, settings for a public relay, Azure | whoever runs a relay |
| [Settings](docs/configuration.md) | every field of `config.json`, monitoring with `/healthz` | whoever runs a relay |
| [Protection against abuse](docs/protection.md) | limits, proof of work, bans, traffic of the day, auto-off, log | whoever runs a public relay |
| [Performance](docs/performance.md) | how many players a server carries, load test | whoever plans a server |
| [Specification](SPECIFICATION.md) | the protocol, the security model, design decisions | whoever writes a client |
| [Development](docs/development.md) | build, tests, source files, releases | whoever changes the code |

## Status

**Beta.**

- Tested with two to three browsers per room and a load test with 3000 simulated players.
- The end-to-end encryption of BlindSwitchClient is tested against a malicious relay.
- A public relay for RunThemAll, CouchFight and Sandbox War runs on Azure since December 2026 (scales to zero when unused,
  with a cost limit that takes it off the internet). No long public operation yet.

## Licence

MIT, see [LICENSE](LICENSE). Dependency: [coder/websocket](https://github.com/coder/websocket) (ISC).
