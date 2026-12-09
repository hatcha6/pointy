package cardsweb

import (
	"net/http"
	"net/url"
	"sort"
	"strconv"
	"strings"
)

// What a search engine is told about each page (the words are in page.go's
// head, the readable copy in static.go, the site's map in sitemap.go).
//
// The app draws itself on a canvas, which a crawler reads as an empty page.
// So every address the app answers is sent with what that page shows, read
// from the same catalog: its own title and description, the one address it
// should be listed under, schema.org data (a brand is a Product with its
// prices), and the page's content as plain HTML under the app.
//
// Pages that are one person's (their cards, their account) or that repeat
// another page (a search) ask not to be listed. An address the app does not
// know answers 404 with the app still in it, so a mistyped link opens the
// shelf for a person and is not listed as a copy of the shelf.

const (
	homeTitle       = siteName + " | كروت شحن واتصالات وإنترنت وألعاب في ليبيا"
	homeDescription = "اشترِ كروت ليبيانا والمدار والإنترنت، وبطاقات الألعاب والهدايا مثل ببجي وبلايستيشن وآيتونز، " +
		"أونلاين في ليبيا من " + siteName + ". ادفع إلكترونياً وتصلك فوراً."
	siteLatinName = "Daftar Cards"
	country       = "ليبيا"
)

// webPage is one address as it is sent.
type webPage struct {
	status  int
	noindex bool
	// canonical is the path (and query) the page is listed under; empty for
	// a page that is not listed.
	canonical string
	title     string
	// shareTitle is the title a messaging app shows, when not title.
	shareTitle  string
	description string
	// picture is the image's path ("og/site.<id>.jpg").
	picture string
	// offer is a brand's or a card's price, for shops' link previews.
	offer *offer
	// schema is the page's schema.org nodes.
	schema []map[string]any
	// content is the page as HTML (trusted: built by static.go).
	content string
	// lang is the page's language and locale its og:locale; alternates
	// the same page in each language, by language (hreflang), for a page
	// listed in its own.
	lang       string
	locale     string
	alternates map[string]string
}

type offer struct {
	price, currency string
	available       bool
}

// crumb is one step of the path to a page.
type crumb struct{ name, path string }

// pages builds the site's pages from one reading of the shelf.
type pages struct {
	h      *Handler
	origin string
	shelf  PreviewCatalog
	// read is whether the shelf could be read; without it no page claims a
	// brand is missing.
	read bool
	// lang is the page's language (lang.go): "ar", "en" or "fr"; path the
	// address asked for, in Arabic (without ?lang=).
	lang string
	path string
}

func (h *Handler) pages(r *http.Request) pages {
	shelf, ok := h.previews.shelf(r.Context())
	path := r.URL.Path
	if item := r.URL.Query().Get("item"); item != "" {
		path += "?item=" + url.QueryEscape(item)
	}
	return pages{h: h, origin: h.origin, shelf: shelf, read: ok && len(shelf.Brands) > 0,
		lang: pageLanguage(r.URL.Query().Get("lang")), path: path}
}

// pageFor is the page at name ("brand/libyana"), on the card ?item= names,
// in the language ?lang= names.
func (h *Handler) pageFor(r *http.Request, name string) webPage {
	p := h.pages(r)
	page := p.pageAt(r, name)
	page.lang, page.locale = p.lang, p.locale()
	if page.canonical == "" || page.noindex {
		return page
	}
	base := strings.TrimSuffix(strings.TrimSuffix(page.canonical, "?lang="+p.lang), "&lang="+p.lang)
	if in(base, p.lang) != page.canonical {
		// Listed only in another language (a legal text the app has only in Arabic).
		return page
	}
	page.alternates = map[string]string{}
	for _, lang := range siteLanguages {
		page.alternates[lang] = in(base, lang)
	}
	return page
}

func (p pages) pageAt(r *http.Request, name string) webPage {
	section, key, _ := strings.Cut(name, "/")
	key, _, _ = strings.Cut(key, "/")
	switch section {
	case "":
		return p.home()
	case "category":
		if _, ok := p.shelf.Categories[key]; ok {
			return p.category(key, p.categoryName(key))
		}
		return p.missing()
	case "brand":
		if brand, ok := p.shelf.Brands[key]; ok {
			return p.brand(key, brand, r.URL.Query().Get("item"))
		}
		return p.missing()
	case "privacy", "terms", "about":
		return p.document(section)
	case "esim":
		return p.esim(strings.TrimPrefix(name, "esim"))
	case "search", "my-cards", "account", "esims":
		// A search repeats the shelf, the rest are one person's own.
		page := p.plain()
		page.noindex = true
		return page
	}
	page := p.plain()
	page.status, page.noindex = http.StatusNotFound, true
	return page
}

