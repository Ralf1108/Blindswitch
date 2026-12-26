# Hosting: run your own relay

[Start page](../README.md) · [Settings](configuration.md) · [Protection against abuse](protection.md) · [Performance](performance.md) · [Development](development.md)

What you need:

- **A server:** Linux, Windows or macOS. A small one is enough ([Performance](performance.md)).
  No server of your own: [Azure](#on-azure-container-apps).
- **A domain with TLS,** if the web page that uses the relay is served over HTTPS. Browsers then
  only allow `wss://`.
- **Docker,** or the program from the [releases](https://github.com/Ralf1108/Blindswitch/releases).

The four steps: [start](#1-start-the-relay), [add TLS](#2-add-tls-wss), [settings](#3-settings-for-a-public-relay), [use it](#4-use-it).

## 1. Start the relay

### With Docker (recommended)

```sh
docker run -d --restart unless-stopped -v blindswitch-data:/data -p 127.0.0.1:8090:8090 \
  --read-only --cap-drop ALL --security-opt no-new-privileges \
  --memory 512m --cpus 2 --pids-limit 100 ghcr.io/ralf1108/blindswitch
```

- **Data:** settings, ban list and auto-off state live in the volume `/data`.
- **Settings:** put them in `/data/config.json`. Without the file the relay uses the defaults.
- **A fixed version** instead of the newest: `ghcr.io/ralf1108/blindswitch:1.2.0`.
- **Build the image yourself:** `docker build -t blindswitch .`

The options lock the container in, so that even a bug in the relay can do little harm:

| Option | Effect |
|---|---|
| `-p 127.0.0.1:8090:8090` | only reachable from the server itself, i.e. through the reverse proxy. Open only port 443 (and 80 for the certificate) in the firewall |
| `--read-only` | the container's files cannot be changed; only `/data` is writable |
| `--cap-drop ALL` | no special Linux rights (the relay needs none, it runs as user 65534) |
| `--security-opt no-new-privileges` | nothing inside can gain rights later |
| `--memory 512m` | at most 512 MB of RAM; over it Docker restarts the relay |
| `--cpus 2` | at most 2 CPU cores |
| `--pids-limit 100` | at most 100 processes and threads (the relay uses about 10–20) |

### Without Docker

Take the program for your system from the
[releases](https://github.com/Ralf1108/Blindswitch/releases), or build it with Go 1.27.5 or newer:

```sh
go build -o blindswitch ./cmd/blindswitch
./blindswitch                               # listens on :8090, plain WebSocket, default settings
./blindswitch -print-config > config.json   # all settings with their defaults, to edit
./blindswitch                               # now with config.json from the working directory
```

| Command line | Meaning |
|---|---|
| `-config FILE` | settings file (also `BLINDSWITCH_CONFIG`). Default: `config.json` in the working directory if it exists, else the defaults |
| `-print-config` | print the settings in effect as JSON and exit |
| `-unlock` | switch the relay on again after an [auto-off](protection.md#auto-off) |
| `-version` | print the version and exit |

With systemd, the same protection as the Docker options: `DynamicUser=yes`,
`ProtectSystem=strict`, `StateDirectory=blindswitch`, `NoNewPrivileges=yes`, `MemoryMax=512M`,
`CPUQuota=200%`, `TasksMax=100`.

## 2. Add TLS (`wss://`)

Two ways:

- **A reverse proxy that adds TLS** (Caddy, nginx, Traefik …). With Caddy the certificate comes
  from Let's Encrypt by itself:

  ```
  relay.example.org {
      reverse_proxy localhost:8090
  }
  ```

- **A certificate for the relay itself:** `tls.cert` and `tls.key` in `config.json`.

## 3. Settings for a public relay

A relay behind such a proxy, used only by pages on `ralf1108.github.io`, needs just this `config.json`:

```json
{
  "origins": ["ralf1108.github.io"],
  "trustProxy": true
}
```

- Everything else keeps its default. All settings: [Settings](configuration.md).
- The repository has this file as `config.prod.json`, there with `trustProxy` off until you know
  that the relay is reachable only through the proxy.

### `origins`

- Keeps other **web pages** from using your relay in a browser.
- Does not stop programs outside a browser, which can send any `Origin` header. The
  [limits and bans](protection.md) do that.

### Behind a reverse proxy

`trustProxy` tells the relay to take the client's address from the proxy.

- **On:** limits and bans use the real client address: the last entry of `X-Forwarded-For`, the
  one your proxy adds. Entries before it come from the client and could be made up.
- **Off:** all clients behind the proxy count as one address. The relay logs a warning when it
  sees `X-Forwarded-For` then.
- **Only switch it on when nobody can reach the relay directly** (port bound to 127.0.0.1,
  firewall). Whoever can, sends any `X-Forwarded-For`, dodges limits and bans, or gets other
  addresses banned.
- **Check it:** from another computer `http://your-server:8090/healthz` must not answer.

## 4. Use it

RunThemAll: click **Multiplayer** at the top right and enter the relay address under *Server*
(`wss://relay.example.org`, or `ws://localhost:8090` for a local test).

## Stop and restart

- Send SIGINT (Ctrl+C) or SIGTERM (`docker stop`). The relay ends within about a second.
- Every client is told why its connection ends (a `bye` message), so the page can say "the relay
  is restarting" and come back by itself.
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
azure\update.cmd          update to the newest release (or: update.cmd 1.2.0) and apply config.json
azure\status.cmd          does it run right now? (no instance: stopped, nobody plays)
azure\logs.cmd            the relay's log, live
azure\logs.cmd system     Azure's log about the app: started, stopped, scaled
azure\logs.cmd history    the relay's log of the last 24 hours (also while it is stopped)
azure\budget.cmd          monthly budget: mails, and at 100 % the relay is taken off the internet
azure\stop.cmd            take the relay off the internet by hand (update.cmd switches it on again)
```

**Before you start**

- You need the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) and an Azure
  subscription. You log in with `az login`: nothing secret is in the scripts.
- **Settings of the app** (name, region, size): `azure\settings.cmd`.
- **Settings of the relay:** `azure\config.json`. It is `config.example.json` with these changes:

  | Field | Value | Why |
  |---|---|---|
  | `origins` | `["ralf1108.github.io"]` | only the pages there (RunThemAll, CouchFight, Sandbox War) may use the relay: put your own page here |
  | `trustProxy` | `true` | the relay is only reachable through Azure's ingress, which adds `X-Forwarded-For` |
  | `rooms.max` | `50` | sized for the small container |
  | `connections.max` | `200` | 0.25 vCPU carries about 175 players ([Performance](performance.md)) |
  | `connections.queueTotal` | `"64MB"` | the container has 0.5 GB of memory |
  | `log.rooms` | `true` | rooms and players in the log, without addresses ([Log](protection.md#log)) |

**Updates**

- After a new release or a change of `config.json` run `azure\update.cmd`.
- An update restarts the relay: running games end, the players enter their rooms again.
- `deploy.cmd` and `update.cmd` wait until the new version answers (Azure switches over about a
  minute after the update). After 5 minutes without it they warn.

**Cost**

- A subscription has a free grant per month. With 0.25 vCPU and 0.5 GB that is about 200 hours
  of running time.
- With `MIN=0` the relay only runs while somebody is connected. The first player after a pause
  waits for it to start: measured up to about 25 seconds. A client should wait that long before
  it gives up. Now and then a connection that began during the start stays without an answer
  although the relay runs (seen once, for 34 seconds): a client should give up such an attempt
  after about 10 seconds and try anew. BlindSwitchClient does both with its option `retry`.
  With `MIN=1` it runs all the time, for about 4–5 $ a month.
- **Logs** go to a Log Analytics workspace (created with the app, kept 31 days, the first 5 GB a
  month are free). `deploy.cmd` sets a daily cap of 0.1 GB (`LOG_GB_PER_DAY` in `settings.cmd`),
  so the log can never cost money.
- **Pay-as-you-go has no spending limit:** over the free grant Azure bills and the relay keeps
  running. One instance all the time costs at most about 14 $ a month; requests over 2 million a
  month (about 0.40 $ a million) are not capped.
- **Budget with an emergency stop:** `azure\budget.cmd` (once, after `deploy.cmd`) sets a monthly
  budget (`BUDGET` in `settings.cmd`, 5 in the currency of the subscription):
  - at 50 % and 100 % the owners of the subscription get a mail,
  - at 100 % a small Logic App (`blindswitch-stop`) takes the relay off the internet: nobody
    reaches it, it scales to zero and costs nothing more,
  - `azure\update.cmd` switches it on again,
  - Azure checks costs only every few hours, so the stop can come up to about a day late.

**Good to know**

- **Keep `MAX=1`:** rooms are in memory, two instances would not see each other's rooms.
- **Port:** the relay listens on 8090 inside the container. From outside it is reached on 443
  (`wss://`) like every web page.
- **Ban list and auto-off state** are lost when the container starts again (no volume on `/data`).

## Keep an eye on it

- `GET /healthz` for monitoring: [Settings, Monitoring](configuration.md#monitoring-healthz).
- The log is short by default (start, bans, auto-off, traffic budget, warnings):
  [Protection, Log](protection.md#log).
