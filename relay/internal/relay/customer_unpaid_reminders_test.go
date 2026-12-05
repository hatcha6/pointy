package relay

import (
	"context"
	"net/http"
	"strings"
	"testing"
	"time"

	"pointy/relay/internal/control"
)

func TestAnUnpaidOrderIsRemindedOnceTheSameDay(t *testing.T) {
	h := newOrderHarness(t)
	pusher := &fakePusher{}
	h.server.CustomerPush = pusher
	// Real orders: test-mode ones are never reminded of.
	h.server.Wallet.TestMode = false
	ctx := context.Background()
	reminders := &CustomerUnpaidReminders{Server: h.server}
	sweep := func() { (&CustomerOrderReconciler{Server: h.server}).Round(ctx) }
	advance := func(d time.Duration) {
		h.clock.mu.Lock()
		h.clock.now = h.clock.now.Add(d)
		h.clock.mu.Unlock()
	}
	setClock := func(at time.Time) {
		h.clock.mu.Lock()
		h.clock.now = at
		h.clock.mu.Unlock()
	}
	sent := func() int {
		pusher.mu.Lock()
		defer pusher.mu.Unlock()
		return len(pusher.tokens)
	}
	// Access tokens last an hour: a phone used again later signs in again
	// (the session holding its push token stays).
	type signedIn struct {
		token string
		at    time.Time
	}
	tokens := map[string]signedIn{}
	tokenOf := func(phone string) string {
		t.Helper()
		h.clock.mu.Lock()
		now := h.clock.now
		h.clock.mu.Unlock()
		if held, ok := tokens[phone]; ok && now.Sub(held.at) < 50*time.Minute {
			return held.token
		}
		token := h.customer(phone)
		tokens[phone] = signedIn{token: token, at: now}
		return token
	}
	signIn := func(phone, pushToken string) string {
		t.Helper()
		token := tokenOf(phone)
		if pushToken != "" {
			if status, _ := h.do(http.MethodPut, "/v1/customers/me/push", token, map[string]any{"token": pushToken}); status != http.StatusNoContent {
				t.Fatalf("register: %d", status)
			}
		}
		return token
	}
	place := func(phone, key string) string {
		t.Helper()
		token := tokenOf(phone)
		_, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", key, 1))
		order := orderOf(t, body)
		if order["status"] != "awaiting_payment" {
			t.Fatalf("placed: %v", body)
		}
		return order["id"].(string)
	}
	ttl := h.server.Customers.orderTTL()

	// 12:00 in Libya. The order waits, is written off, and the phone hears
	// only once the write-off is half an hour old.
	signIn("0911111111", "phone-a")
	first := place("0911111111", "a-1")
	advance(ttl + time.Second)
	sweep()
	if order, _ := h.store.GetCustomerOrder(ctx, first); order.Status != control.CustomerOrderExpired {
		t.Fatalf("not written off: %+v", order)
	}
	if reminders.Round(ctx) != 0 || sent() != 0 {
		t.Fatal("reminded straight after the write-off")
	}
	advance(unpaidReminderAfter)
	if reminders.Round(ctx) != 1 || sent() != 1 {
		t.Fatalf("not reminded: %d", sent())
	}
	pusher.mu.Lock()
	last := pusher.last
	pusher.mu.Unlock()
	if last.Title != "طلبك لم يكتمل" || !strings.Contains(last.Body, "لم يكتمل دفع") ||
		last.Campaign != "unpaid:"+first || !strings.HasPrefix(last.Link, "https://cards.dftr.ly/brand/") {
		t.Fatalf("message: %+v", last)
	}
	for _, word := range []string{"موبي", "بطاقة", "طريقة"} {
		if strings.Contains(last.Body, word) {
			t.Fatalf("the reminder steers to a payment method: %q", last.Body)
		}
	}
	log, err := h.store.ListCustomerNotifications(ctx, control.CustomerNotificationFilter{})
	if err != nil || len(log) != 1 || log[0].SentBy != UnpaidReminderSender || log[0].Sent != 1 || log[0].CustomerID == "" {
		t.Fatalf("log: %+v %v", log, err)
	}
	if reminders.Round(ctx) != 0 || sent() != 1 {
		t.Fatal("reminded twice")
	}

	// The same customer leaves another order the same week: not again.
	place("0911111111", "a-2")
	advance(ttl + time.Second)
	sweep()
	advance(unpaidReminderAfter)
	if reminders.Round(ctx) != 0 || sent() != 1 {
		t.Fatal("reminded again within the week")
	}

	// A customer who placed another order since came back on their own.
	signIn("0922222222", "phone-b")
	place("0922222222", "b-1")
	advance(ttl + time.Second)
	sweep()
	again := place("0922222222", "b-2")
	if status, _ := h.do(http.MethodPost, "/v1/customers/orders/"+again+"/cancel", tokenOf("0922222222"), nil); status != http.StatusOK {
		t.Fatalf("cancel: %d", status)
	}
	advance(unpaidReminderAfter)
	if reminders.Round(ctx) != 0 || sent() != 1 {
		t.Fatal("reminded a customer who came back")
	}

	// An order the customer called off is theirs to call off, and a phone
	// that takes no notifications is never told.
	signIn("0933333333", "phone-c")
	called := place("0933333333", "c-1")
	if status, _ := h.do(http.MethodPost, "/v1/customers/orders/"+called+"/cancel", tokenOf("0933333333"), nil); status != http.StatusOK {
		t.Fatalf("cancel: %d", status)
	}
	signIn("0944444444", "")
	place("0944444444", "e-1")
	advance(ttl + time.Second)
	sweep()
	advance(unpaidReminderAfter)
	if reminders.Round(ctx) != 0 || sent() != 1 {
		t.Fatal("reminded a cancelled order or a phone without notifications")
	}

	// Written off late in the evening: nobody is woken; it goes the next
	// morning, still inside the day it is good for.
	setClock(time.Date(2026, 10, 7, 20, 30, 0, 0, time.UTC)) // 22:30 in Libya
	signIn("0955555555", "phone-d")
	place("0955555555", "d-1")
	advance(ttl + time.Second)
	sweep()
	advance(unpaidReminderAfter)
	if reminders.Round(ctx) != 0 || sent() != 1 {
		t.Fatal("reminded at night")
	}
	setClock(time.Date(2026, 10, 8, 8, 30, 0, 0, time.UTC)) // 10:30 in Libya
	if reminders.Round(ctx) != 1 || sent() != 2 {
		t.Fatalf("not reminded in the morning: %d", sent())
	}

	// A day later it is no longer worth saying.
	signIn("0966666666", "phone-e")
	place("0966666666", "f-1")
	advance(ttl + time.Second)
	sweep()
	advance(unpaidReminderWithin + time.Hour)
	if reminders.Round(ctx) != 0 || sent() != 2 {
		t.Fatal("reminded of a stale order")
	}
}

