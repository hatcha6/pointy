// Package traits reads how each «دفتر كروت» customer behaves, beyond the
// segment they are in (internal/segments).
//
// A segment says where a customer stands (champion, at risk…); traits say
// what kind of buyer they are: deal-driven or not, loyal to one brand or
// exploring, on a clockwork rhythm or erratic, decisive at checkout or
// hesitant, buying for themselves or for others. Traits combine into
// personas (personas.go): labels that are not exclusive, each with the
// evidence that earned it, so the console can always say why.
//
// Rules, not models. Predictive models (BG/NBD, Gamma-Gamma) need hundreds of
// repeat buyers before they calibrate; until then transparent measures,
// pulled towards the whole base while a customer has little history
// (shrink), are both more honest and explainable. Every ratio keeps the
// count it was read from, and a trait with too little evidence is left out
// rather than guessed.
//
// What this package must never infer: gender, religion, health, or a
// customer's finances. Ticket size is read relative to the base to choose
// what to show, never to label anyone as short of money.
package traits

import (
	"math"
	"sort"
	"strings"
	"time"
)

// Attempt statuses, as the package groups them.
const (
	// Delivered gave the customer their card.
	Delivered = "delivered"
	// Refunded was paid, but no card could be bought.
	Refunded = "refunded"
	// Unpaid was started and never paid (cancelled, expired, failed).
	Unpaid = "unpaid"
	// Open can still change; it counts for nothing yet.
	Open = "open"
)

// Interest groups, read from the catalog's categories.
const (
	Games        = "games"
	Connectivity = "connectivity"
	Digital      = "digital"
	Travel       = "travel"
	Bundles      = "bundles"
)

// Interest is the group a catalog category belongs to ("" when unknown).
func Interest(category string) string {
	switch category {
	case "gaming", "game_topup", "game_keys", "steam_gifts":
		return Games
	case "telecom", "intl_topup", "internet":
		return Connectivity
	case "tv", "apps_topup", "gift_cards", "services":
		return Digital
	case "esim":
		return Travel
	case "bundle":
		return Bundles
	}
	return ""
}

// The thresholds. Minimums are counts of evidence below which a trait is not
// read at all.
const (
	// Window is how far back behaviour is read.
	Window = 180 * 24 * time.Hour
	// HalfLife is how fast an old order's weight in an affinity fades.
	HalfLife = 60 * 24 * time.Hour
	// PriorStrength is how many orders' worth of the base's average a
	// customer's own ratio starts from (a Beta prior): with three orders,
	// their own record and the base's weigh about equally.
	PriorStrength = 4.0
	// MinOrders is the orders below which mix traits (brands, deals, time
	// of day) are not read.
	MinOrders = 3
	// MinGaps is the gaps between purchase days below which a rhythm's
	// regularity is not read.
	MinGaps = 3
	// MinAttempts is the checkouts below which hesitation is not read.
	MinAttempts = 3
)

// Customer is one customer to read.
type Customer struct {
	ID        string
	CreatedAt time.Time
	// Campaign is the campaign code that brought them, HeardFrom their own
	// answer to «من أين سمعت عنا؟».
	Campaign  string
	HeardFrom string
}

// Attempt is one checkout a customer started, whatever became of it.
type Attempt struct {
	ID         string
	CustomerID string
	CreatedAt  time.Time
	PaidAt     *time.Time
	// At is when it was delivered (CompletedAt), else CreatedAt.
	At       time.Time
	Status   string
	Brand    string
	Category string
	// Method is the payment method ("" when credit paid it all).
	Method string
	// Total is what the customer paid, in dinars; Discount what an offer
	// took off.
	Total    float64
	Discount float64
	OfferID  string
	// CreditOnly: their credit paid all of it.
	CreditOnly bool
	// Recipient is a stable, one-way fingerprint of the account a card was
	// sent to (a phone number, a player ID); "" for a code card.
	Recipient string
	// Channel is the app build it was bought in (ios, play, apk, web).
	Channel string
}

// Ratio is a share read from N cases, and the same share pulled towards the
// base's (Value) so that two cases do not make a habit.
type Ratio struct {
	Value float64 `json:"value"`
	Raw   float64 `json:"raw"`
	N     int     `json:"n"`
}

