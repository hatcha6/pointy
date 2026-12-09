package relay

import (
	"context"
	"crypto/rand"
	"encoding/binary"
	"errors"
	"log/slog"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/fcm"
	"pointy/relay/internal/traits"
	"pointy/relay/internal/vouchers"
)

// Automatic nudges: pushes the relay sends by itself to customers whose
// behavior says one is welcome. Every rule starts off; the operator watches
// it in shadow (who it would have chosen, sent to no one) before turning it
// live. Live, a share of those chosen is held out at random, so what a rule
// does can be told from what those customers would have done anyway. A
// nudge is a marketing push: it goes at the customer's own hour and counts
// against the weekly cap. A customer who is hesitant to pay, or whose last
// paid order was refunded, is never nudged.

const (
	// NudgeUsualAgain: someone who buys on a rhythm, from a brand they keep
	// to, is past their usual time.
	NudgeUsualAgain = "usual_again"
	// NudgeNewOnShelf: an explorer, when a brand of a kind they buy is new
	// on the shelf.
	NudgeNewOnShelf = "new_on_shelf"
)

// NudgeRules are the rules, in the order the console lists them.
var NudgeRules = []string{NudgeUsualAgain, NudgeNewOnShelf}

const (
	// nudgeCooldown is how long a customer waits for the same rule again.
	nudgeCooldown = 14 * 24 * time.Hour
	// nudgeHoldoutPercent of those a live rule chooses get nothing.
	nudgeHoldoutPercent = 10
	// nudgeNewWithin is how recently a brand came on the shelf to be new.
	nudgeNewWithin = 7 * 24 * time.Hour
	// nudgeConversionWindow is how long after a nudge a purchase counts.
	nudgeConversionWindow = 3 * 24 * time.Hour
	nudgeRoundMark        = "nudges:round"
)

func knownNudgeRule(key string) bool {
	for _, rule := range NudgeRules {
		if rule == key {
			return true
		}
	}
	return false
}

// nudgeCandidate is one customer a rule chose, and the brand it is about.
type nudgeCandidate struct {
	Rule       string
	CustomerID string
	Brand      string
	BrandName  string
}

// nudgeShelf is what the nudges read of the catalog: the brands on sale,
// and which of them are new.
type nudgeShelf struct {
	brands          map[string]vouchers.Brand
	categories      map[string]string
	newBrands       []string
	config          CustomerConfig
	mobileGiftCards string
}

// sells is whether a customer's app sells brand.
func (n nudgeShelf) sells(channel string, brand vouchers.Brand) bool {
	if channel == "" {
		channel = CustomerChannelWeb
	}
	_, sell := n.config.shelf(channel, shelfBrand{Key: brand.Key, Category: brand.Category, Target: brand.Target}, n.mobileGiftCards)
	return sell
}

// readNudgeShelf reads the current catalog, and the newest one published
// nudgeNewWithin ago or before: a brand in the first, not in the second, is
// new. With no catalog that old, nothing is new.
func (s HTTPServer) readNudgeShelf(ctx context.Context) (nudgeShelf, error) {
	shelf := nudgeShelf{
		brands: map[string]vouchers.Brand{}, categories: map[string]string{},
		config: s.Customers, mobileGiftCards: s.mobileGiftCards(ctx),
	}
	store, ok := s.voucherStore()
	if !ok {
		return shelf, errors.New("this relay keeps no catalog")
	}
	current, err := s.currentVoucherCatalog(ctx, store)
	if err != nil || current.empty {
		return shelf, err
	}
	active := map[string]bool{}
	for _, category := range current.document.Categories {
		active[category.Key] = category.Active == nil || *category.Active
	}
	for _, brand := range current.document.Brands {
		if (brand.Active == nil || *brand.Active) && active[brand.Category] {
			shelf.brands[brand.Key] = brand
			shelf.categories[brand.Key] = brand.Category
		}
	}
	records, err := store.ListVoucherCatalogs(ctx, 200)
	if err != nil {
		return shelf, err
	}
	cutoff := s.clock().Now().Add(-nudgeNewWithin)
	for _, record := range records {
		if record.CreatedAt.After(cutoff) {
			continue
		}
		full, err := store.GetVoucherCatalog(ctx, record.ID)
		if err != nil {
			return shelf, err
		}
		before, err := vouchers.ParseDocument(full.Document)
		if err != nil {
			return shelf, err
		}
		had := map[string]bool{}
		for _, brand := range before.Brands {
			had[brand.Key] = true
		}
		for key := range shelf.brands {
			if !had[key] {
				shelf.newBrands = append(shelf.newBrands, key)
			}
		}
		sort.Strings(shelf.newBrands)
		break
	}
	return shelf, nil
}

