package relay

import (
	"context"
	"net/http"
	"testing"
	"time"

	"pointy/relay/internal/segments"
	"pointy/relay/internal/traits"
	"pointy/relay/internal/vouchers"
)

// A hesitant buyer: one delivered order, three checkouts dropped, and a phone
// that takes notifications.
func hesitantBuyer(t *testing.T, h *orderHarness) (string, string) {
	t.Helper()
	h.server.Wallet.TestMode, h.dafa.testWorkspace = false, false
	h.server.CustomerSegments = &CustomerSegmentCache{}
	buyer := h.customer("0911111111")
	if status, body := h.buy(buyer, "first", nil); status != http.StatusOK || orderOf(t, body)["status"] != "delivered" {
		t.Fatalf("first order: %d %v", status, body)
	}
	for _, key := range []string{"drop-1", "drop-2", "drop-3"} {
		status, body := h.do(http.MethodPost, "/v1/customers/orders", buyer, sadadOrder("libyana-10", "10.00", key, 1))
		if status != http.StatusCreated {
			t.Fatalf("order %s: %d %v", key, status, body)
		}
		id := orderOf(t, body)["id"].(string)
		if status, _ := h.do(http.MethodPost, "/v1/customers/orders/"+id+"/cancel", buyer, nil); status != http.StatusOK {
			t.Fatalf("cancel %s: %d", key, status)
		}
	}
	if status, _ := h.do(http.MethodPut, "/v1/customers/me/push", buyer, map[string]any{"token": "phone-1"}); status != http.StatusNoContent {
		t.Fatalf("register: %d", status)
	}
	return buyer, customerIDOf(t, h, buyer)
}

func TestPersonaAudiencesAndTheWeeklyCap(t *testing.T) {
	h := newOrderHarness(t)
	pusher := &fakePusher{}
	h.server.CustomerPush = pusher
	one := 1
	h.server.CustomerMarketingPushCap = &one
	_, id := hesitantBuyer(t, h)
	h.customer("0922222222")

	notify := map[string]any{"audience": "segments", "personas": []string{"hesitant"}, "title": "عرض", "body": "خصم"}
	preview := map[string]any{"audience": "segments", "personas": []string{"hesitant"}, "preview": true}
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", preview); status != http.StatusOK ||
		body["customers"] != float64(1) || body["kept"] != float64(1) || len(pusher.tokens) != 0 {
		t.Fatalf("preview: %d %v %v", status, body, pusher.tokens)
	}
	status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", notify)
	if status != http.StatusOK || len(pusher.tokens) != 1 {
		t.Fatalf("persona notification: %d %v", status, body)
	}
	if audience := body["notification"].(map[string]any)["audience"]; audience != "personas:hesitant" {
		t.Fatalf("audience = %v", audience)
	}
	// Segments and personas together narrow; an unknown persona is refused.
	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", map[string]any{
		"audience": "segments", "segments": []string{"lost"}, "personas": []string{"hesitant"}, "title": "t", "body": "b",
	}); status != http.StatusConflict {
		t.Fatalf("lost and hesitant: %d", status)
	}
	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", map[string]any{
		"audience": "segments", "personas": []string{"nope"}, "title": "t", "body": "b",
	}); status != http.StatusBadRequest {
		t.Fatalf("unknown persona: %d", status)
	}

	if status, body := h.do(http.MethodPost, "/v1/customers/admin/audience", "admin-token", map[string]any{
		"personas": []string{"hesitant"}, "spare": []string{"hesitant"},
	}); status != http.StatusOK || body["reachable"] != float64(1) || body["capped"] != float64(1) || body["spared"] != float64(1) || body["offered"] != float64(0) {
		t.Fatalf("audience count: %d %v", status, body)
	}
	// The week's one marketing push is spent: the next leaves them out.
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", preview); body["capped"] != float64(1) || body["kept"] != float64(0) {
		t.Fatalf("capped preview: %d %v", status, body)
	}
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", notify); status != http.StatusConflict || len(pusher.tokens) != 1 {
		t.Fatalf("over the cap: %d %v", status, body)
	}
	// An operator writing to the one customer is not marketing.
	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", map[string]any{
		"audience": "customer", "customer_id": id, "title": "رصيد", "body": "أضفنا رصيداً",
	}); status != http.StatusOK || len(pusher.tokens) != 2 {
		t.Fatalf("manual: %d %v", status, pusher.tokens)
	}
	_, detail := h.do(http.MethodGet, "/v1/customers/admin/customers/"+id, "admin-token", nil)
	pushes := detail["pushes"].(map[string]any)
	if pushes["marketing_week"] != float64(1) || pushes["cap"] != float64(1) || len(pushes["recent"].([]any)) != 2 {
		t.Fatalf("pushes = %v", pushes)
	}
	// A week on, they can be told again.
	h.clock.advance(8 * 24 * time.Hour)
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", preview); body["kept"] != float64(1) {
		t.Fatalf("a week on: %d %v", status, body)
	}
}

