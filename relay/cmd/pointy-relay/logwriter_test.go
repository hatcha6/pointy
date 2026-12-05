package main

import (
	"bytes"
	"strings"
	"sync"
	"testing"
	"time"
)

// stallingWriter blocks every write until released, like a pipe nobody reads.
type stallingWriter struct {
	release chan struct{}
	mu      sync.Mutex
	buf     bytes.Buffer
}

func (s *stallingWriter) Write(p []byte) (int, error) {
	<-s.release
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.buf.Write(p)
}

func (s *stallingWriter) String() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.buf.String()
}

func TestAsyncLogWriterNeverBlocksOnAStalledOutput(t *testing.T) {
	out := &stallingWriter{release: make(chan struct{})}
	w := newAsyncLogWriter(out, 4)

	done := make(chan struct{})
	go func() {
		for range 100 {
			_, _ = w.Write([]byte("{\"msg\":\"line\"}\n"))
		}
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(time.Second):
		t.Fatal("logging blocked on a stalled output")
	}

	// Once the output moves again, logging resumes: a line written after
	// the backlog drains gets through.
	close(out.release)
	deadline := time.Now().Add(time.Second)
	for !strings.Contains(out.String(), "after") && time.Now().Before(deadline) {
		_, _ = w.Write([]byte("{\"msg\":\"after\"}\n"))
		time.Sleep(10 * time.Millisecond)
	}
	got := out.String()
	if !strings.Contains(got, "after") || !strings.Contains(got, "lines dropped") {
		t.Fatalf("expected the later line and a drop notice, got:\n%s", got)
	}
}
