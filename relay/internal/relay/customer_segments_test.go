package relay

import (
	"context"
	"net/http"
	"testing"
	"time"

	"pointy/relay/internal/vouchers"
)

// buy places and confirms one card order; extra lays more fields on it.
func (h *orderHarness) buy(token, key string, extra map[string]any) (int, map[string]any) {
	h.t.Helper()
	// Each purchase its own supplier order: the relay holds one that names
	// an order already delivered.
	h.supplier.mu.Lock()
	h.supplier.buyResult = vouchers.Purchase{
		OrderID: "order-" + key, Status: vouchers.StatusSucceeded, Cost: "9.70", Currency: "USD",
		Codes: []vouchers.Code{{Code: "code-" + key, Serial: "SN-" + key}},
	}
	h.supplier.mu.Unlock()
	request := sadadOrder("libyana-10", "10.00", key, 1)
	for field, value := range extra {
		request[field] = value
	}
	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, request)
	if status != http.StatusCreated {
		return status, body
	}
	id := orderOf(h.t, body)["id"].(string)
	return h.do(http.MethodPost, "/v1/customers/orders/"+id+"/confirm", token, map[string]any{"otp": "111111"})
}

func segmentByKey(t *testing.T, body map[string]any, key string) map[string]any {
	t.Helper()
	for _, raw := range body["segments"].([]any) {
		if segment := raw.(map[string]any); segment["key"] == key {
			return segment
		}
	}
	t.Fatalf("no segment %s in %v", key, body)
	return nil
}

func TestASegmentIsOfferedADiscountItCanUseOnce(t *testing.T) {
	h := newOrderHarness(t)
	// A live gateway, so sales reach the books and the segments.
	h.server.Wallet.TestMode, h.dafa.testWorkspace = false, false
	pusher := &fakePusher{}
	h.server.CustomerPush = pusher
	h.server.CustomerSegments = &CustomerSegmentCache{}

	buyer := h.customer("0911111111")
	browser := h.customer("0922222222")
	h.do(http.MethodPut, "/v1/customers/me/push", buyer, map[string]any{"token": "buyer-phone"})
	if status, body := h.buy(buyer, "first", nil); status != http.StatusOK || orderOf(t, body)["status"] != "delivered" {
		t.Fatalf("first order: %d %v", status, body)
	}

	// One first purchase, one new account; the buyer can be reached.
	status, body := h.do(http.MethodGet, "/v1/customers/admin/segments?fresh=1", "admin-token", nil)
	if status != http.StatusOK {
		t.Fatalf("segments: %d %v", status, body)
	}
	first := segmentByKey(t, body, "first_purchase")
	if first["customers"] != float64(1) || first["reachable"] != float64(1) || first["revenue"] != "10.000" {
		t.Fatalf("first purchase segment: %v", first)
	}
	if newcomers := segmentByKey(t, body, "new"); newcomers["customers"] != float64(1) {
		t.Fatalf("new segment: %v", newcomers)
	}
	_, listed := h.do(http.MethodGet, "/v1/customers/admin/customers?rfm=first_purchase", "admin-token", nil)
	if rows := listed["customers"].([]any); len(rows) != 1 || rows[0].(map[string]any)["rfm"] != "first_purchase" {
		t.Fatalf("listed by segment: %v", listed)
	}
	if status, _ := h.do(http.MethodGet, "/v1/customers/admin/customers?rfm=nope", "admin-token", nil); status != http.StatusBadRequest {
		t.Fatalf("an unknown segment: %d", status)
	}

	// 20% off the second order, told to the phone.
	status, made := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", map[string]any{
		"name": "second order", "title": "خصم 20٪ على طلبك القادم", "kind": "percent", "value": "20",
		"segments": []string{"first_purchase"}, "notify": map[string]any{"title": "هدية لك", "body": "خصم 20٪"},
	})
	offer, _ := made["offer"].(map[string]any)
	if status != http.StatusCreated || offer["recipients"] != float64(1) || len(pusher.tokens) != 1 || pusher.tokens[0] != "buyer-phone" {
		t.Fatalf("offer: %d %v (pushed %v)", status, made, pusher.tokens)
	}
	id := offer["id"].(string)

	if _, mine := h.do(http.MethodGet, "/v1/customers/me/offers", browser, nil); len(mine["offers"].([]any)) != 0 {
		t.Fatalf("another segment's customer sees it: %v", mine)
	}
	_, mine := h.do(http.MethodGet, "/v1/customers/me/offers", buyer, nil)
	if offers := mine["offers"].([]any); len(offers) != 1 || offers[0].(map[string]any)["uses_left"] != float64(1) {
		t.Fatalf("the buyer's offers: %v", mine)
	}
	if status, _ := h.buy(browser, "not-theirs", map[string]any{"offer_id": id}); status != http.StatusConflict {
		t.Fatalf("an offer used by someone it was not made for: %d", status)
	}

	status, body = h.buy(buyer, "second", map[string]any{"offer_id": id})
	order := orderOf(t, body)
	if status != http.StatusOK || order["total"] != "8.000" || order["discount"] != "2.000" || order["offer_id"] != id ||
		order["status"] != "delivered" {
		t.Fatalf("the order with the offer: %d %v", status, order)
	}
	if status, _ := h.buy(buyer, "third", map[string]any{"offer_id": id}); status != http.StatusConflict {
		t.Fatalf("a second use: %d", status)
	}
	if _, mine := h.do(http.MethodGet, "/v1/customers/me/offers", buyer, nil); len(mine["offers"].([]any)) != 0 {
		t.Fatalf("a used offer is still offered: %v", mine)
	}

	_, results := h.do(http.MethodGet, "/v1/customers/admin/offers", "admin-token", nil)
	result := results["offers"].([]any)[0].(map[string]any)["result"].(map[string]any)
	if result["redeemers"] != float64(1) || result["orders"] != float64(1) || result["discounts"] != "2.000" ||
		result["revenue"] != "8.000" || result["recipient_rate"] != float64(1) {
		t.Fatalf("offer results: %v", result)
	}

	// Two orders now: a repeat buyer on their rhythm, and a notification to
	// that segment reaches their phone.
	status, sent := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", map[string]any{
		"audience": "segments", "segments": []string{"promising"}, "title": "شكراً", "body": "عرض جديد",
	})
	if status != http.StatusOK || sent["customers"] != float64(1) || len(pusher.tokens) != 2 {
		t.Fatalf("segment notification: %d %v (pushed %v)", status, sent, pusher.tokens)
	}
	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", map[string]any{
		"audience": "segments", "segments": []string{"lost"}, "title": "t", "body": "b",
	}); status != http.StatusConflict {
		t.Fatalf("a segment nobody can be sent to: %d", status)
	}
}

