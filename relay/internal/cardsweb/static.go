package cardsweb

import (
	"html"
	"io/fs"
	"strings"
)

// A page's content as plain HTML: what the app draws on its canvas, written
// out for whoever cannot run the app. A search engine reads it, and a browser
// without scripts shows it as the page, its links leading to the same pages
// of the other brands.
//
// It carries no pictures (the app has already fetched its own) and is a few
// kilobytes compressed. Where the app runs it is kept out of sight and out of
// the keyboard's way (staticHead): the app is the page.

// staticHead styles the content for a browser without scripts, and puts it
// aside in one that runs the app.
const staticHead = `  <style>
    #static{font:16px/1.8 system-ui,-apple-system,"Segoe UI",Tahoma,sans-serif;color:#1c1917;max-width:760px;margin:0 auto;padding:24px 20px 64px}
    #static a{color:#0f766e}
    #static table{border-collapse:collapse;width:100%}
    #static th,#static td{padding:8px 4px;border-bottom:1px solid #e7e5e4;text-align:start}
    #static ul{padding-inline-start:20px}
    #static nav,#static footer{font-size:14px}
    .app #static{position:absolute;width:1px;height:1px;margin:-1px;padding:0;overflow:hidden;clip-path:inset(50%);white-space:nowrap}
    @media (prefers-color-scheme:dark){#static{color:#e7e5e4}#static a{color:#5eead4}#static th,#static td{border-color:#292524}}
  </style>
  <script>document.documentElement.classList.add("app")</script>
  <noscript><style>#splash{display:none}</style></noscript>
`

// staticTail takes the content out of the keyboard's and a screen reader's
// way once the app is the page.
const staticTail = `<script>document.getElementById("static").inert=true</script>`

var esc = html.EscapeString

func link(path, text string) string {
	return `<a href="` + esc(path) + `">` + esc(text) + `</a>`
}

// frame is a page's content between the site's header and footer.
func (p pages) frame(crumbs []crumb, inner string) string {
	var out strings.Builder
	out.WriteString(`<div id="static">` + "\n<header><p>" + link(p.at("/"), p.site()) + "</p></header>\n")
	if len(crumbs) > 1 {
		out.WriteString(`<nav aria-label="` + esc(p.say("مسار الصفحة", "Breadcrumb", "Fil d’Ariane")) + `">`)
		for i, c := range crumbs {
			if i > 0 {
				out.WriteString(p.say(" ‹ ", " › ", " › "))
			}
			if i == len(crumbs)-1 {
				out.WriteString(esc(c.name))
			} else {
				out.WriteString(link(c.path, c.name))
			}
		}
		out.WriteString("</nav>\n")
	}
	out.WriteString("<main>\n" + inner + "</main>\n<footer>\n")
	if categories := p.categories(); len(categories) > 0 {
		out.WriteString("<p>" + esc(p.say("الأقسام: ", "Sections: ", "Rayons : ")))
		for i, key := range categories {
			if i > 0 {
				out.WriteString(" · ")
			}
			out.WriteString(link(p.at(categoryPath(key)), p.categoryName(key)))
		}
		out.WriteString("</p>\n")
	}
	out.WriteString("<p>" + link(p.at("/about"), p.say("عن التطبيق", "About the app", "À propos de l’application")) +
		" · " + link(p.at("/privacy"), p.say("سياسة الخصوصية", "Privacy policy", "Politique de confidentialité")) +
		" · " + link(p.at("/terms"), p.say("شروط الاستخدام", "Terms of use", "Conditions d’utilisation")))
	if store := p.h.stores.IOS; store != "" {
		out.WriteString(` · <a href="` + esc(store) + `" rel="noopener">` +
			esc(p.say("التطبيق على App Store", "The app on the App Store", "L’application sur l’App Store")) + `</a>`)
	}
	if store := p.h.stores.Android; store != "" {
		out.WriteString(` · <a href="` + esc(store) + `" rel="noopener">` +
			esc(p.say("التطبيق على Google Play", "The app on Google Play", "L’application sur Google Play")) + `</a>`)
	}
	out.WriteString("<br>" + p.languageLinks())
	out.WriteString("</p>\n</footer>\n</div>\n" + staticTail + "\n")
	return out.String()
}

func (p pages) homeContent() string {
	var out strings.Builder
	out.WriteString("<h1>" + esc(p.say(siteName+": كروت الشحن والإنترنت والألعاب في "+country,
		siteLatinName+": top-up, internet and gaming cards in Libya",
		"Daftar Cartes : cartes de recharge, internet et jeux en Libye")) + "</h1>\n")
	out.WriteString("<p>" + esc(p.homeDescription()) + "</p>\n")
	for _, key := range p.categories() {
		out.WriteString("<section>\n<h2>" + link(p.at(categoryPath(key)), p.categoryName(key)) + "</h2>\n")
		out.WriteString(p.brandList(p.brandsIn(key)))
		out.WriteString("</section>\n")
	}
	return p.frame(nil, out.String())
}