func TestANotificationAtTheirHourWaitsForIt(t *testing.T) {
	h := newOrderHarness(t)
	pusher := &fakePusher{}
	h.server.CustomerPush = pusher
	hesitantBuyer(t, h)

	status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", map[string]any{
		"audience": "segments", "personas": []string{"hesitant"}, "title": "عرض", "body": "خصم", "at_their_hour": true,
	})
	note := body["notification"].(map[string]any)
	if status != http.StatusOK || note["scheduled"] != float64(1) || note["devices"] != float64(0) {
		t.Fatalf("scheduled: %d %v", status, body)
	}
	worker := &CustomerScheduledPushes{Server: h.server}
	h.clock.advance(25 * time.Hour)
	if sent := worker.Round(context.Background()); sent != 1 || len(pusher.tokens) != 1 {
		t.Fatalf("round sent %d, pushed %v", sent, pusher.tokens)
	}
	if sent := worker.Round(context.Background()); sent != 0 {
		t.Fatalf("sent twice: %d", sent)
	}
	_, log := h.do(http.MethodGet, "/v1/customers/admin/notifications", "admin-token", nil)
	if got := log["notifications"].([]any)[0].(map[string]any); got["sent"] != float64(1) || got["devices"] != float64(1) {
		t.Fatalf("counts on the notification: %v", got)
	}
}

func TestQueuesAndOfferSpare(t *testing.T) {
	h := newOrderHarness(t)
	h.server.CustomerPush = &fakePusher{}
	_, id := hesitantBuyer(t, h)

	_, body := h.do(http.MethodGet, "/v1/customers/admin/queues", "admin-token", nil)
	hesitant := body["queues"].(map[string]any)["hesitant"].(map[string]any)
	rows := hesitant["customers"].([]any)
	if hesitant["total"] != float64(1) || len(rows) != 1 || rows[0].(map[string]any)["customer_id"] != id {
		t.Fatalf("hesitant queue: %v", hesitant)
	}
	if _, ok := rows[0].(map[string]any)["payment_errors"].([]any); !ok {
		t.Fatalf("no payment errors list: %v", rows[0])
	}
	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/queues/hesitant/"+id, "admin-token", map[string]any{"note": "اتصلنا"}); status != http.StatusOK {
		t.Fatalf("mark: %d", status)
	}
	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/queues/nope/"+id, "admin-token", map[string]any{}); status != http.StatusNotFound {
		t.Fatalf("unknown queue: %d", status)
	}
	_, body = h.do(http.MethodGet, "/v1/customers/admin/queues", "admin-token", nil)
	hesitant = body["queues"].(map[string]any)["hesitant"].(map[string]any)
	if hesitant["total"] != float64(0) || hesitant["handled"] != float64(1) {
		t.Fatalf("handled still queued: %v", hesitant)
	}
	h.clock.advance(31 * 24 * time.Hour)

	// A persona offer: previewed, then spared of whoever holds a spared persona.
	offer := map[string]any{"name": "h", "title": "خصم", "kind": "amount", "value": "1", "personas": []string{"hesitant"}, "preview": true}
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", offer); status != http.StatusOK || body["customers"] != float64(1) {
		t.Fatalf("offer preview: %d %v", status, body)
	}
	offer["spare"] = []string{"hesitant"}
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", offer); body["customers"] != float64(0) || body["spared"] != float64(1) {
		t.Fatalf("spared preview: %d %v", status, body)
	}
	offer["spare"] = []string{"nope"}
	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", offer); status != http.StatusBadRequest {
		t.Fatalf("unknown spare: %d", status)
	}
	delete(offer, "spare")
	delete(offer, "preview")
	status, made := h.do(http.MethodPost, "/v1/customers/admin/offers", "admin-token", offer)
	created, _ := made["offer"].(map[string]any)
	if status != http.StatusCreated && status != http.StatusOK || created == nil || created["recipients"] != float64(1) {
		t.Fatalf("persona offer: %d %v", status, made)
	}
	if spare, _ := created["spare"].([]any); len(spare) != 2 {
		t.Fatalf("default spare: %v", created["spare"])
	}
}

func TestNudgeRulesSettings(t *testing.T) {
	h := newOrderHarness(t)
	h.server.CustomerPush = &fakePusher{}
	h.server.CustomerSegments = &CustomerSegmentCache{}
	if status, body := h.do(http.MethodGet, "/v1/customers/admin/nudges", "admin-token", nil); status != http.StatusOK ||
		len(body["rules"].([]any)) != len(NudgeRules) || body["rules"].([]any)[0].(map[string]any)["mode"] != "off" {
		t.Fatalf("nudges: %d %v", status, body)
	}
	if status, _ := h.do(http.MethodPut, "/v1/customers/admin/nudges/usual_again", "admin-token", map[string]any{"mode": "loud"}); status != http.StatusBadRequest {
		t.Fatalf("bad mode: %d", status)
	}
	if status, _ := h.do(http.MethodPut, "/v1/customers/admin/nudges/nope", "admin-token", map[string]any{"mode": "live"}); status != http.StatusNotFound {
		t.Fatalf("unknown rule: %d", status)
	}
	if status, body := h.do(http.MethodPut, "/v1/customers/admin/nudges/usual_again", "admin-token", map[string]any{"mode": "shadow", "actor": "Omar"}); status != http.StatusOK ||
		body["rule"].(map[string]any)["updated_by"] != "Omar" {
		t.Fatalf("shadow: %d %v", status, body)
	}
}

