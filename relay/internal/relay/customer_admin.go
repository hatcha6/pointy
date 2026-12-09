package relay

import (
	"context"
	"errors"
	"net/http"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/fcm"
	"pointy/relay/internal/traits"
)

// The operator console's view of «دفتر كروت» (admin token): who the customers
// are and what they bought, their credit, their devices; stopping an
// account, adjusting its credit, and the notifications sent to them.
//
//	GET    /v1/customers/admin/summary
//	GET    /v1/customers/admin/customers?q=&segment=&rfm=&persona=&limit=&offset=
//	GET    /v1/customers/admin/customers/{id}
//	POST   /v1/customers/admin/customers/{id}/credit    {amount, note, key}
//	POST   /v1/customers/admin/customers/{id}/block     {blocked, reason}
//	POST   /v1/customers/admin/customers/{id}/sign-out
//	DELETE /v1/customers/admin/customers/{id}/sessions/{session}
//	DELETE /v1/customers/admin/customers/{id}
//	GET    /v1/customers/admin/orders?status=&channel=&q=&customer=&limit=
//	GET    /v1/customers/admin/orders/{id}                (with its reports)
//	POST   /v1/customers/admin/orders/payment-errors?days= (read refusals back from Dafa)
//	GET    /v1/customers/admin/reports?status=&limit=     (customer_order_reports.go)
//	POST   /v1/customers/admin/reports/{id}/resolve       {reply}
//	GET    /v1/customers/admin/notifications?customer=&limit=
//	POST   /v1/customers/admin/notifications            {audience, customer_id, title, body, link, campaign}
//	GET    /v1/customers/admin/shelf
//	PUT    /v1/customers/admin/shelf                    {ios_gift_cards}
//	GET    /v1/customers/admin/esim-promos              (esim_promos.go)
//	PUT    /v1/customers/admin/esim-promos              {promos}
//	GET    /v1/customers/admin/bundles                  (customer_bundles.go)
//	POST   /v1/customers/admin/bundles/evaluate         {bundle}
//	PUT    /v1/customers/admin/bundles/{key}            {bundle}
//	DELETE /v1/customers/admin/bundles/{key}
//	GET    /v1/customers/admin/campaigns                (customer_campaigns.go)
//	POST   /v1/customers/admin/campaigns                {code, name, kind, note, landing}
//	PATCH  /v1/customers/admin/campaigns/{id}           {name, note, landing, active}

// CustomerPusher sends a notification to a topic or to one device (fcm).
type CustomerPusher interface {
	SendTopic(ctx context.Context, topic string, message fcm.Message) error
	SendToken(ctx context.Context, token string, message fcm.Message) error
}

// customerPushAudiences are the topics every phone of a build joins.
var customerPushAudiences = map[string]bool{"all": true, "ios": true, "play": true, "apk": true}

const customerAdminPrefix = "/v1/customers/admin/"

type customerAdminStore interface {
	control.CustomerStore
	control.CustomerOrderStore
	control.CustomerAdminStore
}

