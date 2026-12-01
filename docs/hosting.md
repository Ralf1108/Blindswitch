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
[releases](https://github.com/Ralf1108/Blindswitch/releases), or build it with Go 1.27.4 or newer:

```sh
go build -o blindswitch ./cmd/blindswitch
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
go run ./cmd/blindswitch -config config.dev.json     # ws://localhost:8090, any page, no limits for this computer, no files written
```

## On Azure (Container Apps)

The quickest way to a public relay without a server of your own: Azure runs the image, adds TLS
and gives the relay an address (`wss://blindswitch.….azurecontainerapps.io`). Not tested for long.

```
azure\deploy.cmd          create the relay (once); prints its address
azure\update.cmd          update to the newest release (or: update.cmd 1.0.1) and apply config.json
azure\status.cmd          does it run right now? (no instance: stopped, nobody plays)
azure\logs.cmd            the relay's log, live
azure\logs.cmd system     Azure's log about the app: started, stopped, scaled
azure\logs.cmd history    the relay's log of the last 24 hours (also while it is stopped)
```

- Needs the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) and an Azure
  subscription. Nothing secret is in the scripts: you log in with `az login`.
- **Settings of the app** (name, region, size): `azure\settings.cmd`.
- **Settings of the relay:** `azure\config.json`, all fields written out. It is
  `config.example.json` with these changes:

  | Field | Value | Why |
  |---|---|---|
  | `origins` | `["ralf1108.github.io"]` | only RunThemAll's page may use the relay: put your own page here |
  | `trustProxy` | `true` | the relay is only reachable through Azure's ingress, which adds `X-Forwarded-For` |
  | `rooms.max` | `50` | sized for the small container |
  | `connections.max` | `200` | 0.25 vCPU carries about 175 players ([Performance](performance.md)) |
  | `connections.queueTotal` | `"64MB"` | the container has 0.5 GB of memory |
  | `log.rooms` | `true` | rooms and players in the log (joined, left with duration and traffic): no addresses, see [Log](protection.md#log) |

  After a change run `azure\update.cmd`: it hands the file to Azure (as `/config/config.json` in
  the container) and the relay starts again.
- **Logs:** Azure keeps what the relay logs in a Log Analytics workspace (created with the app;
  31 days, the first 5 GB a month are free, the relay writes far less). `deploy.cmd` sets a daily
  cap of 0.1 GB (`LOG_GB_PER_DAY` in `settings.cmd`): over it Azure takes no more log data that
  day, so the log can never cost money.
- **Ban list and auto-off state** are lost when the container starts again (no volume on `/data`).
- **Cost:** a subscription has a free grant per month; with 0.25 vCPU and 0.5 GB that is about
  200 hours of running time. With `MIN=0` the relay only runs while somebody is connected (the
  first player waits a few seconds for it to start).
- **Keep `MAX=1`:** rooms are in memory, two instances would not see each other's rooms.
- **Port:** the relay listens on 8090 inside the container (`--target-port 8090`); from outside
  it is reached on 443 (`wss://`) like every web page.
- An update restarts the relay: running games end, the players enter their rooms again.
- `deploy.cmd` and `update.cmd` wait until the new version answers (Azure switches over about a
  minute after the update) and say so; after 5 minutes without it they warn.

## Keep an eye on it

- `GET /healthz` for monitoring: [Settings, Monitoring](configuration.md#monitoring-healthz).
- The log is short by default (start, bans, auto-off, traffic budget, warnings):
  [Protection, Log](protection.md#log).
