package relay

import (
	"context"
	"fmt"
	"log/slog"
	"net/url"
	"strings"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/fcm"
)

// Unpaid-order reminders: a customer whose order was written off because its
// payment never came hears about it once, the same day, so the card they
// wanted is a tap away. Most such orders are a bank-card page left after a few
// seconds (December 2026: about 77 of 88 bank-card orders), and the customer
// never comes back to try again.
//
// The reminder only names what was left; it never steers to a payment method
// (owner's call). It is sent:
//   - for an order written off (expired), never one the customer cancelled;
//   - from unpaidReminderAfter after the write-off, up to unpaidReminderWithin;
//   - only in the day in Libya (the offer notices' hours);
//   - only when the customer placed no order since, so a customer who came
//     back on their own is left alone;
//   - at most once per customer every unpaidReminderEvery, whichever node
//     claims it first (an alert mark), and recorded in the notification log.

const (
	unpaidReminderAfter  = 30 * time.Minute
	unpaidReminderWithin = 24 * time.Hour
	unpaidReminderEvery  = 7 * 24 * time.Hour
	unpaidReminderBatch  = 500
	// unpaidReminderMark prefixes the per-customer alert mark.
	unpaidReminderMark = "unpaid-reminder:"
	// UnpaidReminderSender is the notification log's sent_by.
	UnpaidReminderSender = "unpaid-reminders"
)

// unpaidReminderDue reports whether order, on its own, is one to remind of at
// now: written off by the sweep, a real customer's, and in the window.
func unpaidReminderDue(order control.CustomerOrder, now time.Time) bool {
	if order.Status != control.CustomerOrderExpired || order.Review || order.TestMode || order.LatePaid {
		return false
	}
	if order.CompletedAt == nil {
		return false
	}
	since := now.Sub(*order.CompletedAt)
	return since >= unpaidReminderAfter && since < unpaidReminderWithin
}

// unpaidReminderMessage is what the customer's phone says about order.
func unpaidReminderMessage(order control.CustomerOrder) fcm.Message {
	return unpaidReminderMessageIn("ar", order, order.ItemName)
}

// unpaidReminderMessageIn is unpaidReminderMessage in lang, the order called name.
func unpaidReminderMessageIn(lang string, order control.CustomerOrder, name string) fcm.Message {
	name = strings.TrimSpace(name)
	body := inLanguage(lang, "لم يكتمل دفع طلبك، وما زال بإمكانك إكماله متى شئت.",
		"Your order was not paid yet. You can finish it whenever you like.",
		"Le paiement de votre commande n’a pas abouti. Vous pouvez le terminer quand vous voulez.")
	if name != "" {
		body = inLanguage(lang, fmt.Sprintf("لم يكتمل دفع «%s»، وما زال بإمكانك إكماله متى شئت.", name),
			fmt.Sprintf("Payment for “%s” was not finished. You can complete it whenever you like.", name),
			fmt.Sprintf("Le paiement de « %s » n’a pas abouti. Vous pouvez le terminer quand vous voulez.", name))
	}
	return fcm.Message{
		Title:    inLanguage(lang, "طلبك لم يكتمل", "Your order is not complete", "Votre commande n’est pas terminée"),
		Body:     body,
		Link:     unpaidReminderLink(order),
		Campaign: "unpaid:" + order.ID,
	}
}

// unpaidReminderLink opens the card the order was for: its brand's page on
// that card, the eSIM shelf for a plan, the shelf for a bundle.
func unpaidReminderLink(order control.CustomerOrder) string {
	const origin = "https://cards.dftr.ly"
	brand := strings.TrimSpace(order.BrandKey)
	switch {
	case strings.HasPrefix(brand, "esim:"):
		return origin + "/esim"
	case brand == "" || strings.Contains(brand, ":"):
		return origin + "/"
	}
	link := origin + "/brand/" + url.PathEscape(brand)
	if item := strings.TrimSpace(order.ItemKey); item != "" {
		link += "?" + url.Values{"item": {item}}.Encode()
	}
	return link
}

// CustomerUnpaidReminders sends the unpaid-order reminders that come due.
type CustomerUnpaidReminders struct {
	Server   HTTPServer
	Interval time.Duration
	Logger   *slog.Logger
}

