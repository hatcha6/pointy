package cardsweb

import (
	"net/http"
	"net/url"
	"strconv"
	"strings"
)

// The eSIM shelf's pages, as a chat app previews them and a search engine
// lists them: the shelf, each destination, and each plan of a destination.
// They are sent only while eSIMs are on sale to everyone; until then the
// addresses answer as the shelf, unlisted.

const (
	esimShelfShare = "شرائح eSIM للسفر"
	esimPerks      = "تثبّتها بلمسة، بلا شريحة بلاستيكية"
)

// PreviewESIM is one eSIM destination as its link's preview shows it.
type PreviewESIM struct {
	Name string
	// Names is its name in the other languages ("en", "fr").
	Names map[string]string
	// Kind is "local", "regional" or "global".
	Kind string
	// Country is a local destination's ISO code; empty for a region.
	Country string
	// Countries is how many countries a region reaches.
	Countries int
	// PromoBadge is the running promotion's own words; PromoPercent, when
	// it has none, what it takes off (lang.go words it). Both empty: none.
	PromoBadge   string
	PromoPercent int
	// Plans are on sale, cheapest first is not promised.
	Plans []PreviewESIMPlan
}

// PreviewESIMPlan is one plan at the price a customer pays now.
type PreviewESIMPlan struct {
	ID string
	// Data is the plan's size as sold ("1 GB").
	Data      string
	Days      int
	Unlimited bool
	Price     string
}

func esimPath(key string) string { return "/esim/" + url.PathEscape(key) }

func esimPlanPath(key, plan string) string { return esimPath(key) + "/" + url.PathEscape(plan) }

// esimDays is "7 أيام", "30 يوماً".
func esimDays(days int) string {
	switch {
	case days == 1:
		return "يوم واحد"
	case days == 2:
		return "يومان"
	case days >= 3 && days <= 10:
		return strconv.Itoa(days) + " أيام"
	}
	return strconv.Itoa(days) + " يوماً"
}

func esimPlanName(plan PreviewESIMPlan) string { return pages{lang: "ar"}.esimPlanName(plan) }

// esimPlanName is a plan in the page's language: "1 GB · 7 days".
func (p pages) esimPlanName(plan PreviewESIMPlan) string {
	data := plan.Data
	if plan.Unlimited {
		data = p.say("بيانات غير محدودة", "Unlimited data", "Données illimitées")
	}
	days := esimDays(plan.Days)
	switch p.lang {
	case "en":
		days = strconv.Itoa(plan.Days) + " days"
		if plan.Days == 1 {
			days = "1 day"
		}
	case "fr":
		days = strconv.Itoa(plan.Days) + " jours"
		if plan.Days == 1 {
			days = "1 jour"
		}
	}
	return data + " · " + days
}

// esimShelfShare and esimPerks in the page's language.
func (p pages) esimShelfShare() string {
	return p.say(esimShelfShare, "Travel eSIMs", "eSIM de voyage")
}

func (p pages) esimPerks() string {
	return p.say(esimPerks, "installed in a tap, no plastic SIM", "installée en un geste, sans carte SIM plastique")
}

// payOnline closes an eSIM page's description.
func (p pages) payOnline() string {
	return p.say(". ادفع إلكترونياً من "+siteName+".", ". Pay online on "+siteLatinName+".", ". Payez en ligne sur Daftar Cartes.")
}

// esimPrices is the plans' price range.
func esimPrices(plans []PreviewESIMPlan) priceRange {
	items := make([]PreviewItem, 0, len(plans))
	for _, plan := range plans {
		items = append(items, PreviewItem{Price: plan.Price, Available: true})
	}
	return pricesOf(items)
}

// esimKeys are the destinations in the shelf's order.
func (p pages) esimKeys() []string {
	keys := make([]string, 0, len(p.shelf.ESIMs))
	for _, key := range p.shelf.ESIMOrder {
		if _, ok := p.shelf.ESIMs[key]; ok {
			keys = append(keys, key)
		}
	}
	return keys
}

// esim is the page at rest: "" the shelf, "turkey" a destination,
// "turkey/ea.PTR1G7" one of its plans.
func (p pages) esim(rest string) webPage {
	if len(p.shelf.ESIMs) == 0 {
		// Not on sale to everyone: the address opens the app, unlisted.
		page := p.plain()
		page.noindex = true
		return page
	}
	key, planID, _ := strings.Cut(strings.Trim(rest, "/"), "/")
	if key == "" {
		return p.esimShelf()
	}
	destination, ok := p.shelf.ESIMs[key]
	if !ok {
		return p.missing()
	}
	return p.esimDestination(key, destination, planID)
}

