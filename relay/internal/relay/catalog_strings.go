package relay

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"sort"
	"strings"

	"golang.org/x/text/language"
	"golang.org/x/text/language/display"

	"pointy/relay/internal/control"
	"pointy/relay/internal/vouchers"
)

// The catalog's words in English and French, served apart from the catalog.
//
// GET /v1/customers/catalog is unchanged and stays Arabic: an app from before
// reads exactly what it always read. GET /v2/customers/catalog carries no text
// at all (customer_catalog_v2.go); its words come from GET
// /v2/customers/catalog/strings?lang=ar|en|fr, a flat map from a string's id to
// its text, complete in every language: a string never translated, or
// translated from Arabic that has since changed, is the Arabic (French falls
// back to English first), so nothing is ever blank.
//
// Ids are built from keys the catalog already carries, so the catalog needs no
// new field: "brand.name:<brand>", "item.label:<brand>:<item>" and so on
// (catalogStringID). The app builds the same ids (cards/…/catalog_strings.dart).
//
// Translations are written by an operator in the console. The relay adds only
// what it can say without a translator: country names (CLDR) and face-value
// labels it wrote itself («10 دولار» → "$10"). An operator's row wins over both.

// catalogSource is one Arabic string of the catalog, as the console lists it.
type catalogSource struct {
	ID string `json:"id"`
	// Kind and Field say what it is ("brand", "name"); Context is the brand
	// (or bundle) it belongs to, for the console to group by.
	Kind    string `json:"kind"`
	Field   string `json:"field"`
	Context string `json:"context,omitempty"`
	Arabic  string `json:"arabic"`
	Hash    string `json:"hash"`
	// Defaults is what the relay serves for a language with no operator
	// translation (country names, face-value labels).
	Defaults map[string]string `json:"defaults,omitempty"`
}

func catalogStringID(kind, field string, keys ...string) string {
	return kind + "." + field + ":" + strings.Join(keys, ":")
}

// catalogTextHash is what a translation remembers of the Arabic it was made
// from.
func catalogTextHash(arabic string) string {
	sum := sha256.Sum256([]byte(strings.TrimSpace(arabic)))
	return hex.EncodeToString(sum[:8])
}

// catalogSources lists every translatable string of the shelf (every channel's)
// and of the bundles.
func catalogSources(view vouchers.ShopView, bundles []control.CustomerBundle) []catalogSource {
	out := []catalogSource{}
	seen := map[string]bool{}
	add := func(source catalogSource) {
		source.Arabic = strings.TrimSpace(source.Arabic)
		if source.Arabic == "" || seen[source.ID] {
			return
		}
		seen[source.ID] = true
		source.Hash = catalogTextHash(source.Arabic)
		out = append(out, source)
	}
	for _, category := range view.Categories {
		add(catalogSource{ID: catalogStringID("category", "name", category.Key), Kind: "category", Field: "name", Arabic: category.Name})
	}
	for _, country := range view.Countries {
		add(catalogSource{
			ID: catalogStringID("country", "name", country.Code), Kind: "country", Field: "name",
			Arabic: country.Name, Defaults: countryNameDefaults(country.Code),
		})
	}
	for _, brand := range view.Brands {
		owner := brand.Name
		add(catalogSource{ID: catalogStringID("brand", "name", brand.Key), Kind: "brand", Field: "name", Context: owner, Arabic: brand.Name})
		add(catalogSource{ID: catalogStringID("brand", "badge", brand.Key), Kind: "brand", Field: "badge", Context: owner, Arabic: brand.Badge})
		add(catalogSource{ID: catalogStringID("brand", "redeem_hint", brand.Key), Kind: "brand", Field: "redeem_hint", Context: owner, Arabic: brand.RedeemHint})
		if target := brand.Target; target != nil {
			add(catalogSource{ID: catalogStringID("target", "hint", brand.Key), Kind: "target", Field: "hint", Context: owner, Arabic: target.Hint})
			for _, field := range target.Fields {
				add(catalogSource{ID: catalogStringID("target", "label", brand.Key, field.Key), Kind: "target", Field: "label", Context: owner, Arabic: field.Label})
				for _, option := range field.Options {
					add(catalogSource{
						ID: catalogStringID("target", "option", brand.Key, field.Key, option.Value), Kind: "target", Field: "option",
						Context: owner, Arabic: option.Label,
					})
				}
			}
		}
		for _, item := range brand.Items {
			source := catalogSource{ID: catalogStringID("item", "label", brand.Key, item.Key), Kind: "item", Field: "label", Context: owner, Arabic: item.Label}
			if strings.TrimSpace(item.Label) == vouchers.FaceLabel(item.FaceValue, item.FaceCurrency) {
				source.Defaults = faceLabelDefaults(item.FaceValue, item.FaceCurrency)
			}
			add(source)
			if item.Promo != nil {
				add(catalogSource{ID: catalogStringID("item", "promo", brand.Key, item.Key), Kind: "item", Field: "promo", Context: owner, Arabic: item.Promo.Badge})
			}
		}
	}
	for _, bundle := range bundles {
		add(catalogSource{ID: catalogStringID("bundle", "name", bundle.Key), Kind: "bundle", Field: "name", Context: bundle.Name, Arabic: bundle.Name})
		add(catalogSource{ID: catalogStringID("bundle", "tagline", bundle.Key), Kind: "bundle", Field: "tagline", Context: bundle.Name, Arabic: bundle.Tagline})
	}
	return out
}

