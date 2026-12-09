package relay

import (
	"context"
	"net/url"
	"strings"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/fcm"
	"pointy/relay/internal/vouchers"
)

// customerOrderPushBudget bounds telling one customer's phones.
const customerOrderPushBudget = 10 * time.Second

// customerOrderWaitWindow is how long the app's waiting page asks the
// customer to stay: until then it shows the ending itself, and only after it
// says «يتأخر المورّد» and that a notification will come. An order that ends
// inside it is not pushed. The app reads it from every order (wait_seconds),
// so this is the one place it is set.
const customerOrderWaitWindow = 3 * time.Minute

// tellCustomerOrderEnded lets the customer know how an order ended that their
// app was not asking about: a code a supplier delivered minutes later, or a
// card that could not be had and went back to their credit. Tapping it opens
// the order in «كروتي». Only an order that outlasted the app's waiting page
// ([customerOrderWaitWindow]) is told: one that ended sooner, even through a
// supplier's webhook, is on the customer's screen already. The app also keeps
// quiet while it shows that very order.
func (s HTTPServer) tellCustomerOrderEnded(ctx context.Context, order control.CustomerOrder, toAccount bool) {
	if s.CustomerPush == nil || order.Review || endedWithinTheWait(order, s.clock().Now()) {
		return
	}
	store, ok := s.Store.(customerAdminStore)
	if !ok {
		return
	}
	if _, ok := customerOrderMessage(order, toAccount); !ok {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), customerOrderPushBudget)
	defer cancel()
	sessions, err := store.CustomerSessions(ctx, order.CustomerID)
	if err != nil {
		s.logger().Warn("telling a customer their order ended: sessions unreadable", "order_id", order.ID, "error", err)
		return
	}
	var record control.CustomerNotification
	texts := func(lang string) fcm.Message {
		message, _ := customerOrderMessageIn(lang, order, s.orderNamesIn(ctx, lang).name(order), toAccount)
		return message
	}
	s.pushToDevices(ctx, store, sessions, texts, &record, pushOrderEnded)
	if record.Devices > 0 {
		s.logger().Info("told a customer their order ended", "order_id", order.ID, "status", order.Status,
			"devices", record.Devices, "sent", record.Sent, "failed", record.Failed)
	}
}

// endedWithinTheWait reports whether the order ended inside the app's waiting
// window, counted from its payment (or from when it was placed, for one the
// customer's credit paid).
func endedWithinTheWait(order control.CustomerOrder, now time.Time) bool {
	start := order.CreatedAt
	if order.PaidAt != nil {
		start = *order.PaidAt
	}
	end := now
	if order.CompletedAt != nil {
		end = *order.CompletedAt
	}
	return end.Sub(start) < customerOrderWaitWindow
}

// customerOrderMessage is what a customer's phone says about an order that
// ended without them watching; toAccount is a card sent to an account, which
// has no code to show. A top-up names the account as the customer knows it:
// the player's account, Telegram, the Steam wallet, or a Steam gift.
func customerOrderMessage(order control.CustomerOrder, toAccount bool) (fcm.Message, bool) {
	return customerOrderMessageIn("ar", order, order.ItemName, toAccount)
}

