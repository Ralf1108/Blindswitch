package main

import (
	"strings"
	"testing"
	"time"
)

func TestFormatUptime(t *testing.T) {
	for d, want := range map[time.Duration]string{
		45 * time.Second:               "45s",
		12*time.Minute + 5*time.Second: "12m",
		3*time.Hour + 12*time.Minute:   "3h12m",
		52 * time.Hour:                 "2d4h",
	} {
		if got := formatUptime(d); got != want {
			t.Errorf("formatUptime(%v) = %q, want %q", d, got, want)
		}
	}
}

// The status line comes once an hour, and only when somebody was in a room in that hour.
func TestHourlyStatus(t *testing.T) {
	hub, base := startHub(t, DefaultConfig())
	start := time.Now()
	if line := hub.hourlyStatus(start.Add(2 * time.Hour)); line != "" {
		t.Fatalf("an unused relay logged: %s", line)
	}
	host := dial(t, base+"/v1")
	host.sendJSON(map[string]string{"type": "enter", "room": roomID, "name": "A"})
	host.expect("joined")
	if line := hub.hourlyStatus(start.Add(2*time.Hour + time.Minute)); line != "" {
		t.Fatalf("a second line within the hour: %s", line)
	}
	line := hub.hourlyStatus(start.Add(3*time.Hour + time.Minute))
	if !strings.Contains(line, "1 room(s), 1 player(s)") || !strings.Contains(line, "at most 1 player(s)") {
		t.Fatalf("status line: %q", line)
	}
	if !strings.Contains(hub.Status(start.Add(3*time.Hour)), "up 3h0m") {
		t.Fatalf("status: %q", hub.Status(start.Add(3*time.Hour)))
	}
}