// plain is a page with the shelf's own words and nothing of its own.
func (p pages) plain() webPage {
	return webPage{
		status: http.StatusOK,
		title:  p.site(),
		description: p.say(siteDescription, "Phone, internet and gaming cards, delivered instantly",
			"Cartes télécom, internet et jeux, livrées aussitôt"),
		picture: "og/site." + p.h.previews.site().id + ".jpg",
	}
}

// missing is a brand or category the shelf does not have. While the shelf
// cannot be read nothing is called missing: the page goes out unlisted.
func (p pages) missing() webPage {
	page := p.plain()
	page.noindex = true
	if p.read {
		page.status = http.StatusNotFound
	}
	return page
}

// homeTitle and homeDescription are the shelf's, in the page's language.
func (p pages) homeTitle() string {
	return p.say(homeTitle, siteLatinName+" | Phone, internet and gaming cards in Libya",
		"Daftar Cartes | Cartes télécom, internet et jeux en Libye")
}

func (p pages) homeDescription() string {
	return p.say(homeDescription,
		"Buy Libyana, Al Madar and internet cards, and gaming and gift cards such as PUBG, PlayStation and iTunes, "+
			"online in Libya from "+siteLatinName+". Pay online and get them instantly.",
		"Achetez des cartes Libyana, Al Madar et internet, et des cartes de jeux et cadeaux comme PUBG, PlayStation et iTunes, "+
			"en ligne en Libye sur Daftar Cartes. Payez en ligne et recevez-les aussitôt.")
}

func (p pages) home() webPage {
	page := p.plain()
	page.canonical = p.at("/")
	page.title, page.shareTitle = p.homeTitle(), p.site()
	page.description = p.homeDescription()
	page.schema = []map[string]any{p.organization(), {
		"@type":      "WebSite",
		"@id":        p.origin + "/#site",
		"url":        p.origin + "/",
		"name":       siteName,
		"inLanguage": siteLanguages,
		"alternateName": []string{
			siteLatinName, "دفتر",
		},
		"publisher": map[string]any{"@id": p.origin + "/#org"},
	}}
	if categories := p.categories(); len(categories) > 0 {
		list := make([]map[string]any, 0, len(categories))
		for i, key := range categories {
			list = append(list, map[string]any{
				"@type": "ListItem", "position": i + 1,
				"name": p.categoryName(key), "url": p.origin + p.at(categoryPath(key)),
			})
		}
		page.schema = append(page.schema, map[string]any{"@type": "ItemList", "itemListElement": list})
	}
	page.content = p.homeContent()
	return page
}

func (p pages) category(key, name string) webPage {
	page := p.plain()
	page.canonical = p.at(categoryPath(key))
	page.title = p.say("كروت "+name+" في "+country, name+" cards in Libya", "Cartes "+name+" en Libye") + " | " + p.site()
	page.description = p.say("تصفّح كروت "+name+" واشترِها أونلاين في "+country+" من "+siteName,
		"Browse "+name+" cards and buy them online in Libya from "+siteLatinName,
		"Parcourez les cartes "+name+" et achetez-les en ligne en Libye sur Daftar Cartes") +
		p.brandNames(key) + p.say(". ادفع إلكترونياً وتصلك فوراً.", ". Pay online and get them instantly.",
		". Payez en ligne et recevez-les aussitôt.")
	crumbs := []crumb{p.homeCrumb(), {name, page.canonical}}
	brands := p.brandsIn(key)
	list := make([]map[string]any, 0, len(brands))
	for i, brandKey := range brands {
		list = append(list, map[string]any{
			"@type": "ListItem", "position": i + 1,
			"name": p.brandName(brandKey), "url": p.origin + p.at(brandPath(brandKey)),
		})
	}
	page.schema = []map[string]any{
		{
			"@type": "CollectionPage", "@id": p.origin + page.canonical, "url": p.origin + page.canonical,
			"name": page.title, "description": page.description, "inLanguage": p.lang,
			"isPartOf":   map[string]any{"@id": p.origin + "/#site"},
			"mainEntity": map[string]any{"@type": "ItemList", "itemListElement": list},
		},
		p.breadcrumbs(crumbs),
	}
	page.content = p.categoryContent(key, name, crumbs)
	return page
}