func (s HTTPServer) handleCustomerAdminRoutes(w http.ResponseWriter, r *http.Request) {
	store, ok := s.Store.(customerAdminStore)
	if !ok {
		writeCustomerError(w, http.StatusServiceUnavailable, "customers_unconfigured", "this relay keeps no customers", nil)
		return
	}
	route := strings.TrimPrefix(strings.TrimSuffix(r.URL.Path, "/"), customerAdminPrefix)
	parts := strings.Split(route, "/")
	switch {
	case route == "summary" && r.Method == http.MethodGet:
		s.handleCustomerAdminSummary(w, r, store)
	case route == "customers" && r.Method == http.MethodGet:
		s.handleCustomerAdminList(w, r, store)
	case len(parts) == 2 && parts[0] == "customers" && r.Method == http.MethodGet:
		s.handleCustomerAdminDetail(w, r, store, parts[1])
	case len(parts) == 2 && parts[0] == "customers" && r.Method == http.MethodDelete:
		s.handleCustomerAdminDelete(w, r, store, parts[1])
	case len(parts) == 3 && parts[0] == "customers" && parts[2] == "credit" && r.Method == http.MethodPost:
		s.handleCustomerAdminCredit(w, r, store, parts[1])
	case len(parts) == 3 && parts[0] == "customers" && parts[2] == "block" && r.Method == http.MethodPost:
		s.handleCustomerAdminBlock(w, r, store, parts[1])
	case len(parts) == 3 && parts[0] == "customers" && parts[2] == "sign-out" && r.Method == http.MethodPost:
		s.handleCustomerAdminSignOut(w, r, store, parts[1], "")
	case len(parts) == 4 && parts[0] == "customers" && parts[2] == "sessions" && r.Method == http.MethodDelete:
		s.handleCustomerAdminSignOut(w, r, store, parts[1], parts[3])
	case route == "orders" && r.Method == http.MethodGet:
		s.handleCustomerAdminOrders(w, r, store)
	case route == "orders/payment-errors" && r.Method == http.MethodPost:
		s.handleCustomerAdminPaymentErrors(w, r, store)
	case len(parts) == 2 && parts[0] == "orders" && r.Method == http.MethodGet:
		s.handleCustomerAdminOrder(w, r, store, parts[1])
	case route == "reports" && r.Method == http.MethodGet:
		s.handleCustomerAdminReports(w, r, store)
	case len(parts) == 3 && parts[0] == "reports" && parts[2] == "resolve" && r.Method == http.MethodPost:
		s.handleCustomerAdminResolveReport(w, r, store, parts[1])
	case route == "notifications" && r.Method == http.MethodGet:
		s.handleCustomerAdminNotifications(w, r, store)
	case route == "shelf" && r.Method == http.MethodGet:
		s.handleCustomerAdminShelf(w, r)
		return
	case route == "shelf" && r.Method == http.MethodPut:
		s.handleCustomerAdminSetShelf(w, r)
		return
	case route == "translations" && r.Method == http.MethodGet:
		s.writeCatalogTranslations(w, r)
		return
	case route == "translations" && r.Method == http.MethodPut:
		s.handleCustomerAdminSetTranslations(w, r)
		return
	case route == "esim-promos" && r.Method == http.MethodGet:
		s.handleCustomerAdminESIMPromos(w, r)
		return
	case route == "esim-promos" && r.Method == http.MethodPut:
		s.handleCustomerAdminSetESIMPromos(w, r)
		return
	case route == "bundles" && r.Method == http.MethodGet:
		s.handleCustomerAdminBundles(w, r)
	case route == "bundles/evaluate" && r.Method == http.MethodPost:
		s.handleCustomerAdminEvaluateBundle(w, r)
	case len(parts) == 2 && parts[0] == "bundles" && r.Method == http.MethodPut:
		s.handleCustomerAdminSaveBundle(w, r, parts[1])
	case len(parts) == 2 && parts[0] == "bundles" && r.Method == http.MethodDelete:
		s.handleCustomerAdminDeleteBundle(w, r, parts[1])
	case route == "notifications" && r.Method == http.MethodPost:
		s.handleCustomerAdminNotify(w, r, store)
	case route == "segments" && r.Method == http.MethodGet:
		s.handleCustomerAdminSegments(w, r)
	case route == "traits" && r.Method == http.MethodGet:
		s.handleCustomerAdminTraits(w, r)
	case route == "audience" && r.Method == http.MethodPost:
		s.handleCustomerAdminAudience(w, r)
	case route == "queues" && r.Method == http.MethodGet:
		s.handleCustomerAdminQueues(w, r, store)
	case len(parts) == 3 && parts[0] == "queues" && r.Method == http.MethodPost:
		s.handleCustomerAdminMarkQueue(w, r, parts[1], parts[2])
	case route == "nudges" && r.Method == http.MethodGet:
		s.handleCustomerAdminNudges(w, r)
	case len(parts) == 2 && parts[0] == "nudges" && r.Method == http.MethodPut:
		s.handleCustomerAdminSetNudge(w, r, parts[1])
	case route == "offers" && r.Method == http.MethodGet:
		s.handleCustomerAdminOffers(w, r)
	case route == "offers" && r.Method == http.MethodPost:
		s.handleCustomerAdminCreateOffer(w, r, store)
	case len(parts) == 2 && parts[0] == "offers" && r.Method == http.MethodPatch:
		s.handleCustomerAdminUpdateOffer(w, r, parts[1])
	case route == "campaigns" && r.Method == http.MethodGet:
		s.handleCustomerAdminCampaigns(w, r)
	case route == "campaigns" && r.Method == http.MethodPost:
		s.handleCustomerAdminCreateCampaign(w, r)
	case len(parts) == 2 && parts[0] == "campaigns" && r.Method == http.MethodPatch:
		s.handleCustomerAdminUpdateCampaign(w, r, parts[1])
	default:
		writeNotFound(w)
	}
}

