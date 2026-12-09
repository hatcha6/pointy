package traits

import "strconv"

// Persona is a label a customer earned, with the figures that earned it
// (by name, as decimals), so the console can say why. A customer can hold
// several, or none.
type Persona struct {
	Key    string            `json:"key"`
	Values map[string]string `json:"values"`
}

// The personas. They are internal: for the console and for choosing what to
// send or show, never shown to the customer themselves.
const (
	// Gamer: games are most of what they buy.
	Gamer = "gamer"
	// Connected: top-ups and internet are most of what they buy.
	Connected = "connected"
	// Traveler: bought an eSIM.
	Traveler = "traveler"
	// DealSeeker: offers drive their orders more than the base's.
	DealSeeker = "deal_seeker"
	// BrandLoyal: one brand is nearly all they buy.
	BrandLoyal = "brand_loyal"
	// Explorer: spread over many brands, or trying new ones lately.
	Explorer = "explorer"
	// Routine: buys on a regular clock.
	Routine = "routine"
	// Overdue: past their own usual gap by more than their usual spread.
	Overdue = "overdue"
	// NightOwl: buys mostly late at night.
	NightOwl = "night_owl"
	// Hesitant: starts checkouts they do not pay.
	Hesitant = "hesitant"
	// Provider: sends cards to several accounts (family, friends).
	Provider = "provider"
	// PossibleReseller: sends to many accounts in a month; worth a look.
	PossibleReseller = "possible_reseller"
	// Burned: their last paid order gave no card, and none came since.
	Burned = "burned"
	// BigTicket: their usual order is far above the base's.
	BigTicket = "big_ticket"
	// CreditUser: mostly pays with their app credit.
	CreditUser = "credit_user"
)

// PersonaKeys are every persona, in the order they are shown.
var PersonaKeys = []string{
	Burned, Overdue, Hesitant, Routine, DealSeeker, BrandLoyal, Explorer, Gamer, Connected, Traveler,
	Provider, PossibleReseller, BigTicket, CreditUser, NightOwl,
}

// KnownPersona reports whether key names a persona.
func KnownPersona(key string) bool {
	for _, known := range PersonaKeys {
		if known == key {
			return true
		}
	}
	return false
}

// The persona thresholds.
const (
	InterestShare   = 0.6
	DealShare       = 0.6
	LoyalFocus      = 0.8
	LoyalOrders     = 4
	ExplorerBrands  = 4
	ExplorerVariety = 0.7
	ExplorerNew     = 2
	RoutineAbove    = 0.5
	NightShare      = 0.6
	HesitantShare   = 0.5
	ProviderTo      = 3
	ResellerTo30    = 8
	BigTicketIndex  = 2.0
	CreditShareMost = 0.5
)

func personasOf(p *Profile) []Persona {
	out := []Persona{}
	add := func(key string, values map[string]string) {
		out = append(out, Persona{Key: key, Values: values})
	}
	if p.Burned {
		add(Burned, map[string]string{"refunds": itoa(p.Refunds)})
	}
	if r := p.Rhythm; r != nil && r.Overdue && p.Visits >= 3 {
		add(Overdue, map[string]string{"late_days": ftoa(r.LateDays), "gap_days": ftoa(r.GapDays)})
	}
	if p.Unpaid != nil && p.Unpaid.Value >= HesitantShare {
		add(Hesitant, map[string]string{"unpaid": ftoa(p.Unpaid.Raw), "checkouts": itoa(p.Unpaid.N)})
	}
	if r := p.Rhythm; r != nil && r.Regularity != nil && *r.Regularity >= RoutineAbove {
		add(Routine, map[string]string{"gap_days": ftoa(r.GapDays), "regularity": ftoa(*r.Regularity)})
	}
	if p.Deals != nil && p.Deals.Value >= DealShare {
		add(DealSeeker, map[string]string{"deals": ftoa(p.Deals.Raw), "orders": itoa(p.Deals.N)})
	}
	if p.BrandFocus != nil && *p.BrandFocus >= LoyalFocus && p.Orders >= LoyalOrders {
		add(BrandLoyal, map[string]string{"brand": p.Brands[0].Key, "share": ftoa(*p.BrandFocus)})
	}
	if (p.Variety != nil && len(p.Brands) >= ExplorerBrands && *p.Variety >= ExplorerVariety) || p.NewBrands >= ExplorerNew {
		add(Explorer, map[string]string{"brands": itoa(len(p.Brands)), "new_brands": itoa(p.NewBrands)})
	}
	if p.Orders >= 2 {
		for _, interest := range p.Interests {
			if interest.Share < InterestShare {
				break
			}
			switch interest.Key {
			case Games:
				add(Gamer, map[string]string{"share": ftoa(interest.Share)})
			case Connectivity:
				add(Connected, map[string]string{"share": ftoa(interest.Share)})
			}
		}
	}
	for _, interest := range p.Interests {
		if interest.Key == Travel {
			add(Traveler, map[string]string{"share": ftoa(interest.Share)})
		}
	}
	if p.Recipients30 >= ResellerTo30 {
		add(PossibleReseller, map[string]string{"recipients_30": itoa(p.Recipients30)})
	} else if p.Recipients >= ProviderTo {
		add(Provider, map[string]string{"recipients": itoa(p.Recipients)})
	}
	if p.Orders >= 2 && p.TicketIndex >= BigTicketIndex {
		add(BigTicket, map[string]string{"ticket": ftoa(p.Ticket), "index": ftoa(p.TicketIndex)})
	}
	if p.Orders >= MinOrders && p.CreditShare >= CreditShareMost {
		add(CreditUser, map[string]string{"share": ftoa(p.CreditShare)})
	}
	if len(p.Dayparts) > 0 {
		for _, part := range p.Dayparts {
			if part.Key == "night" && part.Share >= NightShare {
				add(NightOwl, map[string]string{"share": ftoa(part.Share)})
			}
		}
	}
	return out
}

// Has reports whether p holds the persona key.
func (p *Profile) Has(key string) bool {
	for _, persona := range p.Personas {
		if persona.Key == key {
			return true
		}
	}
	return false
}

func itoa(value int) string { return strconv.Itoa(value) }

func ftoa(value float64) string { return strconv.FormatFloat(value, 'f', -1, 64) }