func (p pages) esimShelf() webPage {
	currency := p.shelf.Currency
	low := ""
	var lowest float64
	for _, destination := range p.shelf.ESIMs {
		prices := esimPrices(destination.Plans)
		if value, err := strconv.ParseFloat(prices.low, 64); err == nil && (low == "" || value < lowest) {
			low, lowest = prices.low, value
		}
	}
	count := strconv.Itoa(len(p.shelf.ESIMs))
	page := webPage{
		status:     http.StatusOK,
		canonical:  p.at("/esim"),
		picture:    p.h.previews.esimPicture(""),
		shareTitle: p.esimShelfShare(),
		title: p.esimShelfShare() + p.say(": إنترنت في "+count+" وجهة", ": internet in "+count+" destinations",
			" : internet dans "+count+" destinations") + " | " + p.site(),
		description: p.say("إنترنت فور وصولك في "+count+" وجهة حول العالم: اختر وجهتك و"+esimPerks,
			"Internet as soon as you land in "+count+" destinations worldwide: choose yours, "+p.esimPerks(),
			"Internet dès l’arrivée dans "+count+" destinations : choisissez la vôtre, "+p.esimPerks()) +
			p.priced(p.say(". الباقات تبدأ من ", ". Plans from ", ". Forfaits dès "), low, currency) + p.payOnline(),
	}
	keys := p.esimKeys()
	list := make([]map[string]any, 0, len(keys))
	for i, key := range keys {
		list = append(list, map[string]any{
			"@type": "ListItem", "position": i + 1,
			"name": p.say("شريحة eSIM ", "eSIM ", "eSIM ") + p.esimName(p.shelf.ESIMs[key]), "url": p.origin + p.at(esimPath(key)),
		})
	}
	page.schema = []map[string]any{
		{
			"@type": "CollectionPage", "@id": p.origin + page.canonical, "url": p.origin + page.canonical,
			"name": page.title, "description": page.description, "inLanguage": p.lang,
			"isPartOf":   map[string]any{"@id": p.origin + "/#site"},
			"mainEntity": map[string]any{"@type": "ItemList", "itemListElement": list},
		},
		p.breadcrumbs([]crumb{p.homeCrumb(), {p.esimShelfShare(), page.canonical}}),
	}
	return page
}

// esimDestination is a destination's page, or one plan's when planID names
// one on sale; an unknown plan is listed as its destination.
func (p pages) esimDestination(key string, destination PreviewESIM, planID string) webPage {
	currency := p.shelf.Currency
	picture := p.h.previews.esimPicture(destination.Country)
	place := p.esimName(destination)
	name := p.say("شريحة eSIM ", "eSIM ", "eSIM ") + place
	page := webPage{status: http.StatusOK, canonical: p.at(esimPath(key)), picture: picture}
	crumbs := []crumb{p.homeCrumb(), {p.esimShelfShare(), p.at("/esim")}, {place, page.canonical}}
	reach := p.say("إنترنت في "+place+" فور وصولك", "Internet in "+place+" as soon as you land",
		"Internet en "+place+" dès l’arrivée")
	if destination.Kind != "local" && destination.Countries > 1 {
		countries := strconv.Itoa(destination.Countries)
		reach = p.say("إنترنت في "+countries+" دولة بشريحة واحدة ("+place+")",
			"Internet in "+countries+" countries with one eSIM ("+place+")",
			"Internet dans "+countries+" pays avec une seule eSIM ("+place+")")
	}
	promo := ""
	if badge := p.promoBadge(destination); badge != "" {
		promo = " · " + badge
	}
	product := map[string]any{
		"@type":    "Product",
		"image":    []string{p.origin + "/" + picture},
		"brand":    map[string]any{"@type": "Brand", "name": siteName},
		"category": p.esimShelfShare(),
	}

	var chosen *PreviewESIMPlan
	for i := range destination.Plans {
		if planID != "" && destination.Plans[i].ID == planID {
			chosen = &destination.Plans[i]
		}
	}
	if chosen != nil {
		plan := *chosen
		planName := p.esimPlanName(plan)
		page.canonical = p.at(esimPlanPath(key, plan.ID))
		crumbs = append(crumbs, crumb{planName, page.canonical})
		page.shareTitle = name + " · " + planName + p.priced(" · ", plan.Price, currency) + promo
		page.title = name + " " + planName + p.priced(p.say(" بسعر ", " for ", " à "), plan.Price, currency) + " | " + p.site()
		page.description = reach + p.say(": باقة ", ": the ", " : le forfait ") + planName + p.say("", " plan", "") +
			p.priced(p.say(" بسعر ", " for ", " à "), plan.Price, currency) + p.say("، ", ", ", ", ") + p.esimPerks() + p.payOnline()
		page.offer = &offer{price: plan.Price, currency: currency, available: true}
		product["name"] = name + " " + planName
		product["sku"] = plan.ID
		product["offers"] = map[string]any{
			"@type": "Offer", "url": p.origin + page.canonical,
			"price": plan.Price, "priceCurrency": currency,
			"availability":  "https://schema.org/InStock",
			"itemCondition": "https://schema.org/NewCondition",
			"seller":        map[string]any{"@id": p.origin + "/#org"},
		}
	} else {
		prices := esimPrices(destination.Plans)
		plans := strconv.Itoa(len(destination.Plans))
		page.shareTitle = name + p.priced(p.say(" · من ", " · from ", " · dès "), prices.low, currency) + promo
		page.title = name + p.say(": باقات إنترنت للسفر", ": travel internet plans", " : forfaits internet de voyage") +
			p.priced(p.say(" من ", " from ", " dès "), prices.low, currency) + " | " + p.site()
		page.description = reach + p.say(": "+plans+" باقة", ": "+plans+" plans", " : "+plans+" forfaits") +
			p.priced(p.say(" تبدأ من ", " from ", " dès "), prices.low, currency) + p.say("، ", ", ", ", ") + p.esimPerks() + p.payOnline()
		product["name"] = name
		if prices.count > 0 {
			page.offer = &offer{price: prices.low, currency: currency, available: true}
			product["offers"] = map[string]any{
				"@type": "AggregateOffer", "url": p.origin + page.canonical,
				"lowPrice": prices.low, "highPrice": prices.high, "priceCurrency": currency,
				"offerCount": prices.count, "availability": "https://schema.org/InStock",
				"seller": map[string]any{"@id": p.origin + "/#org"},
			}
		}
	}
	product["@id"] = p.origin + page.canonical + "#product"
	product["url"] = p.origin + page.canonical
	product["description"] = page.description
	page.schema = []map[string]any{product, p.organization(), p.breadcrumbs(crumbs)}
	return page
}
