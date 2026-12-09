package relay

import (
	"net/http"
	"sort"
	"strings"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/traits"
)

// Follow-up queues: customers a persona puts in front of the operator, to
// be handled by a person, never by an automatic push.
//
//   - burned: their latest paid order was refunded and no card came since:
//     a word of apology, maybe credit. Handled lasts until another refund.
//   - resellers: many recipients in a month; a look at whether they are a
//     shop (a business account, a price list), not a block.
//   - hesitant: they start orders and leave them unpaid; read beside their
//     payment errors, which often say why.
//
// The two read-only ones come back 30 days after being handled.

const (
	QueueBurned    = "burned"
	QueueResellers = "resellers"
	QueueHesitant  = "hesitant"
)

var customerQueues = []struct {
	key     string
	persona string
}{
	{QueueBurned, traits.Burned},
	{QueueResellers, traits.PossibleReseller},
	{QueueHesitant, traits.Hesitant},
}

const (
	queueRecheck = 30 * 24 * time.Hour
	queueMost    = 100
)

func knownQueue(key string) bool {
	for _, queue := range customerQueues {
		if queue.key == key {
			return true
		}
	}
	return false
}

// queueHandled is whether a mark takes a customer out of a queue now.
func queueHandled(queue string, mark control.CustomerQueueMark, profile *traits.Profile, now time.Time) bool {
	if mark.HandledAt.IsZero() {
		return false
	}
	if queue == QueueBurned {
		return profile.LastRefundAt == nil || mark.HandledAt.After(*profile.LastRefundAt)
	}
	return now.Sub(mark.HandledAt) < queueRecheck
}

// handleCustomerAdminQueues lists each queue's customers not handled
// (GET /v1/customers/admin/queues).
func (s HTTPServer) handleCustomerAdminQueues(w http.ResponseWriter, r *http.Request, store customerAdminStore) {
	engagement, ok := s.Store.(control.CustomerEngagementStore)
	insights, ok2 := s.Store.(control.CustomerInsightStore)
	if !ok || !ok2 {
		writeCustomerError(w, http.StatusServiceUnavailable, "customers_unconfigured", "this relay keeps no customers", nil)
		return
	}
	ctx := r.Context()
	segmentation, err := s.customerSegmentation(r, insights, false)
	if err != nil {
		s.customerInternalError(w, "customer segmentation failed", err)
		return
	}
	now := s.clock().Now()
	out := map[string]any{}
	for _, queue := range customerQueues {
		marks, err := engagement.CustomerQueueMarks(ctx, queue.key)
		if err != nil {
			s.customerInternalError(w, "queue marks failed", err)
			return
		}
		var profiles []*traits.Profile
		handled := 0
		for _, id := range segmentation.traits.holders(map[string]bool{queue.persona: true}) {
			profile := segmentation.traits.profiles[id]
			if queueHandled(queue.key, marks[id], profile, now) {
				handled++
				continue
			}
			profiles = append(profiles, profile)
		}
		sort.SliceStable(profiles, func(i, j int) bool { return queueOrder(queue.key, profiles[i], profiles[j]) })
		total := len(profiles)
		if len(profiles) > queueMost {
			profiles = profiles[:queueMost]
		}
		rows, err := s.queueRows(r, store, segmentation, queue.key, queue.persona, profiles, marks)
		if err != nil {
			s.customerInternalError(w, "queue customers failed", err)
			return
		}
		out[queue.key] = map[string]any{"total": total, "handled": handled, "customers": rows}
	}
	writeJSON(w, http.StatusOK, map[string]any{"queues": out})
}

// queueOrder puts the most pressing first: the latest refund, the most
// recipients, the most unpaid.
func queueOrder(queue string, a, b *traits.Profile) bool {
	switch queue {
	case QueueBurned:
		if a.LastRefundAt != nil && b.LastRefundAt != nil {
			return a.LastRefundAt.After(*b.LastRefundAt)
		}
		return a.LastRefundAt != nil
	case QueueResellers:
		return a.Recipients30 > b.Recipients30
	}
	ua, ub := 0.0, 0.0
	if a.Unpaid != nil {
		ua = a.Unpaid.Raw
	}
	if b.Unpaid != nil {
		ub = b.Unpaid.Raw
	}
	return ua > ub
}

