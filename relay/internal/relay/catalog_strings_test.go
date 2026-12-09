package relay

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/vouchers"
)

// sourceOf finds a console source by id prefix.
func sourceOf(t *testing.T, body map[string]any, prefix string) map[string]any {
	t.Helper()
	for _, raw := range body["sources"].([]any) {
		source := raw.(map[string]any)
		if strings.HasPrefix(source["id"].(string), prefix) {
			return source
		}
	}
	t.Fatalf("no source %s… in %v", prefix, body["sources"])
	return nil
}

func TestCatalogStringsAreServedApartAndLeaveTheCatalogAlone(t *testing.T) {
	h := newOrderHarness(t)
	_, before := h.do(http.MethodGet, "/v1/customers/catalog?channel=apk", "", nil)

	status, listed := h.do(http.MethodGet, "/v1/customers/admin/translations", "admin-token", nil)
	if status != http.StatusOK || listed["editable"] != true {
		t.Fatalf("list: %d %v", status, listed)
	}
	brand := sourceOf(t, listed, "brand.name:")
	id := brand["id"].(string)

	// A customer cannot write translations.
	if status, _ := h.do(http.MethodPut, "/v1/customers/admin/translations", "", map[string]any{}); status != http.StatusUnauthorized {
		t.Fatalf("unsigned write: %d", status)
	}
	status, saved := h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": []map[string]any{{"id": id, "lang": "en", "text": "Phone credit", "hash": brand["hash"]}},
	})
	if status != http.StatusOK || len(saved["translations"].([]any)) != 1 {
		t.Fatalf("save: %d %v", status, saved)
	}

	status, pack := h.do(http.MethodGet, "/v2/customers/catalog/strings?lang=en", "", nil)
	if status != http.StatusOK || pack["lang"] != "en" || pack["version"] == "" {
		t.Fatalf("strings: %d %v", status, pack)
	}
	if got := pack["strings"].(map[string]any)[id]; got != "Phone credit" {
		t.Fatalf("%s = %v", id, got)
	}
	// French has no translation of it: it falls back to English. Arabic is
	// a pack like the others.
	_, french := h.do(http.MethodGet, "/v2/customers/catalog/strings?lang=fr", "", nil)
	if got := french["strings"].(map[string]any)[id]; got != "Phone credit" {
		t.Fatalf("french %s = %v, want the English", id, got)
	}
	_, arabic := h.do(http.MethodGet, "/v2/customers/catalog/strings?lang=ar", "", nil)
	if got := arabic["strings"].(map[string]any)[id]; got != brand["arabic"] {
		t.Fatalf("arabic %s = %v", id, got)
	}

	// The catalog an older app reads did not move: same version, same name.
	_, after := h.do(http.MethodGet, "/v1/customers/catalog?channel=apk", "", nil)
	if before["version"] != after["version"] {
		t.Fatal("a translation changed the catalog's version: every app would download it again")
	}
	for _, raw := range after["brands"].([]any) {
		b := raw.(map[string]any)
		if "brand.name:"+b["key"].(string) == id && b["name"] != brand["arabic"] {
			t.Fatalf("the catalog's name changed to %v", b["name"])
		}
	}

	// The pack is tagged: the same strings cost a 304.
	request := httptest.NewRequest(http.MethodGet, "http://relay.test/v2/customers/catalog/strings?lang=en", nil)
	request.Header.Set("If-None-Match", `"`+pack["version"].(string)+`"`)
	recorder := httptest.NewRecorder()
	h.server.ServeHTTP(recorder, request)
	if recorder.Code != http.StatusNotModified {
		t.Fatalf("unchanged pack: %d", recorder.Code)
	}

	// Emptied, the row is gone.
	h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": []map[string]any{{"id": id, "lang": "en", "text": ""}},
	})
	_, pack = h.do(http.MethodGet, "/v2/customers/catalog/strings?lang=en", "", nil)
	if got := pack["strings"].(map[string]any)[id]; got != brand["arabic"] {
		t.Fatalf("a deleted translation is still served: %v", got)
	}
}

