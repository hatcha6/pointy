package relay

import (
	"context"
	"net/http"
	"sync"
	"testing"
	"time"

	"pointy/relay/internal/fcm"
)

type fakePusher struct {
	mu     sync.Mutex
	topics []string
	tokens []string
	last   fcm.Message
	dead   map[string]bool
	// sent is each token's last message; conditions each condition's.
	sent       map[string]fcm.Message
	conditions map[string]fcm.Message
}

func (p *fakePusher) SendCondition(_ context.Context, condition string, message fcm.Message) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.conditions == nil {
		p.conditions = map[string]fcm.Message{}
	}
	p.conditions[condition] = message
	p.last = message
	return nil
}

func (p *fakePusher) SendTopic(_ context.Context, topic string, message fcm.Message) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.topics = append(p.topics, topic)
	p.last = message
	return nil
}

func (p *fakePusher) SendToken(_ context.Context, token string, message fcm.Message) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.dead[token] {
		return fcm.ErrUnregistered
	}
	p.tokens = append(p.tokens, token)
	p.last = message
	if p.sent == nil {
		p.sent = map[string]fcm.Message{}
	}
	p.sent[token] = message
	return nil
}

func customerIDOf(t *testing.T, h *orderHarness, token string) string {
	t.Helper()
	_, me := h.do(http.MethodGet, "/v1/customers/me", token, nil)
	return me["customer"].(map[string]any)["id"].(string)
}

func TestTheConsoleSeesCustomersAndTheirOrders(t *testing.T) {
	h := newOrderHarness(t)
	token := h.customer("0911111111")
	id := customerIDOf(t, h, token)
	if status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "o-1", 1)); status != http.StatusCreated {
		t.Fatalf("order: %d %v", status, body)
	}

	// Only the admin token reads them.
	if status, _ := h.do(http.MethodGet, "/v1/customers/admin/customers", token, nil); status != http.StatusUnauthorized {
		t.Fatalf("a customer's token read the list: %d", status)
	}
	status, list := h.do(http.MethodGet, "/v1/customers/admin/customers?q=091-111", "admin-token", nil)
	customers := list["customers"].([]any)
	if status != http.StatusOK || list["total"] != float64(1) || customers[0].(map[string]any)["id"] != id {
		t.Fatalf("list: %d %v", status, list)
	}
	status, detail := h.do(http.MethodGet, "/v1/customers/admin/customers/"+id, "admin-token", nil)
	if status != http.StatusOK || len(detail["orders"].([]any)) != 1 || len(detail["sessions"].([]any)) != 1 {
		t.Fatalf("detail: %d %v", status, detail)
	}
	session := detail["sessions"].([]any)[0].(map[string]any)
	if session["push"] != false || session["access_hash"] != nil {
		t.Fatalf("session view: %v", session)
	}
	status, orders := h.do(http.MethodGet, "/v1/customers/admin/orders?status=open&q=libyana", "admin-token", nil)
	rows := orders["orders"].([]any)
	if status != http.StatusOK || len(rows) != 1 || rows[0].(map[string]any)["customer_phone"] != "218911111111" {
		t.Fatalf("orders: %d %v", status, orders)
	}
	orderID := rows[0].(map[string]any)["id"].(string)
	if status, one := h.do(http.MethodGet, "/v1/customers/admin/orders/"+orderID, "admin-token", nil); status != http.StatusOK ||
		one["order"].(map[string]any)["customer_phone"] != "218911111111" {
		t.Fatalf("order: %d %v", status, one)
	}
	if status, summary := h.do(http.MethodGet, "/v1/customers/admin/summary", "admin-token", nil); status != http.StatusOK ||
		summary["stats"].(map[string]any)["customers"] != float64(1) || summary["push_configured"] != false {
		t.Fatalf("summary: %d %v", status, summary)
	}
}

