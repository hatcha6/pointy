package main

import (
	"fmt"
	"io"
	"sync/atomic"
	"time"
)

// asyncLogWriter hands log lines to one goroutine that writes them out, and
// drops lines when that output stalls. A relay logging straight to stdout
// stops dead, handlers and timers alike, the moment the platform stops
// reading its pipe; this one loses lines instead and says how many.
type asyncLogWriter struct {
	out     io.Writer
	lines   chan []byte
	dropped atomic.Uint64
}

func newAsyncLogWriter(out io.Writer, capacity int) *asyncLogWriter {
	w := &asyncLogWriter{out: out, lines: make(chan []byte, capacity)}
	go w.run()
	return w
}

// Write never blocks. slog reuses its buffer, so the line is copied.
func (w *asyncLogWriter) Write(p []byte) (int, error) {
	line := append([]byte(nil), p...)
	select {
	case w.lines <- line:
	default:
		w.dropped.Add(1)
	}
	return len(p), nil
}

func (w *asyncLogWriter) run() {
	for line := range w.lines {
		if dropped := w.dropped.Swap(0); dropped > 0 {
			fmt.Fprintf(w.out, "{\"time\":%q,\"level\":\"WARN\",\"msg\":\"log output stalled; lines dropped\",\"dropped\":%d}\n",
				time.Now().UTC().Format(time.RFC3339Nano), dropped)
		}
		_, _ = w.out.Write(line)
	}
}
