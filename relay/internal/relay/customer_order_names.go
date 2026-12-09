package relay

import (
	"context"
	"net/http"
	"strconv"
	"strings"

	"pointy/relay/internal/control"
	"pointy/relay/internal/vouchers"
)

// orderNames names orders in a language other than Arabic. An order keeps
// the Arabic name it was placed under (receipts, books, the console); the
// customer's own screens and pushes name it again from today's shelf in their
// language, and fall back to that Arabic name for anything the shelf no
// longer knows.
type orderNames struct {
	lang  string
	words map[string]string
	// items is each card item's brand and country, by item key.
	items map[string][2]string
	esim  *esimCatalog
}

// orderNamesIn reads what naming orders in lang takes; nil for Arabic, and
// nil when the shelf cannot be read (the stored names then stand).
func (s HTTPServer) orderNamesIn(ctx context.Context, lang string) *orderNames {
	lang = control.CustomerLanguage(lang)
	if lang == "ar" {
		return nil
	}
	names := &orderNames{lang: lang, items: map[string][2]string{}, esim: s.esimCatalogNow(ctx)}
	if store, ok := s.voucherStore(); ok && s.Vouchers.Configured() {
		words, err := s.shelfWordsNow(ctx, store)
		if err != nil {
			s.logger().Warn("naming orders: the shelf is unreadable", "error", err)
			return nil
		}
		names.words = words.pack(lang).Strings
		names.items = words.items
	}
	return names
}

// name is order's name in the language; the stored name when n is nil or the
// order is not on today's shelf.
func (n *orderNames) name(order control.CustomerOrder) string {
	if n == nil {
		return order.ItemName
	}
	if item, ok := parseESIMItem(order.ItemKey); ok {
		return n.esimName(order, item)
	}
	if len(order.Bundle) > 0 {
		return n.bundleName(order)
	}
	if name, ok := n.cardName(order.ItemKey); ok {
		return name
	}
	return order.ItemName
}

// cardName is a card item as Located.Name puts it: brand · country · label.
func (n *orderNames) cardName(itemKey string) (string, bool) {
	place, ok := n.items[itemKey]
	if !ok {
		return "", false
	}
	brand := n.words[catalogStringID("brand", "name", place[0])]
	if brand == "" {
		return "", false
	}
	parts := []string{brand}
	if code := place[1]; code != "" {
		country := n.words[catalogStringID("country", "name", code)]
		if country == "" {
			country = countryNameDefaults(code)[n.lang]
		}
		if country != "" {
			parts = append(parts, country)
		}
	}
	if label := n.words[catalogStringID("item", "label", place[0], itemKey)]; label != "" {
		parts = append(parts, label)
	}
	return strings.Join(parts, " · "), true
}

// bundleName is the bundle's name and its cards' labels, as the order was
// named when placed.
func (n *orderNames) bundleName(order control.CustomerOrder) string {
	key := strings.TrimPrefix(order.BrandKey, "bundle:")
	name := n.words[catalogStringID("bundle", "name", key)]
	if name == "" {
		return order.ItemName
	}
	labels := make([]string, 0, len(order.Bundle))
	for _, card := range order.Bundle {
		label := n.words[catalogStringID("item", "label", card.Brand, card.Item)]
		if label == "" {
			return order.ItemName
		}
		labels = append(labels, label)
	}
	return name + " · " + strings.Join(labels, " + ")
}

// esimName names an eSIM plan from today's eSIM catalog, or, for a plan it
// no longer lists (and every top-up), from the stored Arabic name.
func (n *orderNames) esimName(order control.CustomerOrder, item esimItem) string {
	if n.esim != nil {
		if destination, plan, ok := n.esim.find(item.PackageID); ok {
			return esimOrderNameIn(n.lang, esimDestinationName(destination, n.lang), plan)
		}
	}
	return n.esimNameFromStored(order)
}

// esimNameFromStored reads back what esimOrderName wrote in Arabic
// ("destination · amount · days") and writes it in the language.
func (n *orderNames) esimNameFromStored(order control.CustomerOrder) string {
	parts := strings.Split(order.ItemName, " · ")
	if len(parts) < 2 || len(parts) > 3 {
		return order.ItemName
	}
	destination := parts[0]
	_, country, _ := strings.Cut(order.BrandKey, ":")
	var names map[string]string
	if n.esim != nil {
		for _, known := range n.esim.Destinations {
			if known.Name == destination {
				names, country = known.Names, firstNonEmpty(country, known.Country)
				break
			}
		}
	}
	plan := esimPlan{Data: strings.Trim(parts[1], "\u2066\u2069")}
	if parts[1] == esimUnlimitedIn("ar") {
		plan.Unlimited = true
	}
	if len(parts) == 3 {
		days, ok := arabicDaysBack(parts[2])
		if !ok {
			return order.ItemName
		}
		plan.Days = days
	}
	return esimOrderNameIn(n.lang, esimPlaceName(n.lang, destination, country, names), plan)
}

// arabicDaysBack is the count arabicDays wrote.
func arabicDaysBack(text string) (int, bool) {
	for days := 1; days <= 2; days++ {
		if text == arabicDays(days) {
			return days, true
		}
	}
	number, _, _ := strings.Cut(text, " ")
	days, err := strconv.Atoi(number)
	if err != nil || days <= 0 || arabicDays(days) != text {
		return 0, false
	}
	return days, true
}

// orderPayload is customerOrderPayload named in the language r asked for.
func (s HTTPServer) orderPayload(r *http.Request, order control.CustomerOrder, codes []vouchers.Code, codesPending bool) map[string]any {
	payload := customerOrderPayload(order, codes, codesPending)
	if lang := customerLanguage(r); lang != "ar" {
		payload["name"] = s.orderNamesIn(r.Context(), lang).name(order)
	}
	return payload
}

// shelfWordsByLanguage is the shelf's words in each language other than
// Arabic; a language the shelf cannot be read in is left out (its pushes then
// name things in Arabic).
func (s HTTPServer) shelfWordsByLanguage(ctx context.Context) map[string]map[string]string {
	out := map[string]map[string]string{}
	store, ok := s.voucherStore()
	if !ok || !s.Vouchers.Configured() {
		return out
	}
	words, err := s.shelfWordsNow(ctx, store)
	if err != nil {
		s.logger().Warn("the shelf's words are unreadable; pushes name things in Arabic", "error", err)
		return out
	}
	for _, lang := range control.CustomerLanguages[1:] {
		out[lang] = words.pack(lang).Strings
	}
	return out
}