// Rhythm is a repeat buyer's own pace.
type Rhythm struct {
	// GapDays is the median gap between purchase days, SpreadDays its
	// median absolute deviation, and Regularity 1 − their coefficient of
	// variation (1 = clockwork, 0 or less = erratic); nil below MinGaps.
	GapDays    float64  `json:"gap_days"`
	SpreadDays float64  `json:"spread_days"`
	Regularity *float64 `json:"regularity,omitempty"`
	// NextAt is when their next order is due on their own pace; LateDays
	// how far past it they are (negative = not yet due).
	NextAt   time.Time `json:"next_at"`
	LateDays float64   `json:"late_days"`
	// Overdue: late by more than twice their usual spread (and a day).
	Overdue bool `json:"overdue"`
}

// Share is one key's share of a customer's orders.
type Share struct {
	Key   string  `json:"key"`
	Share float64 `json:"share"`
}

// Profile is one customer, read.
type Profile struct {
	CustomerID string `json:"customer_id"`
	// Evidence: checkouts started and delivered orders, within Window, and
	// the distinct days they bought on.
	Attempts int `json:"attempts"`
	Orders   int `json:"orders"`
	Visits   int `json:"visits"`

	Rhythm *Rhythm `json:"rhythm,omitempty"`

	// Brands and Interests are shares of delivered orders, largest first.
	// BrandFocus is the top brand's share, Variety the brands' normalized
	// entropy (0 = one brand, 1 = evenly spread); nil below MinOrders.
	Brands     []Share  `json:"brands"`
	Interests  []Share  `json:"interests"`
	BrandFocus *float64 `json:"brand_focus,omitempty"`
	Variety    *float64 `json:"variety,omitempty"`
	// NewBrands is how many brands they bought for the first time in the
	// last 60 days, after an earlier first order.
	NewBrands int `json:"new_brands"`

	// Deals is the share of orders an offer or discount touched.
	Deals *Ratio `json:"deals,omitempty"`
	// Unpaid is the share of settled checkouts never paid, and
	// MinutesToPay the median time from checkout to payment.
	Unpaid       *Ratio   `json:"unpaid,omitempty"`
	MinutesToPay *float64 `json:"minutes_to_pay,omitempty"`
	// Methods is the payment mix; CreditShare the orders credit paid whole.
	Methods     []Share `json:"methods"`
	CreditShare float64 `json:"credit_share"`
	// Refunds is paid orders that gave no card; Burned when the latest
	// paid order was one, and no card came since.
	Refunds int  `json:"refunds"`
	Burned  bool `json:"burned"`
	// LastRefundAt is when the latest of those was refunded.
	LastRefundAt *time.Time `json:"last_refund_at,omitempty"`

	// Channel is the app build of their latest checkout.
	Channel string `json:"channel,omitempty"`

	// Ticket is the median order, and TicketIndex it over the base's
	// median (1 = typical).
	Ticket      float64 `json:"ticket"`
	TicketIndex float64 `json:"ticket_index"`

	// Dayparts: shares by Libyan time of day; Weekend the share on Friday
	// or Saturday. Read from MinOrders.
	Dayparts []Share `json:"dayparts"`
	Weekend  float64 `json:"weekend"`

	// Recipients are distinct accounts they sent cards to; Recipients30 in
	// the last 30 days.
	Recipients   int `json:"recipients"`
	Recipients30 int `json:"recipients_30"`

	Campaign  string `json:"campaign,omitempty"`
	HeardFrom string `json:"heard_from,omitempty"`

	Personas []Persona `json:"personas"`
}

// Base is what the whole customer base looks like, the prior every
// customer's ratios are pulled towards.
type Base struct {
	Deals        float64 `json:"deals"`
	Unpaid       float64 `json:"unpaid"`
	MedianTicket float64 `json:"median_ticket"`
}

// Read reads every listed customer. Attempts of customers not listed, and
// older than Window, are ignored. loc is the time zone dayparts are read in.
func Read(customers []Customer, attempts []Attempt, now time.Time, loc *time.Location) (map[string]*Profile, Base) {
	if loc == nil {
		loc = time.UTC
	}
	listed := make(map[string]Customer, len(customers))
	for _, customer := range customers {
		listed[customer.ID] = customer
	}
	by := map[string][]Attempt{}
	for _, attempt := range attempts {
		if _, ok := listed[attempt.CustomerID]; !ok || now.Sub(attempt.At) > Window {
			continue
		}
		by[attempt.CustomerID] = append(by[attempt.CustomerID], attempt)
	}
	for id := range by {
		sort.Slice(by[id], func(i, j int) bool {
			if !by[id][i].At.Equal(by[id][j].At) {
				return by[id][i].At.Before(by[id][j].At)
			}
			return by[id][i].ID < by[id][j].ID
		})
	}

	base := readBase(by)
	profiles := make(map[string]*Profile, len(customers))
	for _, customer := range customers {
		profile := readOne(customer, by[customer.ID], base, now, loc)
		profile.Personas = personasOf(profile)
		profiles[customer.ID] = profile
	}
	return profiles, base
}

