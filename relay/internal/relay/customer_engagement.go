package relay

import (
	"context"
	"hash/fnv"
	"log/slog"
	"net/http"
	"sort"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/fcm"
	"pointy/relay/internal/segments"
	"pointy/relay/internal/traits"
)

// pushTag says what a push is, for the push log and the weekly cap.
type pushTag struct {
	Kind  string
	Class string
}

// Push kinds in the log.
var (
	pushOrderEnded    = pushTag{"order_ended", control.PushTransactional}
	pushReportReplied = pushTag{"report_replied", control.PushTransactional}
	pushESIMLevel     = pushTag{"esim_level", control.PushTransactional}
	pushUnpaid        = pushTag{"unpaid_reminder", control.PushService}
	pushOperator      = pushTag{"operator", control.PushManual}
	pushAudience      = pushTag{"audience", control.PushMarketing}
	pushOfferNotice   = pushTag{"offer_notice", control.PushMarketing}
)

func nudgeTag(rule string) pushTag { return pushTag{"nudge:" + rule, control.PushMarketing} }

// DefaultCustomerMarketingPushCap is how many marketing pushes one customer
// gets in a week, whoever sends them, unless the relay is told otherwise.
const DefaultCustomerMarketingPushCap = 2

const marketingCapWindow = 7 * 24 * time.Hour

// marketingPushCap is the weekly cap; 0 or less is no cap.
func (s HTTPServer) marketingPushCap() int {
	if s.CustomerMarketingPushCap == nil {
		return DefaultCustomerMarketingPushCap
	}
	return *s.CustomerMarketingPushCap
}

// underMarketingCap is ids less those who had the week's marketing pushes
// already, and how many were left out. A log that cannot be read leaves
// nobody out (the send itself is the operator's).
func (s HTTPServer) underMarketingCap(ctx context.Context, ids []string) ([]string, int) {
	limit := s.marketingPushCap()
	store, ok := s.Store.(control.CustomerEngagementStore)
	if limit <= 0 || !ok || len(ids) == 0 {
		return ids, 0
	}
	counts, err := store.CustomerPushCounts(ctx, ids, control.PushMarketing, s.clock().Now().Add(-marketingCapWindow))
	if err != nil {
		s.logger().Warn("the push log is unreadable; the weekly cap is not applied", "error", err)
		return ids, 0
	}
	kept := make([]string, 0, len(ids))
	for _, id := range ids {
		if counts[id] < limit {
			kept = append(kept, id)
		}
	}
	return kept, len(ids) - len(kept)
}

// logPushes writes one row per customer a push reached.
func (s HTTPServer) logPushes(ctx context.Context, customerIDs []string, title string, tag pushTag) {
	store, ok := s.Store.(control.CustomerEngagementStore)
	if !ok || len(customerIDs) == 0 || tag.Kind == "" {
		return
	}
	now := s.clock().Now()
	pushes := make([]control.CustomerPush, 0, len(customerIDs))
	for _, id := range customerIDs {
		pushes = append(pushes, control.CustomerPush{CustomerID: id, Kind: tag.Kind, Class: tag.Class, Title: title, At: now})
	}
	if err := store.LogCustomerPushes(context.WithoutCancel(ctx), pushes); err != nil {
		s.logger().Warn("the push log failed", "kind", tag.Kind, "customers", len(pushes), "error", err)
	}
}

// --- audiences ----------------------------------------------------------------

// audience is the customers in any of segmentKeys AND holding any of
// personaKeys; an empty set does not narrow. At least one must be given.
func (c *customerSegmentation) audience(segmentKeys, personaKeys map[string]bool, reachableOnly bool) []segments.Profile {
	if len(segmentKeys) == 0 && len(personaKeys) == 0 {
		return []segments.Profile{}
	}
	var holding map[string]bool
	if len(personaKeys) > 0 {
		holding = map[string]bool{}
		for _, id := range c.traits.holders(personaKeys) {
			holding[id] = true
		}
	}
	out := []segments.Profile{}
	for _, profile := range c.profiles {
		if len(segmentKeys) > 0 && !segmentKeys[profile.Segment] {
			continue
		}
		if holding != nil && !holding[profile.CustomerID] {
			continue
		}
		if reachableOnly && !profile.Reachable {
			continue
		}
		out = append(out, *profile)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].CustomerID < out[j].CustomerID })
	return out
}

// profileOf is one customer's traits, or nil.
func (c *customerSegmentation) profileOf(id string) *traits.Profile {
	if c == nil || c.traits == nil {
		return nil
	}
	return c.traits.profiles[id]
}

