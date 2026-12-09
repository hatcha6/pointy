package relay

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/fcm"
)

// doIn is do from an app set to lang ("" is an app from before the setting).
func (h *orderHarness) doIn(lang, method, target, bearer string, body any) (int, map[string]any) {
	h.t.Helper()
	var raw []byte
	if body != nil {
		raw, _ = json.Marshal(body)
	}
	request := httptest.NewRequest(method, "http://relay.test"+target, bytes.NewReader(raw))
	request.RemoteAddr = "203.0.113.9:4000"
	if bearer != "" {
		request.Header.Set("Authorization", "Bearer "+bearer)
	}
	if lang != "" {
		request.Header.Set("Accept-Language", lang)
	}
	recorder := httptest.NewRecorder()
	h.server.ServeHTTP(recorder, request)
	return recorder.Code, decodeBody(h.t, recorder)
}

func TestTheAppsLanguageHeader(t *testing.T) {
	for raw, want := range map[string]string{
		"en": "en", "FR": "fr", " ar ": "ar", "": "",
		// A browser's own list, or a region, is not the app's choice.
		"en-US,en;q=0.9": "", "en-GB": "", "de": "",
	} {
		request := httptest.NewRequest(http.MethodGet, "/", nil)
		request.Header.Set("Accept-Language", raw)
		if got := customerLanguageHeader(request); got != want {
			t.Fatalf("%q: %q, want %q", raw, got, want)
		}
	}
}

// Each phone is written to in the language its app is in; a phone on a
// build from before the setting is written to in Arabic, as it always was.
func TestPushesGoInEachPhonesLanguage(t *testing.T) {
	h := newOrderHarness(t)
	pusher := &fakePusher{}
	h.server.CustomerPush = pusher
	english := h.customer("0911111111")
	id := customerIDOf(t, h, english)
	if status, _ := h.doIn("en", http.MethodPut, "/v1/customers/me/push", english, map[string]any{"token": "english-phone"}); status != http.StatusNoContent {
		t.Fatalf("register: %d", status)
	}
	h.clock.advance(2 * time.Minute)
	old := h.customer("0911111111")
	h.doIn("", http.MethodPut, "/v1/customers/me/push", old, map[string]any{"token": "old-phone"})
	h.clock.advance(2 * time.Minute)
	french := h.customer("0911111111")
	h.doIn("fr", http.MethodPut, "/v1/customers/me/push", french, map[string]any{"token": "french-phone"})

	notify := map[string]any{"audience": "customer", "customer_id": id, "title": "رصيدك جاهز", "body": "أضفنا ٥ دنانير",
		"texts": map[string]any{"en": map[string]any{"title": "Your credit is ready", "body": "We added 5 dinars"}}}
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", notify); status != http.StatusOK {
		t.Fatalf("notify: %d %v", status, body)
	}
	if got := pusher.sent["english-phone"].Title; got != "Your credit is ready" {
		t.Fatalf("the English phone got %q", got)
	}
	// French falls back to the operator's English, never to a machine's French.
	if got := pusher.sent["french-phone"].Title; got != "Your credit is ready" {
		t.Fatalf("the French phone got %q", got)
	}
	if got := pusher.sent["old-phone"].Title; got != "رصيدك جاهز" {
		t.Fatalf("the old phone got %q", got)
	}
	// The log keeps the Arabic the operator wrote first.
	_, log := h.do(http.MethodGet, "/v1/customers/admin/notifications?customer="+id, "admin-token", nil)
	if note := log["notifications"].([]any)[0].(map[string]any); note["title"] != "رصيدك جاهز" {
		t.Fatalf("logged %v", note)
	}

	// A language half written is refused, not sent half in Arabic.
	half := map[string]any{"audience": "all", "title": "t", "body": "b", "texts": map[string]any{"en": map[string]any{"title": "only a title"}}}
	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", half); status != http.StatusBadRequest {
		t.Fatalf("half a language: %d", status)
	}

	// To a topic: one send per language, Arabic to phones of no other.
	topic := map[string]any{"audience": "all", "title": "عرض", "body": "خصم",
		"texts": map[string]any{"en": map[string]any{"title": "Offer", "body": "A discount"}, "fr": map[string]any{"title": "Offre", "body": "Une remise"}}}
	if status, body := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token", topic); status != http.StatusOK {
		t.Fatalf("topic: %d %v", status, body)
	}
	want := map[string]string{
		"'all' in topics && !('lang-en' in topics) && !('lang-fr' in topics)": "عرض",
		"'all' in topics && 'lang-en' in topics":                              "Offer",
		"'all' in topics && 'lang-fr' in topics":                              "Offre",
	}
	if len(pusher.conditions) != len(want) {
		t.Fatalf("conditions = %v", pusher.conditions)
	}
	for condition, title := range want {
		if pusher.conditions[condition].Title != title {
			t.Fatalf("%s got %+v", condition, pusher.conditions[condition])
		}
	}
	// Without other languages the topic send is the plain one it always was.
	if status, _ := h.do(http.MethodPost, "/v1/customers/admin/notifications", "admin-token",
		map[string]any{"audience": "apk", "title": "عرض", "body": "خصم"}); status != http.StatusOK || pusher.topics[len(pusher.topics)-1] != "apk" {
		t.Fatalf("plain topic: %v", pusher.topics)
	}
}

