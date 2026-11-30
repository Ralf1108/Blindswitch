# Development and releases

[Start page](../README.md) · [Hosting](hosting.md) · [Settings](configuration.md) · [Protection against abuse](protection.md) · [Performance](performance.md)

## Build and test

```sh
go vet ./... && go test ./...
go run . -config config.dev.json     # local relay: ws://localhost:8090, any page, no limits for this computer
```

- Go 1.24 or newer. One dependency: [coder/websocket](https://github.com/coder/websocket) (ISC).
- The tests start the relay in-process and check rooms, the proof of work, limits, bans, packets,
  the switch and DHCP.
- Clients that encrypt can be tested against a running relay: RunThemAll's tests
  (`npm run test:netplay` in [RunThemAll](https://github.com/Ralf1108/RunThemAll), with this relay
  on `ws://localhost:8090`) include a malicious relay that attacks the encryption.
- The version comes from the build: `go build -ldflags "-X main.Version=1.2.3"`.
- Load test: [Performance](performance.md#run-the-load-test-yourself).

## Where things are

| File | What |
|---|---|
| `main.go` | command line, start and stop |
| `relay.go` | rooms, members, packets and messages (control socket `/v1`) |
| `ethernet.go` | the virtual switch (Ethernet port `/v1/eth`) |
| `dhcp.go` | the optional DHCP server of a room |
| `guard.go`, `limits.go` | limits, strikes, bans, auto-off |
| `config.go` | `config.json` |
| `loadtest/` | the load test |
| [SPECIFICATION.md](../SPECIFICATION.md) | the protocol and what the relay guarantees |

## Releases

`.github/workflows/` holds two workflows:

- **CI:** vet, test and build on every push.
- **Release:** a tag `v*` (e.g. `v1.2.3`)
  - builds binaries for Linux, Windows and macOS (amd64 and arm64) with the tag as version,
  - attaches them with checksums to a GitHub release,
  - pushes a Docker image to the GitHub container registry: `ghcr.io/ralf1108/blindswitch` with
    the tags `1.2.3`, `1.2` and `latest`.

Make a release:

```sh
git tag -a v1.2.3 -m "BlindSwitch 1.2.3"
git push origin v1.2.3
```

Needed once in a new repository (fork): allow Actions to write (*Settings → Actions → General →
Workflow permissions → Read and write*), and make the package public under *Packages → Package
settings* so others can pull it.