func queryInt(values url.Values, key string, fallback, most int) int {
	value, err := strconv.Atoi(values.Get(key))
	if err != nil || value <= 0 {
		return fallback
	}
	return min(value, most)
}

func (s HTTPServer) handleCustomerAdminSummary(w http.ResponseWriter, r *http.Request, store customerAdminStore) {
	stats, err := store.CustomerStats(r.Context())
	if err != nil {
		s.customerInternalError(w, "customer stats failed", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"stats": stats, "push_configured": s.CustomerPush != nil})
}

func (s HTTPServer) handleCustomerAdminList(w http.ResponseWriter, r *http.Request, store customerAdminStore) {
	query := r.URL.Query()
	filter := control.CustomerListFilter{
		Query:   query.Get("q"),
		Segment: query.Get("segment"),
		Limit:   queryInt(query, "limit", 100, 500),
		Offset:  queryInt(query, "offset", 0, 1_000_000),
	}
	segmentation, ok, err := s.customerSegmentFilter(r, &filter)
	if err != nil {
		s.customerInternalError(w, "customer segmentation failed", err)
		return
	}
	if !ok {
		writeCustomerError(w, http.StatusBadRequest, "invalid_segments", "rfm names unknown segments", nil)
		return
	}
	if raw := strings.TrimSpace(query.Get("persona")); raw != "" {
		keys, valid := requestedPersonas(raw)
		if !valid {
			writeCustomerError(w, http.StatusBadRequest, "invalid_personas", "persona names unknown personas", nil)
			return
		}
		if segmentation == nil || segmentation.traits == nil {
			writeCustomerError(w, http.StatusServiceUnavailable, "traits_unconfigured", "this relay keeps no checkouts", nil)
			return
		}
		holders := segmentation.traits.holders(keys)
		if filter.OnlyIDs {
			// Both ?rfm= and ?persona=: customers in both.
			holding := map[string]bool{}
			for _, id := range holders {
				holding[id] = true
			}
			kept := []string{}
			for _, id := range filter.IDs {
				if holding[id] {
					kept = append(kept, id)
				}
			}
			holders = kept
		}
		filter.OnlyIDs, filter.IDs = true, holders
	}
	list, total, err := store.ListCustomers(r.Context(), filter)
	if err != nil {
		s.customerInternalError(w, "customer list failed", err)
		return
	}
	rows := make([]customerListRow, 0, len(list))
	for _, summary := range list {
		row := customerListRow{CustomerSummary: summary}
		if segmentation != nil {
			if profile := segmentation.profiles[summary.ID]; profile != nil {
				row.RFM = profile.Segment
			}
			if segmentation.traits != nil {
				if profile := segmentation.traits.profiles[summary.ID]; profile != nil {
					row.Personas = personaKeys(profile)
				}
			}
		}
		rows = append(rows, row)
	}
	writeJSON(w, http.StatusOK, map[string]any{"customers": rows, "total": total})
}

// customerListRow is a customer with their segment ("" for one in none: a
// deleted or blocked account).
type customerListRow struct {
	control.CustomerSummary
	RFM string `json:"rfm,omitempty"`
	// Personas are the behavioral personas they hold (customer_traits.go).
	Personas []string `json:"personas,omitempty"`
}

// customerAdminSessionView is a device as the console shows it: never its
// token hashes, only whether it can be sent a notification.
func customerAdminSessionView(session control.CustomerSession) map[string]any {
	return map[string]any{
		"id":           session.ID,
		"device_name":  session.DeviceName,
		"platform":     session.Platform,
		"created_at":   session.CreatedAt,
		"last_seen_at": session.LastSeenAt,
		"expires_at":   session.ExpiresAt,
		"push":         session.PushToken != "",
	}
}