func TestLanguageConditionsGroupLanguagesThatShareAMessage(t *testing.T) {
	arabic := fcm.Message{Title: "عرض"}
	english := fcm.Message{Title: "Offer"}
	got := languageConditions("ios", map[fcm.Message][]string{arabic: {"ar"}, english: {"en", "fr"}})
	if len(got) != 2 || got[0].condition != "'ios' in topics && !('lang-en' in topics) && !('lang-fr' in topics)" ||
		got[1].condition != "'ios' in topics && ('lang-en' in topics || 'lang-fr' in topics)" || got[1].message != english {
		t.Fatalf("conditions = %+v", got)
	}
}

// The customer's screens name an order in their language, from today's
// shelf; the order itself keeps the Arabic it was placed under.
func TestOrderNamesInTheAppsLanguage(t *testing.T) {
	h := newOrderHarness(t)
	token := h.customer("0911111111")
	if status, body := h.do(http.MethodPost, "/v1/customers/orders", token, sadadOrder("libyana-10", "10.00", "o-1", 1)); status != http.StatusCreated {
		t.Fatalf("order: %d %v", status, body)
	}
	_, arabic := h.do(http.MethodGet, "/v1/customers/orders", token, nil)
	stored := arabic["orders"].([]any)[0].(map[string]any)["name"].(string)
	brand, _, _ := strings.Cut(stored, " · ")
	if err := h.store.SetCatalogTranslations(context.Background(), []control.CatalogTranslation{{
		ID: "brand.name:libyana", Lang: "en", Text: "Libyana", SourceHash: catalogTextHash(brand), Actor: "test",
	}}); err != nil {
		t.Fatal(err)
	}
	_, english := h.doIn("en", http.MethodGet, "/v1/customers/orders", token, nil)
	if name := english["orders"].([]any)[0].(map[string]any)["name"].(string); !strings.HasPrefix(name, "Libyana") || strings.Contains(name, brand) {
		t.Fatalf("English name %q (Arabic %q)", name, stored)
	}
	// An app from before the setting, and an Arabic one, see the stored name.
	for _, lang := range []string{"", "ar"} {
		_, again := h.doIn(lang, http.MethodGet, "/v1/customers/orders", token, nil)
		if name := again["orders"].([]any)[0].(map[string]any)["name"]; name != stored {
			t.Fatalf("%q: %v, want %q", lang, name, stored)
		}
	}
	order, err := h.store.ListCustomerOrders(context.Background(), control.CustomerOrderFilter{Limit: 1})
	if err != nil || order[0].ItemName != stored {
		t.Fatalf("stored %v %v", order, err)
	}
}