func TestCreditAndStoppingAnAccount(t *testing.T) {
	h := newOrderHarness(t)
	token := h.customer("0911111111")
	id := customerIDOf(t, h, token)

	adjust := map[string]any{"amount": "7.5", "note": "تعويض عن طلب", "key": "k-1"}
	status, body := h.do(http.MethodPost, "/v1/customers/admin/customers/"+id+"/credit", "admin-token", adjust)
	if status != http.StatusOK || body["balance"] != "7.500" || body["created"] != true {
		t.Fatalf("grant: %d %v", status, body)
	}
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/customers/"+id+"/credit", "admin-token",
		map[string]any{"amount": "-10", "note": "خطأ", "key": "k-2"}); status != http.StatusConflict || body["code"] != "insufficient_credit" {
		t.Fatalf("overdraw: %d %v", status, body)
	}
	if status, body := h.do(http.MethodGet, "/v1/customers/credit", token, nil); status != http.StatusOK || body["balance"] != "7.500" {
		t.Fatalf("the customer's own credit: %d %v", status, body)
	}

	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/customers/"+id+"/block", "admin-token",
		map[string]any{"blocked": true}); status != http.StatusBadRequest {
		t.Fatalf("a stop without a reason: %d", status)
	}
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/customers/"+id+"/block", "admin-token",
		map[string]any{"blocked": true, "reason": "احتيال"}); status != http.StatusOK {
		t.Fatalf("block: %d %v", status, body)
	}
	if status, _ := h.do(http.MethodGet, "/v1/customers/me", token, nil); status != http.StatusUnauthorized {
		t.Fatalf("a stopped account kept its session: %d", status)
	}
	h.clock.advance(2 * time.Minute)
	_, otp := h.do(http.MethodPost, "/v1/customers/auth/otp", "", map[string]any{"phone": "0911111111"})
	status, refused := h.do(http.MethodPost, "/v1/customers/auth/verify", "", map[string]any{"phone": "0911111111", "code": otp["test_code"]})
	if status != http.StatusForbidden || refused["code"] != "account_blocked" {
		t.Fatalf("blocked sign-in: %d %v", status, refused)
	}
	h.do(http.MethodPost, "/v1/customers/admin/customers/"+id+"/block", "admin-token", map[string]any{"blocked": false})
	h.clock.advance(2 * time.Minute)
	h.customer("0911111111")

	if status, _ := h.do(http.MethodDelete, "/v1/customers/admin/customers/"+id, "admin-token", nil); status != http.StatusNoContent {
		t.Fatalf("delete: %d", status)
	}
	if status, body := h.do(http.MethodGet, "/v1/customers/admin/customers/"+id, "admin-token", nil); status != http.StatusOK ||
		body["customer"].(map[string]any)["deleted_at"] == nil {
		t.Fatalf("deleted: %d %v", status, body)
	}
}

