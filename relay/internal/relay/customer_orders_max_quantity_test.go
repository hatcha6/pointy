package relay

import (
	"context"
	"encoding/json"
	"net/http"
	"strings"
	"testing"
	"time"

	"pointy/relay/internal/vouchers"
)

// 2026-12-09: BN Plus sells some cards one per order (Xbox Turkey: "Max: 1" on
// its portal, nowhere in its API). Customers paid for 7 and 10 of them, and BN
// Plus refused each whole order after the money was taken. The catalog now
// says the limit, and an order above it is refused before any payment starts.

// publishCappedLibyana republishes the harness catalog with libyana-10 capped
// at limit cards per BN Plus order.
func publishCappedLibyana(t *testing.T, h *orderHarness, limit int) {
	t.Helper()
	document := `{
	  "categories": [{"key": "telecom", "name": "اتصالات", "sort": 1}],
	  "brands": [
	    {"key": "libyana", "name": "ليبيانا", "category": "telecom", "logo": {},
	     "items": [{"key": "libyana-10", "face_value": "10", "face_currency": "LYD", "price": "9.70", "retail_price": "10.00",
	                "supplier": {"key": "bnplus", "card_id": 12, "max_quantity": ` + jsonInt(limit) + `}}]}
	  ]
	}`
	body := []byte(`{"document": ` + document + `, "actor": "ops", "note": "capped"}`)
	// Later than the harness's own catalog, so this one is the current one.
	h.clock.mu.Lock()
	h.clock.now = h.clock.now.Add(time.Second)
	h.clock.mu.Unlock()
	status, published := h.cards.admin(t, http.MethodPut, "/v1/vouchers/admin/catalog", "application/json", body)
	if status != http.StatusCreated {
		t.Fatalf("publish: %d %v", status, published)
	}
	// Past the catalog cache's head check, as every node is a moment later.
	h.clock.mu.Lock()
	h.clock.now = h.clock.now.Add(voucherCatalogHeadTTL + time.Second)
	h.clock.mu.Unlock()
}

func jsonInt(n int) string {
	raw, _ := json.Marshal(n)
	return string(raw)
}

func TestAnOrderAboveTheSuppliersLimitIsRefusedBeforePayment(t *testing.T) {
	h, _ := newBalanceOrderHarness(t, "500")
	publishCappedLibyana(t, h, 1)
	token := h.customer("0911111111")

	// The balance pays for ten, but BN Plus sells this card one at a time.
	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "q-10", 10))
	if status != http.StatusConflict || body["code"] != "item_unavailable" {
		t.Fatalf("ten cards capped at one: %d %v", status, body)
	}
	if h.dafa.count("POST /payments/initiate") != 0 || len(h.supplier.calls()) != 0 {
		t.Fatalf("no payment may start (%d) and nothing is bought (%d)",
			h.dafa.count("POST /payments/initiate"), len(h.supplier.calls()))
	}

	// One card is still on sale: the limit is per order, not the card's stock.
	if _, catalog := h.do(http.MethodGet, "/v1/customers/catalog?channel=apk", "", nil); !strings.Contains(availableItems(catalog), "libyana-10") {
		t.Fatalf("the card stays on the shelf: %v", availableItems(catalog))
	}
	status, body = h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "q-1", 1))
	if status != http.StatusCreated || orderOf(t, body)["status"] != "awaiting_payment" {
		t.Fatalf("one card: %d %v", status, body)
	}
}

func TestAWalletCodeIsNotSentForAnOrderAboveANewLimit(t *testing.T) {
	h, _ := newBalanceOrderHarness(t, "500")
	token := h.customer("0911111111")
	_, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "o-3", 3))
	id := orderOf(t, body)["id"].(string)

	// The limit is published between the order and its code.
	publishCappedLibyana(t, h, 1)
	status, body := h.do(http.MethodPost, "/v1/customers/orders/"+id+"/confirm", token, map[string]any{"otp": "111111"})
	if status != http.StatusConflict || body["code"] != "item_unavailable" || orderOf(t, body)["status"] != "failed" {
		t.Fatalf("confirm above the limit: %d %v", status, body)
	}
	if h.dafa.count("POST /payments/pay-1/confirm") != 0 || len(h.supplier.calls()) != 0 {
		t.Fatalf("the code went to Dafa (%d) or a card was bought (%d)",
			h.dafa.count("POST /payments/pay-1/confirm"), len(h.supplier.calls()))
	}
}

