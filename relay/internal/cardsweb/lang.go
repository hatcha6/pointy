package cardsweb

import (
	"strconv"
	"strings"
)

// The site in the app's three languages. Arabic is the site as it always
// was, at the addresses it always had; English and French are the same pages
// with ?lang=en or ?lang=fr, each listed with the others as its alternates
// (hreflang), so a search engine shows a person the page in their language.
// The shelf's own words (brand, category and country names, card labels)
// come from the catalog's translations (PreviewCatalog.Words), the site's
// own words from here.

// siteLanguages are the languages a page is written in, Arabic first.
var siteLanguages = []string{"ar", "en", "fr"}

// pageLanguage is the language ?lang= asks for; Arabic for any other.
func pageLanguage(raw string) string {
	raw = strings.ToLower(strings.TrimSpace(raw))
	for _, lang := range siteLanguages {
		if raw == lang {
			return lang
		}
	}
	return "ar"
}

// say picks the words written for the page's language.
func (p pages) say(arabic, english, french string) string {
	switch p.lang {
	case "en":
		return english
	case "fr":
		return french
	}
	return arabic
}

// in is path in lang: the path itself for Arabic.
func in(path, lang string) string {
	if lang == "" || lang == "ar" {
		return path
	}
	if strings.Contains(path, "?") {
		return path + "&lang=" + lang
	}
	return path + "?lang=" + lang
}

// at is path in the page's language.
func (p pages) at(path string) string { return in(path, p.lang) }

// word is the catalog's word id in the page's language; fallback for Arabic
// and for a word the catalog has none of.
func (p pages) word(id, fallback string) string {
	if p.lang == "ar" {
		return fallback
	}
	if text := strings.TrimSpace(p.shelf.Words[p.lang][id]); text != "" {
		return text
	}
	return fallback
}

// The catalog's word ids (the relay's catalogStringID).
func wordID(kind, field string, keys ...string) string {
	return kind + "." + field + ":" + strings.Join(keys, ":")
}

func (p pages) categoryName(key string) string {
	return p.word(wordID("category", "name", key), p.shelf.Categories[key])
}

func (p pages) brandName(key string) string {
	return p.word(wordID("brand", "name", key), p.shelf.Brands[key].Name)
}

func (p pages) countryName(code string) string {
	return p.word(wordID("country", "name", code), p.shelf.Countries[code])
}

func (p pages) itemLabel(brand string, item PreviewItem) string {
	return p.word(wordID("item", "label", brand, item.Key), item.Label)
}

func (p pages) redeemHint(key string, brand PreviewBrand) string {
	return p.word(wordID("brand", "redeem_hint", key), brand.RedeemHint)
}

// esimName is a destination's name in the page's language.
func (p pages) esimName(destination PreviewESIM) string {
	if p.lang == "ar" {
		return destination.Name
	}
	return firstWord(destination.Names[p.lang], destination.Names["en"], destination.Name)
}

func firstWord(words ...string) string {
	for _, word := range words {
		if strings.TrimSpace(word) != "" {
			return word
		}
	}
	return ""
}

// locale is the page's og:locale.
func (p pages) locale() string {
	return p.say("ar_LY", "en_US", "fr_FR")
}

// country is Libya in the page's language.
func (p pages) country() string { return p.say(country, "Libya", "Libye") }

// site is the app's name in the page's language.
func (p pages) site() string { return p.say(siteName, siteLatinName, "Daftar Cartes") }

// homeCrumb is the first crumb.
func (p pages) homeCrumb() crumb {
	return crumb{p.say("الرئيسية", "Home", "Accueil"), p.at("/")}
}

// payLine closes a description: how a card is had.
func (p pages) payLine() string {
	return p.say("ادفع إلكترونياً ويصلك فوراً.", "Pay online and get it instantly.", "Payez en ligne et recevez-la aussitôt.")
}

// promoBadge is a running eSIM promotion's words: the operator's, else the
// percentage off.
func (p pages) promoBadge(destination PreviewESIM) string {
	if destination.PromoBadge != "" || destination.PromoPercent <= 0 {
		return destination.PromoBadge
	}
	percent := strconv.Itoa(destination.PromoPercent)
	return p.say("خصم "+percent+"%", percent+"% off", "-"+percent+" %")
}

// priced is " من 10.25 د.ل" for a known price, nothing otherwise.
func (p pages) priced(lead, price, currency string) string {
	if price == "" {
		return ""
	}
	return lead + p.money(price, currency)
}

// money is a price in the page's language.
func (p pages) money(price, currency string) string { return moneyIn(p.lang, price, currency) }
