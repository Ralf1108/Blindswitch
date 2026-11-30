# Performance

[Start page](../README.md) · [Hosting](hosting.md) · [Settings](configuration.md) · [Protection against abuse](protection.md) · [Development](development.md)

In short:

- One CPU core carries about **700 players** of a game like Doom.
- The relay adds **below 1 ms** of delay.
- On a rented server the **network** is usually the limit first: 1000 players need about 150 Mbit/s.

## Measurements

Measured with `loadtest/` on one PC (AMD Ryzen 7 7800X3D, Windows 11, loopback). The test
clients ran on the same machine and used part of the CPU; Linux is usually faster.

| Test | Result |
|---|---|
| one sender → one receiver, 64 / 512 / 1400 B packets | ~114,000 packets/s each = 7 / 59 / 159 MB/s payload |
| 8 pairs at once, 512 B | ~225,000 packets/s = 115 MB/s (saturated) |
| round trip through the relay | below 0.6 ms (p99 0.54 ms) |
| game-like: rooms of 4, every member 35 packets/s × 100 B to the 3 others | |
| – 1000 members | 100 % delivered, delay median 1.0 ms, p99 6.5 ms, relay ~1.3 CPU cores |
| – 2000 members | 100 %, median 2.0 ms, p99 16 ms, ~2.8 cores |
| – 3000 members | 99.9 %, median 6.9 ms, p99 44 ms, ~4.3 cores |
| – 4000 members | overloaded (with the test clients on the same machine): 91 %, median 265 ms |

What follows from that:

- One relay core carries roughly 70,000 delivered packets per second, about 700 members of a
  game like this.
- Such a member needs about 10 KB/s down and 3.5 KB/s up (plus TCP/WebSocket overhead, about half
  again for 100 B packets); 1000 members about 150 Mbit/s.

## Under overload

- Over the limits a member's packets are dropped; the relay never blocks.
- A receiver that reads too slowly loses packets from its queue (256 messages, at most
  `connections.queue` 1 MB, and all queues together at most `connections.queueTotal` 256 MB).

## Run the load test yourself

```sh
./blindswitch -config loadtest/config.json    # :8091, no limits for this computer, no proof of work
go run ./loadtest -mode game -rooms 250 -members 4 -rate 35 -size 100
```