// customerOrderMessageIn is customerOrderMessage in lang, the order called name.
func customerOrderMessageIn(lang string, order control.CustomerOrder, name string, toAccount bool) (fcm.Message, bool) {
	link := customerOrderLink(order.ID)
	toAccount = toAccount || len(order.Account) > 0
	kind := orderAccountKind(order.BrandKey)
	say := func(title, body string) (fcm.Message, bool) {
		return fcm.Message{Title: title, Body: body, Link: link, Order: order.ID}, true
	}
	switch order.Status {
	case control.CustomerOrderDelivered:
		if item, isESIM := parseESIMItem(order.ItemKey); isESIM {
			if item.topUp() {
				return fcm.Message{
					Title: inLanguage(lang, "تمّ شحن شريحتك", "Your eSIM is topped up", "Votre eSIM est rechargée"),
					Body:  inLanguage(lang, name+" أُضيفت إلى شريحتك.", name+" was added to your eSIM.", name+" a été ajouté à votre eSIM."),
					Link:  customerESIMLink(item.ICCID), Order: order.ID,
				}, true
			}
			return say(inLanguage(lang, "شريحتك جاهزة للتثبيت", "Your eSIM is ready to install", "Votre eSIM est prête à installer"),
				inLanguage(lang, name+": اضغط لتثبيتها.", name+": tap to install it.", name+" : touchez pour l’installer."))
		}
		if toAccount {
			switch kind {
			case vouchers.TargetSteamInvite:
				return say(inLanguage(lang, "أُرسلت الهدية", "Gift sent", "Cadeau envoyé"),
					inLanguage(lang, "اقبل طلب الصداقة في ستيم لتصلك "+name+".",
						"Accept the friend request on Steam to receive "+name+".",
						"Acceptez la demande d’ami sur Steam pour recevoir "+name+"."))
			case vouchers.TargetSteam:
				return say(inLanguage(lang, "أُضيف الرصيد", "Balance added", "Solde ajouté"),
					inLanguage(lang, name+" أُضيف إلى محفظة ستيم.", name+" was added to your Steam wallet.", name+" a été ajouté à votre portefeuille Steam."))
			}
			return say(inLanguage(lang, "تمّ الشحن", "Top-up done", "Recharge effectuée"),
				inLanguage(lang, name+" وصل إلى "+accountPlaceIn("ar", kind)+".",
					name+" reached "+accountPlaceIn("en", kind)+".",
					name+" est arrivé sur "+accountPlaceIn("fr", kind)+"."))
		}
		return say(inLanguage(lang, "رمز بطاقتك جاهز", "Your card code is ready", "Le code de votre carte est prêt"),
			inLanguage(lang, name+": اضغط لعرض الرمز.", name+": tap to see the code.", name+" : touchez pour voir le code."))
	case control.CustomerOrderRefunded:
		if toAccount {
			if kind == vouchers.TargetSteamInvite {
				return say(inLanguage(lang, "تعذّر إرسال الهدية", "The gift could not be sent", "Le cadeau n’a pas pu être envoyé"),
					inLanguage(lang, "لم نتمكن من إرسال "+name+"، وأعدنا المبلغ إلى رصيدك.",
						"We could not send "+name+", and the amount is back in your balance.",
						"Nous n’avons pas pu envoyer "+name+" ; le montant a été remis sur votre solde."))
			}
			return say(inLanguage(lang, "تعذّر الشحن", "The top-up failed", "La recharge a échoué"),
				inLanguage(lang, "لم يصل "+name+" إلى "+accountPlaceIn("ar", kind)+"، وأعدنا المبلغ إلى رصيدك.",
					name+" did not reach "+accountPlaceIn("en", kind)+", and the amount is back in your balance.",
					name+" n’est pas arrivé sur "+accountPlaceIn("fr", kind)+" ; le montant a été remis sur votre solde."))
		}
		return say(inLanguage(lang, "تعذّر تسليم بطاقتك", "Your card could not be delivered", "Votre carte n’a pas pu être livrée"),
			inLanguage(lang, "لم نتمكن من الحصول على "+name+"، وأعدنا المبلغ إلى رصيدك.",
				"We could not get "+name+", and the amount is back in your balance.",
				"Nous n’avons pas pu obtenir "+name+" ; le montant a été remis sur votre solde."))
	}
	return fcm.Message{}, false
}

// orderAccountKind is the kind of account an order's brand sends to, by the
// catalog's brand prefixes: tg- Telegram, steam- a Steam wallet, sg- a Steam
// gift; anything else a game's player account.
func orderAccountKind(brandKey string) string {
	switch {
	case strings.HasPrefix(brandKey, "tg-"):
		return vouchers.TargetTelegram
	case strings.HasPrefix(brandKey, "steam-"):
		return vouchers.TargetSteam
	case strings.HasPrefix(brandKey, "sg-"):
		return vouchers.TargetSteamInvite
	}
	return vouchers.TargetGameAccount
}

// accountPlace is where a top-up lands, as a sentence ends («إلى حساب
// اللاعب»), in the app's own words: the customer may top up someone else.
func accountPlace(kind string) string { return accountPlaceIn("ar", kind) }

// accountPlaceIn is accountPlace in lang.
func accountPlaceIn(lang, kind string) string {
	switch kind {
	case vouchers.TargetTelegram:
		return inLanguage(lang, "حساب تيليجرام", "the Telegram account", "le compte Telegram")
	case vouchers.TargetSteam:
		return inLanguage(lang, "محفظة ستيم", "the Steam wallet", "le portefeuille Steam")
	}
	return inLanguage(lang, "حساب اللاعب", "the player’s account", "le compte du joueur")
}

// customerOrderLink opens one order in «كروتي».
func customerOrderLink(orderID string) string {
	return "https://cards.dftr.ly/my-cards/" + url.PathEscape(orderID)
}