func TestBNPlusMaxQuantityIsRead(t *testing.T) {
	ref, err := vouchers.ParseRef(json.RawMessage(`{"key": "bnplus", "card_id": 19758, "max_quantity": 1}`))
	if err != nil || ref.MaxQuantity != 1 {
		t.Fatalf("max_quantity 1: %+v %v", ref, err)
	}
	ref, err = vouchers.ParseRef(json.RawMessage(`{"key": "bnplus", "card_id": 12}`))
	if err != nil || ref.MaxQuantity != 0 {
		t.Fatalf("no max_quantity is no limit: %+v %v", ref, err)
	}
	if _, err := vouchers.ParseRef(json.RawMessage(`{"key": "bnplus", "card_id": 12, "max_quantity": -1}`)); err == nil {
		t.Fatal("a negative max_quantity is refused")
	}
}

func TestAForeignGiftCardIsSoldOnePerOrderAtBNPlus(t *testing.T) {
	h, _ := newBalanceOrderHarness(t, "5000")
	h.supplier.offers = append(h.supplier.offers,
		vouchers.Offer{Ref: "101", Name: "iTunes US 10", Price: "9.90", Currency: "LYD", InStock: true, SyncedAt: h.clock.now})
	if _, err := SyncVoucherOffers(context.Background(), h.server.Vouchers, h.store); err != nil {
		t.Fatal(err)
	}
	token := h.customer("0911111111")

	// iTunes US is priced in dollars: one per order, though nothing in the
	// catalog says so.
	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("itunes-us-10", "", "i-2", 2))
	if status != http.StatusConflict || body["code"] != "item_unavailable" {
		t.Fatalf("two iTunes cards: %d %v", status, body)
	}
	if h.dafa.count("POST /payments/initiate") != 0 {
		t.Fatal("no payment may start for two foreign gift cards")
	}
	// A dinar card is not capped.
	status, body = h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "l-3", 3))
	if status != http.StatusCreated {
		t.Fatalf("three Libyana cards: %d %v", status, body)
	}
}

func TestSupplierMaxQuantity(t *testing.T) {
	bnplus := vouchers.Ref{Supplier: vouchers.SupplierBNPlus, ID: "1"}
	item := func(category, currency string) vouchers.Located {
		return vouchers.Located{Brand: vouchers.Brand{Category: category}, Item: vouchers.Item{FaceCurrency: currency}}
	}
	capped := bnplus
	capped.MaxQuantity = 3
	for _, c := range []struct {
		name    string
		located vouchers.Located
		ref     vouchers.Ref
		want    int
	}{
		{"dinar card", item("telecom", "LYD"), bnplus, 0},
		{"no currency", item("internet", ""), bnplus, 0},
		{"foreign gift card", item("gift_cards", "USD"), bnplus, 1},
		{"foreign game card", item("gaming", "TRY"), bnplus, 1},
		{"foreign tv card", item("tv", "USD"), bnplus, 1},
		{"catalog cap above the rule", item("gift_cards", "USD"), capped, 1},
		{"catalog cap on a dinar card", item("telecom", "LYD"), capped, 3},
		{"international airtime", item("intl_topup", "EGP"), bnplus, 0},
		{"another supplier", item("gift_cards", "USD"), vouchers.Ref{Supplier: vouchers.SupplierFazer, ID: "x"}, 0},
	} {
		if got := supplierMaxQuantity(c.located, c.ref); got != c.want {
			t.Errorf("%s: %d, want %d", c.name, got, c.want)
		}
	}
}
