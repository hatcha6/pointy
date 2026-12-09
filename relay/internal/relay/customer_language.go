package relay

import (
	"context"
	"net/http"
	"strings"

	"pointy/relay/internal/control"
)

// customerLanguageHeader is the language the app asked for, or "" when it did
// not say. The app sends one bare tag ("ar", "en" or "fr"). A browser's own
// list ("en-US,en;q=0.9") or an older build's silence is not a choice, so
// both stay Arabic: the app the customer had before spoke only Arabic.
func customerLanguageHeader(r *http.Request) string {
	value := strings.ToLower(strings.TrimSpace(r.Header.Get("Accept-Language")))
	for _, lang := range control.CustomerLanguages {
		if value == lang {
			return lang
		}
	}
	return ""
}

// customerLanguage is the language to answer r in: Arabic unless the app
// chose another.
func customerLanguage(r *http.Request) string {
	return control.CustomerLanguage(customerLanguageHeader(r))
}

// rememberCustomerLanguage keeps the language this device asked for, so what
// the relay sends it later (pushes) is in that language too. A failure only
// costs the push its language, never the request.
func (s HTTPServer) rememberCustomerLanguage(ctx context.Context, store control.CustomerStore, session *control.CustomerSession, lang string) {
	if lang == "" || session.Language == lang {
		return
	}
	languages, ok := store.(control.CustomerLanguageStore)
	if !ok {
		return
	}
	if err := languages.SetCustomerSessionLanguage(context.WithoutCancel(ctx), session.CustomerID, session.ID, lang); err != nil {
		s.logger().Warn("customer language not kept", "error", err)
		return
	}
	session.Language = lang
}

// inLanguage picks the text written for lang: the relay's own words, written
// by hand in each language the app speaks. Arabic for any other.
func inLanguage(lang, arabic, english, french string) string {
	switch control.CustomerLanguage(lang) {
	case "en":
		return english
	case "fr":
		return french
	}
	return arabic
}
