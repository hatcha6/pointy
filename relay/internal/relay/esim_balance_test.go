package relay

import (
	"context"
	"net/http"
	"testing"

	"pointy/relay/internal/esimaccess/esimaccessfake"
	"pointy/relay/internal/vouchers"
)

// When eSIM Access's prepaid balance runs low, a customer used to pay for a
// plan, eSIM Access refused it for want of funds, and the money came back as
// credit. The relay now knows the balance and sells only what it covers.

func (h *esimAccessHarness) accessSupplier() *vouchers.ESIMAccessSupplier {
	h.t.Helper()
	supplier, ok := h.server.Vouchers.Suppliers[vouchers.SupplierESIMAccess].(*vouchers.ESIMAccessSupplier)
	if !ok {
		h.t.Fatal("no eSIM Access supplier")
	}
	return supplier
}

func (h *esimAccessHarness) setAccessBalance(units int64) {
	h.t.Helper()
	h.access.Set(func(s *esimaccessfake.Server) { s.Balance = units })
	if _, err := h.accessSupplier().ReadBalance(context.Background()); err != nil {
		h.t.Fatal(err)
	}
}

func TestAnESIMPlanTheBalanceCannotPayForIsShownButNotSold(t *testing.T) {
	h := newESIMAccessHarness(t, false, nil)
	h.setAccessBalance(5000) // half a dollar; the plan costs 0.95
	plan := h.plan("tunisia", 1024, 7)
	if plan["available"] != false {
		t.Fatalf("a plan the balance cannot pay for: %v", plan)
	}
	token := h.customer("0911111111")
	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder(plan["item"].(string), plan["price"].(string), "e-1", 1))
	if status != http.StatusConflict || body["code"] != "item_unavailable" {
		t.Fatalf("ordering it: %d %v", status, body)
	}
	if h.dafa.count("POST /payments/initiate") != 0 || h.access.Orders != 0 {
		t.Fatal("no payment and no order for a plan the balance cannot cover")
	}

	// The shelf's front page says the same of that plan.
	_, shelf := h.do(http.MethodGet, "/v1/customers/esim/destinations", "", nil)
	for _, raw := range shelf["destinations"].([]any) {
		row := raw.(map[string]any)
		if row["key"] != "tunisia" {
			continue
		}
		for _, entry := range row["plan_list"].([]any) {
			e := entry.(map[string]any)
			if e["mb"] == float64(1024) && e["days"] == float64(7) && e["available"] != false {
				t.Fatalf("front page: %v", e)
			}
		}
	}

	// Topped up: on sale again, and what it cost leaves the remembered balance.
	h.setAccessBalance(10 * 10000)
	plan = h.plan("tunisia", 1024, 7)
	if plan["available"] != true {
		t.Fatalf("after the top-up: %v", plan)
	}
	order := h.buy(token, plan, "e-2")
	if order["status"] != "delivered" {
		t.Fatalf("bought: %v", order)
	}
	balance, currency, _, known := h.accessSupplier().LastBalance()
	if !known || currency != "USD" || balance.FloatString(2) != "9.05" {
		t.Fatalf("remembered balance after a 0.95 plan: %v %s", balance, currency)
	}
}

func TestTheReviewAccountBuysAnESIMWhateverTheBalance(t *testing.T) {
	h := newESIMAccessHarness(t, false, nil)
	h.setAccessBalance(0)
	token := h.reviewer()
	plan := h.plan("tunisia", 1024, 7)
	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder(plan["item"].(string), plan["price"].(string), "r-1", 1))
	if status != http.StatusCreated {
		t.Fatalf("review order: %d %v", status, body)
	}
}

func TestESIMAccessBalanceIsInTheDollarBooks(t *testing.T) {
	h := newESIMAccessHarness(t, false, nil)
	h.setAccessBalance(42 * 10000)
	balance, ok := h.server.fxBalances()[vouchers.SupplierESIMAccess]
	if !ok || balance.USD.FloatString(2) != "42.00" {
		t.Fatalf("eSIM Access in the books: %v %v", balance, ok)
	}
}