func readBase(by map[string][]Attempt) Base {
	var deals, orders, unpaid, settled int
	var tickets []float64
	for _, list := range by {
		for _, attempt := range list {
			switch attempt.Status {
			case Delivered:
				orders++
				settled++
				tickets = append(tickets, attempt.Total)
				if touchedByDeal(attempt) {
					deals++
				}
			case Refunded:
				settled++
			case Unpaid:
				unpaid++
				settled++
			}
		}
	}
	return Base{Deals: safeRatio(deals, orders), Unpaid: safeRatio(unpaid, settled), MedianTicket: median(tickets)}
}

func readOne(customer Customer, list []Attempt, base Base, now time.Time, loc *time.Location) *Profile {
	p := &Profile{
		CustomerID: customer.ID, Campaign: customer.Campaign, HeardFrom: customer.HeardFrom,
		Brands: []Share{}, Interests: []Share{}, Methods: []Share{}, Dayparts: []Share{}, Personas: []Persona{},
	}
	var delivered []Attempt
	var unpaid, settled, deals, creditOnly int
	var toPay, tickets []float64
	recipients, recent := map[string]bool{}, map[string]bool{}
	lastPaidRefunded := false
	for _, attempt := range list {
		p.Attempts++
		if attempt.Channel != "" {
			p.Channel = attempt.Channel
		}
		if attempt.Status != Open && attempt.PaidAt != nil && attempt.PaidAt.After(attempt.CreatedAt) {
			toPay = append(toPay, attempt.PaidAt.Sub(attempt.CreatedAt).Minutes())
		}
		switch attempt.Status {
		case Delivered:
			settled++
			delivered = append(delivered, attempt)
			tickets = append(tickets, attempt.Total)
			if touchedByDeal(attempt) {
				deals++
			}
			if attempt.CreditOnly {
				creditOnly++
			}
			if attempt.Recipient != "" {
				recipients[attempt.Recipient] = true
				if now.Sub(attempt.At) <= 30*24*time.Hour {
					recent[attempt.Recipient] = true
				}
			}
			lastPaidRefunded = false
		case Refunded:
			settled++
			p.Refunds++
			lastPaidRefunded = true
			refunded := attempt.At
			p.LastRefundAt = &refunded
		case Unpaid:
			settled++
			unpaid++
		}
	}
	p.Orders = len(delivered)
	p.Burned = lastPaidRefunded
	p.Recipients, p.Recipients30 = len(recipients), len(recent)
	p.Ticket = median(tickets)
	if base.MedianTicket > 0 && p.Ticket > 0 {
		p.TicketIndex = p.Ticket / base.MedianTicket
	}
	if settled >= MinAttempts {
		p.Unpaid = shrink(unpaid, settled, base.Unpaid)
	}
	if len(toPay) > 0 {
		value := median(toPay)
		p.MinutesToPay = &value
	}
	if p.Orders > 0 {
		p.CreditShare = float64(creditOnly) / float64(p.Orders)
	}
	if p.Orders >= MinOrders {
		p.Deals = shrink(deals, p.Orders, base.Deals)
	}
	readMix(p, delivered, now, loc)
	p.Rhythm, p.Visits = readRhythm(delivered, now)
	return p
}

// readMix reads what they buy, how they pay and when.
func readMix(p *Profile, delivered []Attempt, now time.Time, loc *time.Location) {
	brands, interests, methods, dayparts := map[string]int{}, map[string]int{}, map[string]int{}, map[string]int{}
	firstSeen := map[string]time.Time{}
	weekend := 0
	for _, order := range delivered {
		brands[order.Brand]++
		if _, seen := firstSeen[order.Brand]; !seen {
			firstSeen[order.Brand] = order.At
		}
		if interest := Interest(order.Category); interest != "" {
			interests[interest]++
		}
		method := order.Method
		if order.CreditOnly || method == "" {
			method = "credit"
		}
		methods[method]++
		local := order.At.In(loc)
		dayparts[daypart(local.Hour())]++
		if day := local.Weekday(); day == time.Friday || day == time.Saturday {
			weekend++
		}
	}
	n := len(delivered)
	p.Brands, p.Interests, p.Methods = shares(brands, n), shares(interests, n), shares(methods, n)
	if n > 0 {
		first := delivered[0].At
		for _, at := range firstSeen {
			if at.After(first) && now.Sub(at) <= 60*24*time.Hour {
				p.NewBrands++
			}
		}
	}
	if n < MinOrders {
		return
	}
	focus := p.Brands[0].Share
	p.BrandFocus = &focus
	variety := normalizedEntropy(brands, n)
	p.Variety = &variety
	p.Dayparts = shares(dayparts, n)
	p.Weekend = float64(weekend) / float64(n)
}

