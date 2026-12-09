package relay

import (
	"context"
	"errors"
	"sort"
	"strings"

	"pointy/relay/internal/control"
	"pointy/relay/internal/fcm"
)

// customerLanguageTopic is the topic a phone joins for the app's language;
// an Arabic phone (and every build from before) joins none.
func customerLanguageTopic(lang string) string { return "lang-" + lang }

// conditionPusher sends to a Firebase topic condition. The live client does;
// a relay whose pusher does not sends the Arabic to the plain topic.
type conditionPusher interface {
	SendCondition(ctx context.Context, condition string, message fcm.Message) error
}

var errOperatorTexts = errors.New("a translated notification needs both its title and its words, in en or fr")

// operatorPushText is an operator's notification in each language: the
// Arabic they wrote, and their own words for the other languages, French
// falling back to English, then to the Arabic.
func operatorPushText(arabic fcm.Message, texts map[string]control.PushWords) (pushText, error) {
	given := map[string]control.PushWords{}
	for lang, words := range texts {
		words.Title, words.Body = strings.TrimSpace(words.Title), strings.TrimSpace(words.Body)
		if words.Title == "" && words.Body == "" {
			continue
		}
		if lang == "ar" || control.CustomerLanguage(lang) != lang || words.Title == "" || words.Body == "" {
			return nil, errOperatorTexts
		}
		given[lang] = words
	}
	return func(lang string) fcm.Message {
		chain := map[string][]string{"fr": {"fr", "en"}, "en": {"en"}}[control.CustomerLanguage(lang)]
		for _, each := range chain {
			if words, ok := given[each]; ok {
				message := arabic
				message.Title, message.Body = words.Title, words.Body
				return message
			}
		}
		return arabic
	}, nil
}

// sendTopicInLanguages sends texts to every phone of topic, each in its
// language: one Firebase send per distinct message, Arabic to the phones of
// no other language's topic. With one message for all, it is the plain
// topic send it always was.
func (s HTTPServer) sendTopicInLanguages(ctx context.Context, topic string, texts pushText) error {
	groups := map[fcm.Message][]string{}
	for _, lang := range control.CustomerLanguages {
		message := texts(lang)
		groups[message] = append(groups[message], lang)
	}
	conditions, ok := s.CustomerPush.(conditionPusher)
	if len(groups) == 1 || !ok {
		return s.CustomerPush.SendTopic(ctx, topic, texts("ar"))
	}
	var failed []error
	for _, condition := range languageConditions(topic, groups) {
		if err := conditions.SendCondition(ctx, condition.condition, condition.message); err != nil {
			failed = append(failed, err)
		}
	}
	return errors.Join(failed...)
}

type languageCondition struct {
	condition string
	message   fcm.Message
}

// languageConditions writes each group's Firebase condition, in a stable
// order: the Arabic group is topic less every other language's topic.
func languageConditions(topic string, groups map[fcm.Message][]string) []languageCondition {
	out := make([]languageCondition, 0, len(groups))
	for message, langs := range groups {
		in := map[string]bool{}
		for _, lang := range langs {
			in[lang] = true
		}
		var parts []string
		if in["ar"] {
			for _, lang := range control.CustomerLanguages[1:] {
				if !in[lang] {
					parts = append(parts, "!('"+customerLanguageTopic(lang)+"' in topics)")
				}
			}
		} else {
			var any []string
			for _, lang := range langs {
				any = append(any, "'"+customerLanguageTopic(lang)+"' in topics")
			}
			sort.Strings(any)
			if len(any) == 1 {
				parts = append(parts, any[0])
			} else {
				parts = append(parts, "("+strings.Join(any, " || ")+")")
			}
		}
		condition := "'" + topic + "' in topics"
		for _, part := range parts {
			condition += " && " + part
		}
		out = append(out, languageCondition{condition: condition, message: message})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].condition < out[j].condition })
	return out
}
