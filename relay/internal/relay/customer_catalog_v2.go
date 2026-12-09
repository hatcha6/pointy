package relay

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"sync"

	"pointy/relay/internal/vouchers"
)

// GET /v2/customers/catalog: the shelf without its words.
//
// It carries what changes often (prices, availability, promotions) and what
// the app needs to lay the shelf out (keys, ranks, images, how a code is
// redeemed), and none of the text: names, labels and hints come apart, one
// complete pack per language (GET /v2/customers/catalog/strings?lang=ar|en|fr,
// catalog_strings.go). A price change no longer sends the text again, and a
// text edit no longer sends the prices again: each has its own ETag, taken
// from its content.
//
// GET /v1/customers/catalog is unchanged, Arabic text and all, for the app
// builds from before v2.
//
// The first part (?part=first) is the one exception: it carries the words of
// what it holds (&lang=, Arabic by default), so a first launch on a slow line
// shows the home screen from one small answer.

type catalogV2 struct {
	Version    string              `json:"version"`
	Channel    string              `json:"channel"`
	Currency   string              `json:"currency"`
	TestMode   bool                `json:"test_mode"`
	Categories []catalogV2Category `json:"categories"`
	Countries  []catalogV2Country  `json:"countries"`
	Brands     []catalogV2Brand    `json:"brands"`
	Bundles    []catalogV2Bundle   `json:"bundles,omitempty"`
	Partial    bool                `json:"partial,omitempty"`
	Lang       string              `json:"lang,omitempty"`
	Strings    map[string]string   `json:"strings,omitempty"`
}

type catalogV2Category struct {
	Key  string `json:"key"`
	Rank int    `json:"rank"`
}

type catalogV2Country struct {
	Code string `json:"code"`
	Flag string `json:"flag"`
}

type catalogV2Brand struct {
	Key string `json:"key"`
	// Aliases are what a search matches besides the shown name, in every
	// language, the Arabic name among them: a search typed in Arabic finds a
	// card whatever language the app shows.
	Aliases  []string         `json:"aliases"`
	Category string           `json:"category"`
	Rank     int              `json:"rank"`
	Featured bool             `json:"featured"`
	Redeem   *vouchers.Redeem `json:"redeem,omitempty"`
	Logo     string           `json:"logo"`
	WebOnly  bool             `json:"web_only"`
	Target   *catalogV2Target `json:"target,omitempty"`
	Platform string           `json:"platform,omitempty"`
	Items    []catalogV2Item  `json:"items"`
}

type catalogV2Target struct {
	Kind   string                 `json:"kind"`
	Check  string                 `json:"check,omitempty"`
	Fields []catalogV2TargetField `json:"fields"`
}

type catalogV2TargetField struct {
	Key     string                  `json:"key"`
	Type    string                  `json:"type,omitempty"`
	Options []catalogV2TargetOption `json:"options,omitempty"`
}

type catalogV2TargetOption struct {
	Value string `json:"value"`
}

type catalogV2Item struct {
	Key          string              `json:"key"`
	Country      string              `json:"country"`
	FaceValue    string              `json:"face_value"`
	FaceCurrency string              `json:"face_currency"`
	Price        string              `json:"price"`
	RegularPrice string              `json:"regular_price"`
	Promo        *vouchers.ShopPromo `json:"promo"`
	Available    bool                `json:"available"`
	Rank         int                 `json:"rank"`
}

type catalogV2Bundle struct {
	Key   string               `json:"key"`
	Rank  int                  `json:"rank"`
	Art   map[string]string    `json:"art"`
	Tiers []customerBundleTier `json:"tiers"`
}

// withoutText is the shelf with its words left out (versioned by
// versionByContent).
func (catalog CustomerCatalogView) withoutText() catalogV2 {
	out := catalogV2{
		Channel: catalog.Channel, Currency: catalog.Currency, TestMode: catalog.TestMode, Partial: catalog.Partial,
		Categories: make([]catalogV2Category, 0, len(catalog.Categories)),
		Countries:  make([]catalogV2Country, 0, len(catalog.Countries)),
		Brands:     make([]catalogV2Brand, 0, len(catalog.Brands)),
	}
	for _, category := range catalog.Categories {
		out.Categories = append(out.Categories, catalogV2Category{Key: category.Key, Rank: category.Rank})
	}
	for _, country := range catalog.Countries {
		out.Countries = append(out.Countries, catalogV2Country{Code: country.Code, Flag: country.Flag})
	}
	for _, brand := range catalog.Brands {
		aliases := append([]string{}, brand.Aliases...)
		if name := strings.TrimSpace(brand.Name); name != "" && !containsString(aliases, name) {
			aliases = append(aliases, name)
		}
		items := make([]catalogV2Item, 0, len(brand.Items))
		for _, item := range brand.Items {
			items = append(items, catalogV2Item{
				Key: item.Key, Country: item.Country, FaceValue: item.FaceValue, FaceCurrency: item.FaceCurrency,
				Price: item.Price, RegularPrice: item.RegularPrice, Promo: item.Promo, Available: item.Available, Rank: item.Rank,
			})
		}
		out.Brands = append(out.Brands, catalogV2Brand{
			Key: brand.Key, Aliases: aliases, Category: brand.Category, Rank: brand.Rank, Featured: brand.Featured,
			Redeem: brand.Redeem, Logo: brand.Logo, WebOnly: brand.WebOnly, Target: targetWithoutText(brand.Target),
			Platform: brand.Platform, Items: items,
		})
	}
	for _, bundle := range catalog.Bundles {
		out.Bundles = append(out.Bundles, catalogV2Bundle{Key: bundle.Key, Rank: bundle.Rank, Art: bundle.Art, Tiers: bundle.Tiers})
	}
	return out
}

