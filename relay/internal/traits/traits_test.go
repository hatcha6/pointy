package traits

import (
	"fmt"
	"testing"
	"time"
)

var now = time.Date(2026, 12, 7, 12, 0, 0, 0, time.UTC)

func days(n float64) time.Time { return now.Add(-time.Duration(n * float64(24*time.Hour))) }

type order struct {
	customer, brand, category string
	ago                       float64
	status                    string
	total, discount           float64
	recipient                 string
	creditOnly                bool
}

func attempts(orders ...order) []Attempt {
	out := make([]Attempt, 0, len(orders))
	for i, o := range orders {
		at := days(o.ago)
		status := o.status
		if status == "" {
			status = Delivered
		}
		total := o.total
		if total == 0 {
			total = 10
		}
		attempt := Attempt{
			ID: fmt.Sprintf("o%03d", i), CustomerID: o.customer, CreatedAt: at, At: at, Status: status,
			Brand: o.brand, Category: o.category, Total: total, Discount: o.discount,
			Recipient: o.recipient, CreditOnly: o.creditOnly, Method: "dafa_sadad",
		}
		if status == Delivered || status == Refunded {
			paid := at.Add(3 * time.Minute)
			attempt.PaidAt = &paid
		}
		out = append(out, attempt)
	}
	return out
}

func customers(ids ...string) []Customer {
	out := make([]Customer, 0, len(ids))
	for _, id := range ids {
		out = append(out, Customer{ID: id, CreatedAt: days(170)})
	}
	return out
}

func read(t *testing.T, list []Attempt, ids ...string) map[string]*Profile {
	t.Helper()
	profiles, _ := Read(customers(ids...), list, now, time.UTC)
	return profiles
}

func TestRoutineLoyalGamer(t *testing.T) {
	var list []order
	for i := 0; i < 6; i++ {
		list = append(list, order{customer: "a", brand: "pubg", category: "game_topup", ago: float64(5 + 7*i)})
	}
	p := read(t, attempts(list...), "a")["a"]
	for _, key := range []string{Routine, BrandLoyal, Gamer} {
		if !p.Has(key) {
			t.Fatalf("want persona %s, got %+v", key, p.Personas)
		}
	}
	if p.Rhythm == nil || p.Rhythm.GapDays != 7 || p.Rhythm.Overdue {
		t.Fatalf("rhythm = %+v", p.Rhythm)
	}
	if p.Has(Explorer) || p.Has(DealSeeker) {
		t.Fatalf("unexpected personas %+v", p.Personas)
	}
}

func TestOverdueAgainstOwnPace(t *testing.T) {
	// Weekly for a month, then silent for three weeks.
	list := []order{}
	for i := 0; i < 4; i++ {
		list = append(list, order{customer: "a", brand: "libyana", category: "telecom", ago: float64(21 + 7*i)})
	}
	p := read(t, attempts(list...), "a")["a"]
	if !p.Has(Overdue) || p.Rhythm.LateDays != 14 {
		t.Fatalf("want overdue by 14 days, got %+v %+v", p.Rhythm, p.Personas)
	}
	if !p.Has(Connected) {
		t.Fatalf("want connected, got %+v", p.Personas)
	}
}

func TestTooLittleEvidenceIsNotRead(t *testing.T) {
	p := read(t, attempts(
		order{customer: "a", brand: "x", ago: 3, discount: 2},
		order{customer: "a", brand: "y", ago: 1, discount: 2},
	), "a")["a"]
	if p.Deals != nil || p.BrandFocus != nil || p.Variety != nil || len(p.Dayparts) != 0 {
		t.Fatalf("two orders must not read mix traits: %+v", p)
	}
	if p.Has(DealSeeker) {
		t.Fatalf("two discounted orders are not a deal seeker")
	}
}

func TestDealSeekerIsShrunkTowardsBase(t *testing.T) {
	var list []order
	// Base: ten customers who never use deals.
	for i := 0; i < 10; i++ {
		for j := 0; j < 3; j++ {
			list = append(list, order{customer: fmt.Sprintf("b%d", i), brand: "x", ago: float64(10 + j)})
		}
	}
	// Three of three orders on a deal: raw 1.0, but the base pulls it down.
	for j := 0; j < 3; j++ {
		list = append(list, order{customer: "few", brand: "x", ago: float64(10 + j), discount: 1})
	}
	// Eight of eight: enough evidence to stand.
	for j := 0; j < 8; j++ {
		list = append(list, order{customer: "many", brand: "x", ago: float64(10 + j), discount: 1})
	}
	ids := []string{"few", "many"}
	for i := 0; i < 10; i++ {
		ids = append(ids, fmt.Sprintf("b%d", i))
	}
	profiles := read(t, attempts(list...), ids...)
	if profiles["few"].Deals.Raw != 1 || profiles["few"].Has(DealSeeker) {
		t.Fatalf("few: %+v %+v", profiles["few"].Deals, profiles["few"].Personas)
	}
	if !profiles["many"].Has(DealSeeker) {
		t.Fatalf("many: %+v", profiles["many"].Deals)
	}
}

