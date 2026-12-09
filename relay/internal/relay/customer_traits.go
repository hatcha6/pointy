package relay

import (
	"context"
	"net/http"
	"sort"
	"strings"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/segments"
	"pointy/relay/internal/traits"
)

// «دفتر كروت» behavioral traits (internal/traits): what kind of buyer each
// customer is, beyond the segment they are in, and the brands to put in
// front of them. Read in the same pass as the segmentation, and cached with
// it. Internal: for the console, never shown to the customer.
//
//	GET /v1/customers/admin/traits                  how many customers hold each persona, and the base
//	GET /v1/customers/admin/customers?persona=a,b   customers holding any of the personas (customer_admin.go)
//	GET /v1/customers/admin/customers/{id}          adds "traits" and "for_you"

// customerTraits is every live customer read, at one moment.
type customerTraits struct {
	profiles    map[string]*traits.Profile
	base        traits.Base
	recommender *traits.Recommender
}

// readCustomerTraits reads traits for the segmentation's customers; nil when
// the store keeps no checkouts (an older store), which is not an error: the
// segments stand without them.
func (s HTTPServer) readCustomerTraits(ctx context.Context, profiles map[string]*segments.Profile, now time.Time) (*customerTraits, error) {
	store, ok := s.Store.(control.CustomerTraitStore)
	if !ok {
		return nil, nil
	}
	facts, err := store.CustomerAttemptFacts(ctx, now.Add(-traits.Window))
	if err != nil {
		return nil, err
	}
	sources, err := store.CustomerSources(ctx)
	if err != nil {
		return nil, err
	}
	from := make(map[string]control.CustomerSource, len(sources))
	for _, source := range sources {
		from[source.CustomerID] = source
	}
	customers := make([]traits.Customer, 0, len(profiles))
	for id := range profiles {
		source := from[id]
		customers = append(customers, traits.Customer{ID: id, Campaign: source.CampaignCode, HeardFrom: source.HeardFrom})
	}
	categoryOf := s.brandCategories(ctx)
	attempts := make([]traits.Attempt, 0, len(facts))
	for _, fact := range facts {
		attempts = append(attempts, attemptOf(fact, categoryOf))
	}
	read, base := traits.Read(customers, attempts, now, libyaLocation())
	return &customerTraits{profiles: read, base: base, recommender: traits.NewRecommender(attempts, now)}, nil
}

func attemptOf(fact control.CustomerAttemptFact, categoryOf func(string) string) traits.Attempt {
	at := fact.CreatedAt
	if fact.CompletedAt != nil {
		at = *fact.CompletedAt
	}
	method := fact.Method
	creditOnly := method == "" && ratOf(fact.CreditUsed).Sign() > 0
	return traits.Attempt{
		ID: fact.ID, CustomerID: fact.CustomerID, CreatedAt: fact.CreatedAt, PaidAt: fact.PaidAt, At: at,
		Status: traits.StatusOf(fact.Status), Brand: fact.BrandKey, Category: categoryOf(fact.BrandKey),
		Method: method, Total: floatOf(fact.Total), Discount: floatOf(fact.Discount), OfferID: fact.OfferID,
		CreditOnly: creditOnly, Recipient: fact.Recipient, Channel: fact.Channel,
	}
}

// brandCategories maps a brand key to its catalog category; bundles and
// eSIMs are named by their keys.
func (s HTTPServer) brandCategories(ctx context.Context) func(string) string {
	categories := map[string]string{}
	if cards, ok := s.voucherStore(); ok {
		if loaded, err := s.currentVoucherCatalog(ctx, cards); err == nil {
			for _, brand := range loaded.document.Brands {
				categories[brand.Key] = brand.Category
			}
		}
	}
	return func(brand string) string {
		switch {
		case strings.HasPrefix(brand, "bundle:"):
			return "bundle"
		case brand == esimBrandKey || strings.HasPrefix(brand, esimBrandKey+":"):
			return "esim"
		}
		return categories[brand]
	}
}

func floatOf(amount string) float64 {
	value, _ := ratOf(amount).Float64()
	return value
}

func libyaLocation() *time.Location {
	if location, err := time.LoadLocation("Africa/Tripoli"); err == nil {
		return location
	}
	return time.FixedZone("EET", 2*60*60)
}

// requestedPersonas reads persona keys (comma-separated); false when one is
// not a persona.
func requestedPersonas(raw string) (map[string]bool, bool) {
	out := map[string]bool{}
	for _, part := range strings.Split(raw, ",") {
		part = strings.TrimSpace(part)
		if part == "" {
			continue
		}
		if !traits.KnownPersona(part) {
			return nil, false
		}
		out[part] = true
	}
	return out, len(out) > 0
}

// holders are the customers holding any of keys, in id order.
func (t *customerTraits) holders(keys map[string]bool) []string {
	out := []string{}
	if t == nil {
		return out
	}
	for id, profile := range t.profiles {
		for _, persona := range profile.Personas {
			if keys[persona.Key] {
				out = append(out, id)
				break
			}
		}
	}
	sort.Strings(out)
	return out
}

// personaKeys are a profile's persona keys, for a list row.
func personaKeys(profile *traits.Profile) []string {
	out := make([]string, 0, len(profile.Personas))
	for _, persona := range profile.Personas {
		out = append(out, persona.Key)
	}
	return out
}

func (s HTTPServer) handleCustomerAdminTraits(w http.ResponseWriter, r *http.Request) {
	store, ok := s.customerInsightStore(w)
	if !ok {
		return
	}
	segmentation, err := s.customerSegmentation(r, store, r.URL.Query().Get("fresh") == "1")
	if err != nil {
		s.customerInternalError(w, "customer segmentation failed", err)
		return
	}
	if segmentation.traits == nil {
		writeCustomerError(w, http.StatusServiceUnavailable, "traits_unconfigured", "this relay keeps no checkouts", nil)
		return
	}
	type personaView struct {
		Key       string         `json:"key"`
		Customers int            `json:"customers"`
		Reachable int            `json:"reachable"`
		Segments  map[string]int `json:"segments"`
	}
	views := make([]personaView, 0, len(traits.PersonaKeys))
	for _, key := range traits.PersonaKeys {
		view := personaView{Key: key, Segments: map[string]int{}}
		for _, id := range segmentation.traits.holders(map[string]bool{key: true}) {
			view.Customers++
			if profile := segmentation.profiles[id]; profile != nil {
				view.Segments[profile.Segment]++
				if profile.Reachable {
					view.Reachable++
				}
			}
		}
		views = append(views, view)
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"generated_at": segmentation.at,
		"personas":     views,
		"base":         segmentation.traits.base,
		"rules": map[string]any{
			"window_days": int(traits.Window.Hours() / 24), "prior_strength": traits.PriorStrength,
			"min_orders": traits.MinOrders, "min_gaps": traits.MinGaps, "min_attempts": traits.MinAttempts,
			"interest_share": traits.InterestShare, "deal_share": traits.DealShare,
			"loyal_focus": traits.LoyalFocus, "loyal_orders": traits.LoyalOrders,
			"explorer_brands": traits.ExplorerBrands, "explorer_variety": traits.ExplorerVariety,
			"explorer_new": traits.ExplorerNew, "routine_above": traits.RoutineAbove,
			"night_share": traits.NightShare, "hesitant_share": traits.HesitantShare,
			"provider_to": traits.ProviderTo, "reseller_to_30": traits.ResellerTo30,
			"big_ticket_index": traits.BigTicketIndex, "credit_share": traits.CreditShareMost,
		},
	})
}