// chooseNudges is who each rule would nudge now: reachable customers, not
// nudged by the same rule within nudgeCooldown (recent).
func chooseNudges(segmentation *customerSegmentation, shelf nudgeShelf, rules map[string]bool, recent map[string]bool) []nudgeCandidate {
	if segmentation == nil || segmentation.traits == nil {
		return nil
	}
	ids := make([]string, 0, len(segmentation.traits.profiles))
	for id := range segmentation.traits.profiles {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	out := []nudgeCandidate{}
	for _, id := range ids {
		profile := segmentation.traits.profiles[id]
		place := segmentation.profiles[id]
		if place == nil || !place.Reachable || profile.Has(traits.Hesitant) || profile.Has(traits.Burned) {
			continue
		}
		if rules[NudgeUsualAgain] && !recent[NudgeUsualAgain+"\x00"+id] {
			if candidate, ok := usualAgain(profile, shelf); ok {
				out = append(out, candidate)
				continue
			}
		}
		if rules[NudgeNewOnShelf] && !recent[NudgeNewOnShelf+"\x00"+id] {
			if candidate, ok := newOnShelf(profile, shelf); ok {
				out = append(out, candidate)
			}
		}
	}
	return out
}

// usualAgain: overdue, and routine or loyal to a brand; about the brand
// they buy most, if their app still sells it.
func usualAgain(profile *traits.Profile, shelf nudgeShelf) (nudgeCandidate, bool) {
	if !profile.Has(traits.Overdue) || !(profile.Has(traits.Routine) || profile.Has(traits.BrandLoyal)) {
		return nudgeCandidate{}, false
	}
	if len(profile.Brands) == 0 {
		return nudgeCandidate{}, false
	}
	brand, ok := shelf.brands[profile.Brands[0].Key]
	if !ok || !shelf.sells(profile.Channel, brand) {
		return nudgeCandidate{}, false
	}
	return nudgeCandidate{Rule: NudgeUsualAgain, CustomerID: profile.CustomerID, Brand: brand.Key, BrandName: brand.Name}, true
}

// newOnShelf: an explorer, and a new brand of a kind they buy that they
// have not bought, that their app sells.
func newOnShelf(profile *traits.Profile, shelf nudgeShelf) (nudgeCandidate, bool) {
	if !profile.Has(traits.Explorer) || len(shelf.newBrands) == 0 {
		return nudgeCandidate{}, false
	}
	interests, bought := map[string]bool{}, map[string]bool{}
	for _, share := range profile.Interests {
		interests[share.Key] = true
	}
	for _, share := range profile.Brands {
		bought[share.Key] = true
	}
	for _, key := range shelf.newBrands {
		brand := shelf.brands[key]
		if bought[key] || !interests[traits.Interest(brand.Category)] || !shelf.sells(profile.Channel, brand) {
			continue
		}
		return nudgeCandidate{Rule: NudgeNewOnShelf, CustomerID: profile.CustomerID, Brand: key, BrandName: brand.Name}, true
	}
	return nudgeCandidate{}, false
}

// nudgeMessage is what a nudge says. It names the brand and nothing about
// the customer: no persona, no habit, no payment method.
func nudgeMessage(candidate nudgeCandidate) fcm.Message {
	return nudgeMessageIn("ar", candidate, candidate.BrandName)
}

// nudgeMessageIn is nudgeMessage in lang, the brand called brand.
func nudgeMessageIn(lang string, candidate nudgeCandidate, brand string) fcm.Message {
	link := "https://cards.dftr.ly/brand/" + url.PathEscape(candidate.Brand)
	message := fcm.Message{Link: link, Campaign: "nudge_" + candidate.Rule}
	switch candidate.Rule {
	case NudgeUsualAgain:
		message.Title = inLanguage(lang, "حان موعد "+brand+"؟", "Time for "+brand+"?", "C’est l’heure de "+brand+" ?")
		message.Body = inLanguage(lang, "طلبك من "+brand+" على بُعد لمسة في دفتر كروت.",
			"Your "+brand+" order is one tap away in Daftar Cards.",
			"Votre commande "+brand+" est à portée de main dans Daftar Cartes.")
	default:
		message.Title = inLanguage(lang, "جديد في دفتر كروت: "+brand, "New in Daftar Cards: "+brand, "Nouveau dans Daftar Cartes : "+brand)
		message.Body = inLanguage(lang, "أضفنا "+brand+" إلى الرف. ألقِ نظرة.",
			"We added "+brand+" to the shelf. Take a look.",
			"Nous avons ajouté "+brand+" au rayon. Jetez un œil.")
	}
	return message
}

// heldOut is a fair coin weighted to percent.
func heldOut(percent int) bool {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		return false
	}
	return binary.BigEndian.Uint64(b[:])%100 < uint64(percent)
}