// --- at their own hour ----------------------------------------------------------

// daypartHour is when, in Libya, a push reaches someone who orders in a
// daypart: inside the hours the relay sends marketing at all (10 to 21).
var daypartHour = map[string]int{"morning": 10, "afternoon": 14, "evening": 19, "night": 20}

// theirHour is the next time, from now, that is a customer's own hour: the
// hour of the daypart they order in most, spread over half an hour by who
// they are. Someone with no dayparts read gets now.
func theirHour(profile *traits.Profile, now time.Time) time.Time {
	if profile == nil || len(profile.Dayparts) == 0 {
		return now
	}
	best := profile.Dayparts[0]
	for _, share := range profile.Dayparts[1:] {
		if share.Share > best.Share {
			best = share
		}
	}
	hour, ok := daypartHour[best.Key]
	if !ok {
		return now
	}
	h := fnv.New32a()
	_, _ = h.Write([]byte(profile.CustomerID))
	local := now.In(libyaTime)
	due := time.Date(local.Year(), local.Month(), local.Day(), hour, int(h.Sum32()%30), 0, 0, libyaTime)
	// Inside their hour already, or just past it: now.
	if !now.Before(due) && now.Before(due.Add(time.Hour)) {
		return now
	}
	if due.Before(now) {
		due = due.AddDate(0, 0, 1)
	}
	return due.UTC()
}

// scheduleAtTheirHour queues message for each of ids at their own hour,
// counted on notification. It returns how many were queued.
func (s HTTPServer) scheduleAtTheirHour(ctx context.Context, segmentation *customerSegmentation, ids []string, texts pushText, notificationID string, tag pushTag) (int, error) {
	store, ok := s.Store.(control.CustomerEngagementStore)
	if !ok {
		return 0, errCustomerEngagementUnsupported
	}
	now := s.clock().Now()
	message, other := texts("ar"), scheduledTexts(texts)
	pushes := make([]control.ScheduledCustomerPush, 0, len(ids))
	for _, id := range ids {
		pushes = append(pushes, control.ScheduledCustomerPush{
			CustomerID: id, NotificationID: notificationID, Kind: tag.Kind, Class: tag.Class,
			Title: message.Title, Body: message.Body, Texts: other, Link: message.Link, Campaign: message.Campaign,
			DueAt: theirHour(segmentation.profileOf(id), now),
		})
	}
	return len(pushes), store.ScheduleCustomerPushes(ctx, pushes)
}

// scheduledTexts keeps a push's words in each language other than Arabic,
// where they differ from the Arabic.
func scheduledTexts(texts pushText) map[string]control.PushWords {
	arabic := texts("ar")
	var out map[string]control.PushWords
	for _, lang := range control.CustomerLanguages[1:] {
		message := texts(lang)
		if message.Title == arabic.Title && message.Body == arabic.Body {
			continue
		}
		if out == nil {
			out = map[string]control.PushWords{}
		}
		out[lang] = control.PushWords{Title: message.Title, Body: message.Body}
	}
	return out
}

// scheduledPushText is a scheduled push as each language has it: the Arabic
// for one written without that language.
func scheduledPushText(push control.ScheduledCustomerPush) pushText {
	return func(lang string) fcm.Message {
		message := fcm.Message{Title: push.Title, Body: push.Body, Link: push.Link, Campaign: push.Campaign}
		if words, ok := push.Texts[lang]; ok && words.Title != "" && words.Body != "" {
			message.Title, message.Body = words.Title, words.Body
		}
		return message
	}
}

type engagementError string

func (e engagementError) Error() string { return string(e) }

const errCustomerEngagementUnsupported = engagementError("this relay keeps no push log")

// CustomerScheduledPushes sends the pushes that waited for their customer's
// hour. Each is claimed once, by one node; the weekly cap is read again as
// it goes, since other pushes may have gone out meanwhile.
type CustomerScheduledPushes struct {
	Server   HTTPServer
	Interval time.Duration
	Logger   *slog.Logger
}

