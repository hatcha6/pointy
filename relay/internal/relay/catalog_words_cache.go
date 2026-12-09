package relay

import (
	"context"
	"fmt"
	"sync"
	"time"

	"pointy/relay/internal/control"
)

// shelfWords is the shelf's words in every language, and which brand and
// country each card item is: what the strings packs, the first part of a v2
// shelf, the names of orders and pushes, and the website's ?lang= pages are
// read from.
//
// Building it reads the whole shop view and every translation row, so it is
// built at most once per shelfWordsTTL on a node, rather than once per
// request: an order polled by a phone set to English would otherwise build it
// at every poll. A save of translations on this node, or a new catalog seen
// by it, builds it again at once; another node's save shows within the TTL,
// the same window a node already trusts its idea of the catalog for.
type shelfWords struct {
	packs map[string]catalogStringsPack
	items map[string][2]string
}

// pack is lang's complete pack; Arabic for a language with none.
func (w *shelfWords) pack(lang string) catalogStringsPack {
	if pack, ok := w.packs[lang]; ok {
		return pack
	}
	return w.packs["ar"]
}

const shelfWordsTTL = voucherCatalogHeadTTL

type shelfWordsEntry struct {
	// store is held so its address, the key, is never another store's.
	store      control.VoucherStore
	words      *shelfWords
	head       string
	generation uint64
	builtAt    time.Time
}

var shelfWordsMemo = struct {
	sync.Mutex
	entries map[string]shelfWordsEntry
	// generation moves on with every translation save on this node.
	generation uint64
}{entries: map[string]shelfWordsEntry{}}

// forgetShelfWords makes the next read build the words again.
func forgetShelfWords() {
	shelfWordsMemo.Lock()
	shelfWordsMemo.generation++
	shelfWordsMemo.Unlock()
}

// shelfWordsNow is the shelf's words, built again when they are older than the
// TTL, the catalog moved on, or translations were saved here.
func (s HTTPServer) shelfWordsNow(ctx context.Context, store control.VoucherStore) (*shelfWords, error) {
	loaded, err := s.currentVoucherCatalog(ctx, store)
	if err != nil {
		return nil, err
	}
	head := loaded.record.SHA256
	key := fmt.Sprintf("%p", store)
	now := s.clock().Now()

	// One build at a time: a burst of first launches waits for one build
	// instead of each reading the shelf and the translations itself.
	shelfWordsMemo.Lock()
	defer shelfWordsMemo.Unlock()
	if entry, ok := shelfWordsMemo.entries[key]; ok && entry.head == head &&
		entry.generation == shelfWordsMemo.generation && !now.Before(entry.builtAt) && now.Sub(entry.builtAt) < shelfWordsTTL {
		return entry.words, nil
	}
	view, err := s.voucherShopView(ctx, store)
	if err != nil {
		return nil, err
	}
	rows, err := s.catalogTranslationRows(ctx)
	if err != nil {
		return nil, err
	}
	sources := catalogSources(view, s.bundlesFor(ctx, true))
	words := &shelfWords{packs: make(map[string]catalogStringsPack, len(packLanguages)), items: map[string][2]string{}}
	for _, lang := range packLanguages {
		words.packs[lang] = completeCatalogStrings(lang, sources, rows)
	}
	for _, brand := range view.Brands {
		for _, item := range brand.Items {
			words.items[item.Key] = [2]string{brand.Key, item.Country}
		}
	}
	if len(shelfWordsMemo.entries) > 16 {
		shelfWordsMemo.entries = map[string]shelfWordsEntry{}
	}
	shelfWordsMemo.entries[key] = shelfWordsEntry{store: store, words: words, head: head, generation: shelfWordsMemo.generation, builtAt: now}
	return words, nil
}