// The order-ended push names the order in the phone's language too.
func TestOrderEndedPushInEnglish(t *testing.T) {
	order := control.CustomerOrder{ID: "o", Status: control.CustomerOrderDelivered, ItemKey: "libyana-10", BrandKey: "libyana"}
	english, ok := customerOrderMessageIn("en", order, "Libyana · 10 LYD", false)
	if !ok || english.Title != "Your card code is ready" || english.Body != "Libyana · 10 LYD: tap to see the code." {
		t.Fatalf("english %+v", english)
	}
	order.ItemName = "ليبيانا · 10 دينار"
	arabic, _ := customerOrderMessage(order, false)
	if arabic.Body != "ليبيانا · 10 دينار: اضغط لعرض الرمز." {
		t.Fatalf("arabic %+v", arabic)
	}
}

func TestScheduledPushesKeepTheirOtherLanguages(t *testing.T) {
	texts := func(lang string) fcm.Message {
		return fcm.Message{Title: inLanguage(lang, "عنوان", "Title", "Titre"), Body: inLanguage(lang, "نص", "Body", "Corps")}
	}
	kept := scheduledTexts(texts)
	if kept["en"].Title != "Title" || kept["fr"].Body != "Corps" || len(kept) != 2 {
		t.Fatalf("kept %v", kept)
	}
	if scheduledTexts(samePush(fcm.Message{Title: "a", Body: "b"})) != nil {
		t.Fatalf("an Arabic-only push kept other languages")
	}
	push := control.ScheduledCustomerPush{Title: "عنوان", Body: "نص", Texts: kept}
	if got := scheduledPushText(push)("fr"); got.Title != "Titre" {
		t.Fatalf("fr %+v", got)
	}
	if got := scheduledPushText(control.ScheduledCustomerPush{Title: "عنوان", Body: "نص"})("en"); got.Title != "عنوان" {
		t.Fatalf("a push from before: %+v", got)
	}
}

type languageOTPSender struct{ lang, phone string }

func (s *languageOTPSender) SendCustomerOTP(ctx context.Context, phone, code string) error {
	return s.SendCustomerOTPIn(ctx, phone, code, "ar")
}

func (s *languageOTPSender) SendCustomerOTPIn(_ context.Context, phone, _ string, lang string) error {
	s.lang, s.phone = lang, phone
	return nil
}

func TestTheSignInCodeGoesInTheAppsLanguage(t *testing.T) {
	h := newOrderHarness(t)
	sender := &languageOTPSender{}
	h.server.Customers.Sender = sender
	h.server.Customers.TestMode = false
	for _, c := range []struct{ header, want, phone string }{
		{"fr", "fr", "0911111111"}, {"", "ar", "0922222222"}, {"en-US,en;q=0.9", "ar", "0933333333"},
	} {
		if status, body := h.doIn(c.header, http.MethodPost, "/v1/customers/auth/otp", "", map[string]any{"phone": c.phone}); status != http.StatusOK {
			t.Fatalf("otp: %d %v", status, body)
		}
		if sender.lang != c.want {
			t.Fatalf("%q texted in %q", c.header, sender.lang)
		}
	}
	resala := ResalaCustomerOTPSender{TemplateID: "ar-1", Templates: map[string]string{"en": "en-1", "fr": ""}}
	if resala.otpTemplate("en") != "en-1" || resala.otpTemplate("fr") != "ar-1" || resala.otpTemplate("ar") != "ar-1" {
		t.Fatalf("templates")
	}
}

func TestOfferWordsInEachLanguage(t *testing.T) {
	offer := control.CustomerOffer{Title: "خصم", Badge: "شتاء", Notice: control.CustomerOfferNotice{Title: "هدية", Body: "لك"},
		Texts: map[string]control.OfferWords{"en": {Title: "Discount", NoticeTitle: "A gift"}}}
	if words := offer.In("en"); words.Title != "Discount" || words.Badge != "شتاء" || words.NoticeTitle != "A gift" || words.NoticeBody != "لك" {
		t.Fatalf("en %+v", words)
	}
	if words := offer.In("fr"); words.Title != "خصم" {
		t.Fatalf("fr %+v", words)
	}
	if got := offerNoticeMessageIn("en", offer, control.CustomerOfferReminderNotice); got.Title != "Your offer ends tomorrow" ||
		!strings.Contains(got.Body, "“Discount”") {
		t.Fatalf("reminder %+v", got)
	}
	if _, err := control.NormalizeOfferTexts(map[string]control.OfferWords{"de": {Title: "x"}}); err == nil {
		t.Fatalf("German words were taken")
	}
}