func (s HTTPServer) queueRows(r *http.Request, store customerAdminStore, segmentation *customerSegmentation, queue, persona string, profiles []*traits.Profile, marks map[string]control.CustomerQueueMark) ([]map[string]any, error) {
	ctx := r.Context()
	ids := make([]string, 0, len(profiles))
	for _, profile := range profiles {
		ids = append(ids, profile.CustomerID)
	}
	summaries := map[string]control.CustomerSummary{}
	if len(ids) > 0 {
		list, _, err := store.ListCustomers(ctx, control.CustomerListFilter{Segment: "all", OnlyIDs: true, IDs: ids, Limit: len(ids)})
		if err != nil {
			return nil, err
		}
		for _, summary := range list {
			summaries[summary.ID] = summary
		}
	}
	rows := make([]map[string]any, 0, len(profiles))
	for _, profile := range profiles {
		summary, ok := summaries[profile.CustomerID]
		if !ok || summary.DeletedAt != nil {
			continue
		}
		row := map[string]any{
			"customer_id": profile.CustomerID, "phone": summary.Phone,
			"orders": profile.Orders, "last_order_at": summary.LastOrderAt, "credit": summary.Credit,
			"push_devices": summary.PushDevices, "refunds": profile.Refunds, "last_refund_at": profile.LastRefundAt,
			"recipients_30": profile.Recipients30, "recipients": profile.Recipients,
		}
		if place := segmentation.profiles[profile.CustomerID]; place != nil {
			row["segment"] = place.Segment
		}
		for _, held := range profile.Personas {
			if held.Key == persona {
				row["values"] = held.Values
			}
		}
		if mark, ok := marks[profile.CustomerID]; ok {
			row["last_handled"] = mark
		}
		if queue == QueueHesitant {
			row["unpaid"] = profile.Unpaid
			row["minutes_to_pay"] = profile.MinutesToPay
			row["methods"] = profile.Methods
			if errs, err := s.recentPaymentErrors(r, store, profile.CustomerID); err == nil {
				row["payment_errors"] = errs
			} else {
				s.logger().Warn("queue: payment errors unreadable", "customer_id", profile.CustomerID, "error", err)
			}
		}
		rows = append(rows, row)
	}
	return rows, nil
}

// recentPaymentErrors are the refusals Dafa recorded on a customer's
// latest orders, newest first.
func (s HTTPServer) recentPaymentErrors(r *http.Request, store customerAdminStore, customerID string) ([]map[string]any, error) {
	orders, err := store.ListCustomerOrders(r.Context(), control.CustomerOrderFilter{
		CustomerID: customerID, CreatedAfter: s.clock().Now().Add(-traits.Window), Limit: 30,
	})
	if err != nil {
		return nil, err
	}
	out := []map[string]any{}
	for _, order := range orders {
		if order.PaymentError == "" {
			continue
		}
		out = append(out, map[string]any{
			"order_id": order.ID, "method": order.Method, "error": order.PaymentError, "at": order.PaymentErrorAt,
		})
		if len(out) == 5 {
			break
		}
	}
	return out, nil
}

// handleCustomerAdminMarkQueue marks a customer handled in a queue
// (POST /v1/customers/admin/queues/{queue}/{customer}, {"note": ""}).
func (s HTTPServer) handleCustomerAdminMarkQueue(w http.ResponseWriter, r *http.Request, queue, customerID string) {
	engagement, ok := s.Store.(control.CustomerEngagementStore)
	if !ok {
		writeCustomerError(w, http.StatusServiceUnavailable, "customers_unconfigured", "this relay keeps no customers", nil)
		return
	}
	if !knownQueue(queue) {
		writeCustomerError(w, http.StatusNotFound, "queue_not_found", "no such queue", nil)
		return
	}
	var request struct {
		Note  string `json:"note"`
		Actor string `json:"actor"`
	}
	if !decodeCustomerBody(w, r, &request) {
		return
	}
	mark, err := engagement.MarkCustomerQueue(r.Context(), control.CustomerQueueMark{
		Queue: queue, CustomerID: strings.TrimSpace(customerID), Note: request.Note, Actor: adminActor(r, request.Actor),
	})
	if err != nil {
		s.customerInternalError(w, "queue mark failed", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"mark": mark})
}
