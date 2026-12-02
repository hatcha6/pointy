package relay

import (
	"context"
	"net/http"
	"testing"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/vouchers"
)

// 2026-11-30 and 2026-12-01: customers paid for cards BN Plus had stopped
// listing since the relay's last sync (PUBG 60 UC by credit, an Xbox card by
// bank card), and were refunded to credit after the money was taken. The app's
// shelf is read without asking any supplier, so the card's stock is asked of the
// supplier itself before any of the customer's money moves.

func newStockOrderHarness(t *testing.T) (*orderHarness, *refreshingSupplier) {
	t.Helper()
	h := newOrderHarness(t)
	refreshing := &refreshingSupplier{fakeSupplier: h.supplier}
	h.server.Vouchers.Suppliers[vouchers.SupplierBNPlus] = refreshing
	h.server.Vouchers.Refreshes = NewOfferRefreshes()
	// Listed in stock by the last sync, twenty minutes ago.
	if err := h.store.ReplaceVoucherOffers(context.Background(), vouchers.SupplierBNPlus, []control.VoucherOffer{
		{Ref: "12", Name: "Libyana 10", Price: "9.70", Currency: "LYD", InStock: true, SyncedAt: h.clock.now.Add(-20 * time.Minute)},
	}); err != nil {
		t.Fatal(err)
	}
	return h, refreshing
}

func TestACardOutOfStockAtTheSupplierIsRefusedBeforePayment(t *testing.T) {
	h, supplier := newStockOrderHarness(t)
	supplier.fresh = []vouchers.Offer{{Ref: "12", Name: "Libyana 10", Price: "9.70", Currency: "LYD", InStock: false}}
	token := h.customer("0911111111")

	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "s-1", 1))
	if status != http.StatusConflict || body["code"] != "item_unavailable" {
		t.Fatalf("a card the supplier ran out of: %d %v", status, body)
	}
	if supplier.reads() != 1 {
		t.Fatalf("the supplier is asked once before the order: %d reads", supplier.reads())
	}
	if h.dafa.count("POST /payments/initiate") != 0 {
		t.Fatal("no payment may start for a card the supplier has none of")
	}
}

func TestACardInStockIsReadOncePerMinuteAndSold(t *testing.T) {
	h, supplier := newStockOrderHarness(t)
	supplier.fresh = []vouchers.Offer{{Ref: "12", Name: "Libyana 10", Price: "9.70", Currency: "LYD", InStock: true}}
	token := h.customer("0911111111")

	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "s-1", 1))
	if status != http.StatusCreated || orderOf(t, body)["status"] != "awaiting_payment" {
		t.Fatalf("a card in stock: %d %v", status, body)
	}
	// A second order within the minute takes that read: no second round trip.
	status, body = h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "s-2", 1))
	if status != http.StatusCreated || supplier.reads() != 1 {
		t.Fatalf("second order: %d %v (%d reads)", status, body, supplier.reads())
	}
}

func TestASupplierThatCannotBeReadDoesNotStopTheSale(t *testing.T) {
	h, supplier := newStockOrderHarness(t)
	supplier.refresh = context.DeadlineExceeded
	token := h.customer("0911111111")

	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "s-1", 1))
	if status != http.StatusCreated {
		t.Fatalf("the relay's own read failing says nothing about the card: %d %v", status, body)
	}
}

func TestTheCardFormIsNotHandedOverForACardThatRanOut(t *testing.T) {
	h, supplier := newStockOrderHarness(t)
	supplier.fresh = []vouchers.Offer{{Ref: "12", Name: "Libyana 10", Price: "9.70", Currency: "LYD", InStock: true}}
	gateway := newFakeCardGateway(t)
	h.server.Wallet.DafaCardGatewayURL = gateway.server.URL
	token := h.customer("0911111111")
	request := map[string]any{"item": "libyana-10", "unit_price": "10.00", "idempotency_key": "card-1", "channel": "ios", "method": "dafa_moamalat"}
	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, request)
	if status != http.StatusCreated {
		t.Fatalf("card order: %d %v", status, body)
	}
	id := orderOf(t, body)["id"].(string)

	// Sold out while the customer looked at the card form's opening.
	supplier.mu.Lock()
	supplier.fresh = []vouchers.Offer{{Ref: "12", Name: "Libyana 10", Price: "9.70", Currency: "LYD", InStock: false}}
	supplier.mu.Unlock()
	h.clock.now = h.clock.now.Add(2 * time.Minute)

	status, body = h.do(http.MethodPost, "/v1/customers/orders/"+id+"/card", token, nil)
	if status != http.StatusConflict || body["code"] != "item_unavailable" {
		t.Fatalf("card form for a card that ran out: %d %v", status, body)
	}
	order := orderOf(t, body)
	if order["status"] != string(control.CustomerOrderFailed) || order["error_code"] != "item_unavailable" {
		t.Fatalf("the order ends before any money moves: %v", order)
	}
	if _, handed := body["card_session"]; handed {
		t.Fatal("no Moamalat session for a card that cannot be bought")
	}
	if len(h.supplier.calls()) != 0 {
		t.Fatal("nothing is bought")
	}
}

func TestAMethodDafaSwitchedOffLeavesTheOfferedMethods(t *testing.T) {
	h := newOrderHarness(t)
	h.server.Wallet.Pauses = NewMethodPauses()
	h.dafa.queue("POST /payments/initiate", fakeDafaAnswer{status: 400,
		body: `{"status":400,"type":"BadRequest","message":"بوابة الدفع غير مفعلة لهذه المساحة"}`})
	token := h.customer("0911111111")

	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "m-1", 1))
	if status != http.StatusUnprocessableEntity || body["code"] != walletCodeMethodUnavailable {
		t.Fatalf("a method off in the workspace: %d %v", status, body)
	}
	_, methods := h.do(http.MethodGet, "/v1/customers/payment-methods", "", nil)
	for _, raw := range methods["methods"].([]any) {
		if raw.(map[string]any)["key"] == control.WalletTopUpMethodDafaSadad {
			t.Fatalf("Sadad is still offered: %v", methods)
		}
	}
	// An app that still shows it is told the same, without a second payment.
	status, body = h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "m-2", 1))
	if status != http.StatusUnprocessableEntity || body["code"] != walletCodeMethodUnavailable ||
		h.dafa.count("POST /payments/initiate") != 1 {
		t.Fatalf("a paused method: %d %v", status, body)
	}
}