func TestTheirHour(t *testing.T) {
	// 09:00 in Libya.
	now := time.Date(2026, 12, 7, 7, 0, 0, 0, time.UTC)
	evening := &traits.Profile{CustomerID: "c1", Dayparts: []traits.Share{{Key: "morning", Share: 0.2}, {Key: "evening", Share: 0.8}}}
	due := theirHour(evening, now).In(libyaTime)
	if due.Day() != 7 || due.Hour() != 19 || due.Minute() >= 30 {
		t.Fatalf("evening = %v", due)
	}
	morning := &traits.Profile{CustomerID: "c2", Dayparts: []traits.Share{{Key: "morning", Share: 1}}}
	if due := theirHour(morning, now.Add(5*time.Hour)).In(libyaTime); due.Day() != 8 || due.Hour() != 10 {
		t.Fatalf("morning, past it = %v", due)
	}
	if due := theirHour(&traits.Profile{CustomerID: "c3"}, now); !due.Equal(now) {
		t.Fatalf("no dayparts = %v", due)
	}
	if due := theirHour(nil, now); !due.Equal(now) {
		t.Fatalf("nil = %v", due)
	}
}

func TestChooseNudges(t *testing.T) {
	persona := func(keys ...string) []traits.Persona {
		out := []traits.Persona{}
		for _, key := range keys {
			out = append(out, traits.Persona{Key: key})
		}
		return out
	}
	profiles := map[string]*traits.Profile{
		"due":      {CustomerID: "due", Personas: persona(traits.Overdue, traits.Routine), Brands: []traits.Share{{Key: "pubg"}}, Channel: "web"},
		"hesitant": {CustomerID: "hesitant", Personas: persona(traits.Overdue, traits.Routine, traits.Hesitant), Brands: []traits.Share{{Key: "pubg"}}},
		"burned":   {CustomerID: "burned", Personas: persona(traits.Overdue, traits.BrandLoyal, traits.Burned), Brands: []traits.Share{{Key: "pubg"}}},
		"gone":     {CustomerID: "gone", Personas: persona(traits.Overdue, traits.Routine), Brands: []traits.Share{{Key: "retired"}}},
		"explorer": {CustomerID: "explorer", Personas: persona(traits.Explorer), Brands: []traits.Share{{Key: "pubg"}},
			Interests: []traits.Share{{Key: traits.Interest("games")}}, Channel: "web"},
		"quiet": {CustomerID: "quiet", Personas: persona(traits.Overdue, traits.Routine), Brands: []traits.Share{{Key: "pubg"}}},
	}
	places := map[string]*segments.Profile{}
	for id := range profiles {
		places[id] = &segments.Profile{CustomerID: id, Reachable: id != "quiet"}
	}
	segmentation := &customerSegmentation{profiles: places, traits: &customerTraits{profiles: profiles}}
	shelf := nudgeShelf{
		brands: map[string]vouchers.Brand{
			"pubg":     {Key: "pubg", Name: "ببجي", Category: "games"},
			"freefire": {Key: "freefire", Name: "فري فاير", Category: "games"},
		},
		newBrands: []string{"freefire"},
	}
	all := map[string]bool{NudgeUsualAgain: true, NudgeNewOnShelf: true}
	chosen := chooseNudges(segmentation, shelf, all, map[string]bool{})
	got := map[string]string{}
	for _, candidate := range chosen {
		got[candidate.CustomerID] = candidate.Rule + ":" + candidate.Brand
	}
	if len(got) != 2 || got["due"] != "usual_again:pubg" || got["explorer"] != "new_on_shelf:freefire" {
		t.Fatalf("chosen = %v", got)
	}
	// Nudged by the rule lately: not again.
	if again := chooseNudges(segmentation, shelf, all, map[string]bool{NudgeUsualAgain + "\x00due": true}); len(again) != 1 {
		t.Fatalf("cooldown: %+v", again)
	}
	// A rule that is off chooses no one.
	if none := chooseNudges(segmentation, shelf, map[string]bool{NudgeNewOnShelf: true}, map[string]bool{}); len(none) != 1 || none[0].Rule != NudgeNewOnShelf {
		t.Fatalf("only new on shelf: %+v", none)
	}
	message := nudgeMessage(chosen[0])
	if message.Link != "https://cards.dftr.ly/brand/pubg" || message.Title == "" {
		t.Fatalf("message = %+v", message)
	}
}