func (s HTTPServer) handleCustomerAdminDetail(w http.ResponseWriter, r *http.Request, store customerAdminStore, id string) {
	ctx := r.Context()
	summary, err := store.CustomerSummaryByID(ctx, id)
	if errors.Is(err, control.ErrCustomerNotFound) {
		writeCustomerError(w, http.StatusNotFound, "customer_not_found", "no such customer", nil)
		return
	}
	if err != nil {
		s.customerInternalError(w, "customer read failed", err)
		return
	}
	sessions, err := store.CustomerSessions(ctx, id)
	if err != nil {
		s.customerInternalError(w, "customer sessions failed", err)
		return
	}
	devices := make([]map[string]any, 0, len(sessions))
	for _, session := range sessions {
		devices = append(devices, customerAdminSessionView(session))
	}
	balance, entries, err := store.CustomerCredit(ctx, id, 100)
	if err != nil {
		s.customerInternalError(w, "customer credit failed", err)
		return
	}
	orders, err := store.ListCustomerOrders(ctx, control.CustomerOrderFilter{CustomerID: id, Limit: 200})
	if err != nil {
		s.customerInternalError(w, "customer orders failed", err)
		return
	}
	notifications, err := store.ListCustomerNotifications(ctx, control.CustomerNotificationFilter{CustomerID: id, Limit: 50})
	if err != nil {
		s.customerInternalError(w, "customer notifications failed", err)
		return
	}
	var attribution *control.CustomerAttribution
	if campaigns, ok := s.Store.(control.CustomerCampaignStore); ok {
		found, err := campaigns.CustomerAttribution(ctx, id)
		if err != nil {
			s.customerInternalError(w, "customer attribution failed", err)
			return
		}
		attribution = &found
	}
	// Their segment, and the rhythm it is read from.
	var segment map[string]any
	var profileTraits *traits.Profile
	var forYou []traits.Pick
	if insights, ok := s.Store.(control.CustomerInsightStore); ok {
		if segmentation, err := s.customerSegmentation(r, insights, false); err == nil {
			if profile := segmentation.profiles[id]; profile != nil {
				segment = map[string]any{
					"key": profile.Segment, "orders": profile.Orders, "recent_orders": profile.RecentOrders,
					"revenue": money(profile.Revenue), "recent_revenue": money(profile.RecentRevenue),
					"cycle_days": profile.Cycle.Hours() / 24, "due_ratio": profile.DueRatio,
					"high_value": profile.HighValue, "last_order_at": profile.LastOrderAt,
				}
			}
			if t := segmentation.traits; t != nil {
				profileTraits = t.profiles[id]
				forYou = t.recommender.For(id, 8, nil)
			}
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"pushes":        s.customerPushesView(ctx, id),
		"customer":      summary,
		"segment":       segment,
		"traits":        profileTraits,
		"for_you":       forYou,
		"attribution":   attribution,
		"sessions":      devices,
		"credit":        map[string]any{"balance": balance, "entries": entries},
		"orders":        s.orderViews(r, store, orders),
		"notifications": notifications,
	})
}

func (s HTTPServer) handleCustomerAdminDelete(w http.ResponseWriter, r *http.Request, store customerAdminStore, id string) {
	err := store.DeleteCustomer(r.Context(), id)
	if errors.Is(err, control.ErrCustomerNotFound) {
		writeCustomerError(w, http.StatusNotFound, "customer_not_found", "no such customer", nil)
		return
	}
	if err != nil {
		s.customerInternalError(w, "customer delete failed", err)
		return
	}
	s.forgetCustomerReports(r.Context(), id)
	s.logger().Info("operator deleted a customer account", "customer_id", id, "actor", adminActor(r, ""))
	w.WriteHeader(http.StatusNoContent)
}

func (s HTTPServer) handleCustomerAdminCredit(w http.ResponseWriter, r *http.Request, store customerAdminStore, id string) {
	var request struct {
		Amount string `json:"amount"`
		Note   string `json:"note"`
		Key    string `json:"key"`
		Actor  string `json:"actor"` // the console names its operator in every write
	}
	if !decodeCustomerBody(w, r, &request) {
		return
	}
	entry, balance, created, err := store.AdjustCustomerCredit(r.Context(), control.CustomerCreditChange{
		CustomerID: id, Amount: request.Amount, Note: request.Note, Actor: adminActor(r, request.Actor), Reference: request.Key,
	})
	switch {
	case errors.Is(err, control.ErrCustomerNotFound):
		writeCustomerError(w, http.StatusNotFound, "customer_not_found", "no such customer", nil)
	case errors.Is(err, control.ErrCustomerCreditInvalid):
		writeCustomerError(w, http.StatusBadRequest, "invalid_adjustment",
			"an adjustment needs a non-zero amount (at most three decimals), a note and a key", nil)
	case errors.Is(err, control.ErrCustomerCreditInsufficient):
		writeCustomerError(w, http.StatusConflict, "insufficient_credit", "the customer's credit cannot go below zero", nil)
	case err != nil:
		s.customerInternalError(w, "customer credit adjustment failed", err)
	default:
		if created {
			s.logger().Info("operator adjusted a customer's credit",
				"customer_id", id, "amount", entry.Amount, "actor", entry.Actor)
		}
		writeJSON(w, http.StatusOK, map[string]any{"entry": entry, "balance": balance, "created": created})
	}
}