// readRhythm reads a customer's pace from their purchase days (three cards
// in one sitting are one visit).
func readRhythm(delivered []Attempt, now time.Time) (*Rhythm, int) {
	var visits []time.Time
	for _, order := range delivered {
		if len(visits) == 0 || order.At.Sub(visits[len(visits)-1]) >= 24*time.Hour {
			visits = append(visits, order.At)
		}
	}
	if len(visits) < 2 {
		return nil, len(visits)
	}
	gaps := make([]float64, 0, len(visits)-1)
	for i := 1; i < len(visits); i++ {
		gaps = append(gaps, visits[i].Sub(visits[i-1]).Hours()/24)
	}
	gap := median(gaps)
	deviations := make([]float64, len(gaps))
	for i, value := range gaps {
		deviations[i] = math.Abs(value - gap)
	}
	spread := median(deviations)
	last := visits[len(visits)-1]
	next := last.Add(time.Duration(gap * float64(24*time.Hour)))
	late := now.Sub(next).Hours() / 24
	rhythm := &Rhythm{
		GapDays: round2(gap), SpreadDays: round2(spread), NextAt: next, LateDays: round2(late),
		Overdue: late > math.Max(2*spread, 1),
	}
	if len(gaps) >= MinGaps {
		mean, deviation := meanAndDeviation(gaps)
		if mean > 0 {
			regularity := round2(1 - deviation/mean)
			rhythm.Regularity = &regularity
		}
	}
	return rhythm, len(visits)
}

func touchedByDeal(attempt Attempt) bool {
	return attempt.OfferID != "" || attempt.Discount > 0
}

// daypart names a Libyan hour.
func daypart(hour int) string {
	switch {
	case hour >= 5 && hour < 12:
		return "morning"
	case hour >= 12 && hour < 17:
		return "afternoon"
	case hour >= 17 && hour < 22:
		return "evening"
	}
	return "night"
}

// shrink is k of n, pulled towards prior by PriorStrength cases.
func shrink(k, n int, prior float64) *Ratio {
	if n == 0 {
		return nil
	}
	value := (float64(k) + prior*PriorStrength) / (float64(n) + PriorStrength)
	return &Ratio{Value: round2(value), Raw: round2(float64(k) / float64(n)), N: n}
}

func shares(counts map[string]int, n int) []Share {
	out := make([]Share, 0, len(counts))
	if n == 0 {
		return out
	}
	for key, count := range counts {
		out = append(out, Share{Key: key, Share: round2(float64(count) / float64(n))})
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Share != out[j].Share {
			return out[i].Share > out[j].Share
		}
		return out[i].Key < out[j].Key
	})
	return out
}

// normalizedEntropy is Shannon entropy over log(n) (the most n orders can
// spread over): 0 for one brand, 1 for every order a different brand.
func normalizedEntropy(counts map[string]int, n int) float64 {
	if n < 2 || len(counts) < 2 {
		return 0
	}
	entropy := 0.0
	for _, count := range counts {
		share := float64(count) / float64(n)
		entropy -= share * math.Log(share)
	}
	return round2(entropy / math.Log(float64(n)))
}

func median(values []float64) float64 {
	if len(values) == 0 {
		return 0
	}
	sorted := append([]float64(nil), values...)
	sort.Float64s(sorted)
	middle := len(sorted) / 2
	if len(sorted)%2 == 1 {
		return sorted[middle]
	}
	return (sorted[middle-1] + sorted[middle]) / 2
}

func meanAndDeviation(values []float64) (float64, float64) {
	sum := 0.0
	for _, value := range values {
		sum += value
	}
	mean := sum / float64(len(values))
	squares := 0.0
	for _, value := range values {
		squares += (value - mean) * (value - mean)
	}
	return mean, math.Sqrt(squares / float64(len(values)))
}

func safeRatio(k, n int) float64 {
	if n == 0 {
		return 0
	}
	return float64(k) / float64(n)
}

func round2(value float64) float64 { return math.Round(value*100) / 100 }

// StatusOf groups a relay order status.
func StatusOf(status string) string {
	switch strings.ToLower(status) {
	case "delivered":
		return Delivered
	case "refunded":
		return Refunded
	case "cancelled", "expired", "failed":
		return Unpaid
	}
	return Open
}
