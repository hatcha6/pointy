package relay

import (
	"context"
	"math/big"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/vouchers"
)

// 2026-12-01: the company's BN Plus balance ran low and customers of the cards
// app kept paying for cards the relay then could not buy (each refusal went to
// their credit). These tests hold the three doors shut: an order of several
// cards is judged by its whole cost, a refusal for want of balance is believed
// at once, and a wallet's code is not sent while the card cannot be bought.

// notingSupplier is BN Plus with a balance it reports, which a refusal for want
// of balance corrects to what a fresh read would find.
type notingSupplier struct {
	*fakeSupplier
	mu       sync.Mutex
	balance  string
	afterRef string
	readAt   time.Time
	refusals int
}

func (n *notingSupplier) LastBalance() (*big.Rat, string, time.Time, bool) {
	n.mu.Lock()
	defer n.mu.Unlock()
	amount, _ := new(big.Rat).SetString(n.balance)
	return amount, "LYD", n.readAt, true
}

func (n *notingSupplier) NoteCreditRefused(context.Context) {
	n.mu.Lock()
	defer n.mu.Unlock()
	n.refusals++
	n.balance = n.afterRef
}

func (n *notingSupplier) setBalance(amount string) {
	n.mu.Lock()
	defer n.mu.Unlock()
	n.balance = amount
}

func newBalanceOrderHarness(t *testing.T, balance string) (*orderHarness, *notingSupplier) {
	t.Helper()
	h := newOrderHarness(t)
	noting := &notingSupplier{fakeSupplier: h.supplier, balance: balance, readAt: h.clock.now}
	h.server.Vouchers.Suppliers[vouchers.SupplierBNPlus] = noting
	h.supplier.offers = []vouchers.Offer{{Ref: "12", Name: "Libyana 10", Price: "9.70", Currency: "LYD", InStock: true, SyncedAt: h.clock.now}}
	if _, err := SyncVoucherOffers(context.Background(), h.server.Vouchers, h.store); err != nil {
		t.Fatal(err)
	}
	return h, noting
}

func TestAnOrderOfSeveralCardsIsJudgedByItsWholeCost(t *testing.T) {
	h, _ := newBalanceOrderHarness(t, "25")
	token := h.customer("0911111111")

	// Three cards cost 29.10 at BN Plus: one fits in 25, three do not.
	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "q-3", 3))
	if status != http.StatusConflict || body["code"] != "item_unavailable" {
		t.Fatalf("three cards on 25 LYD: %d %v", status, body)
	}
	if h.dafa.count("POST /payments/initiate") != 0 {
		t.Fatal("no payment may start for cards the balance cannot buy")
	}
	status, body = h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "q-2", 2))
	if status != http.StatusCreated || orderOf(t, body)["status"] != "awaiting_payment" {
		t.Fatalf("two cards on 25 LYD: %d %v", status, body)
	}
}

func TestAWalletCodeIsNotSentWhileTheCardCannotBeBought(t *testing.T) {
	h, noting := newBalanceOrderHarness(t, "100")
	token := h.customer("0911111111")
	_, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "o-1", 2))
	id := orderOf(t, body)["id"].(string)

	// Between the order and the code the balance runs out (other buyers).
	noting.setBalance("5")
	status, body := h.do(http.MethodPost, "/v1/customers/orders/"+id+"/confirm", token, map[string]any{"otp": "111111"})
	if status != http.StatusConflict || body["code"] != "item_unavailable" || orderOf(t, body)["status"] != "failed" {
		t.Fatalf("confirm on an empty balance: %d %v", status, body)
	}
	if h.dafa.count("POST /payments/pay-1/confirm") != 0 || len(h.supplier.calls()) != 0 {
		t.Fatalf("the code went to Dafa (%d) or a card was bought (%d)", h.dafa.count("POST /payments/pay-1/confirm"), len(h.supplier.calls()))
	}
	if got := h.credit(token); got != "0.000" {
		t.Fatalf("nothing was paid, so nothing is owed: credit %s", got)
	}
}

func TestARefusalForWantOfBalanceIsBelievedAtOnce(t *testing.T) {
	h, noting := newBalanceOrderHarness(t, "100")
	noting.afterRef = "4.49"
	token := h.customer("0911111111")
	h.supplier.buyErr = &vouchers.Failure{Code: vouchers.FailureCredit, Definite: true,
		Detail: "bnplus: HTTP 422: Insufficient balance. Your available LYD wallet balance is 4.49 LYD."}

	if _, body := h.do(http.MethodGet, "/v1/customers/catalog?channel=apk", "", nil); !strings.Contains(availableItems(body), "libyana-10") {
		t.Fatalf("the card is on the shelf before: %v", availableItems(body))
	}
	// The relay believed 100 LYD, so this one is paid and refused: it goes to
	// the customer's credit (the race the checks cannot close).
	_, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "o-1", 1))
	id := orderOf(t, body)["id"].(string)
	status, body := h.do(http.MethodPost, "/v1/customers/orders/"+id+"/confirm", token, map[string]any{"otp": "111111"})
	if status != http.StatusOK || orderOf(t, body)["status"] != string(control.CustomerOrderRefunded) {
		t.Fatalf("refused purchase: %d %v", status, body)
	}
	if noting.refusals != 1 {
		t.Fatalf("the supplier is told its balance was wrong once: %d", noting.refusals)
	}

	// The next customer is refused before paying, not after.
	other := h.customer("0922222222")
	status, body = h.do(http.MethodPost, "/v1/customers/orders", other, sadadOrder("libyana-10", "10.00", "o-2", 1))
	if status != http.StatusConflict || body["code"] != "item_unavailable" {
		t.Fatalf("after the refusal: %d %v", status, body)
	}
	status, body = h.do(http.MethodGet, "/v1/customers/catalog?channel=apk", "", nil)
	if status != http.StatusOK || strings.Contains(availableItems(body), "libyana-10") {
		t.Fatalf("the card leaves the shelf too: %v", availableItems(body))
	}
}