// brand is a brand's page, or one of its cards' when itemKey names one on
// sale. A card that is out of stock, or unknown, is listed as its brand.
func (p pages) brand(key string, brand PreviewBrand, itemKey string) webPage {
	b := p.h.previews.brandBanner(key, brand)
	picture := "og/brand/" + url.PathEscape(key) + "." + b.id + ".jpg"
	phrase := p.brandPhrase(key, brand)
	brandName := p.brandName(key)
	prices := pricesOf(brand.Items)
	currency := p.shelf.Currency
	page := webPage{status: http.StatusOK, picture: picture, canonical: p.at(brandPath(key))}
	crumbs := []crumb{p.homeCrumb()}
	if _, ok := p.shelf.Categories[brand.Category]; ok {
		crumbs = append(crumbs, crumb{p.categoryName(brand.Category), p.at(categoryPath(brand.Category))})
	}
	crumbs = append(crumbs, crumb{brandName, page.canonical})

	product := map[string]any{
		"@type":    "Product",
		"image":    []string{p.origin + "/" + picture},
		"brand":    map[string]any{"@type": "Brand", "name": brandName},
		"category": p.categoryName(brand.Category),
	}
	if len(brand.Aliases) > 0 {
		product["alternateName"] = brand.Aliases
	}

	var chosen *PreviewItem
	for i := range brand.Items {
		if brand.Items[i].Key == itemKey && itemKey != "" {
			chosen = &brand.Items[i]
		}
	}
	if chosen != nil && chosen.Available {
		item := *chosen
		name := brandName + " " + p.itemName(key, brand, item)
		page.canonical = p.at(itemPath(key, item.Key))
		crumbs = append(crumbs, crumb{p.itemName(key, brand, item), page.canonical})
		page.title = name + p.priced(p.say(" بسعر ", " for ", " à "), item.Price, currency) + " | " + p.site()
		page.description = p.say("اشترِ "+name+" أونلاين في "+country+" من "+siteName,
			"Buy "+name+" online in Libya from "+siteLatinName,
			"Achetez "+name+" en ligne en Libye sur Daftar Cartes") +
			p.priced(p.say(" بسعر ", " for ", " à "), item.Price, currency) + ". " + p.payLine()
		page.offer = &offer{price: item.Price, currency: currency, available: true}
		product["name"] = name
		product["sku"] = item.Key
		product["offers"] = map[string]any{
			"@type": "Offer", "url": p.origin + page.canonical,
			"price": item.Price, "priceCurrency": currency,
			"availability":  "https://schema.org/InStock",
			"itemCondition": "https://schema.org/NewCondition",
			"seller":        map[string]any{"@id": p.origin + "/#org"},
		}
	} else {
		chosen = nil
		page.title = phrase + p.say(" في "+country, " in Libya", " en Libye") +
			p.priced(p.say(" من ", " from ", " dès "), prices.low, currency) + " | " + p.site()
		page.description = phrase + p.say(" أونلاين في "+country+" من "+siteName, " online in Libya from "+siteLatinName,
			" en ligne en Libye sur Daftar Cartes") +
			p.priced(p.say("، والأسعار تبدأ من ", ", with prices from ", ", à partir de "), prices.low, currency) + ". " + p.payLine()
		product["name"] = phrase
		if prices.count > 0 {
			availability := "https://schema.org/OutOfStock"
			if prices.available {
				availability = "https://schema.org/InStock"
			}
			page.offer = &offer{price: prices.low, currency: currency, available: prices.available}
			product["offers"] = map[string]any{
				"@type": "AggregateOffer", "url": p.origin + page.canonical,
				"lowPrice": prices.low, "highPrice": prices.high, "priceCurrency": currency,
				"offerCount": prices.count, "availability": availability,
				"seller": map[string]any{"@id": p.origin + "/#org"},
			}
		}
	}
	product["@id"] = p.origin + page.canonical + "#product"
	product["url"] = p.origin + page.canonical
	product["description"] = page.description
	page.schema = []map[string]any{product, p.organization(), p.breadcrumbs(crumbs)}
	page.content = p.brandContent(key, brand, chosen, crumbs)
	return page
}

func (p pages) organization() map[string]any {
	org := map[string]any{
		"@type": "Organization", "@id": p.origin + "/#org",
		"name": siteName, "alternateName": siteLatinName,
		"url": p.origin + "/", "logo": p.origin + "/icons/Icon-512.png",
		"areaServed": "LY",
	}
	same := []string{}
	for _, store := range []string{p.h.stores.IOS, p.h.stores.Android} {
		link, err := url.Parse(store)
		if err != nil || store == "" {
			continue
		}
		// The store page itself, without a campaign's own parameters.
		query := url.Values{}
		if id := link.Query().Get("id"); id != "" {
			query.Set("id", id)
		}
		link.RawQuery = query.Encode()
		same = append(same, link.String())
	}
	if len(same) > 0 {
		org["sameAs"] = same
	}
	return org
}

func (p pages) breadcrumbs(crumbs []crumb) map[string]any {
	list := make([]map[string]any, 0, len(crumbs))
	for i, c := range crumbs {
		list = append(list, map[string]any{
			"@type": "ListItem", "position": i + 1, "name": c.name, "item": p.origin + c.path,
		})
	}
	return map[string]any{"@type": "BreadcrumbList", "itemListElement": list}
}

