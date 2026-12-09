package traits

import (
	"math"
	"sort"
	"time"
)

// Recommender ranks brands for one customer, the start of a personal shelf.
//
// Three sources, in the order of what works for a cards app: buying again
// (a top-up buyer wants the same network, not a new idea), brands bought by
// the customers who buy what they buy (item-to-item lift, Amazon's classic,
// with a minimum support so two customers make no pattern), then what is
// popular lately (the cold start). Each pick says which source chose it.
type Recommender struct {
	// weight is each customer's recency-weighted orders per brand.
	weight map[string]map[string]float64
	// buyers is the customers per brand, together the customers per pair.
	buyers   map[string]int
	together map[[2]string]int
	total    int
	popular  []string
}

// Pick is one recommended brand.
type Pick struct {
	Brand string  `json:"brand"`
	Score float64 `json:"score"`
	// Why: "again", "together" or "popular".
	Why string `json:"why"`
}

// The recommender's thresholds.
const (
	// MinSupport is the customers a pair of brands must share to count.
	MinSupport = 2
	// PopularFor is the window popularity is read over.
	PopularFor = 30 * 24 * time.Hour
)

// NewRecommender learns from delivered attempts.
func NewRecommender(attempts []Attempt, now time.Time) *Recommender {
	r := &Recommender{
		weight: map[string]map[string]float64{}, buyers: map[string]int{}, together: map[[2]string]int{},
	}
	popularity := map[string]int{}
	for _, attempt := range attempts {
		if attempt.Status != Delivered || attempt.Brand == "" {
			continue
		}
		age := now.Sub(attempt.At)
		if r.weight[attempt.CustomerID] == nil {
			r.weight[attempt.CustomerID] = map[string]float64{}
		}
		r.weight[attempt.CustomerID][attempt.Brand] += math.Pow(0.5, float64(age)/float64(HalfLife))
		if age <= PopularFor {
			popularity[attempt.Brand]++
		}
	}
	r.total = len(r.weight)
	for _, brands := range r.weight {
		keys := sortedKeys(brands)
		for i, a := range keys {
			r.buyers[a]++
			for _, b := range keys[i+1:] {
				r.together[[2]string{a, b}]++
			}
		}
	}
	r.popular = sortedByCount(popularity)
	return r
}

// For ranks up to limit brands for customerID, keeping only those allowed
// says may be shown (nil allows all): the shelf differs by app build.
func (r *Recommender) For(customerID string, limit int, allowed func(brand string) bool) []Pick {
	ok := func(brand string) bool { return allowed == nil || allowed(brand) }
	picked := map[string]bool{}
	out := []Pick{}
	push := func(pick Pick) {
		if len(out) < limit && !picked[pick.Brand] && ok(pick.Brand) {
			picked[pick.Brand] = true
			out = append(out, pick)
		}
	}
	own := r.weight[customerID]
	for _, brand := range sortedByWeight(own) {
		push(Pick{Brand: brand, Score: round2(own[brand]), Why: "again"})
	}
	if len(own) > 0 {
		scores := map[string]float64{}
		for a, weight := range own {
			for b := range r.buyers {
				if own[b] > 0 {
					continue
				}
				if lift := r.lift(a, b); lift > 1 {
					scores[b] += weight * lift
				}
			}
		}
		for _, brand := range sortedByWeight(scores) {
			push(Pick{Brand: brand, Score: round2(scores[brand]), Why: "together"})
		}
	}
	for _, brand := range r.popular {
		push(Pick{Brand: brand, Why: "popular"})
	}
	return out
}

// lift is how much likelier a buyer of a is to buy b than anyone is; zero
// below MinSupport.
func (r *Recommender) lift(a, b string) float64 {
	pair := [2]string{a, b}
	if b < a {
		pair = [2]string{b, a}
	}
	both := r.together[pair]
	if both < MinSupport || r.total == 0 {
		return 0
	}
	return float64(both) * float64(r.total) / (float64(r.buyers[a]) * float64(r.buyers[b]))
}

func sortedKeys(values map[string]float64) []string {
	keys := make([]string, 0, len(values))
	for key := range values {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	return keys
}

func sortedByWeight(values map[string]float64) []string {
	keys := sortedKeys(values)
	sort.SliceStable(keys, func(i, j int) bool { return values[keys[i]] > values[keys[j]] })
	return keys
}

func sortedByCount(values map[string]int) []string {
	keys := make([]string, 0, len(values))
	for key := range values {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	sort.SliceStable(keys, func(i, j int) bool { return values[keys[i]] > values[keys[j]] })
	return keys
}