func TestCatalogStringsRefuseWhatTheyCannotTrust(t *testing.T) {
	h := newOrderHarness(t)
	if status, body := h.do(http.MethodGet, "/v2/customers/catalog/strings?lang=de", "", nil); status != http.StatusBadRequest || body["code"] != "invalid_lang" {
		t.Fatalf("unknown language pack: %d %v", status, body)
	}
	if status, _ := h.do(http.MethodGet, "/v1/customers/catalog/strings?lang=en", "", nil); status != http.StatusNotFound {
		t.Fatalf("v1 strings: %d", status)
	}
	if status, body := h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": []map[string]any{{"id": "brand.name:nope", "lang": "en", "text": "Nope"}},
	}); status != http.StatusBadRequest || body["code"] != "unknown_string" {
		t.Fatalf("unknown string: %d %v", status, body)
	}
	_, listed := h.do(http.MethodGet, "/v1/customers/admin/translations", "admin-token", nil)
	id := sourceOf(t, listed, "brand.name:")["id"]
	if status, body := h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": []map[string]any{{"id": id, "lang": "en", "text": "X", "hash": "old"}},
	}); status != http.StatusConflict || body["code"] != "source_changed" {
		t.Fatalf("changed Arabic: %d %v", status, body)
	}
	if status, body := h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": []map[string]any{{"id": id, "lang": "de", "text": "X"}},
	}); status != http.StatusBadRequest || body["code"] != "invalid_lang" {
		t.Fatalf("unknown language: %d %v", status, body)
	}
	// A translation that does not name the Arabic it was written from is not
	// trusted as current.
	if status, body := h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": []map[string]any{{"id": id, "lang": "en", "text": "X"}},
	}); status != http.StatusConflict || body["code"] != "source_changed" {
		t.Fatalf("no hash: %d %v", status, body)
	}
	if status, body := h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": make([]map[string]any, maxCatalogTranslationEntries+1),
	}); status != http.StatusBadRequest || body["code"] != "too_many_entries" {
		t.Fatalf("too many: %d %v", status, body)
	}
}

func TestCatalogTranslationsKeepNamesOnOneLine(t *testing.T) {
	h := newOrderHarness(t)
	_, listed := h.do(http.MethodGet, "/v1/customers/admin/translations", "admin-token", nil)
	brand := sourceOf(t, listed, "brand.name:")
	status, saved := h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": []map[string]any{{"id": brand["id"], "lang": "en", "text": "  Phone\n  credit ", "hash": brand["hash"]}},
	})
	if status != http.StatusOK {
		t.Fatalf("save: %d %v", status, saved)
	}
	if got := saved["translations"].([]any)[0].(map[string]any)["text"]; got != "Phone credit" {
		t.Fatalf("a name kept its line break: %q", got)
	}
	if got := catalogTranslationText(catalogSource{Kind: "brand", Field: "redeem_hint"}, "Open the app.\nEnter the code."); got != "Open the app.\nEnter the code." {
		t.Fatalf("a hint lost its lines: %q", got)
	}
	// Clearing it deletes the row.
	status, cleared := h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": []map[string]any{{"id": brand["id"], "lang": "en", "text": ""}},
	})
	if status != http.StatusOK || len(cleared["translations"].([]any)) != 0 {
		t.Fatalf("clear: %d %v", status, cleared)
	}
}