func TestAnOffersHoldoutIsNotGivenIt(t *testing.T) {
	h := newOrderHarness(t)
	h.server.Wallet.TestMode, h.dafa.testWorkspace = false, false
	tokens := []string{}
	for _, phone := range []string{"0911111111", "0911111112", "0911111113", "0911111114"} {
		token := h.customer(phone)
		tokens = append(tokens, token)
		if status, _ := h.buy(token, "first-"+phone, nil); status != http.StatusOK {
			t.Fatalf("order for %s: %d", phone, status)
		}
	}
	status, made := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", map[string]any{
		"name": "held", "title": "خصم", "kind": "amount", "value": "1", "segments": []string{"first_purchase"},
		"holdout_percent": 50,
	})
	offer := made["offer"].(map[string]any)
	if status != http.StatusCreated || offer["recipients"] != float64(2) || offer["holdouts"] != float64(2) {
		t.Fatalf("offer with a holdout: %d %v", status, made)
	}
	given := 0
	for _, token := range tokens {
		_, mine := h.do(http.MethodGet, "/v1/customers/me/offers", token, nil)
		given += len(mine["offers"].([]any))
	}
	if given != 2 {
		t.Fatalf("the offer reached %d customers, not 2", given)
	}
	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", map[string]any{
		"name": "all held", "title": "x", "kind": "amount", "value": "1", "segments": []string{"lost"},
	}); status != http.StatusBadRequest {
		t.Fatalf("an offer for nobody: %d", status)
	}
}