var catalogLanguageNamers = map[string]display.Namer{
	"en": display.English.Regions(),
	"fr": display.French.Regions(),
}

// countryNameDefaults are a region's CLDR names; none for a code that is not
// a region.
func countryNameDefaults(code string) map[string]string {
	region, err := language.ParseRegion(strings.TrimSpace(code))
	if err != nil {
		return nil
	}
	out := map[string]string{}
	for lang, namer := range catalogLanguageNamers {
		if name := namer.Name(region); name != "" {
			out[lang] = name
		}
	}
	if len(out) == 0 {
		return nil
	}
	return out
}

var currencySymbols = map[string]string{"USD": "$", "EUR": "€", "GBP": "£"}

// faceLabelDefaults writes a face value the relay labelled itself («10 دولار»)
// in each language: "$10" and "10 $", or "10 AED".
func faceLabelDefaults(value, currency string) map[string]string {
	arabic := vouchers.FaceLabel(value, currency)
	if arabic == "" {
		return nil
	}
	number := strings.TrimSpace(value)
	if strings.Contains(number, ".") {
		number = strings.TrimRight(strings.TrimRight(number, "0"), ".")
	}
	currency = strings.ToUpper(strings.TrimSpace(currency))
	if currency == "" {
		return map[string]string{"en": number, "fr": number}
	}
	if symbol, ok := currencySymbols[currency]; ok {
		return map[string]string{"en": symbol + number, "fr": number + " " + symbol}
	}
	return map[string]string{"en": number + " " + currency, "fr": number + " " + currency}
}

// catalogStringsPack is the answer of GET /v2/customers/catalog/strings.
type catalogStringsPack struct {
	Lang    string            `json:"lang"`
	Version string            `json:"version"`
	Strings map[string]string `json:"strings"`
}

// buildCatalogStrings lays a language's current translations over the relay's
// defaults. A translation made from other Arabic than today's is left out.
func buildCatalogStrings(lang string, sources []catalogSource, rows []control.CatalogTranslation) catalogStringsPack {
	translated := map[string]control.CatalogTranslation{}
	for _, row := range rows {
		if row.Lang == lang {
			translated[row.ID] = row
		}
	}
	pack := catalogStringsPack{Lang: lang, Strings: map[string]string{}}
	for _, source := range sources {
		if row, ok := translated[source.ID]; ok && row.Text != "" && row.SourceHash == source.Hash {
			pack.Strings[source.ID] = row.Text
		} else if text := source.Defaults[lang]; text != "" {
			pack.Strings[source.ID] = text
		}
	}
	// encoding/json writes map keys in order: the same strings, the same bytes.
	encoded, _ := json.Marshal(pack.Strings)
	sum := sha256.Sum256(append([]byte(lang+"|"), encoded...))
	pack.Version = hex.EncodeToString(sum[:16])
	return pack
}

// catalogTranslationRows are the stored rows; none when the store keeps none.
func (s HTTPServer) catalogTranslationRows(ctx context.Context) ([]control.CatalogTranslation, error) {
	store, ok := s.Store.(control.CatalogTranslationStore)
	if !ok {
		return nil, nil
	}
	return store.CatalogTranslations(ctx)
}

// currentCatalogSources reads the shelf (every brand, every channel's) and the
// bundles, the demo ones included.
func (s HTTPServer) currentCatalogSources(ctx context.Context, store control.VoucherStore) ([]catalogSource, error) {
	view, err := s.voucherShopView(ctx, store)
	if err != nil {
		return nil, err
	}
	return catalogSources(view, s.bundlesFor(ctx, true)), nil
}

// packLanguages are the languages a v2 shelf's words come in.
var packLanguages = []string{"ar", "en", "fr"}

func validPackLanguage(lang string) bool { return containsString(packLanguages, lang) }