// categories are the shelf's categories in its order (by key where the
// source gave none).
func (p pages) categories() []string {
	if len(p.shelf.CategoryOrder) > 0 {
		return p.shelf.CategoryOrder
	}
	keys := make([]string, 0, len(p.shelf.Categories))
	for key := range p.shelf.Categories {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	return keys
}

// brandsIn are a category's brand keys in the shelf's order; every brand's
// for an empty category.
func (p pages) brandsIn(category string) []string {
	keys := []string{}
	for key, brand := range p.shelf.Brands {
		if category == "" || brand.Category == category {
			keys = append(keys, key)
		}
	}
	sort.Slice(keys, func(i, j int) bool {
		a, b := p.shelf.Brands[keys[i]], p.shelf.Brands[keys[j]]
		if a.Order != b.Order {
			return a.Order < b.Order
		}
		return keys[i] < keys[j]
	})
	return keys
}

// brandNames names a category's first brands, for its description.
func (p pages) brandNames(category string) string {
	names := []string{}
	for _, key := range p.brandsIn(category) {
		if len(names) == 4 {
			break
		}
		names = append(names, p.brandName(key))
	}
	if len(names) == 0 {
		return ""
	}
	switch p.lang {
	case "en":
		return ", such as " + strings.Join(names, ", ")
	case "fr":
		return ", comme " + strings.Join(names, ", ")
	}
	return "، مثل " + strings.Join(names, " و")
}

// itemName is a card's label, with its country where the brand sells the
// same card for several.
func (p pages) itemName(key string, brand PreviewBrand, item PreviewItem) string {
	label := p.itemLabel(key, item)
	if item.Country == "" {
		return label
	}
	for _, other := range brand.Items {
		if other.Country != item.Country {
			if name := p.countryName(item.Country); name != "" {
				return label + " " + name
			}
			return label + " " + item.Country
		}
	}
	return label
}

// brandPhrase is how people ask for a brand's cards: «كروت شحن ليبيانا»,
// «شحن ببجي موبايل», «مفتاح لعبة Arma 3»; "Libyana top-up cards".
func (p pages) brandPhrase(key string, brand PreviewBrand) string {
	name := p.brandName(key)
	switch brand.Category {
	case "telecom", "intl_topup":
		return p.say("كروت شحن "+name, name+" top-up cards", "Cartes de recharge "+name)
	case "internet":
		return p.say("كروت إنترنت "+name, name+" internet cards", "Cartes internet "+name)
	case "gaming":
		return p.say("شحن "+name, name+" top-up", "Recharge "+name)
	case "game_keys":
		return p.say("مفتاح لعبة "+name, name+" game key", "Clé de jeu "+name)
	case "gift_cards":
		return p.say("بطاقات "+name, name+" gift cards", "Cartes cadeaux "+name)
	case "tv":
		return p.say("اشتراك "+name, name+" subscription", "Abonnement "+name)
	}
	return p.say("كروت "+name, name+" cards", "Cartes "+name)
}

type priceRange struct {
	low, high string
	// count is how many cards the range covers.
	count     int
	available bool
}

// pricesOf is the range of the cards on sale, or of every card when none is.
func pricesOf(items []PreviewItem) priceRange {
	out := priceRange{}
	for _, item := range items {
		out.available = out.available || item.Available
	}
	var low, high float64
	for _, item := range items {
		value, err := strconv.ParseFloat(item.Price, 64)
		if err != nil || value <= 0 || (out.available && !item.Available) {
			continue
		}
		if out.count == 0 || value < low {
			low, out.low = value, item.Price
		}
		if out.count == 0 || value > high {
			high, out.high = value, item.Price
		}
		out.count++
	}
	return out
}

// priced is " من 10.25 د.ل" for a known price, nothing otherwise.
func priced(lead, price, currency string) string {
	if price == "" {
		return ""
	}
	return lead + money(price, currency)
}

// money writes a price as people read it: "5 د.ل", "10.25 د.ل".
func money(price, currency string) string { return moneyIn("ar", price, currency) }

// moneyIn is money in lang: "5 LYD" in English and French.
func moneyIn(lang, price, currency string) string {
	if strings.Contains(price, ".") {
		price = strings.TrimRight(strings.TrimRight(price, "0"), ".")
	}
	if currency == "LYD" || currency == "" {
		if lang == "en" || lang == "fr" {
			return price + " LYD"
		}
		return price + " د.ل"
	}
	return price + " " + currency
}

func categoryPath(key string) string { return "/category/" + url.PathEscape(key) }

func brandPath(key string) string { return "/brand/" + url.PathEscape(key) }

func itemPath(brand, item string) string {
	return brandPath(brand) + "?item=" + url.QueryEscape(item)
}
