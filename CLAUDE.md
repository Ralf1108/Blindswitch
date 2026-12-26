# BlindSwitch: notes for working on it

A network switch in software for browsers: rooms are virtual network segments, the relay passes
packets and JSON messages between the members of a room without reading them (virtual PCs send
their Ethernet frames as packets; the switch by MAC address runs in the browser, BlindSwitchClient's
`ethernet.js`; the clients encrypt end to end). Main user: RunThemAll (emulators in the browser, LAN parties).

Related projects (separate repositories next to this one):
- `D:\Projects\BlindswitchClient`: the JavaScript client library (encryption, direct WebRTC
  links with STUN only, the relay as meeting point and fallback; no TURN).
- `D:\Projects\CouchFight`, `D:\Projects\SandboxWar`, `D:\Projects\RunThemAll`: browser games and
  emulators. All three speak to the relay only through a copy of BlindSwitchClient.
A protocol change here must be checked against BlindSwitchClient (`npm test` there with `RELAY` set)
and RunThemAll (`npm run test:netplay`).

## Where things are

- [README.md](README.md): what it is, use cases (short, for non-technical readers too)
- [SPECIFICATION.md](SPECIFICATION.md): the protocol, limits, security model, design decisions
  (section 10: read it before changing behaviour), WebTransport outlook (section 9)
- [docs/](docs/):
  - [hosting.md](docs/hosting.md): run a relay, TLS, reverse proxy, Azure
  - [configuration.md](docs/configuration.md): every field of `config.json`, `/healthz`
  - [protection.md](docs/protection.md): limits, proof of work, bans, traffic of the day,
    auto-off, log
  - [performance.md](docs/performance.md): measurements, load test
  - [development.md](docs/development.md): build, tests, source files, releases
- Settings files: `config.example.json` (all defaults), `config.prod.json` (public relay behind
  a proxy), `config.dev.json` (local testing), `azure/config.json` (the Azure relay)
- `cmd/blindswitch/`: the Go program (package `main`, tests next to the code)
- `loadtest/`: load test; `azure/`: scripts for Azure Container Apps
- `docs/how-it-works.mmd` is the template of `docs/how-it-works.svg` and its upright version for
  phones, `docs/how-it-works-mobile.svg` (the README picture, `<picture>` picks one; drawn
  by hand, dark colors like the portfolio page, without encryption: that is the clients' job and lives in
  BlindSwitchClient's `docs/encryption.svg`, the same picture with encryption): change all three together, do not put Mermaid back into the README (GitHub adds zoom
  buttons to it)

## Build and test

```sh
go vet ./... && go test ./...
go run golang.org/x/vuln/cmd/govulncheck@latest ./...
go run ./cmd/blindswitch -config config.dev.json      # local relay on ws://localhost:8090
```

- Go 1.27.5 or newer (`go.mod`: `go 1.27`, `toolchain go1.27.5`; an older Go downloads it).
  CI and release take the newest 1.27.x. 1.27.0 to 1.27.4 have known holes in net/http and encoding/json.
- Go 1.27.5 is installed at `C:\Program Files\Go` (winget `GoLang.Go`; on the PATH of new shells,
  else `export PATH="/c/Program Files/Go/bin:$PATH"`). No C compiler, so `-race` runs only in CI. Docker is not running. CI on GitHub runs vet, tests with `-race`, govulncheck and the
  build on every push. The workflow `security.yml` checks the
  source and the newest release binary every day and opens an issue when it finds holes.
- `gh` (GitHub CLI, logged in as Ralf1108) is at `C:\Program Files\GitHub CLI\gh.exe`, not on
  the PATH of the shell. Use it for workflow runs and releases: without login the GitHub API
  allows only 60 requests an hour.
- Every fix gets a test that fails without it.

## Conventions

- Docs and code comments in plain English, short sentences, bullet points; the README stays
  short, details go to `docs/`.
- One commit per fix or topic. Commit and push only when asked.
- Docs and spec change in the same commit as the behaviour they describe.
- Do not put the production address of the Azure relay into this repository (it was removed
  from the whole history once). Ask Azure for it when needed. (Clients like SandboxWar must
  name it in their code; that is their choice.)

## Release and deployment

- Release: `git tag -a v1.2.3 -m "BlindSwitch 1.2.3" && git push origin v1.2.3`. The workflow
  tests, then builds binaries (GitHub release) and the Docker image
  `ghcr.io/ralf1108/blindswitch` (tags `1.2.3`, `1.2`, `latest`; public, no login needed).
- Azure Container Apps, resource group `blindswitch-de-rg`, region `germanywestcentral`
  (Frankfurt; since 19 Dec 2026, before `blindswitch-se-rg` in `swedencentral`, deleted; West
  Europe hung while creating an environment), 0.25 vCPU, 0.5 GB, scale 0 to 1 (must stay at most
  1: rooms are in memory). Not App Service: its free tier F1 allows 5 WebSockets and 60 CPU
  minutes a day. The address is not kept in the repository: ask Azure for it
  (`az containerapp show -n blindswitch -g blindswitch-de-rg --query properties.configuration.ingress.fqdn -o tsv`).
  CouchFight, SandboxWar and RunThemAll name it in their code (RunThemAll maps the old Sweden
  address to it, `currentRelay` in `site/js/lobby.js`).
- `azure\update.cmd` deploys the newest release with `azure\config.json` and waits until the new
  version answers; `azure\status.cmd`, `azure\logs.cmd` (`system`, `history`) show the state.
  An update restarts the relay: running games end.
- Settings on Azure: `azure/config.json` (origins `ralf1108.github.io`, `trustProxy` true,
  rooms.max 50, rooms.maxMembers 16 (CouchFight asks for 6, RunThemAll 8, Sandbox War 16), connections.max 200, `log.rooms` on). Log Analytics with a daily cap of 0.1 GB.
- Subscription is pay-as-you-go without a spending limit. `azure\budget.cmd` set a budget of
  5 EUR a month on the resource group: mails to the owners at 50 % and 100 %; at 100 % the Logic
  App `blindswitch-stop` sets the app's ingress to internal (relay off the internet).
  `azure\update.cmd` sets it external again.

## Open

- Tested in Sweden: the emergency stop (`azure\stop.cmd` runs the same Logic App as the budget)
  and switching on again with `azure\update.cmd`. In Germany the budget and the Logic App were
  set up by `budget.ps1` the same way, the stop was not run there. Not tested: the budget firing
  by itself at 5 EUR.
- Fixed in BlindSwitchClient 1.5.0, not here: with direct WebRTC links nothing passed the relay,
  so it closed the room after `rooms.idle`. The client now sends a 1-byte packet (its tag 6) to the
  room after 4 minutes of silence on the relay. Checked against a local relay with `rooms.idle` 1m.
- Tested on the Azure relay in Germany: Sandbox War and CouchFight from their live pages with two
  browser tabs each on one computer. Not tested: players in different networks.
- Not verified: that Azure's ingress puts the real player address last in `X-Forwarded-For`
  (look at the first real ban in the log or ban list).
- Not checked on Azure: that open WebSockets keep the app from scaling to zero.
- A cold start on Azure takes 14 to 25 seconds; clients should wait that long before giving up.
  Azure holds connections back meanwhile and lets them through together. Once (25 Dec 2026) one stayed
  without an answer until the relay's ping gave it up 35 s after the start, and a browser opens only
  one WebSocket at a time to an address, so all tabs waited. BlindSwitchClient 1.8.1 tries anew after 10 s.
- The GitHub "About" text and topics are set by hand in the repository settings.