// completeCatalogStrings is every word of the shelf in lang: Arabic as
// written; English laid over the Arabic; French over English over Arabic. The
// app reads one pack and never meets a blank.
func completeCatalogStrings(lang string, sources []catalogSource, rows []control.CatalogTranslation) catalogStringsPack {
	merged := map[string]string{}
	for _, source := range sources {
		merged[source.ID] = source.Arabic
	}
	chain := map[string][]string{"ar": nil, "en": {"en"}, "fr": {"en", "fr"}}[lang]
	for _, layer := range chain {
		for id, text := range buildCatalogStrings(layer, sources, rows).Strings {
			merged[id] = text
		}
	}
	pack := catalogStringsPack{Lang: lang, Strings: merged}
	// encoding/json writes map keys in order: the same strings, the same bytes.
	encoded, _ := json.Marshal(merged)
	sum := sha256.Sum256(append([]byte(lang+"|"), encoded...))
	pack.Version = hex.EncodeToString(sum[:16])
	return pack
}

// completeCatalogPack is lang's pack (catalog_words_cache.go); false when it
// answered with an error.
func (s HTTPServer) completeCatalogPack(w http.ResponseWriter, r *http.Request, store control.VoucherStore, lang string) (catalogStringsPack, bool) {
	words, err := s.shelfWordsNow(r.Context(), store)
	if err != nil {
		s.customerInternalError(w, "catalog strings read failed", err)
		return catalogStringsPack{}, false
	}
	return words.pack(lang), true
}

// handleCustomerCatalogStrings serves GET /v2/customers/catalog/strings?lang=…,
// public like the catalog.
func (s HTTPServer) handleCustomerCatalogStrings(w http.ResponseWriter, r *http.Request) {
	lang := strings.TrimSpace(r.URL.Query().Get("lang"))
	if !validPackLanguage(lang) {
		writeCustomerError(w, http.StatusBadRequest, "invalid_lang",
			"lang must be one of "+strings.Join(packLanguages, ", "), nil)
		return
	}
	store, ok := s.customerVoucherStore(w)
	if !ok {
		return
	}
	pack, ok := s.completeCatalogPack(w, r, store, lang)
	if !ok {
		return
	}
	etag := `"` + pack.Version + `"`
	w.Header().Set("ETag", etag)
	w.Header().Set("Cache-Control", "public, no-cache")
	if match := strings.TrimSpace(r.Header.Get("If-None-Match")); match != "" && match == etag {
		w.WriteHeader(http.StatusNotModified)
		return
	}
	answer, err := encodedCatalogs.get(fmt.Sprintf("%p|strings|%s", store, etag), func() any { return pack })
	if err != nil {
		s.customerInternalError(w, "catalog strings encode failed", err)
		return
	}
	writeEncodedJSON(w, r, answer)
}

// --- console -------------------------------------------------------------------

// catalogTranslationView is a stored row as the console reads it.
type catalogTranslationView struct {
	control.CatalogTranslation
	// Stale is a row written from other Arabic than today's: the app shows
	// the Arabic (or the relay's default) until it is written again.
	Stale bool `json:"stale"`
	// Orphan is a row whose string is no longer in the catalog.
	Orphan bool `json:"orphan,omitempty"`
}

func (s HTTPServer) writeCatalogTranslations(w http.ResponseWriter, r *http.Request) {
	store, ok := s.customerVoucherStore(w)
	if !ok {
		return
	}
	sources, err := s.currentCatalogSources(r.Context(), store)
	if err != nil {
		s.customerInternalError(w, "catalog strings read failed", err)
		return
	}
	rows, err := s.catalogTranslationRows(r.Context())
	if err != nil {
		s.customerInternalError(w, "catalog translations read failed", err)
		return
	}
	hashes := make(map[string]string, len(sources))
	for _, source := range sources {
		hashes[source.ID] = source.Hash
	}
	views := make([]catalogTranslationView, 0, len(rows))
	for _, row := range rows {
		hash, known := hashes[row.ID]
		views = append(views, catalogTranslationView{CatalogTranslation: row, Stale: known && hash != row.SourceHash, Orphan: !known})
	}
	_, editable := s.Store.(control.CatalogTranslationStore)
	writeJSON(w, http.StatusOK, map[string]any{
		"languages":    control.CatalogLanguages,
		"sources":      sources,
		"translations": views,
		"editable":     editable,
	})
}

// maxCatalogTranslationRequest bounds one save from the console.
const maxCatalogTranslationRequest = 1 << 20

// maxCatalogTranslationEntries bounds the strings of one save: the whole shelf
// in one language is a few thousand.
const maxCatalogTranslationEntries = 10000