// CustomerNudges runs the rules that are not off, in the hours the relay
// sends marketing at all.
type CustomerNudges struct {
	Server   HTTPServer
	Interval time.Duration
	Logger   *slog.Logger
}

func (n *CustomerNudges) Run(ctx context.Context) {
	interval := n.Interval
	if interval <= 0 {
		interval = 15 * time.Minute
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		n.Round(ctx)
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// Round chooses and records (and, for a live rule, schedules) this round's
// nudges; it returns how many customers it chose.
func (n *CustomerNudges) Round(ctx context.Context) int {
	s := n.Server
	logger := n.Logger
	if logger == nil {
		logger = s.logger()
	}
	store, ok := s.Store.(control.CustomerEngagementStore)
	insights, ok2 := s.Store.(control.CustomerInsightStore)
	if !ok || !ok2 || s.CustomerPush == nil || !offerNoticeHours(s.clock().Now()) {
		return 0
	}
	modes, err := store.CustomerNudgeRules(ctx)
	if err != nil {
		logger.Warn("nudges: rules unreadable", "error", err)
		return 0
	}
	on := map[string]bool{}
	for _, key := range NudgeRules {
		if mode := modes[key].Mode; mode == control.NudgeShadow || mode == control.NudgeLive {
			on[key] = true
		}
	}
	if len(on) == 0 {
		return 0
	}
	// One node a round.
	if marks, ok := s.Store.(control.AlertStore); ok {
		won, err := marks.ClaimAlert(ctx, nudgeRoundMark, max(n.Interval-time.Minute, time.Minute))
		if err != nil || !won {
			return 0
		}
	}
	chosen, segmentation, err := s.nudgeCandidates(ctx, store, insights, on)
	if err != nil {
		logger.Warn("nudges: choosing failed", "error", err)
		return 0
	}
	var records []control.CustomerNudge
	words := s.shelfWordsByLanguage(ctx)
	for _, candidate := range chosen {
		outcome := control.NudgeOutcomeShadow
		if modes[candidate.Rule].Mode == control.NudgeLive {
			outcome = control.NudgeOutcomeScheduled
			if heldOut(nudgeHoldoutPercent) {
				outcome = control.NudgeOutcomeHeld
			}
		}
		if outcome == control.NudgeOutcomeScheduled {
			if _, err := s.scheduleAtTheirHour(ctx, segmentation, []string{candidate.CustomerID}, func(lang string) fcm.Message {
				brand := words[lang][catalogStringID("brand", "name", candidate.Brand)]
				return nudgeMessageIn(lang, candidate, firstNonEmpty(brand, candidate.BrandName))
			}, "", nudgeTag(candidate.Rule)); err != nil {
				logger.Warn("nudges: scheduling failed", "rule", candidate.Rule, "error", err)
				continue
			}
		}
		records = append(records, control.CustomerNudge{Rule: candidate.Rule, CustomerID: candidate.CustomerID, Brand: candidate.Brand, Outcome: outcome})
	}
	if err := store.RecordCustomerNudges(ctx, records); err != nil {
		logger.Warn("nudges: recording failed", "error", err)
	}
	if len(records) > 0 {
		logger.Info("nudges chosen", "customers", len(records))
	}
	return len(records)
}

// nudgeCandidates reads what the rules need and chooses.
func (s HTTPServer) nudgeCandidates(ctx context.Context, store control.CustomerEngagementStore, insights control.CustomerInsightStore, on map[string]bool) ([]nudgeCandidate, *customerSegmentation, error) {
	segmentation, err := s.customerSegmentationAt(ctx, insights, false)
	if err != nil {
		return nil, nil, err
	}
	shelf, err := s.readNudgeShelf(ctx)
	if err != nil {
		return nil, nil, err
	}
	past, err := store.ListCustomerNudges(ctx, s.clock().Now().Add(-nudgeCooldown), 0)
	if err != nil {
		return nil, nil, err
	}
	recent := map[string]bool{}
	for _, nudge := range past {
		recent[nudge.Rule+"\x00"+nudge.CustomerID] = true
	}
	return chooseNudges(segmentation, shelf, on, recent), segmentation, nil
}

// --- console -----------------------------------------------------------------

// handleCustomerAdminNudges is each rule's mode, who it would choose now,
// and what it did in the last 30 days: of those it sent to, held out, or
// only watched, how many bought within three days
// (GET /v1/customers/admin/nudges).
func (s HTTPServer) handleCustomerAdminNudges(w http.ResponseWriter, r *http.Request) {
	store, ok := s.Store.(control.CustomerEngagementStore)
	insights, ok2 := s.Store.(control.CustomerInsightStore)
	if !ok || !ok2 {
		writeCustomerError(w, http.StatusServiceUnavailable, "customers_unconfigured", "this relay keeps no customers", nil)
		return
	}
	ctx := r.Context()
	modes, err := store.CustomerNudgeRules(ctx)
	if err != nil {
		s.customerInternalError(w, "nudge rules failed", err)
		return
	}
	now := s.clock().Now()
	log, err := store.ListCustomerNudges(ctx, now.Add(-30*24*time.Hour), 0)
	if err != nil {
		s.customerInternalError(w, "nudge log failed", err)
		return
	}
	segmentation, err := s.customerSegmentation(r, insights, false)
	if err != nil {
		s.customerInternalError(w, "customer segmentation failed", err)
		return
	}
	all := map[string]bool{}
	for _, key := range NudgeRules {
		all[key] = true
	}
	wouldChoose := map[string]int{}
	if candidates, _, err := s.nudgeCandidates(ctx, store, insights, all); err == nil {
		for _, candidate := range candidates {
			wouldChoose[candidate.Rule]++
		}
	} else {
		s.logger().Warn("nudges: preview failed", "error", err)
	}
	bought := nudgeConversions(segmentation, log, now)
	type tally struct {
		Chosen int `json:"chosen"`
		// Measured are those older than the conversion window; Bought of
		// them bought within it.
		Measured int `json:"measured"`
		Bought   int `json:"bought"`
	}
	rules := make([]map[string]any, 0, len(NudgeRules))
	for _, key := range NudgeRules {
		mode := modes[key]
		if mode.Mode == "" {
			mode = control.CustomerNudgeRule{Key: key, Mode: control.NudgeOff}
		}
		outcomes := map[string]*tally{
			control.NudgeOutcomeShadow: {}, control.NudgeOutcomeScheduled: {}, control.NudgeOutcomeHeld: {},
		}
		for i, nudge := range log {
			t := outcomes[nudge.Outcome]
			if nudge.Rule != key || t == nil {
				continue
			}
			t.Chosen++
			if now.Sub(nudge.CreatedAt) >= nudgeConversionWindow {
				t.Measured++
				if bought[i] {
					t.Bought++
				}
			}
		}
		rules = append(rules, map[string]any{
			"key": key, "mode": mode.Mode, "updated_by": mode.UpdatedBy, "updated_at": mode.UpdatedAt,
			"would_choose": wouldChoose[key], "holdout_percent": nudgeHoldoutPercent,
			"shadow": outcomes[control.NudgeOutcomeShadow], "sent": outcomes[control.NudgeOutcomeScheduled],
			"held": outcomes[control.NudgeOutcomeHeld],
		})
	}
	recent := log
	if len(recent) > 100 {
		recent = recent[:100]
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"rules": rules, "recent": recent, "cap": s.marketingPushCap(),
		"cooldown_days": int(nudgeCooldown.Hours() / 24), "window_days": int(nudgeConversionWindow.Hours() / 24),
	})
}

// nudgeConversions says, for each nudge in log, whether its customer
// bought within the conversion window after it.
func nudgeConversions(segmentation *customerSegmentation, log []control.CustomerNudge, now time.Time) []bool {
	out := make([]bool, len(log))
	if segmentation == nil {
		return out
	}
	byCustomer := map[string][]time.Time{}
	for _, order := range segmentation.orders {
		byCustomer[order.CustomerID] = append(byCustomer[order.CustomerID], order.At)
	}
	for i, nudge := range log {
		end := nudge.CreatedAt.Add(nudgeConversionWindow)
		for _, at := range byCustomer[nudge.CustomerID] {
			if at.After(nudge.CreatedAt) && !at.After(end) && !at.After(now) {
				out[i] = true
				break
			}
		}
	}
	return out
}

// handleCustomerAdminSetNudge sets a rule's mode
// (PUT /v1/customers/admin/nudges/{rule}, {"mode": "off|shadow|live"}).
func (s HTTPServer) handleCustomerAdminSetNudge(w http.ResponseWriter, r *http.Request, key string) {
	store, ok := s.Store.(control.CustomerEngagementStore)
	if !ok {
		writeCustomerError(w, http.StatusServiceUnavailable, "customers_unconfigured", "this relay keeps no customers", nil)
		return
	}
	if !knownNudgeRule(key) {
		writeCustomerError(w, http.StatusNotFound, "nudge_not_found", "no such nudge", nil)
		return
	}
	var request struct {
		Mode  string `json:"mode"`
		Actor string `json:"actor"`
	}
	if !decodeCustomerBody(w, r, &request) {
		return
	}
	rule, err := store.SetCustomerNudgeRule(r.Context(), control.CustomerNudgeRule{
		Key: key, Mode: strings.TrimSpace(request.Mode), UpdatedBy: adminActor(r, request.Actor),
	})
	if errors.Is(err, control.ErrCustomerEngagementInvalid) {
		writeCustomerError(w, http.StatusBadRequest, "invalid_mode", "mode is off, shadow or live", nil)
		return
	}
	if err != nil {
		s.customerInternalError(w, "nudge rule failed", err)
		return
	}
	s.logger().Info("operator set a nudge", "rule", key, "mode", rule.Mode, "actor", rule.UpdatedBy)
	writeJSON(w, http.StatusOK, map[string]any{"rule": rule})
}