func (s HTTPServer) handleCustomerAdminBlock(w http.ResponseWriter, r *http.Request, store customerAdminStore, id string) {
	var request struct {
		Blocked bool   `json:"blocked"`
		Reason  string `json:"reason"`
		Actor   string `json:"actor"`
	}
	if !decodeCustomerBody(w, r, &request) {
		return
	}
	if request.Blocked && strings.TrimSpace(request.Reason) == "" {
		writeCustomerError(w, http.StatusBadRequest, "reason_required", "say why the account is stopped", nil)
		return
	}
	customer, err := store.SetCustomerBlocked(r.Context(), id, request.Blocked, request.Reason)
	if errors.Is(err, control.ErrCustomerNotFound) {
		writeCustomerError(w, http.StatusNotFound, "customer_not_found", "no such customer", nil)
		return
	}
	if err != nil {
		s.customerInternalError(w, "customer block failed", err)
		return
	}
	s.logger().Info("operator changed a customer's access",
		"customer_id", id, "blocked", request.Blocked, "actor", adminActor(r, request.Actor))
	writeJSON(w, http.StatusOK, map[string]any{"customer": customer})
}

func (s HTTPServer) handleCustomerAdminSignOut(w http.ResponseWriter, r *http.Request, store customerAdminStore, id, sessionID string) {
	if sessionID != "" {
		deleted, err := store.DeleteCustomerSession(r.Context(), id, sessionID)
		if err != nil {
			s.customerInternalError(w, "customer sign-out failed", err)
			return
		}
		if !deleted {
			writeCustomerError(w, http.StatusNotFound, "session_not_found", "no such session", nil)
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"signed_out": 1})
		return
	}
	count, err := store.DeleteCustomerSessions(r.Context(), id)
	if err != nil {
		s.customerInternalError(w, "customer sign-out failed", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"signed_out": count})
}

// customerOrderAdminView is an order with its customer's phone and what it
// made the company (sale_profit.go).
type customerOrderAdminView struct {
	control.CustomerOrder
	CustomerPhone string `json:"customer_phone,omitempty"`
	saleProfit
}

// withPhones names each order's customer, reading each customer once.
func withPhones(ctx context.Context, store customerAdminStore, orders []control.CustomerOrder) []customerOrderAdminView {
	phones := map[string]string{}
	views := make([]customerOrderAdminView, 0, len(orders))
	for _, order := range orders {
		phone, known := phones[order.CustomerID]
		if !known {
			if customer, err := store.GetCustomer(ctx, order.CustomerID); err == nil {
				phone = customer.Phone
			}
			phones[order.CustomerID] = phone
		}
		views = append(views, customerOrderAdminView{CustomerOrder: order, CustomerPhone: phone})
	}
	return views
}

// orderViews is withPhones, and each delivered order priced from the purchase
// that supplied it.
func (s HTTPServer) orderViews(r *http.Request, store customerAdminStore, orders []control.CustomerOrder) []customerOrderAdminView {
	views := withPhones(r.Context(), store, orders)
	voucherStore, ok := s.voucherStore()
	if !ok {
		return views
	}
	purchases := orderPurchases(r.Context(), voucherStore, orders)
	if len(purchases) == 0 {
		return views
	}
	list := make([]control.VoucherPurchase, 0, len(purchases))
	for _, purchase := range purchases {
		list = append(list, purchase)
	}
	rates, _ := s.financeRatesFor(r, earliestPurchase(list, s.clock().Now()))
	for i := range views {
		views[i].saleProfit = orderProfit(views[i].CustomerOrder, purchases, rates)
	}
	return views
}

func (s HTTPServer) handleCustomerAdminOrders(w http.ResponseWriter, r *http.Request, store customerAdminStore) {
	query := r.URL.Query()
	orders, err := store.ListCustomerOrders(r.Context(), control.CustomerOrderFilter{
		CustomerID: query.Get("customer"),
		Status:     query.Get("status"),
		Channel:    query.Get("channel"),
		Query:      query.Get("q"),
		Limit:      queryInt(query, "limit", 200, 1000),
	})
	if err != nil {
		s.customerInternalError(w, "customer orders failed", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"orders": s.orderViews(r, store, orders)})
}