func (p pages) categoryContent(key, name string, crumbs []crumb) string {
	var out strings.Builder
	out.WriteString("<h1>" + esc(p.say("كروت "+name+" في "+country, name+" cards in Libya", "Cartes "+name+" en Libye")) + "</h1>\n")
	out.WriteString("<p>" + esc(p.say("اختر الكرت، ادفع إلكترونياً، ويصلك فوراً من "+siteName+".",
		"Choose the card, pay online, and get it instantly from "+siteLatinName+".",
		"Choisissez la carte, payez en ligne et recevez-la aussitôt sur Daftar Cartes.")) + "</p>\n")
	out.WriteString(p.brandList(p.brandsIn(key)))
	return p.frame(crumbs, out.String())
}

// brandList links brands, each with where its prices start.
func (p pages) brandList(keys []string) string {
	var out strings.Builder
	out.WriteString("<ul>\n")
	for _, key := range keys {
		brand := p.shelf.Brands[key]
		out.WriteString("<li>" + link(p.at(brandPath(key)), p.brandPhrase(key, brand)))
		prices := pricesOf(brand.Items)
		switch {
		case !prices.available:
			out.WriteString(esc(p.say(" (غير متوفر حالياً)", " (not available right now)", " (indisponible pour le moment)")))
		case prices.low != "":
			out.WriteString(esc(p.priced(p.say("، من ", ", from ", ", dès "), prices.low, p.shelf.Currency)))
		}
		out.WriteString("</li>\n")
	}
	out.WriteString("</ul>\n")
	return out.String()
}

// brandContent is a brand's page, led by the chosen card when there is one.
func (p pages) brandContent(key string, brand PreviewBrand, chosen *PreviewItem, crumbs []crumb) string {
	currency := p.shelf.Currency
	phrase := p.brandPhrase(key, brand)
	brandName := p.brandName(key)
	var out strings.Builder
	if chosen != nil {
		name := brandName + " " + p.itemName(key, brand, *chosen)
		out.WriteString("<h1>" + esc(name) + "</h1>\n")
		out.WriteString("<p>" + esc(p.say("السعر: "+p.money(chosen.Price, currency)+"، متوفر الآن. ادفع إلكترونياً ويصلك فوراً من "+siteName+".",
			"Price: "+p.money(chosen.Price, currency)+", available now. Pay online and get it instantly from "+siteLatinName+".",
			"Prix : "+p.money(chosen.Price, currency)+", disponible maintenant. Payez en ligne et recevez-la aussitôt sur Daftar Cartes.")) + "</p>\n")
		out.WriteString("<p>" + link(p.at(brandPath(key)), p.say("كل فئات "+brandName, "All "+brandName+" cards", "Toutes les cartes "+brandName)) + "</p>\n")
	} else {
		out.WriteString("<h1>" + esc(phrase+p.say(" في "+country, " in Libya", " en Libye")) + "</h1>\n")
		prices := pricesOf(brand.Items)
		lead := phrase + p.say(" أونلاين في "+country+" من "+siteName, " online in Libya from "+siteLatinName, " en ligne en Libye sur Daftar Cartes")
		if prices.available {
			lead += p.priced(p.say("، والأسعار تبدأ من ", ", with prices from ", ", à partir de "), prices.low, currency)
		}
		out.WriteString("<p>" + esc(lead+". "+p.payLine()) + "</p>\n")
	}
	if len(brand.Aliases) > 0 {
		out.WriteString("<p>" + esc(p.say("يُعرف أيضاً باسم: "+strings.Join(brand.Aliases, "، ")+".",
			"Also known as: "+strings.Join(brand.Aliases, ", ")+".",
			"Aussi appelé : "+strings.Join(brand.Aliases, ", ")+".")) + "</p>\n")
	}

	if len(brand.Items) > 0 {
		countries := false
		for _, item := range brand.Items {
			countries = countries || item.Country != brand.Items[0].Country
		}
		out.WriteString("<h2>" + esc(p.say("فئات "+brandName+" وأسعارها", brandName+" cards and prices", "Cartes "+brandName+" et prix")) +
			"</h2>\n<table>\n<thead><tr><th>" + esc(p.say("الفئة", "Card", "Carte")) + "</th>")
		if countries {
			out.WriteString("<th>" + esc(p.say("الدولة", "Country", "Pays")) + "</th>")
		}
		out.WriteString("<th>" + esc(p.say("السعر", "Price", "Prix")) + "</th><th>" + esc(p.say("التوفر", "Availability", "Disponibilité")) + "</th></tr></thead>\n<tbody>\n")
		for _, item := range brand.Items {
			label := p.itemLabel(key, item)
			out.WriteString("<tr><td>")
			if item.Available {
				out.WriteString(link(p.at(itemPath(key, item.Key)), label))
			} else {
				out.WriteString(esc(label))
			}
			out.WriteString("</td>")
			if countries {
				name := p.countryName(item.Country)
				if name == "" {
					name = item.Country
				}
				out.WriteString("<td>" + esc(name) + "</td>")
			}
			out.WriteString("<td>" + esc(p.money(item.Price, currency)) + "</td><td>")
			if item.Available {
				out.WriteString(esc(p.say("متوفر", "Available", "Disponible")))
			} else {
				out.WriteString(esc(p.say("غير متوفر حالياً", "Not available right now", "Indisponible pour le moment")))
			}
			out.WriteString("</td></tr>\n")
		}
		out.WriteString("</tbody>\n</table>\n")
	}
	if hint := strings.TrimSpace(p.redeemHint(key, brand)); hint != "" {
		out.WriteString("<h2>" + esc(p.say("طريقة الاستخدام", "How to use it", "Mode d’emploi")) + "</h2>\n<p>" + esc(hint) + "</p>\n")
	}
	others := []string{}
	for _, other := range p.brandsIn(brand.Category) {
		if other != key && len(others) < 24 {
			others = append(others, other)
		}
	}
	if name := p.categoryName(brand.Category); name != "" && len(others) > 0 {
		out.WriteString("<h2>" + esc(p.say("المزيد من "+name, "More "+name, "Plus de "+name)) + "</h2>\n" + p.brandList(others))
	}
	return p.frame(crumbs, out.String())
}