func TestTheUnpaidReminderLinksToTheCard(t *testing.T) {
	cases := []struct {
		brand, item, want string
	}{
		{"libyana", "libyana-10", "https://cards.dftr.ly/brand/libyana?item=libyana-10"},
		{"esim:TR", "esim:ea.CKH265", "https://cards.dftr.ly/esim"},
		{"bundle:weekly", "tier-1", "https://cards.dftr.ly/"},
		{"", "", "https://cards.dftr.ly/"},
	}
	for _, c := range cases {
		if got := unpaidReminderLink(control.CustomerOrder{BrandKey: c.brand, ItemKey: c.item}); got != c.want {
			t.Errorf("%s: %s, want %s", c.brand, got, c.want)
		}
	}
	if message := unpaidReminderMessage(control.CustomerOrder{ID: "o", ItemName: "ليبيانا · 5 دينار"}); message.Body != "لم يكتمل دفع «ليبيانا · 5 دينار»، وما زال بإمكانك إكماله متى شئت." {
		t.Fatalf("body: %q", message.Body)
	}
}

func TestOnlyRealWrittenOffOrdersAreReminded(t *testing.T) {
	now := time.Date(2026, 12, 4, 10, 0, 0, 0, time.UTC)
	ended := now.Add(-time.Hour)
	base := control.CustomerOrder{Status: control.CustomerOrderExpired, CompletedAt: &ended}
	if !unpaidReminderDue(base, now) {
		t.Fatal("a real written-off order is due")
	}
	for name, order := range map[string]control.CustomerOrder{
		"test":      {Status: base.Status, CompletedAt: &ended, TestMode: true},
		"review":    {Status: base.Status, CompletedAt: &ended, Review: true},
		"late paid": {Status: base.Status, CompletedAt: &ended, LatePaid: true},
		"cancelled": {Status: control.CustomerOrderCancelled, CompletedAt: &ended},
		"failed":    {Status: control.CustomerOrderFailed, CompletedAt: &ended},
	} {
		if unpaidReminderDue(order, now) {
			t.Errorf("%s order is due", name)
		}
	}
}