func TestESIMNamesInEachLanguage(t *testing.T) {
	if got := esimPlaceName("en", "تركيا", "TR", nil); got != "Türkiye" && got != "Turkey" {
		t.Fatalf("en %q", got)
	}
	if got := esimPlaceName("fr", "أوروبا", "", map[string]string{"en": "Europe"}); got != "Europe" {
		t.Fatalf("fr falls back to en: %q", got)
	}
	if got := esimPlaceName("ar", "تركيا", "TR", nil); got != "تركيا" {
		t.Fatalf("ar %q", got)
	}
	names := esimAccessRegionNames("EU-43", make([]string, 33))
	if names["en"] != "Europe and Morocco · 33 countries" || names["fr"] != "Europe et Maroc · 33 pays" {
		t.Fatalf("regions %v", names)
	}
	n := &orderNames{lang: "en"}
	order := control.CustomerOrder{ItemKey: "esim-topup:8901:pkg", BrandKey: "esim:TR", ItemName: "تركيا · ⁦3 GB⁩ · 7 أيام"}
	if got := n.esimNameFromStored(order); !strings.HasSuffix(got, " · ⁦3 GB⁩ · 7 days") || strings.Contains(got, "تركيا") {
		t.Fatalf("stored eSIM name %q", got)
	}
	order.ItemName = "تركيا · غير محدودة · يومان"
	if got := n.esimNameFromStored(order); !strings.HasSuffix(got, " · Unlimited · 2 days") {
		t.Fatalf("unlimited %q", got)
	}
}

func TestAiraloPlanNotesInEachLanguage(t *testing.T) {
	plan := esimPlan{Operator: "تركسل", OtherInfo: "يعمل على شبكة تركسل",
		Words: map[string]esimPlanWords{"en": {Operator: "Turkcell", OtherInfo: "Works on Turkcell"}, "fr": {OtherInfo: "Fonctionne sur Turkcell"}}}
	if operator, info := plan.in("ar"); operator != "تركسل" || info != "يعمل على شبكة تركسل" {
		t.Fatalf("ar %q %q", operator, info)
	}
	if operator, info := plan.in("en"); operator != "Turkcell" || info != "Works on Turkcell" {
		t.Fatalf("en %q %q", operator, info)
	}
	// French has its own notes, and falls back to the English operator.
	if operator, info := plan.in("fr"); operator != "Turkcell" || info != "Fonctionne sur Turkcell" {
		t.Fatalf("fr %q %q", operator, info)
	}
	if operator, _ := (esimPlan{Operator: "Vodafone"}).in("fr"); operator != "Vodafone" {
		t.Fatalf("no words: %q", operator)
	}
}

func TestRunnerAliasesInEachLanguage(t *testing.T) {
	if len(runnerAnimalsEN) != len(runnerAnimals) || len(runnerAnimalsFR) != len(runnerAnimals) ||
		len(runnerTraitsEN) != len(runnerTraits) || len(runnerTraitsFR) != len(runnerTraits) {
		t.Fatal("the tables are out of step")
	}
	for _, id := range []string{"c1", "c2", "c3", "c4"} {
		if RunnerAlias(id) != RunnerAliasIn("ar", id) {
			t.Fatalf("%s: the Arabic name moved", id)
		}
		if en := RunnerAliasIn("en", id); strings.ContainsAny(en, "ابتثجحخدذرزسشصضطظعغفقكلمنهوي") {
			t.Fatalf("%s: English %q", id, en)
		}
	}
	// The gazelle is feminine in French.
	for i := 0; i < 5000; i++ {
		id := fmt.Sprint(i)
		if name := RunnerAliasIn("fr", id); strings.HasPrefix(name, "Gazelle ") {
			if name != "Gazelle dorée" && strings.HasSuffix(name, "doré") {
				t.Fatalf("%q", name)
			}
			return
		}
	}
	t.Fatal("no gazelle in 5000 ids")
}
