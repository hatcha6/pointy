package relay

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestCatalogV2CarriesNoTextAndIgnoresTextEdits(t *testing.T) {
	h := newOrderHarness(t)
	status, shelf := h.do(http.MethodGet, "/v2/customers/catalog?channel=apk", "", nil)
	if status != http.StatusOK || shelf["version"] == "" {
		t.Fatalf("v2: %d %v", status, shelf)
	}
	_, v1 := h.do(http.MethodGet, "/v1/customers/catalog?channel=apk", "", nil)
	v1Names := map[string]string{}
	for _, raw := range v1["brands"].([]any) {
		brand := raw.(map[string]any)
		v1Names[brand["key"].(string)] = brand["name"].(string)
	}
	brands := shelf["brands"].([]any)
	if len(brands) != len(v1Names) || len(brands) == 0 {
		t.Fatalf("v2 has %d brands, v1 %d", len(brands), len(v1Names))
	}
	for _, raw := range brands {
		brand := raw.(map[string]any)
		for _, field := range []string{"name", "badge", "redeem_hint"} {
			if _, ok := brand[field]; ok {
				t.Fatalf("v2 brand carries %s", field)
			}
		}
		for _, item := range brand["items"].([]any) {
			if _, ok := item.(map[string]any)["label"]; ok {
				t.Fatal("v2 item carries a label")
			}
		}
		// The Arabic name stays searchable.
		found := false
		for _, alias := range brand["aliases"].([]any) {
			found = found || alias == v1Names[brand["key"].(string)]
		}
		if !found {
			t.Fatalf("%v: the Arabic name is not among the aliases", brand["key"])
		}
	}

	// A translation changes the words, not the v2 shelf.
	request := httptest.NewRequest(http.MethodGet, "http://relay.test/v2/customers/catalog?channel=apk", nil)
	recorder := httptest.NewRecorder()
	h.server.ServeHTTP(recorder, request)
	etag := recorder.Header().Get("ETag")
	_, listed := h.do(http.MethodGet, "/v1/customers/admin/translations", "admin-token", nil)
	source := sourceOf(t, listed, "brand.name:")
	if status, _ := h.do(http.MethodPut, "/v1/customers/admin/translations", "admin-token", map[string]any{
		"entries": []map[string]any{{"id": source["id"], "lang": "en", "text": "Translated", "hash": source["hash"]}},
	}); status != http.StatusOK {
		t.Fatalf("save: %d", status)
	}
	request = httptest.NewRequest(http.MethodGet, "http://relay.test/v2/customers/catalog?channel=apk", nil)
	request.Header.Set("If-None-Match", etag)
	recorder = httptest.NewRecorder()
	h.server.ServeHTTP(recorder, request)
	if etag == "" || recorder.Code != http.StatusNotModified {
		t.Fatalf("after a translation: %d (etag %q)", recorder.Code, etag)
	}
}

func TestCatalogV2FirstPartCarriesItsOwnWords(t *testing.T) {
	h := newOrderHarness(t)
	status, part := h.do(http.MethodGet, "/v2/customers/catalog?channel=apk&part=first&lang=en", "", nil)
	if status != http.StatusOK || part["partial"] != true || part["lang"] != "en" {
		t.Fatalf("first part: %d %v", status, part)
	}
	words := part["strings"].(map[string]any)
	for _, raw := range part["brands"].([]any) {
		key := raw.(map[string]any)["key"].(string)
		if words["brand.name:"+key] == nil {
			t.Fatalf("no name for %s in the first part", key)
		}
	}
	if status, _ := h.do(http.MethodGet, "/v2/customers/catalog?channel=apk&part=first&lang=xx", "", nil); status != http.StatusBadRequest {
		t.Fatalf("bad lang: %d", status)
	}
	_, whole := h.do(http.MethodGet, "/v2/customers/catalog?channel=apk", "", nil)
	if _, ok := whole["strings"]; ok {
		t.Fatal("the whole v2 shelf carries words")
	}
}

func TestCatalogV2VersionFollowsPricesNotWords(t *testing.T) {
	shelf := func(label, hint, price string) CustomerCatalogView {
		return CustomerCatalogView{Brands: []customerBrand{{
			Key: "a", Name: "ليبيانا", RedeemHint: hint, Aliases: []string{"x"},
			Items: []customerItem{{Key: "i", Label: label, Price: price}},
		}}}
	}
	same := versionByContent(shelf("10 دينار", "اطلب", "10").withoutText()).Version
	if reworded := versionByContent(shelf("عشرة", "اتصل", "10").withoutText()).Version; reworded != same {
		t.Fatal("new words changed the v2 version")
	}
	if repriced := versionByContent(shelf("10 دينار", "اطلب", "11").withoutText()).Version; repriced == same {
		t.Fatal("a price change kept the version")
	}
}