// handleCustomerAdminPaymentErrors reads back from Dafa the payments of the
// orders that never got paid in the last `days` (default 30, at most 90) and
// records each one's latest refusal (noteCustomerPaymentError). It only
// reads: a payment found paid is left to the sweep, which settles it as
// always. Answers how many were read and the refusals found.
func (s HTTPServer) handleCustomerAdminPaymentErrors(w http.ResponseWriter, r *http.Request, store customerAdminStore) {
	days := queryInt(r.URL.Query(), "days", 30, 90)
	ctx := context.WithoutCancel(r.Context())
	orders, err := store.ListCustomerOrders(ctx, control.CustomerOrderFilter{
		CreatedAfter: s.clock().Now().Add(-time.Duration(days) * 24 * time.Hour),
		Limit:        1000,
	})
	if err != nil {
		s.customerInternalError(w, "customer orders failed", err)
		return
	}
	type refusal struct {
		OrderID string `json:"order_id"`
		Method  string `json:"method"`
		Channel string `json:"channel"`
		Status  string `json:"status"`
		Refusal string `json:"refusal"`
	}
	read, failed := 0, 0
	refusals := []refusal{}
	for _, order := range orders {
		if order.PaymentID == "" || order.Review || order.LatePaid || order.PaidAt != nil {
			continue
		}
		switch order.Status {
		case control.CustomerOrderAwaitingPayment, control.CustomerOrderExpired,
			control.CustomerOrderCancelled, control.CustomerOrderFailed:
		default:
			continue
		}
		callCtx, cancel := context.WithTimeout(ctx, s.Wallet.requestTimeout())
		payment, err := s.Wallet.dafaClient().Payment(callCtx, order.PaymentID)
		cancel()
		if err != nil || payment.ID != order.PaymentID {
			failed++
			continue
		}
		read++
		noted := s.noteCustomerPaymentError(ctx, store, order, payment, "operator_backfill")
		if noted.PaymentError != "" {
			refusals = append(refusals, refusal{
				OrderID: order.ID, Method: order.Method, Channel: order.Channel,
				Status: order.Status, Refusal: noted.PaymentError,
			})
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"days": days, "read": read, "failed": failed, "refusals": refusals,
	})
}

func (s HTTPServer) handleCustomerAdminOrder(w http.ResponseWriter, r *http.Request, store customerAdminStore, id string) {
	order, err := store.GetCustomerOrder(r.Context(), id)
	if errors.Is(err, control.ErrCustomerOrderNotFound) {
		writeCustomerError(w, http.StatusNotFound, "order_not_found", "no such order", nil)
		return
	}
	if err != nil {
		s.customerInternalError(w, "customer order read failed", err)
		return
	}
	payload := map[string]any{"order": s.orderViews(r, store, []control.CustomerOrder{order})[0]}
	if reports, ok := s.Store.(control.CustomerOrderReportStore); ok {
		if list, err := reports.CustomerOrderReports(r.Context(), order.ID); err == nil {
			payload["reports"] = list
		}
	}
	writeJSON(w, http.StatusOK, payload)
}

func (s HTTPServer) handleCustomerAdminNotifications(w http.ResponseWriter, r *http.Request, store customerAdminStore) {
	query := r.URL.Query()
	list, err := store.ListCustomerNotifications(r.Context(), control.CustomerNotificationFilter{
		CustomerID: query.Get("customer"),
		Limit:      queryInt(query, "limit", 100, 500),
	})
	if err != nil {
		s.customerInternalError(w, "customer notifications failed", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"notifications": list, "push_configured": s.CustomerPush != nil})
}

// customerNotificationLink keeps a notification's link on the app's own
// address: anything else would open in the app as the shelf, or not at all.
func customerNotificationLink(raw string) (string, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return "", true
	}
	link, err := url.Parse(raw)
	if err != nil || link.Scheme != "https" || link.Host != "cards.dftr.ly" || link.User != nil {
		return "", false
	}
	return link.String(), true
}

