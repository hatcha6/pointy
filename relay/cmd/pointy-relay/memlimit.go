package main

import (
	"log"
	"os"
	"runtime/debug"
	"strconv"
	"strings"
)

// applyContainerMemoryLimit gives the Go runtime a soft memory ceiling below
// the container's own limit. Without it the heap grows until the kernel kills
// the process, and a node dies instead of collecting garbage harder. An
// explicit GOMEMLIMIT always wins.
func applyContainerMemoryLimit() {
	if strings.TrimSpace(os.Getenv("GOMEMLIMIT")) != "" {
		return
	}
	limit, ok := containerMemoryLimit()
	if !ok {
		return
	}
	soft := limit / 100 * 85
	debug.SetMemoryLimit(soft)
	log.Printf("memory: container limit %d MiB, Go soft limit %d MiB", limit>>20, soft>>20)
}

// containerMemoryLimit reads the cgroup v2 limit, then v1.
func containerMemoryLimit() (int64, bool) {
	for _, path := range []string{
		"/sys/fs/cgroup/memory.max",
		"/sys/fs/cgroup/memory/memory.limit_in_bytes",
	} {
		raw, err := os.ReadFile(path)
		if err != nil {
			continue
		}
		if limit, ok := parseMemoryLimit(string(raw)); ok {
			return limit, true
		}
	}
	return 0, false
}

// parseMemoryLimit accepts a byte count and refuses "max" and the huge
// values cgroup v1 reports for "no limit".
func parseMemoryLimit(raw string) (int64, bool) {
	value, err := strconv.ParseInt(strings.TrimSpace(raw), 10, 64)
	if err != nil || value <= 0 || value >= 1<<40 {
		return 0, false
	}
	return value, true
}