func targetWithoutText(target *vouchers.Target) *catalogV2Target {
	if target == nil {
		return nil
	}
	out := &catalogV2Target{Kind: target.Kind, Check: target.Check, Fields: make([]catalogV2TargetField, 0, len(target.Fields))}
	for _, field := range target.Fields {
		stripped := catalogV2TargetField{Key: field.Key, Type: field.Type}
		for _, option := range field.Options {
			stripped.Options = append(stripped.Options, catalogV2TargetOption{Value: option.Value})
		}
		out.Fields = append(out.Fields, stripped)
	}
	return out
}

// stringsOf picks a pack's strings for what a (partial) shelf holds.
func (catalog catalogV2) stringsOf(pack catalogStringsPack) map[string]string {
	wanted := map[string]bool{}
	for _, category := range catalog.Categories {
		wanted[catalogStringID("category", "name", category.Key)] = true
	}
	for _, country := range catalog.Countries {
		wanted[catalogStringID("country", "name", country.Code)] = true
	}
	brands := map[string]bool{}
	for _, brand := range catalog.Brands {
		brands[brand.Key] = true
	}
	bundles := map[string]bool{}
	for _, bundle := range catalog.Bundles {
		bundles[bundle.Key] = true
	}
	out := map[string]string{}
	for id, text := range pack.Strings {
		if wanted[id] || brands[catalogStringOwner(id, "brand", "target", "item", "promo")] || bundles[catalogStringOwner(id, "bundle")] {
			out[id] = text
		}
	}
	return out
}

// catalogStringOwner is the key a string id belongs to ("pubg" of
// "item.label:pubg:uc-60") when its kind is one of kinds.
func catalogStringOwner(id string, kinds ...string) string {
	head, rest, ok := strings.Cut(id, ":")
	if !ok {
		return ""
	}
	kind, _, _ := strings.Cut(head, ".")
	if !containsString(kinds, kind) {
		return ""
	}
	owner, _, _ := strings.Cut(rest, ":")
	return owner
}

// v2Versions keeps each encoded v2 shelf's tag, by what it was built from:
// hashing a megabyte and a half at every request is what the cache spares.
var v2Versions = struct {
	sync.Mutex
	tags map[*encodedAnswer]string
}{tags: map[*encodedAnswer]string{}}

func v2Tag(answer *encodedAnswer) string {
	v2Versions.Lock()
	defer v2Versions.Unlock()
	if tag, ok := v2Versions.tags[answer]; ok {
		return tag
	}
	if len(v2Versions.tags) > 64 {
		v2Versions.tags = map[*encodedAnswer]string{}
	}
	sum := sha256.Sum256(answer.plain)
	tag := `"` + hex.EncodeToString(sum[:16]) + `"`
	v2Versions.tags[answer] = tag
	return tag
}

// versionByContent names a v2 shelf by what it holds: the same prices, the
// same version, whatever happened to the words.
func versionByContent(catalog catalogV2) catalogV2 {
	catalog.Version = ""
	encoded, _ := json.Marshal(catalog)
	sum := sha256.Sum256(encoded)
	catalog.Version = hex.EncodeToString(sum[:16])
	return catalog
}

// handleCustomerCatalogV2 serves GET /v2/customers/catalog?channel=…, public
// like v1.
func (s HTTPServer) handleCustomerCatalogV2(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query()
	channel := strings.TrimSpace(query.Get("channel"))
	if !validCustomerChannel(channel) {
		writeCustomerError(w, http.StatusBadRequest, "invalid_channel",
			"channel must be one of "+strings.Join(customerChannels, ", "), nil)
		return
	}
	first := query.Get("part") == "first"
	lang := strings.TrimSpace(query.Get("lang"))
	if lang == "" {
		lang = "ar"
	}
	if first && !validPackLanguage(lang) {
		writeCustomerError(w, http.StatusBadRequest, "invalid_lang", "lang must be one of "+strings.Join(packLanguages, ", "), nil)
		return
	}
	store, catalog, ok := s.customerCatalogFor(w, r, channel)
	if !ok {
		return
	}
	key := fmt.Sprintf("%p|v2|%s", store, catalog.Version)
	build := func() any { return versionByContent(catalog.withoutText()) }
	if first {
		pack, ok := s.completeCatalogPack(w, r, store, lang)
		if !ok {
			return
		}
		key = fmt.Sprintf("%p|v2-first|%s|%s|%s", store, catalog.Version, lang, pack.Version)
		build = func() any {
			part := catalog.firstPart().withoutText()
			part.Lang = lang
			part.Strings = part.stringsOf(pack)
			return versionByContent(part)
		}
	}
	answer, err := encodedCatalogs.get(key, build)
	if err != nil {
		s.customerInternalError(w, "customer catalog encode failed", err)
		return
	}
	if notModifiedCatalog(w, r, v2Tag(answer)) {
		return
	}
	writeEncodedJSON(w, r, answer)
}