func (s HTTPServer) handleCustomerAdminNotify(w http.ResponseWriter, r *http.Request, store customerAdminStore) {
	if s.CustomerPush == nil {
		writeCustomerError(w, http.StatusServiceUnavailable, "push_unconfigured",
			"notifications are not configured (POINTY_RELAY_FCM_SERVICE_ACCOUNT)", nil)
		return
	}
	var request struct {
		Audience   string `json:"audience"`
		CustomerID string `json:"customer_id"`
		Title      string `json:"title"`
		Body       string `json:"body"`
		Link       string `json:"link"`
		Campaign   string `json:"campaign"`
		Actor      string `json:"actor"`
		// Segments and Personas, for the audience "segments": every
		// reachable customer in any of the segments AND holding any of the
		// personas (either may be left empty, not both).
		Segments []string `json:"segments"`
		Personas []string `json:"personas"`
		// AtTheirHour sends to each customer at their own hour of the day
		// instead of now.
		AtTheirHour bool `json:"at_their_hour"`
		// Preview counts the audience and sends nothing.
		Preview bool `json:"preview"`
		// Texts is the operator's own words for phones in English or
		// French ({"en": {"title", "body"}}); a language without is sent
		// the Arabic (French: the English, if written).
		Texts map[string]control.PushWords `json:"texts"`
	}
	if !decodeCustomerBody(w, r, &request) {
		return
	}
	request.Title, request.Body = strings.TrimSpace(request.Title), strings.TrimSpace(request.Body)
	if _, err := operatorPushText(fcm.Message{}, request.Texts); err != nil {
		writeCustomerError(w, http.StatusBadRequest, "invalid_notification", err.Error(), nil)
		return
	}
	if request.Audience == "segments" {
		s.notifySegments(w, r, store, audienceRequest{
			Segments: request.Segments, Personas: request.Personas, AtTheirHour: request.AtTheirHour,
			Preview: request.Preview, Title: request.Title, Body: request.Body, Link: request.Link,
			Campaign: request.Campaign, Actor: request.Actor, Texts: request.Texts,
		})
		return
	}
	if request.Title == "" || request.Body == "" {
		writeCustomerError(w, http.StatusBadRequest, "invalid_notification", "a notification needs a title and words", nil)
		return
	}
	link, ok := customerNotificationLink(request.Link)
	if !ok {
		writeCustomerError(w, http.StatusBadRequest, "invalid_link", "a link must be a https://cards.dftr.ly/… address", nil)
		return
	}
	message := fcm.Message{Title: request.Title, Body: request.Body, Link: link, Campaign: strings.TrimSpace(request.Campaign)}
	texts, _ := operatorPushText(message, request.Texts)
	record := control.CustomerNotification{
		Audience: request.Audience, Title: message.Title, Body: message.Body, Link: link,
		Campaign: message.Campaign, SentBy: adminActor(r, request.Actor),
	}
	ctx := r.Context()
	switch {
	case customerPushAudiences[request.Audience]:
		if err := s.sendTopicInLanguages(ctx, request.Audience, texts); err != nil {
			record.Failed, record.Error = 1, err.Error()
		} else {
			record.Sent = 1
		}
	case request.Audience == "customer":
		customer, err := store.GetCustomer(ctx, request.CustomerID)
		if err != nil || customer.DeletedAt != nil {
			writeCustomerError(w, http.StatusNotFound, "customer_not_found", "no such customer", nil)
			return
		}
		record.CustomerID = customer.ID
		sessions, err := store.CustomerSessions(ctx, customer.ID)
		if err != nil {
			s.customerInternalError(w, "customer sessions failed", err)
			return
		}
		s.pushToDevices(ctx, store, sessions, texts, &record, pushOperator)
		if record.Devices == 0 {
			writeCustomerError(w, http.StatusConflict, "no_devices",
				"this customer has no phone that accepts notifications", nil)
			return
		}
	default:
		writeCustomerError(w, http.StatusBadRequest, "invalid_audience",
			"audience is all, ios, play, apk, customer or segments", nil)
		return
	}
	stored, err := store.RecordCustomerNotification(ctx, record)
	if err != nil {
		s.customerInternalError(w, "customer notification log failed", err)
		return
	}
	s.logger().Info("operator sent a notification", "audience", record.Audience,
		"customer_id", record.CustomerID, "sent", record.Sent, "failed", record.Failed, "actor", record.SentBy)
	status := http.StatusOK
	if record.Sent == 0 {
		status = http.StatusBadGateway
	}
	writeJSON(w, status, map[string]any{"notification": stored})
}