func TestNotificationsReachEveryoneOrOneCustomer(t *testing.T) {
	h := newOrderHarness(t)
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token",
		map[string]any{"audience": "all", "title": "t", "body": "b"}); status != http.StatusServiceUnavailable || body["code"] != "push_unconfigured" {
		t.Fatalf("unconfigured: %d %v", status, body)
	}
	pusher := &fakePusher{dead: map[string]bool{"old-phone": true}}
	h.server.CustomerPush = pusher

	token := h.customer("0911111111")
	id := customerIDOf(t, h, token)
	if status, _ := h.do(http.MethodPut, "/v1/customers/me/push", token, map[string]any{"token": "new-phone"}); status != http.StatusNoContent {
		t.Fatalf("register: %d", status)
	}
	h.clock.advance(2 * time.Minute)
	second := h.customer("0911111111")
	h.do(http.MethodPut, "/v1/customers/me/push", second, map[string]any{"token": "old-phone"})

	notify := map[string]any{"audience": "customer", "customer_id": id, "title": "رصيدك جاهز", "body": "أضفنا ٥ دنانير",
		"link": "https://cards.dftr.ly/my-cards", "campaign": "credit"}
	status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", notify)
	sent := body["notification"].(map[string]any)
	if status != http.StatusOK || sent["devices"] != float64(2) || sent["sent"] != float64(1) || sent["failed"] != float64(1) {
		t.Fatalf("customer send: %d %v", status, body)
	}
	if len(pusher.tokens) != 1 || pusher.tokens[0] != "new-phone" || pusher.last.Link != "https://cards.dftr.ly/my-cards" {
		t.Fatalf("pushed = %+v", pusher)
	}
	// The dead phone's token was forgotten.
	_, detail := h.do(http.MethodGet, "/v1/customers/admin/customers/"+id, "admin-token", nil)
	if detail["customer"].(map[string]any)["push_devices"] != float64(1) {
		t.Fatalf("dead token kept: %v", detail["customer"])
	}

	if status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token",
		map[string]any{"audience": "apk", "title": "عرض", "body": "خصم على الألعاب"}); status != http.StatusOK ||
		len(pusher.topics) != 1 || pusher.topics[0] != "apk" {
		t.Fatalf("topic send: %d %v %v", status, body, pusher.topics)
	}
	for _, bad := range []map[string]any{
		{"audience": "everyone", "title": "t", "body": "b"},
		{"audience": "all", "title": "", "body": "b"},
		{"audience": "all", "title": "t", "body": "b", "link": "https://evil.example/x"},
		{"audience": "all", "title": "t", "body": "b", "link": "http://cards.dftr.ly/x"},
	} {
		if status, _ := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", bad); status != http.StatusBadRequest {
			t.Fatalf("%v: %d", bad, status)
		}
	}
	other := h.customer("0922222222")
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token",
		map[string]any{"audience": "customer", "customer_id": customerIDOf(t, h, other), "title": "t", "body": "b"}); status != http.StatusConflict ||
		body["code"] != "no_devices" {
		t.Fatalf("no devices: %d %v", status, body)
	}

	_, log := h.do(http.MethodGet, "/v1/customers/admin/notifications", "admin-token", nil)
	if notes := log["notifications"].([]any); len(notes) != 2 || log["push_configured"] != true {
		t.Fatalf("log = %v", log)
	}
	_, mine := h.do(http.MethodGet, "/v1/customers/admin/notifications?customer="+id, "admin-token", nil)
	if notes := mine["notifications"].([]any); len(notes) != 1 || notes[0].(map[string]any)["campaign"] != "credit" {
		t.Fatalf("customer's log = %v", mine)
	}
}

// The console names its operator in every write it forwards (withActor in
// internal/console): the routes must take that field, and keep the name.
func TestConsoleWritesCarryTheOperator(t *testing.T) {
	h := newOrderHarness(t)
	h.server.CustomerPush = &fakePusher{}
	token := h.customer("0911111111")
	id := customerIDOf(t, h, token)

	if status, body := h.do(http.MethodPost, "/v1/customers/admin/customers/"+id+"/credit", "admin-token",
		map[string]any{"amount": "2", "note": "هدية", "key": "k-1", "actor": "Omar"}); status != http.StatusOK {
		t.Fatalf("credit: %d %v", status, body)
	}
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token",
		map[string]any{"audience": "all", "title": "t", "body": "b", "actor": "Omar"}); status != http.StatusOK ||
		body["notification"].(map[string]any)["sent_by"] != "Omar" {
		t.Fatalf("notify: %d %v", status, body)
	}
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/customers/"+id+"/block", "admin-token",
		map[string]any{"blocked": true, "reason": "احتيال", "actor": "Omar"}); status != http.StatusOK {
		t.Fatalf("block: %d %v", status, body)
	}
	_, detail := h.do(http.MethodGet, "/v1/customers/admin/customers/"+id, "admin-token", nil)
	entries := detail["credit"].(map[string]any)["entries"].([]any)
	if len(entries) == 0 || entries[0].(map[string]any)["actor"] != "Omar" {
		t.Fatalf("credit entries = %v", entries)
	}
}