// multilineCatalogFields are the fields a line break belongs in; any other is
// a name or a label shown on one line (a tile, a button), so its translation
// is kept on one line too.
var multilineCatalogFields = map[string]bool{"brand.redeem_hint": true, "target.hint": true, "bundle.tagline": true}

// catalogTranslationText is text as it is saved for source: trimmed, and on
// one line unless the field is a hint.
func catalogTranslationText(source catalogSource, text string) string {
	text = strings.TrimSpace(text)
	if multilineCatalogFields[source.Kind+"."+source.Field] {
		return text
	}
	return strings.Join(strings.Fields(text), " ")
}

// handleCustomerAdminSetTranslations saves translations written in the console.
// The Arabic each was written from is today's: the relay names it, not the
// console, so a row saved against a shelf that changed meanwhile is marked out
// of date rather than trusted.
func (s HTTPServer) handleCustomerAdminSetTranslations(w http.ResponseWriter, r *http.Request) {
	translations, ok := s.Store.(control.CatalogTranslationStore)
	if !ok {
		writeCustomerError(w, http.StatusServiceUnavailable, "customers_unconfigured", "this relay keeps no translations", nil)
		return
	}
	store, ok := s.customerVoucherStore(w)
	if !ok {
		return
	}
	var request struct {
		Entries []struct {
			ID   string `json:"id"`
			Lang string `json:"lang"`
			Text string `json:"text"`
			// Hash is the Arabic the operator saw; a row typed against Arabic
			// that has changed since is refused rather than saved as current.
			Hash string `json:"hash"`
		} `json:"entries"`
		Actor string `json:"actor"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxCatalogTranslationRequest))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&request); err != nil {
		writeCustomerError(w, http.StatusBadRequest, "invalid_body", "the body must be a JSON object of entries", nil)
		return
	}
	if len(request.Entries) > maxCatalogTranslationEntries {
		writeCustomerError(w, http.StatusBadRequest, "too_many_entries",
			fmt.Sprintf("save at most %d strings at a time", maxCatalogTranslationEntries), nil)
		return
	}
	sources, err := s.currentCatalogSources(r.Context(), store)
	if err != nil {
		s.customerInternalError(w, "catalog strings read failed", err)
		return
	}
	byID := make(map[string]catalogSource, len(sources))
	for _, source := range sources {
		byID[source.ID] = source
	}
	actor := adminActor(r, request.Actor)
	rows := make([]control.CatalogTranslation, 0, len(request.Entries))
	var changed []string
	for _, entry := range request.Entries {
		entry.ID = strings.TrimSpace(entry.ID)
		if !control.ValidCatalogLanguage(strings.TrimSpace(entry.Lang)) {
			writeCustomerError(w, http.StatusBadRequest, "invalid_lang",
				"lang must be one of "+strings.Join(control.CatalogLanguages, ", "), map[string]any{"id": entry.ID})
			return
		}
		source, known := byID[entry.ID]
		text := catalogTranslationText(source, entry.Text)
		if text == "" {
			// Clearing a translation (an orphan's too): nothing to check it
			// against.
			rows = append(rows, control.CatalogTranslation{ID: entry.ID, Lang: entry.Lang, Actor: actor})
			continue
		}
		if !known {
			writeCustomerError(w, http.StatusBadRequest, "unknown_string",
				"the catalog has no string "+entry.ID, map[string]any{"id": entry.ID})
			return
		}
		// The Arabic it was written from must be named, and be today's: a
		// translation of Arabic that changed while it was typed is refused,
		// not saved as current.
		if entry.Hash != source.Hash {
			changed = append(changed, entry.ID)
			continue
		}
		rows = append(rows, control.CatalogTranslation{ID: entry.ID, Lang: entry.Lang, Text: text, SourceHash: source.Hash, Actor: actor})
	}
	if len(changed) > 0 {
		sort.Strings(changed)
		writeCustomerError(w, http.StatusConflict, "source_changed",
			"the Arabic of some strings changed while they were translated", map[string]any{"ids": changed})
		return
	}
	if err := translations.SetCatalogTranslations(r.Context(), rows); err != nil {
		if errors.Is(err, control.ErrInvalidCatalogTranslation) {
			writeCustomerError(w, http.StatusBadRequest, "invalid_translation",
				"each entry needs a string id, a language ("+strings.Join(control.CatalogLanguages, ", ")+") and a text of at most 600 characters", nil)
			return
		}
		s.customerInternalError(w, "catalog translations write failed", err)
		return
	}
	forgetShelfWords()
	s.logger().Info("operator saved catalog translations", "rows", len(rows), "actor", actor)
	s.writeCatalogTranslations(w, r)
}