func TestHesitantAndBurned(t *testing.T) {
	p := read(t, attempts(
		order{customer: "a", brand: "x", ago: 9},
		order{customer: "a", brand: "x", ago: 8, status: Unpaid},
		order{customer: "a", brand: "x", ago: 7, status: Unpaid},
		order{customer: "a", brand: "x", ago: 6, status: Unpaid},
		order{customer: "a", brand: "x", ago: 5, status: Unpaid},
		order{customer: "a", brand: "x", ago: 4, status: Refunded},
		order{customer: "a", brand: "x", ago: 3, status: Open},
	), "a")["a"]
	if !p.Has(Hesitant) || !p.Has(Burned) {
		t.Fatalf("want hesitant and burned, got %+v (unpaid %+v)", p.Personas, p.Unpaid)
	}
	if p.Attempts != 7 || p.Orders != 1 || p.Refunds != 1 {
		t.Fatalf("counts: %+v", p)
	}
}

func TestDeliveryAfterRefundHeals(t *testing.T) {
	p := read(t, attempts(
		order{customer: "a", brand: "x", ago: 5, status: Refunded},
		order{customer: "a", brand: "x", ago: 2},
	), "a")["a"]
	if p.Has(Burned) {
		t.Fatal("a card after the refund is not burned")
	}
}

func TestProviderAndReseller(t *testing.T) {
	var list []order
	for i := 0; i < 3; i++ {
		list = append(list, order{customer: "family", brand: "libyana", ago: float64(10 * i), recipient: fmt.Sprint("r", i)})
	}
	for i := 0; i < 9; i++ {
		list = append(list, order{customer: "shop", brand: "libyana", ago: float64(i), recipient: fmt.Sprint("s", i)})
	}
	profiles := read(t, attempts(list...), "family", "shop")
	if !profiles["family"].Has(Provider) || profiles["family"].Has(PossibleReseller) {
		t.Fatalf("family: %+v", profiles["family"].Personas)
	}
	if !profiles["shop"].Has(PossibleReseller) || profiles["shop"].Has(Provider) {
		t.Fatalf("shop: %+v", profiles["shop"].Personas)
	}
}

func TestNightOwlInLibyanTime(t *testing.T) {
	tripoli := time.FixedZone("EET", 2*60*60)
	var list []Attempt
	for i := 0; i < 3; i++ {
		// 21:30 UTC is 23:30 in Tripoli.
		at := time.Date(2026, 12, 1+i, 21, 30, 0, 0, time.UTC)
		list = append(list, Attempt{ID: fmt.Sprint(i), CustomerID: "a", CreatedAt: at, At: at, Status: Delivered, Brand: "x", Total: 5})
	}
	profiles, _ := Read(customers("a"), list, now, tripoli)
	if !profiles["a"].Has(NightOwl) {
		t.Fatalf("want night owl, got %+v", profiles["a"].Dayparts)
	}
	profiles, _ = Read(customers("a"), list, now, time.UTC)
	if profiles["a"].Has(NightOwl) {
		t.Fatal("21:30 UTC is evening in UTC")
	}
}

func TestOldOrdersAreOutsideTheWindow(t *testing.T) {
	p := read(t, attempts(order{customer: "a", brand: "x", ago: 400}), "a")["a"]
	if p.Orders != 0 || p.Attempts != 0 {
		t.Fatalf("old order counted: %+v", p)
	}
}

func TestRecommender(t *testing.T) {
	list := attempts(
		order{customer: "a", brand: "libyana", ago: 1},
		order{customer: "a", brand: "pubg", ago: 2},
		order{customer: "b", brand: "libyana", ago: 3},
		order{customer: "b", brand: "pubg", ago: 4},
		order{customer: "c", brand: "madar", ago: 5},
		order{customer: "c", brand: "madar", ago: 6},
		order{customer: "d", brand: "libyana", ago: 7},
		order{customer: "e", brand: "madar", ago: 8},
	)
	r := NewRecommender(list, now)
	picks := r.For("d", 3, nil)
	if len(picks) != 3 || picks[0] != (Pick{Brand: "libyana", Score: picks[0].Score, Why: "again"}) {
		t.Fatalf("picks = %+v", picks)
	}
	if picks[1].Brand != "pubg" || picks[1].Why != "together" {
		t.Fatalf("want pubg bought together, got %+v", picks)
	}
	if picks[2].Brand != "madar" || picks[2].Why != "popular" {
		t.Fatalf("want madar popular, got %+v", picks)
	}
	cold := r.For("nobody", 2, func(brand string) bool { return brand != "libyana" })
	if len(cold) != 2 || cold[0].Brand != "madar" || cold[0].Why != "popular" {
		t.Fatalf("cold = %+v", cold)
	}
}