func TestCatalogStringsDropTranslationsOfChangedArabic(t *testing.T) {
	sources := []catalogSource{
		{ID: "brand.name:a", Arabic: "ليبيانا", Hash: catalogTextHash("ليبيانا")},
		{ID: "country.name:FR", Arabic: "فرنسا", Hash: catalogTextHash("فرنسا"), Defaults: map[string]string{"en": "France"}},
	}
	rows := []control.CatalogTranslation{
		{ID: "brand.name:a", Lang: "en", Text: "Libyana old", SourceHash: catalogTextHash("المدار")},
		{ID: "country.name:FR", Lang: "en", Text: "La France", SourceHash: catalogTextHash("فرنسا")},
	}
	pack := buildCatalogStrings("en", sources, rows)
	if _, ok := pack.Strings["brand.name:a"]; ok {
		t.Fatal("a translation of other Arabic is served")
	}
	if pack.Strings["country.name:FR"] != "La France" {
		t.Fatalf("the operator's row lost to the default: %v", pack.Strings)
	}
	rows[1].SourceHash = "stale"
	if got := buildCatalogStrings("en", sources, rows).Strings["country.name:FR"]; got != "France" {
		t.Fatalf("stale row should fall back to the default, got %q", got)
	}
	again := buildCatalogStrings("en", sources, rows)
	if again.Version != buildCatalogStrings("en", sources, rows).Version {
		t.Fatal("the same strings gave two versions")
	}
}

func TestCatalogSourcesDefaultWhatTheRelayWroteItself(t *testing.T) {
	view := vouchers.ShopView{
		Countries: []vouchers.ShopCountry{{Code: "TR", Name: "تركيا"}},
		Brands: []vouchers.ShopBrand{{
			Key: "itunes", Name: "آيتونز",
			Items: []vouchers.ShopItem{
				{Key: "us-10", Label: vouchers.FaceLabel("10.00", "USD"), FaceValue: "10.00", FaceCurrency: "USD"},
				{Key: "month", Label: "اشتراك شهر", FaceValue: "5", FaceCurrency: "USD"},
			},
		}},
	}
	byID := map[string]catalogSource{}
	for _, source := range catalogSources(view, nil) {
		byID[source.ID] = source
	}
	if got := byID["country.name:TR"].Defaults; got["en"] == "" || got["fr"] == "" {
		t.Fatalf("country defaults = %v", got)
	}
	if got := byID["item.label:itunes:us-10"].Defaults; got["en"] != "$10" || got["fr"] != "10 $" {
		t.Fatalf("face label defaults = %v", got)
	}
	if got := byID["item.label:itunes:month"].Defaults; got != nil {
		t.Fatalf("an operator's own label got a default: %v", got)
	}
	if _, ok := byID["brand.badge:itunes"]; ok {
		t.Fatal("an empty badge is listed for translation")
	}
}

func TestTheShelfsWordsAreBuiltOncePerWindow(t *testing.T) {
	h := newOrderHarness(t)
	_, listed := h.do(http.MethodGet, "/v1/customers/admin/translations", "admin-token", nil)
	brand := sourceOf(t, listed, "brand.name:")
	id := brand["id"].(string)
	read := func() any {
		t.Helper()
		_, pack := h.do(http.MethodGet, "/v2/customers/catalog/strings?lang=en", "", nil)
		return pack["strings"].(map[string]any)[id]
	}
	before := read()

	// Another node saves a translation: this node's words are trusted for a
	// few seconds, as its idea of the catalog is, then read again.
	if err := h.store.SetCatalogTranslations(context.Background(), []control.CatalogTranslation{
		{ID: id, Lang: "en", Text: "From another node", SourceHash: brand["hash"].(string)},
	}); err != nil {
		t.Fatal(err)
	}
	if got := read(); got != before {
		t.Fatalf("read again inside the window: %v", got)
	}
	h.clock.advance(shelfWordsTTL + time.Second)
	if got := read(); got != "From another node" {
		t.Fatalf("after the window: %v", got)
	}

	// A save on this node shows at once.
	if status, _ := h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": []map[string]any{{"id": id, "lang": "en", "text": "Saved here", "hash": brand["hash"]}},
	}); status != http.StatusOK {
		t.Fatalf("save: %d", status)
	}
	if got := read(); got != "Saved here" {
		t.Fatalf("after a save here: %v", got)
	}
}