func TestAnOfferForEveryoneIsShownToVisitorsAndKeepsToItsScope(t *testing.T) {
	h := newOrderHarness(t)
	h.server.Wallet.TestMode, h.dafa.testWorkspace = false, false
	status, made := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", map[string]any{
		"name": "libyana 2+1", "title": "اشترِ 2 واحصل على 1 مجاناً", "kind": "bundle", "audience": "everyone",
		"buy_quantity": 2, "get_quantity": 1, "scope": map[string]any{"brands": []string{"libyana"}}, "badge": "2+1 مجاناً",
	})
	if status != http.StatusCreated {
		t.Fatalf("offer: %d %v", status, made)
	}
	id := made["offer"].(map[string]any)["id"].(string)

	// A visitor sees it, with what it covers and its badge.
	_, public := h.do(http.MethodGet, "/v1/customers/offers", "", nil)
	offers := public["offers"].([]any)
	if len(offers) != 1 {
		t.Fatalf("public offers: %v", public)
	}
	shown := offers[0].(map[string]any)
	if shown["badge"] != "2+1 مجاناً" || shown["kind"] != "bundle" || shown["for_everyone"] != true ||
		shown["scope"].(map[string]any)["brands"].([]any)[0] != "libyana" {
		t.Fatalf("public offer: %v", shown)
	}

	// Anyone who signs in may use it on three Libyana cards: one is free.
	token := h.customer("0911111111")
	request := sadadOrder("libyana-10", "10.00", "three", 3)
	request["offer_id"] = id
	status, body := h.do(http.MethodPost, "/v1/customers/orders", token, request)
	order := orderOf(t, body)
	if status != http.StatusCreated || order["total"] != "20.000" || order["discount"] != "10.000" {
		t.Fatalf("buy 2 get 1: %d %v", status, order)
	}
	// Not on two: nothing is free yet.
	request = sadadOrder("libyana-10", "10.00", "two", 2)
	request["offer_id"] = id
	if status, _ := h.do(http.MethodPost, "/v1/customers/orders", token, request); status != http.StatusConflict {
		t.Fatalf("two cards took a buy-2-get-1: %d", status)
	}
}

func TestAnOfferThatStartsLaterIsToldThenInTheDayAndRemindsWhoHasNotUsedIt(t *testing.T) {
	h := newOrderHarness(t)
	h.server.Wallet.TestMode, h.dafa.testWorkspace = false, false
	pusher := &fakePusher{}
	h.server.CustomerPush = pusher
	phones := []string{"0911111111", "0911111112", "0911111113"}
	for _, phone := range phones {
		token := h.customer(phone)
		h.do(http.MethodPut, "/v1/customers/me/push", token, map[string]any{"token": "phone-" + phone})
		if status, _ := h.buy(token, "first-"+phone, nil); status != http.StatusOK {
			t.Fatalf("order for %s: %d", phone, status)
		}
	}
	// Starts tomorrow at 08:00 in Libya, runs three days; one of three held out.
	starts := h.clock.Now().Add(20 * time.Hour)
	ends := starts.Add(72 * time.Hour)
	status, made := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", map[string]any{
		"name": "later", "title": "خصم 2 دينار", "kind": "amount", "value": "2", "segments": []string{"first_purchase"},
		"holdout_percent": 34, "starts_at": starts, "ends_at": ends,
		"notify": map[string]any{"title": "عرض لك", "body": "خصم 2 دينار يبدأ اليوم", "remind": true},
	})
	if status != http.StatusCreated || made["notification"] != nil || len(pusher.tokens) != 0 {
		t.Fatalf("an offer for later was told now: %d %v (pushed %v)", status, made, pusher.tokens)
	}
	notices := &CustomerOfferNotices{Server: h.server}
	if sent := notices.Round(context.Background()); sent != 0 {
		t.Fatalf("told before it starts: %d", sent)
	}
	// Started, but 08:01 in Libya: it waits for the day.
	h.clock.advance(20*time.Hour + time.Minute)
	if sent := notices.Round(context.Background()); sent != 0 || len(pusher.tokens) != 0 {
		t.Fatalf("told at night: %d %v", sent, pusher.tokens)
	}
	h.clock.advance(2 * time.Hour)
	if sent := notices.Round(context.Background()); sent != 1 || len(pusher.tokens) != 2 || pusher.last.Title != "عرض لك" ||
		pusher.last.Link != offerDefaultLink {
		t.Fatalf("the launch: %d %v %+v", sent, pusher.tokens, pusher.last)
	}
	if sent := notices.Round(context.Background()); sent != 0 || len(pusher.tokens) != 2 {
		t.Fatalf("told twice: %d %v", sent, pusher.tokens)
	}
	id := made["offer"].(map[string]any)["id"].(string)

	// One recipient uses it; the reminder, in the last day, goes to the other.
	var users, told []string
	for _, phone := range phones {
		token := h.customer(phone)
		if _, mine := h.do(http.MethodGet, "/v1/customers/me/offers", token, nil); len(mine["offers"].([]any)) == 1 {
			if len(users) == 0 {
				if status, _ := h.buy(token, "with-offer", map[string]any{"offer_id": id}); status != http.StatusOK {
					t.Fatalf("using the offer: %d", status)
				}
				users = append(users, "phone-"+phone)
				continue
			}
			told = append(told, "phone-"+phone)
		}
	}
	if len(users) != 1 || len(told) != 1 {
		t.Fatalf("recipients: used %v, not %v", users, told)
	}
	h.clock.advance(ends.Sub(h.clock.Now()) - 30*time.Hour)
	if sent := notices.Round(context.Background()); sent != 0 {
		t.Fatalf("reminded too early: %d", sent)
	}
	h.clock.advance(10 * time.Hour)
	pusher.tokens = nil
	if sent := notices.Round(context.Background()); sent != 1 || len(pusher.tokens) != 1 || pusher.tokens[0] != told[0] ||
		pusher.last.Title != "عرضك ينتهي غداً" {
		t.Fatalf("the reminder: %d %v %+v", sent, pusher.tokens, pusher.last)
	}
	if sent := notices.Round(context.Background()); sent != 0 {
		t.Fatalf("reminded twice: %d", sent)
	}
	_, listed := h.do(http.MethodGet, "/v1/customers/admin/offers", "admin-token", nil)
	view := listed["offers"].([]any)[0].(map[string]any)
	notice := view["offer"].(map[string]any)["notice"].(map[string]any)
	if notice["sent_at"] == nil || notice["reminded_at"] == nil || view["use"].(map[string]any)["spent"] != "2.000" {
		t.Fatalf("the offer's notices and use: %v", view)
	}
}