// availableItems lists the catalog's items a customer can buy now.
func availableItems(body map[string]any) string {
	var keys []string
	var walk func(any)
	walk = func(node any) {
		switch value := node.(type) {
		case map[string]any:
			if key, ok := value["key"].(string); ok && value["available"] == true {
				keys = append(keys, key)
			}
			for _, child := range value {
				walk(child)
			}
		case []any:
			for _, child := range value {
				walk(child)
			}
		}
	}
	walk(body)
	return strings.Join(keys, ",")
}

// fundedBundleSupplier is the bundle harness's BN Plus with a balance it reports.
type fundedBundleSupplier struct {
	*bundleSupplier
	mu      sync.Mutex
	balance string
	readAt  time.Time
}

func (f *fundedBundleSupplier) LastBalance() (*big.Rat, string, time.Time, bool) {
	f.mu.Lock()
	defer f.mu.Unlock()
	amount, _ := new(big.Rat).SetString(f.balance)
	return amount, "LYD", f.readAt, true
}

func (f *fundedBundleSupplier) setBalance(amount string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.balance = amount
}

func TestABundleIsJudgedByWhatAllItsCardsCostTogether(t *testing.T) {
	h := newBundleHarness(t)
	h.saveGamer()
	// PUBG 60 costs 4.20 and Al Madar 5 costs 4.90: 9.10 together.
	funded := &fundedBundleSupplier{bundleSupplier: h.supplier, balance: "6", readAt: h.clock.now}
	h.server.Vouchers.Suppliers[vouchers.SupplierBNPlus] = funded
	token := h.customer("0911111111")

	// Each card alone fits in 6 LYD; both do not.
	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, bundleOrder("b-1", "pubg-60", "almadar-5"))
	if status != http.StatusConflict || body["code"] != "item_unavailable" {
		t.Fatalf("bundle on 6 LYD: %d %v", status, body)
	}
	if h.dafa.count("POST /payments/initiate") != 0 {
		t.Fatal("no payment may start for a bundle the balance cannot buy")
	}

	// With 10 LYD it is ordered; the balance then falls before the code.
	funded.setBalance("10")
	status, body = h.do(http.MethodPost, "/v1/customers/orders", token, bundleOrder("b-2", "pubg-60", "almadar-5"))
	if status != http.StatusCreated {
		t.Fatalf("bundle on 10 LYD: %d %v", status, body)
	}
	id := orderOf(t, body)["id"].(string)
	funded.setBalance("6")
	status, body = h.do(http.MethodPost, "/v1/customers/orders/"+id+"/confirm", token, map[string]any{"otp": "111111"})
	if status != http.StatusConflict || body["code"] != "item_unavailable" || orderOf(t, body)["status"] != "failed" {
		t.Fatalf("confirm on 6 LYD: %d %v", status, body)
	}
	if len(h.supplier.calls()) != 0 || h.credit(token) != "0.000" {
		t.Fatalf("nothing is bought and nothing owed: buys %d, credit %s", len(h.supplier.calls()), h.credit(token))
	}
}

func TestSharedFundsFallBackToTheNextSupplier(t *testing.T) {
	lyd := func(v string) *big.Rat { r, _ := new(big.Rat).SetString(v); return r }
	card := func(candidates ...supplierEvaluation) supplierRanking {
		return supplierRanking{Listed: true, Candidates: candidates}
	}
	bn := func(cost, funds string) supplierEvaluation {
		return supplierEvaluation{Ref: vouchers.Ref{Supplier: vouchers.SupplierBNPlus}, Cost: lyd(cost), Funds: lyd(funds)}
	}
	fz := func(cost, funds string) supplierEvaluation {
		return supplierEvaluation{Ref: vouchers.Ref{Supplier: vouchers.SupplierFazer}, Cost: lyd(cost), Funds: lyd(funds)}
	}
	unknown := supplierEvaluation{Ref: vouchers.Ref{Supplier: vouchers.SupplierReloadly}, Cost: lyd("5")}

	if reason := sharedFundsReason([]supplierRanking{card(bn("5", "8")), card(bn("5", "8"), fz("6", "6"))}); reason != "" {
		t.Fatalf("the second card goes to FazerCards: %q", reason)
	}
	if reason := sharedFundsReason([]supplierRanking{card(bn("5", "8")), card(bn("5", "8"), fz("6", "5"))}); !strings.Contains(reason, "card 2") {
		t.Fatalf("neither balance covers the second card: %q", reason)
	}
	if reason := sharedFundsReason([]supplierRanking{card(bn("5", "8")), card(bn("5", "8"), unknown)}); reason != "" {
		t.Fatalf("an unread balance is judged as a single card is: %q", reason)
	}
}