// Run sends on every interval until ctx ends.
func (r *CustomerUnpaidReminders) Run(ctx context.Context) {
	interval := r.Interval
	if interval <= 0 {
		interval = 5 * time.Minute
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		r.Round(ctx)
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// Round sends what is due now and says how many reminders went.
func (r *CustomerUnpaidReminders) Round(ctx context.Context) int {
	logger := r.Logger
	if logger == nil {
		logger = slog.Default()
	}
	s := r.Server
	orders, ok := s.Store.(control.CustomerOrderStore)
	insights, ok2 := s.Store.(control.CustomerInsightStore)
	marks, ok3 := s.Store.(control.AlertStore)
	admin, ok4 := s.Store.(customerAdminStore)
	now := s.clock().Now().UTC()
	if !ok || !ok2 || !ok3 || !ok4 || s.CustomerPush == nil || !offerNoticeHours(now) {
		return 0
	}
	list, err := orders.ListCustomerOrders(ctx, control.CustomerOrderFilter{
		Status:       control.CustomerOrderExpired,
		CreatedAfter: now.Add(-unpaidReminderWithin - s.Customers.orderTTL()),
		Limit:        unpaidReminderBatch,
	})
	if err != nil {
		logger.Warn("unpaid reminders: orders unreadable", "error", err)
		return 0
	}
	// The newest written-off order of each customer: several in a row are
	// one attempt, retried.
	candidates := []control.CustomerOrder{}
	seen := map[string]bool{}
	for _, order := range list {
		if seen[order.CustomerID] {
			continue
		}
		seen[order.CustomerID] = true
		if unpaidReminderDue(order, now) {
			candidates = append(candidates, order)
		}
	}
	if len(candidates) == 0 {
		return 0
	}
	facts, err := insights.CustomerFacts(ctx)
	if err != nil {
		logger.Warn("unpaid reminders: customers unreadable", "error", err)
		return 0
	}
	reachable := map[string]bool{}
	for _, fact := range facts {
		if fact.DeletedAt == nil && fact.BlockedAt == nil && fact.PushDevices > 0 {
			reachable[fact.ID] = true
		}
	}
	sent := 0
	for _, order := range candidates {
		if ctx.Err() != nil {
			break
		}
		if !reachable[order.CustomerID] {
			continue
		}
		cameBack, err := customerOrderedSince(ctx, orders, order)
		if err != nil {
			logger.Warn("unpaid reminders: the customer's orders unreadable", "order_id", order.ID, "error", err)
			continue
		}
		if cameBack {
			continue
		}
		won, err := marks.ClaimAlert(ctx, unpaidReminderMark+order.CustomerID, unpaidReminderEvery)
		if err != nil {
			logger.Warn("unpaid reminders: claim failed", "order_id", order.ID, "error", err)
			continue
		}
		if !won {
			continue
		}
		message := unpaidReminderMessage(order)
		record := control.CustomerNotification{
			Audience: "customer", CustomerID: order.CustomerID, Title: message.Title, Body: message.Body,
			Link: message.Link, Campaign: message.Campaign, SentBy: UnpaidReminderSender,
		}
		texts := func(lang string) fcm.Message {
			return unpaidReminderMessageIn(lang, order, s.orderNamesIn(ctx, lang).name(order))
		}
		if _, err := s.pushToCustomers(ctx, admin, []string{order.CustomerID}, texts, &record, pushUnpaid); err != nil {
			record.Error = err.Error()
		}
		if _, err := admin.RecordCustomerNotification(ctx, record); err != nil {
			logger.Warn("unpaid reminders: recording failed", "order_id", order.ID, "error", err)
		}
		logger.Info("unpaid order reminder sent", "order_id", order.ID, "devices", record.Devices,
			"sent", record.Sent, "failed", record.Failed)
		if record.Sent > 0 {
			sent++
		}
	}
	return sent
}

// customerOrderedSince reports whether the customer placed any order after
// order: they came back on their own.
func customerOrderedSince(ctx context.Context, orders control.CustomerOrderStore, order control.CustomerOrder) (bool, error) {
	later, err := orders.ListCustomerOrders(ctx, control.CustomerOrderFilter{
		CustomerID: order.CustomerID, CreatedAfter: order.CreatedAt, Limit: 10,
	})
	if err != nil {
		return false, err
	}
	for _, other := range later {
		if other.ID != order.ID && !other.CreatedAt.Before(order.CreatedAt) {
			return true, nil
		}
	}
	return false, nil
}
