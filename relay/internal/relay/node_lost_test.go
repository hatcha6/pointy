package relay

import (
	"context"
	"testing"
	"time"
)

// A node whose record expired died; one that deleted its record, or said it
// was draining, shut down. Only the first is worth waking someone for.
func TestFleetReportsOnlyANodeThatDied(t *testing.T) {
	cases := []struct {
		name      string
		lastSeen  time.Duration
		draining  bool
		wantAlert bool
	}{
		{"record expired a TTL after its last refresh", 16 * time.Second, false, true},
		{"record deleted right after a refresh", 3 * time.Second, false, false},
		{"node said it was draining", 30 * time.Second, true, false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			registry := &memoryRegistry{}
			lost := make(chan int, 1)
			fleet := &Fleet{
				Registry: registry, NodeID: "node-a", TTL: 15 * time.Second,
				OnNodeLost: func(node NodeInfo, remaining int) {
					if node.NodeID != "node-b" {
						t.Errorf("reported %q", node.NodeID)
					}
					lost <- remaining
				},
			}
			_ = registry.Publish(context.Background(), NodeInfo{
				NodeID:    "node-b",
				Draining:  c.draining,
				UpdatedAt: time.Now().UTC().Add(-c.lastSeen),
			}, time.Minute)
			fleet.Refresh(context.Background())
			_ = registry.Leave(context.Background(), "node-b")
			fleet.Refresh(context.Background())

			select {
			case remaining := <-lost:
				if !c.wantAlert {
					t.Fatal("a node that shut down was reported lost")
				}
				if remaining != 1 {
					t.Fatalf("expected 1 node left, got %d", remaining)
				}
			case <-time.After(200 * time.Millisecond):
				if c.wantAlert {
					t.Fatal("a node that died was not reported")
				}
			}
		})
	}
}
