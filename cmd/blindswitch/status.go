package main

import (
	"fmt"
	"time"
)

// The relay's own state in the log: one line an hour while it is in use, and one when it stops.
// Numbers only (rooms, players, traffic): nothing about who played.

const statusEvery = time.Hour

// Status: how long the relay runs, what is in it now and what it delivered today.
func (h *Hub) Status(now time.Time) string {
	h.mu.Lock()
	rooms, players := len(h.rooms), len(h.peers)
	h.mu.Unlock()
	today, _ := h.budget.state(now)
	return fmt.Sprintf("up %s, %d room(s), %d player(s), %s delivered today",
		formatUptime(now.Sub(h.started)), rooms, players, formatBytes(today))
}

// hourlyStatus returns the status line when statusEvery has passed since the last one and
// somebody was in a room in that time; else "". An unused relay logs nothing.
func (h *Hub) hourlyStatus(now time.Time) string {
	h.mu.Lock()
	if now.Sub(h.statusAt) < statusEvery {
		h.mu.Unlock()
		return ""
	}
	most := h.mostPlayers
	h.statusAt, h.mostPlayers = now, len(h.peers)
	h.mu.Unlock()
	if most == 0 {
		return ""
	}
	return fmt.Sprintf("status: %s, at most %d player(s) at the same time in the last hour", h.Status(now), most)
}

// formatUptime: "45s", "12m", "3h12m", "2d4h".
func formatUptime(d time.Duration) string {
	switch {
	case d < time.Minute:
		return fmt.Sprintf("%ds", d/time.Second)
	case d < time.Hour:
		return fmt.Sprintf("%dm", d/time.Minute)
	case d < 24*time.Hour:
		return fmt.Sprintf("%dh%dm", d/time.Hour, d%time.Hour/time.Minute)
	}
	return fmt.Sprintf("%dd%dh", d/(24*time.Hour), d%(24*time.Hour)/time.Hour)
}