func TestTheConsoleChoosesWhatTheStoreBuildsDoWithGiftCards(t *testing.T) {
	h := newOrderHarness(t)
	token := h.customer("0911111111")
	// Google Play leaves gift cards out of its billing, so only the App Store
	// build follows the choice for them; TestGooglePlaySellsWhatItsPolicyLeavesOpen
	// has the rest of Play's rule.
	storeBuilds := []string{"ios"}
	shelfOf := func(channel string) (map[string]any, map[string]bool) {
		_, catalog := h.do(http.MethodGet, "/v1/customers/catalog?channel="+channel, "", nil)
		webOnly := map[string]bool{}
		for _, raw := range catalog["brands"].([]any) {
			brand := raw.(map[string]any)
			webOnly[brand["key"].(string)] = brand["web_only"].(bool)
		}
		return catalog, webOnly
	}
	orderFrom := func(channel, key string) (int, map[string]any) {
		order := sadadOrder("itunes-us-10", "60.00", key, 1)
		order["channel"] = channel
		return h.do(http.MethodPost, "/v1/customers/orders", token, order)
	}

	if _, body := h.do(http.MethodGet, "/v1/customers/admin/shelf", "admin-token", nil); body["shelf"].(map[string]any)["ios_gift_cards"] != "web_only" {
		t.Fatalf("default: %v", body)
	}
	playSells := func(mode string) {
		t.Helper()
		if _, shelf := shelfOf("play"); len(shelf) != 2 || shelf["itunes"] || shelf["libyana"] {
			t.Fatalf("play under %s: %v", mode, shelf)
		}
		if status, body := orderFrom("play", "play-"+mode); status != http.StatusCreated {
			t.Fatalf("play under %s did not sell a gift card: %d %v", mode, status, body)
		}
	}
	playSells("web_only")
	listed := map[string]any{}
	for _, channel := range storeBuilds {
		catalog, shelf := shelfOf(channel)
		if !shelf["itunes"] || shelf["libyana"] {
			t.Fatalf("%s web only: %v", channel, shelf)
		}
		if status, _ := orderFrom(channel, channel+"-web-only"); status != http.StatusNotFound {
			t.Fatalf("%s sold a web-only gift card: %d", channel, status)
		}
		listed[channel] = catalog["version"]
	}

	if status, body := h.do(http.MethodPut, "/v1/customers/admin/shelf", "admin-token",
		map[string]any{"ios_gift_cards": "sell", "actor": "Omar"}); status != http.StatusOK ||
		body["shelf"].(map[string]any)["actor"] != "Omar" {
		t.Fatalf("sell: %d %v", status, body)
	}
	for _, channel := range storeBuilds {
		sold, shelf := shelfOf(channel)
		if shelf["itunes"] || sold["version"] == listed[channel] {
			t.Fatalf("%s sold: %v (version %v)", channel, shelf, sold["version"])
		}
		if status, body := orderFrom(channel, channel+"-sell"); status != http.StatusCreated {
			t.Fatalf("a gift card %s now sells: %d %v", channel, status, body)
		}
	}

	h.do(http.MethodPut, "/v1/customers/admin/shelf", "admin-token", map[string]any{"ios_gift_cards": "hidden"})
	for _, channel := range storeBuilds {
		if _, shelf := shelfOf(channel); len(shelf) != 1 || shelf["libyana"] {
			t.Fatalf("%s hidden: %v", channel, shelf)
		}
		if status, _ := orderFrom(channel, channel+"-hidden"); status != http.StatusNotFound {
			t.Fatalf("%s sold a hidden gift card: %d", channel, status)
		}
	}
	playSells("hidden")
	// Our own APK is no store build: it never follows the choice.
	if _, apk := h.do(http.MethodGet, "/v1/customers/catalog?channel=apk", "", nil); len(apk["brands"].([]any)) != 2 {
		t.Fatalf("apk: %v", apk)
	}
	if status, _ := h.do(http.MethodPut, "/v1/customers/admin/shelf", "admin-token",
		map[string]any{"ios_gift_cards": "everything"}); status != http.StatusBadRequest {
		t.Fatalf("unknown mode: %d", status)
	}
}