func TestAnOfferStopsAtItsBudget(t *testing.T) {
	h := newOrderHarness(t)
	h.server.Wallet.TestMode, h.dafa.testWorkspace = false, false
	status, made := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", map[string]any{
		"name": "budget", "title": "خصم 3", "kind": "amount", "value": "3", "audience": "everyone",
		"uses_per_customer": 5, "budget": "5",
	})
	if status != http.StatusCreated {
		t.Fatalf("offer: %d %v", status, made)
	}
	id := made["offer"].(map[string]any)["id"].(string)
	token := h.customer("0911111111")
	for _, key := range []string{"one", "two"} {
		if status, body := h.buy(token, key, map[string]any{"offer_id": id}); status != http.StatusOK || orderOf(t, body)["discount"] != "3.000" {
			t.Fatalf("order %s: %d %v", key, status, body)
		}
	}
	if status, _ := h.buy(token, "three", map[string]any{"offer_id": id}); status != http.StatusConflict {
		t.Fatalf("past its budget: %d", status)
	}
	if _, public := h.do(http.MethodGet, "/v1/customers/offers", "", nil); len(public["offers"].([]any)) != 0 {
		t.Fatalf("an offer past its budget is shown: %v", public)
	}
}

// The console names the operator ("actor") in every write it forwards: an
// offer is stopped and extended with that body, not refused for its field.
func TestTheConsoleStopsAndExtendsAnOffer(t *testing.T) {
	h := newOrderHarness(t)
	status, made := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", map[string]any{
		"name": "winter", "title": "خصم الشتاء", "kind": "percent", "value": "10", "audience": "everyone",
		"ends_at": time.Now().Add(48 * time.Hour).UTC().Format(time.RFC3339), "actor": "Omar",
	})
	if status != http.StatusCreated {
		t.Fatalf("offer: %d %v", status, made)
	}
	id := made["offer"].(map[string]any)["id"].(string)
	ends := time.Now().Add(9 * 24 * time.Hour).UTC().Format(time.RFC3339)
	if status, body := h.do(http.MethodPatch, "/v1/customers/admin/offers/"+id, "admin-token", map[string]any{
		"ends_at": ends, "actor": "Omar",
	}); status != http.StatusOK {
		t.Fatalf("extend: %d %v", status, body)
	}
	if status, body := h.do(http.MethodPatch, "/v1/customers/admin/offers/"+id, "admin-token", map[string]any{
		"active": false, "actor": "Omar",
	}); status != http.StatusOK || body["offer"].(map[string]any)["active"] != false {
		t.Fatalf("stop: %d %v", status, body)
	}
	if _, public := h.do(http.MethodGet, "/v1/customers/offers", "", nil); len(public["offers"].([]any)) != 0 {
		t.Fatalf("a stopped offer is still shown: %v", public)
	}
}