func (p *CustomerScheduledPushes) Run(ctx context.Context) {
	interval := p.Interval
	if interval <= 0 {
		interval = time.Minute
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		p.Round(ctx)
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// Round sends what is due, and says how many it sent.
func (p *CustomerScheduledPushes) Round(ctx context.Context) int {
	s := p.Server
	store, ok := s.Store.(control.CustomerEngagementStore)
	admin, ok2 := s.Store.(customerAdminStore)
	if !ok || !ok2 || s.CustomerPush == nil {
		return 0
	}
	logger := p.Logger
	if logger == nil {
		logger = s.logger()
	}
	sent := 0
	for range 20 {
		due, err := store.ClaimDueCustomerPushes(ctx, s.clock().Now(), 100)
		if err != nil {
			logger.Warn("scheduled pushes: claim failed", "error", err)
			return sent
		}
		for _, push := range due {
			if p.send(ctx, store, admin, push) {
				sent++
			}
		}
		if len(due) < 100 {
			break
		}
	}
	return sent
}

func (p *CustomerScheduledPushes) send(ctx context.Context, store control.CustomerEngagementStore, admin customerAdminStore, push control.ScheduledCustomerPush) bool {
	s := p.Server
	var record control.CustomerNotification
	capped, err := s.pushToCustomers(ctx, admin, []string{push.CustomerID}, scheduledPushText(push), &record, pushTag{push.Kind, push.Class})
	outcome := control.ScheduledPushSent
	switch {
	case err != nil:
		outcome = control.ScheduledPushFailed
	case capped > 0:
		outcome = control.ScheduledPushCapped
	case record.Devices == 0:
		outcome = control.ScheduledPushNoDevices
	case record.Sent == 0:
		outcome = control.ScheduledPushFailed
	}
	if err := store.FinishScheduledCustomerPush(ctx, push.ID, outcome); err != nil {
		s.logger().Warn("scheduled pushes: finishing failed", "id", push.ID, "error", err)
	}
	if push.NotificationID != "" && record.Devices > 0 {
		if err := store.AddCustomerNotificationCounts(ctx, push.NotificationID, record.Devices, record.Sent, record.Failed); err != nil {
			s.logger().Warn("scheduled pushes: counts failed", "notification_id", push.NotificationID, "error", err)
		}
	}
	return outcome == control.ScheduledPushSent
}

// customerPushesView is what a customer was pushed in the last 30 days, and
// where they stand against the weekly cap; nil when no log is kept.
func (s HTTPServer) customerPushesView(ctx context.Context, customerID string) map[string]any {
	store, ok := s.Store.(control.CustomerEngagementStore)
	if !ok {
		return nil
	}
	now := s.clock().Now()
	recent, err := store.ListCustomerPushes(ctx, customerID, now.Add(-30*24*time.Hour))
	if err != nil {
		s.logger().Warn("customer pushes unreadable", "customer_id", customerID, "error", err)
		return nil
	}
	week := 0
	for _, push := range recent {
		if push.Class == control.PushMarketing && now.Sub(push.At) < marketingCapWindow {
			week++
		}
	}
	return map[string]any{"recent": recent, "marketing_week": week, "cap": s.marketingPushCap()}
}

// handleCustomerAdminAudience counts an audience before anything is sent
// or given (POST /v1/customers/admin/audience, {"segments", "personas",
// "spare"}): who is in it, who takes notifications, who the weekly cap
// leaves out, and who a spare list leaves out of an offer.
func (s HTTPServer) handleCustomerAdminAudience(w http.ResponseWriter, r *http.Request) {
	insights, ok := s.customerInsightStore(w)
	if !ok {
		return
	}
	var request struct {
		Segments []string `json:"segments"`
		Personas []string `json:"personas"`
		Spare    []string `json:"spare"`
		// Actor is the console naming its operator in every write.
		Actor string `json:"actor"`
	}
	if !decodeCustomerBody(w, r, &request) {
		return
	}
	chosen, personas, ok := parseAudienceKeys(request.Segments, request.Personas)
	var spare map[string]bool
	if ok {
		spare, ok = offerSpare(&request.Spare)
	}
	if !ok {
		writeCustomerError(w, http.StatusBadRequest, "invalid_segments", "name one known segment or persona or more", nil)
		return
	}
	segmentation, err := s.customerSegmentation(r, insights, false)
	if err != nil {
		s.customerInternalError(w, "customer segmentation failed", err)
		return
	}
	members := segmentation.audience(chosen, personas, false)
	ids := []string{}
	for _, member := range members {
		if member.Reachable {
			ids = append(ids, member.CustomerID)
		}
	}
	kept, capped := s.underMarketingCap(r.Context(), ids)
	given, spared := spareFrom(segmentation, members, spare)
	writeJSON(w, http.StatusOK, map[string]any{
		"customers": len(members), "reachable": len(ids), "kept": len(kept), "capped": capped,
		"offered": len(given), "spared": spared, "cap": s.marketingPushCap(),
	})
}
