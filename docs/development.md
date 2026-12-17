# Development and releases

[Start page](../README.md) · [Hosting](hosting.md) · [Settings](configuration.md) · [Protection against abuse](protection.md) · [Performance](performance.md)

## Build and test

```sh
go vet ./... && go test ./...
go run ./cmd/blindswitch -config config.dev.json     # local relay: ws://localhost:8090, any page, no limits for this computer
```

- Go 1.27.5 or newer. One dependency: [coder/websocket](https://github.com/coder/websocket) (ISC).
- The tests start the relay in-process and check rooms, the proof of work, limits, bans, packets,
  the switch and DHCP.
- Clients that encrypt can be tested against a running relay: RunThemAll's tests
  (`npm run test:netplay` in [RunThemAll](https://github.com/Ralf1108/RunThemAll), with this relay
  on `ws://localhost:8090`) include a malicious relay that attacks the encryption.
- The version comes from the build: `go build -ldflags "-X main.Version=1.2.3" ./cmd/blindswitch`.
- Load test: [Performance](performance.md#run-the-load-test-yourself).

## Where things are

The relay is one Go program in `cmd/blindswitch/` (package `main`, the tests next to the code):

| File | What |
|---|---|
| `cmd/blindswitch/main.go` | command line, start and stop |
| `cmd/blindswitch/relay.go` | rooms, members, packets and messages (control socket `/v1`) |
| `cmd/blindswitch/ethernet.go` | the virtual switch (Ethernet port `/v1/eth`) |
| `cmd/blindswitch/dhcp.go` | the optional DHCP server of a room |
| `cmd/blindswitch/guard.go`, `limits.go` | limits, strikes, bans, auto-off |
| `cmd/blindswitch/config.go` | `config.json` |
| `cmd/blindswitch/status.go` | status lines in the log |
| `loadtest/` | the load test |
| `azure/` | scripts to run the relay on Azure Container Apps |
| [SPECIFICATION.md](../SPECIFICATION.md) | the protocol and what the relay guarantees |

## Releases

`.github/workflows/` holds three workflows:

- **CI:** on every push: vet, tests with the race detector, `govulncheck` (known holes in Go
  and the dependency) and the build.
- **Release:** a tag `v*` (e.g. `v1.2.3`)
  - runs the tests first; nothing is published when they fail,
  - builds binaries for Linux, Windows and macOS (amd64 and arm64) with the tag as version,
  - attaches them with checksums to a GitHub release,
  - pushes a Docker image to the GitHub container registry: `ghcr.io/ralf1108/blindswitch` with
    the tags `1.2.3`, `1.2` and `latest`.
- **Security:** every day at 05:17 UTC (or by hand under *Actions → Security → Run workflow*)
  - runs `govulncheck` on the source with the newest Go 1.27.x (holes in the dependency),
  - and on the Linux binary of the newest release (holes in the Go it was built with; CI does
    not see these once a newer Go has the fix),
  - opens an issue "Security: govulncheck found known holes", or updates the open one. The fix
    is usually a new release and `azure\update.cmd`.

Make a release:

```sh
git tag -a v1.2.3 -m "BlindSwitch 1.2.3"
git push origin v1.2.3
```

Needed once in a new repository (fork): allow Actions to write (*Settings → Actions → General →
Workflow permissions → Read and write*), and make the package public under *Packages → Package
settings* so others can pull it.