// languageLinks offers the page in the other languages.
func (p pages) languageLinks() string {
	names := map[string]string{"ar": "العربية", "en": "English", "fr": "Français"}
	links := []string{}
	for _, lang := range siteLanguages {
		if lang != p.lang {
			links = append(links, `<a href="`+esc(in(p.path, lang))+`" hreflang="`+lang+`" lang="`+lang+`">`+names[lang]+`</a>`)
		}
	}
	return strings.Join(links, " · ")
}

// documents are the app's own pages of words.
var documents = map[string]struct{ file string }{
	"privacy": {"privacy"},
	"terms":   {"terms"},
	"about":   {""},
}

// documentWords are a document's title and description in the page's language.
func (p pages) documentWords(name string) (string, string) {
	switch name {
	case "privacy":
		return p.say("سياسة الخصوصية", "Privacy policy", "Politique de confidentialité"),
			p.say("ما يجمعه تطبيق "+siteName+" من بيانات، ولماذا، وكيف تتحكم فيها.",
				"What data the "+siteLatinName+" app collects, why, and how you control it.",
				"Les données que l’application Daftar Cartes collecte, pourquoi, et comment les contrôler.")
	case "terms":
		return p.say("شروط الاستخدام", "Terms of use", "Conditions d’utilisation"),
			p.say("شروط استخدام تطبيق "+siteName+" وشراء الكروت منه.",
				"The terms for using the "+siteLatinName+" app and buying cards from it.",
				"Les conditions d’utilisation de l’application Daftar Cartes et d’achat de cartes.")
	}
	return p.say("عن "+siteName, "About "+siteLatinName, "À propos de Daftar Cartes"), p.homeDescription()
}

func (p pages) document(name string) webPage {
	doc := documents[name]
	title, description := p.documentWords(name)
	page := p.plain()
	page.canonical = p.at("/" + name)
	page.title = title + " | " + p.site()
	if name == "about" {
		page.title = title
	}
	page.description = description
	crumbs := []crumb{p.homeCrumb(), {title, page.canonical}}
	page.schema = []map[string]any{p.breadcrumbs(crumbs)}
	body := "<p>" + esc(p.homeDescription()) + "</p>\n"
	if doc.file != "" {
		// The text the app itself shows (cards/assets/legal), from the build:
		// in the page's language where the app has it, else the Arabic,
		// which is then the only one listed.
		text, err := fs.ReadFile(p.h.files, "assets/assets/legal/"+doc.file+"."+p.lang+".md")
		if err != nil && p.lang != "ar" {
			page.canonical = "/" + name
			text, err = fs.ReadFile(p.h.files, "assets/assets/legal/"+doc.file+".ar.md")
		}
		if err == nil {
			body = legalHTML(string(text))
		}
	}
	page.content = p.frame(crumbs, "<h1>"+esc(title)+"</h1>\n"+body)
	return page
}

// legalHTML renders the legal texts' own small format: "## " headings, "- "
// items, and paragraphs.
func legalHTML(text string) string {
	var out strings.Builder
	list := false
	closeList := func() {
		if list {
			out.WriteString("</ul>\n")
			list = false
		}
	}
	for _, line := range strings.Split(text, "\n") {
		line = strings.TrimSpace(line)
		switch {
		case line == "":
			closeList()
		case strings.HasPrefix(line, "## "):
			closeList()
			out.WriteString("<h2>" + esc(strings.TrimPrefix(line, "## ")) + "</h2>\n")
		case strings.HasPrefix(line, "- "):
			if !list {
				out.WriteString("<ul>\n")
				list = true
			}
			out.WriteString("<li>" + esc(strings.TrimPrefix(line, "- ")) + "</li>\n")
		default:
			closeList()
			out.WriteString("<p>" + esc(line) + "</p>\n")
		}
	}
	closeList()
	return out.String()
}
