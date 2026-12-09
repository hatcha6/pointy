package relay

import (
	"net/http"
	"testing"
)

func personaCount(t *testing.T, body map[string]any, key string) map[string]any {
	t.Helper()
	for _, raw := range body["personas"].([]any) {
		if persona := raw.(map[string]any); persona["key"] == key {
			return persona
		}
	}
	t.Fatalf("no persona %s in %v", key, body)
	return nil
}

func TestTraitsReadUnpaidCheckoutsAndRecommend(t *testing.T) {
	h := newOrderHarness(t)
	h.server.Wallet.TestMode, h.dafa.testWorkspace = false, false
	h.server.CustomerSegments = &CustomerSegmentCache{}

	buyer := h.customer("0911111111")
	h.customer("0922222222")
	if status, body := h.buy(buyer, "first", nil); status != http.StatusOK || orderOf(t, body)["status"] != "delivered" {
		t.Fatalf("first order: %d %v", status, body)
	}
	// Three checkouts started and dropped.
	for _, key := range []string{"drop-1", "drop-2", "drop-3"} {
		status, body := h.do(http.MethodPost, "/v1/customers/orders", buyer, sadadOrder("libyana-10", "10.00", key, 1))
		if status != http.StatusCreated {
			t.Fatalf("order %s: %d %v", key, status, body)
		}
		id := orderOf(t, body)["id"].(string)
		if status, body := h.do(http.MethodPost, "/v1/customers/orders/"+id+"/cancel", buyer, nil); status != http.StatusOK {
			t.Fatalf("cancel %s: %d %v", key, status, body)
		}
	}

	status, body := h.do(http.MethodGet, "/v1/customers/admin/traits?fresh=1", "admin-token", nil)
	if status != http.StatusOK {
		t.Fatalf("traits: %d %v", status, body)
	}
	if hesitant := personaCount(t, body, "hesitant"); hesitant["customers"] != float64(1) {
		t.Fatalf("hesitant: %v", hesitant)
	}

	_, listed := h.do(http.MethodGet, "/v1/customers/admin/customers?persona=hesitant", "admin-token", nil)
	rows := listed["customers"].([]any)
	if len(rows) != 1 {
		t.Fatalf("listed by persona: %v", listed)
	}
	row := rows[0].(map[string]any)
	if personas, _ := row["personas"].([]any); len(personas) == 0 || row["rfm"] != "first_purchase" {
		t.Fatalf("row: %v", row)
	}
	// Persona and segment together: nobody new is hesitant.
	_, both := h.do(http.MethodGet, "/v1/customers/admin/customers?persona=hesitant&rfm=new", "admin-token", nil)
	if rows := both["customers"].([]any); len(rows) != 0 {
		t.Fatalf("hesitant and new: %v", both)
	}
	if status, _ := h.do(http.MethodGet, "/v1/customers/admin/customers?persona=nope", "admin-token", nil); status != http.StatusBadRequest {
		t.Fatalf("an unknown persona: %d", status)
	}

	id := row["id"].(string)
	_, detail := h.do(http.MethodGet, "/v1/customers/admin/customers/"+id, "admin-token", nil)
	read, _ := detail["traits"].(map[string]any)
	if read == nil || read["attempts"] != float64(4) || read["orders"] != float64(1) {
		t.Fatalf("detail traits: %v", detail["traits"])
	}
	picks, _ := detail["for_you"].([]any)
	if len(picks) == 0 || picks[0].(map[string]any)["why"] != "again" {
		t.Fatalf("for you: %v", detail["for_you"])
	}
}
