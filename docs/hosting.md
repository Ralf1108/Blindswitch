# Hosting: run your own relay

[Start page](../README.md) · [Settings](configuration.md) · [Protection against abuse](protection.md) · [Performance](performance.md) · [Development](development.md)

What you need:

- a server (Linux, Windows or macOS; a small one is enough, see [Performance](performance.md)),
- a domain with TLS, if the web page that uses the relay is served over HTTPS (browsers then only
  allow `wss://`),
- Docker, or the binary from the [releases](https://github.com/Ralf1108/Blindswitch/releases).

## 1. Start the relay

**With Docker** (recommended):

```sh
docker run -d --restart unless-stopped -v blindswitch-data:/data -p 127.0.0.1:8090:8090 \
  --read-only --cap-drop ALL --security-opt no-new-privileges \
  --memory 512m --cpus 2 --pids-limit 100 ghcr.io/ralf1108/blindswitch
```

- Settings, ban list and auto-off state live in the volume `/data`.
- Your settings go to `/data/config.json` (or start with `-config /path/in/container`). Without
  the file the relay uses the defaults.
- A fixed version instead of the newest: `ghcr.io/ralf1108/blindswitch:1.0.0`.
- Build the image yourself: `docker build -t blindswitch .`

The options lock the container in, so that even a bug in the relay can do little harm:

| Option | Effect |
|---|---|
| `-p 127.0.0.1:8090:8090` | only reachable from the server itself, i.e. through the reverse proxy; open only port 443 (and 80 for the certificate) in the firewall |
| `--read-only` | the container's files cannot be changed; only the volume `/data` is writable |
| `--cap-drop ALL` | no special Linux rights at all (the relay needs none, it runs as user 65534) |
| `--security-opt no-new-privileges` | nothing inside can gain rights later (setuid programs) |
| `--memory 512m` | at most 512 MB of RAM; more and Docker restarts it instead of the server running out |
| `--cpus 2` | at most 2 CPU cores, the rest of the server stays free |
| `--pids-limit 100` | at most 100 processes and threads in the container (the relay uses about 10–20); stops anything that would start processes without end. It does not limit the CPU |

**Without Docker:** download the binary for your system from the
[releases](https://github.com/Ralf1108/Blindswitch/releases), or build it with Go 1.24 or newer:

```sh
go build -o blindswitch .
./blindswitch                               # listens on :8090, plain WebSocket, default settings
./blindswitch -print-config > config.json   # all settings with their defaults, to edit
./blindswitch                               # now with config.json from the working directory
```

With systemd the same protection as the Docker options: `DynamicUser=yes`, `ProtectSystem=strict`,
`StateDirectory=blindswitch`, `NoNewPrivileges=yes`, `MemoryMax=512M`, `CPUQuota=200%`, `TasksMax=100`.

| Command line | Meaning |
|---|---|
| `-config FILE` | settings file (also `BLINDSWITCH_CONFIG`); default `config.json` in the working directory if it exists, else the defaults |
| `-print-config` | print the settings in effect as JSON and exit |
| `-unlock` | switch the relay on again after an [auto-off](protection.md#auto-off) (deletes the state file) |
| `-version` | print the version and exit |

## 2. Add TLS (`wss://`)

Pages served over HTTPS can only use `wss://`. Two ways:

- **A reverse proxy that adds TLS** (Caddy, nginx, Traefik …). Caddy example, the TLS certificate
  comes from Let's Encrypt automatically:

  ```
  relay.example.org {
      reverse_proxy localhost:8090
  }
  ```

- **A certificate for the relay itself:** `tls.cert` and `tls.key` in `config.json`.

## 3. Settings for a public relay

A public relay behind such a proxy, used only by RunThemAll, needs just this `config.json`
(everything else keeps its default):

```json
{
  "origins": ["ralf1108.github.io"],
  "trustProxy": true
}
```

The repository has it as `config.prod.json`, there with `trustProxy` off until the relay is known
to be reachable only through the proxy. All settings: [Settings](configuration.md).

### `origins`

- Keeps other **web pages** from using your relay in a browser.
- It does not stop programs outside a browser (they can send any `Origin` header); the
  [limits and bans](protection.md) do.

### Behind a reverse proxy

`trustProxy` tells the relay to take the client's address from the proxy:

- **On:** rate limits and bans use the real client IP, the last entry of `X-Forwarded-For` (the
  one your proxy adds; entries before it come from the client and could be made up).
- **Off:** all clients behind the proxy count as one address. The relay logs a warning when it
  sees `X-Forwarded-For` then.
- **Only switch it on when nobody can reach the relay directly** (port bound to 127.0.0.1,
  firewall). Whoever can, sends any `X-Forwarded-For` and dodges limits and bans, or gets other
  addresses banned.
- Check from another computer that `http://your-server:8090/healthz` does not answer.

## 4. Use it

RunThemAll: click **Multiplayer** at the top right of the page and enter the relay address under
*Server* (`wss://relay.example.org`, or `ws://localhost:8090` for a local test).

## Stop and restart

- Send SIGINT (Ctrl+C) or SIGTERM (`docker stop`).
- The relay tells every client why its connection ends (a `bye` message, so the page can say "the
  relay is restarting" and come back by itself) and ends within about a second.
- Rooms are in memory only: after a restart they are gone, the players enter them again.

## Try it on your own computer

```sh
go run . -config config.dev.json     # ws://localhost:8090, any page, no limits for this computer, no files written
```

## Keep an eye on it

- `GET /healthz` for monitoring: [Settings, Monitoring](configuration.md#monitoring-healthz).
- The log is short by default (start, bans, auto-off, traffic budget, warnings):
  [Protection, Log](protection.md#log).