// pushToDevices sends to each device that registered a token, a few at a
// time, forgetting the tokens Firebase no longer knows.
// Each customer it reached is written to the push log as tag.
// Each device is told in its own language (texts).
func (s HTTPServer) pushToDevices(ctx context.Context, store customerAdminStore, sessions []control.CustomerSession, texts pushText, record *control.CustomerNotification, tag pushTag) {
	var (
		mu      sync.Mutex
		wait    sync.WaitGroup
		errs    []string
		lanes   = make(chan struct{}, 4)
		reached = map[string]bool{}
		written = map[string]fcm.Message{}
	)
	for _, session := range sessions {
		if session.PushToken == "" {
			continue
		}
		lang := control.CustomerLanguage(session.Language)
		message, ok := written[lang]
		if !ok {
			message = texts(lang)
			written[lang] = message
		}
		record.Devices++
		wait.Add(1)
		lanes <- struct{}{}
		go func(customerID, token string, message fcm.Message) {
			defer wait.Done()
			defer func() { <-lanes }()
			err := s.CustomerPush.SendToken(ctx, token, message)
			if errors.Is(err, fcm.ErrUnregistered) {
				_ = store.ForgetCustomerPushToken(context.WithoutCancel(ctx), token)
			}
			mu.Lock()
			defer mu.Unlock()
			if err != nil {
				record.Failed++
				errs = append(errs, err.Error())
				return
			}
			record.Sent++
			reached[customerID] = true
		}(session.CustomerID, session.PushToken, message)
	}
	wait.Wait()
	if len(errs) > 0 {
		record.Error = errs[0]
	}
	ids := make([]string, 0, len(reached))
	for id := range reached {
		if id != "" {
			ids = append(ids, id)
		}
	}
	sort.Strings(ids)
	s.logPushes(ctx, ids, texts("ar").Title, tag)
}

// pushText is a push as written in one language ("ar", "en" or "fr").
type pushText func(lang string) fcm.Message

// samePush is a push every device gets as it is, whatever its language.
func samePush(message fcm.Message) pushText {
	return func(string) fcm.Message { return message }
}

// handleCustomerPushToken is the app telling the relay where this device
// takes notifications (PUT /v1/customers/me/push, {"token": ""} to stop).
func (s HTTPServer) handleCustomerPushToken(w http.ResponseWriter, r *http.Request, store control.CustomerStore, customer control.Customer, session control.CustomerSession) {
	admin, ok := store.(control.CustomerAdminStore)
	if !ok {
		writeCustomerError(w, http.StatusServiceUnavailable, "customers_unconfigured", "this relay keeps no customers", nil)
		return
	}
	var request struct {
		Token string `json:"token"`
	}
	if !decodeCustomerBody(w, r, &request) {
		return
	}
	token := strings.TrimSpace(request.Token)
	if len(token) > 4096 || strings.ContainsAny(token, " \n\t") {
		writeCustomerError(w, http.StatusBadRequest, "invalid_token", "not a notification token", nil)
		return
	}
	if err := admin.SetCustomerPushToken(r.Context(), customer.ID, session.ID, token); err != nil {
		s.customerInternalError(w, "customer push token failed", err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s HTTPServer) customerShelfStore(w http.ResponseWriter) (control.CustomerShelfStore, bool) {
	store, ok := s.Store.(control.CustomerShelfStore)
	if !ok {
		writeCustomerError(w, http.StatusServiceUnavailable, "customers_unconfigured", "this relay keeps no customers", nil)
	}
	return store, ok
}

func (s HTTPServer) handleCustomerAdminShelf(w http.ResponseWriter, r *http.Request) {
	store, ok := s.customerShelfStore(w)
	if !ok {
		return
	}
	settings, err := store.CustomerShelfSettings(r.Context())
	if err != nil {
		s.customerInternalError(w, "customer shelf read failed", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"shelf": settings})
}

// handleCustomerAdminSetShelf changes what the store builds (iPhone, Play) do
// with the cards the stores reserve for their own billing. Every shelf read after it sees the new
// choice: the catalog's version names it, so the app's cached shelf is stale.
func (s HTTPServer) handleCustomerAdminSetShelf(w http.ResponseWriter, r *http.Request) {
	store, ok := s.customerShelfStore(w)
	if !ok {
		return
	}
	var request struct {
		MobileGiftCards string `json:"ios_gift_cards"`
		Actor           string `json:"actor"`
	}
	if !decodeCustomerBody(w, r, &request) {
		return
	}
	settings, err := store.SetCustomerShelfSettings(r.Context(), control.CustomerShelfSettings{
		MobileGiftCards: request.MobileGiftCards, Actor: adminActor(r, request.Actor),
	})
	if errors.Is(err, control.ErrInvalidCustomerShelf) {
		writeCustomerError(w, http.StatusBadRequest, "invalid_shelf",
			"ios_gift_cards must be hidden, web_only or sell", nil)
		return
	}
	if err != nil {
		s.customerInternalError(w, "customer shelf write failed", err)
		return
	}
	s.logger().Warn("operator changed the store builds' gift cards",
		"ios_gift_cards", settings.MobileGiftCards, "actor", settings.Actor)
	writeJSON(w, http.StatusOK, map[string]any{"shelf": settings})
}
