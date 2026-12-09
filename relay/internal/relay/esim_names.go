package relay

import (
	"fmt"
	"strings"

	"golang.org/x/text/language"

	"pointy/relay/internal/control"
)

// esimPlaceName is a destination (or a country it covers) in lang. Arabic is
// the name the catalog was built with. A country is named by CLDR in the
// other languages; a region by the supplier's own name in that language
// (names), French falling back to English, and Arabic when neither is known.
func esimPlaceName(lang, arabic, country string, names map[string]string) string {
	lang = control.CustomerLanguage(lang)
	if lang == "ar" {
		return arabic
	}
	if name := strings.TrimSpace(names[lang]); name != "" {
		return name
	}
	if country != "" {
		if region, err := language.ParseRegion(country); err == nil {
			if namer, ok := catalogLanguageNamers[lang]; ok {
				if name := namer.Name(region); name != "" {
					return name
				}
			}
		}
	}
	if name := strings.TrimSpace(names["en"]); name != "" {
		return name
	}
	return arabic
}

// esimDestinationName is d's name in lang.
func esimDestinationName(d esimDestination, lang string) string {
	return esimPlaceName(lang, d.Name, d.Country, d.Names)
}

// esimDaysIn counts a plan's days in lang.
func esimDaysIn(lang string, days int) string {
	switch control.CustomerLanguage(lang) {
	case "en":
		if days == 1 {
			return "1 day"
		}
		return fmt.Sprintf("%d days", days)
	case "fr":
		if days == 1 {
			return "1 jour"
		}
		return fmt.Sprintf("%d jours", days)
	}
	return arabicDays(days)
}

// esimCountriesIn counts a region's countries in lang.
func esimCountriesIn(lang string, count int) string {
	switch control.CustomerLanguage(lang) {
	case "en":
		return fmt.Sprintf("%d countries", count)
	case "fr":
		return fmt.Sprintf("%d pays", count)
	}
	return arabicCountries(count)
}

// esimUnlimitedIn is "unlimited data" in lang.
func esimUnlimitedIn(lang string) string {
	switch control.CustomerLanguage(lang) {
	case "en":
		return "Unlimited"
	case "fr":
		return "Illimité"
	}
	return "غير محدودة"
}

// esimOrderNameIn is esimOrderName in lang.
func esimOrderNameIn(lang, destination string, plan esimPlan) string {
	amount := esimUnlimitedIn(lang)
	if !plan.Unlimited && plan.Data != "" {
		amount = "⁦" + plan.Data + "⁩"
	}
	if plan.Days <= 0 {
		return destination + " · " + amount
	}
	return destination + " · " + amount + " · " + esimDaysIn(lang, plan.Days)
}

// esimCustomerDestinationName is where a bought eSIM works, in lang: the name
// it was bought under, for Arabic.
func esimCustomerDestinationName(lang string, esim control.CustomerESIM, catalog *esimCatalog) string {
	var names map[string]string
	if catalog != nil {
		if destination, ok := catalog.destination(esim.Destination); ok {
			names = destination.Names
		}
	}
	return esimPlaceName(lang, esim.DestinationName, esim.Country, names)
}

// esimCountriesNamedIn is countries, each named in lang.
func esimCountriesNamedIn(lang string, countries []esimCountry) []esimCountry {
	if control.CustomerLanguage(lang) == "ar" {
		return countries
	}
	out := make([]esimCountry, len(countries))
	for i, country := range countries {
		country.Name = esimPlaceName(lang, country.Name, country.Code, nil)
		out[i] = country
	}
	return out
}
