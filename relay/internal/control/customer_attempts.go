package control

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"sort"
	"strings"
	"time"
)

// What the relay's behavioral traits (internal/traits, relay/customer_traits.go)
// read beyond the segmentation's facts: every checkout a customer started,
// whatever became of it (an unpaid checkout says as much about a buyer as a
// delivered one), and where each customer came from.

// CustomerAttemptFact is one real order (not test, not review), in any status.
type CustomerAttemptFact struct {
	ID          string     `json:"id"`
	CustomerID  string     `json:"customer_id"`
	Status      string     `json:"status"`
	Channel     string     `json:"channel"`
	BrandKey    string     `json:"brand"`
	Method      string     `json:"method,omitempty"`
	Total       string     `json:"total"`
	Discount    string     `json:"discount"`
	OfferID     string     `json:"offer_id,omitempty"`
	CreditUsed  string     `json:"credit_used"`
	CreatedAt   time.Time  `json:"created_at"`
	PaidAt      *time.Time `json:"paid_at,omitempty"`
	CompletedAt *time.Time `json:"completed_at,omitempty"`
	// Recipient is a one-way fingerprint of the account the card went to
	// (RecipientFingerprint); "" for a code card. The account itself is
	// never handed out for analysis.
	Recipient string `json:"recipient,omitempty"`
}

// CustomerSource is where one customer came from.
type CustomerSource struct {
	CustomerID   string `json:"customer_id"`
	CampaignCode string `json:"campaign_code,omitempty"`
	HeardFrom    string `json:"heard_from,omitempty"`
}

// CustomerTraitStore is an optional store capability (type-asserted).
type CustomerTraitStore interface {
	// CustomerAttemptFacts is every real order created at or after since,
	// oldest first.
	CustomerAttemptFacts(ctx context.Context, since time.Time) ([]CustomerAttemptFact, error)
	// CustomerSources is where every customer who answered, or came by a
	// campaign, came from.
	CustomerSources(ctx context.Context) ([]CustomerSource, error)
}

var (
	_ CustomerTraitStore = (*FileStore)(nil)
	_ CustomerTraitStore = (*PostgresStore)(nil)
	_ CustomerTraitStore = (*CachedInstallationStore)(nil)
)

// RecipientFingerprint is a stable one-way fingerprint of an order's account:
// the same player ID or number gives the same fingerprint, and none can be
// turned back into it. "" when there is no account.
func RecipientFingerprint(account map[string]string) string {
	if len(account) == 0 {
		return ""
	}
	keys := make([]string, 0, len(account))
	for key := range account {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	hash := sha256.New()
	hash.Write([]byte("pointy-recipient\x00"))
	wrote := false
	for _, key := range keys {
		value := strings.ToLower(strings.TrimSpace(account[key]))
		if value == "" {
			continue
		}
		wrote = true
		hash.Write([]byte(key + "\x00" + value + "\x00"))
	}
	if !wrote {
		return ""
	}
	return hex.EncodeToString(hash.Sum(nil))[:24]
}

func sortAttemptFacts(facts []CustomerAttemptFact) {
	sort.Slice(facts, func(i, j int) bool {
		if !facts[i].CreatedAt.Equal(facts[j].CreatedAt) {
			return facts[i].CreatedAt.Before(facts[j].CreatedAt)
		}
		return facts[i].ID < facts[j].ID
	})
}

func attemptFactOf(order CustomerOrder) CustomerAttemptFact {
	total := order.Total
	if order.Status == CustomerOrderDelivered {
		total = CustomerOrderEarned(order)
	}
	return CustomerAttemptFact{
		ID: order.ID, CustomerID: order.CustomerID, Status: order.Status, Channel: order.Channel,
		BrandKey: order.BrandKey, Method: order.Method, Total: NormalizeWalletAmount(orDefault(total, "0")),
		Discount: NormalizeWalletAmount(orDefault(order.Discount, "0")), OfferID: order.OfferID,
		CreditUsed: NormalizeWalletAmount(orDefault(order.CreditUsed, "0")),
		CreatedAt:  order.CreatedAt.UTC(), PaidAt: utcPointer(order.PaidAt), CompletedAt: utcPointer(order.CompletedAt),
		Recipient: RecipientFingerprint(order.Account),
	}
}

func utcPointer(at *time.Time) *time.Time {
	if at == nil {
		return nil
	}
	value := at.UTC()
	return &value
}

// --- file store ------------------------------------------------------------

func (s *FileStore) CustomerAttemptFacts(_ context.Context, since time.Time) ([]CustomerAttemptFact, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	facts := []CustomerAttemptFact{}
	if s.data.CustomerOrders == nil {
		return facts, nil
	}
	for _, order := range s.data.CustomerOrders.Orders {
		if order.TestMode || order.Review || order.CreatedAt.Before(since) {
			continue
		}
		facts = append(facts, attemptFactOf(order))
	}
	sortAttemptFacts(facts)
	return facts, nil
}

func (s *FileStore) CustomerSources(_ context.Context) ([]CustomerSource, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	sources := []CustomerSource{}
	if s.data.CustomerCampaigns == nil {
		return sources, nil
	}
	for id, attribution := range s.data.CustomerCampaigns.Attributions {
		if attribution.CampaignCode == "" && attribution.HeardFrom == "" {
			continue
		}
		sources = append(sources, CustomerSource{CustomerID: id, CampaignCode: attribution.CampaignCode, HeardFrom: attribution.HeardFrom})
	}
	sort.Slice(sources, func(i, j int) bool { return sources[i].CustomerID < sources[j].CustomerID })
	return sources, nil
}

// --- postgres ----------------------------------------------------------------

func (s *PostgresStore) CustomerAttemptFacts(ctx context.Context, since time.Time) ([]CustomerAttemptFact, error) {
	rows, err := s.pool.Query(ctx, `
SELECT id, customer_id, status, channel, brand_key, method,
	(CASE WHEN status = 'delivered' THEN total - refunded ELSE total END)::text, discount::text, offer_id,
	credit_used::text, created_at, paid_at, completed_at, account
FROM relay_customer_orders
WHERE NOT test_mode AND NOT review AND created_at >= $1
ORDER BY created_at, id`, since.UTC())
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	facts := []CustomerAttemptFact{}
	for rows.Next() {
		var fact CustomerAttemptFact
		var account []byte
		if err := rows.Scan(&fact.ID, &fact.CustomerID, &fact.Status, &fact.Channel, &fact.BrandKey, &fact.Method,
			&fact.Total, &fact.Discount, &fact.OfferID, &fact.CreditUsed, &fact.CreatedAt, &fact.PaidAt,
			&fact.CompletedAt, &account); err != nil {
			return nil, err
		}
		if len(account) > 0 {
			var parsed map[string]string
			if json.Unmarshal(account, &parsed) == nil {
				fact.Recipient = RecipientFingerprint(normalizeCustomerAccount(parsed))
			}
		}
		fact.CreatedAt, fact.PaidAt, fact.CompletedAt = fact.CreatedAt.UTC(), utcPointer(fact.PaidAt), utcPointer(fact.CompletedAt)
		fact.Total, fact.Discount = NormalizeWalletAmount(fact.Total), NormalizeWalletAmount(fact.Discount)
		fact.CreditUsed = NormalizeWalletAmount(fact.CreditUsed)
		facts = append(facts, fact)
	}
	return facts, rows.Err()
}

func (s *PostgresStore) CustomerSources(ctx context.Context) ([]CustomerSource, error) {
	rows, err := s.pool.Query(ctx, `
SELECT id, campaign_code, heard_from FROM relay_customers
WHERE campaign_code <> '' OR heard_from <> ''
ORDER BY id`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	sources := []CustomerSource{}
	for rows.Next() {
		var source CustomerSource
		if err := rows.Scan(&source.CustomerID, &source.CampaignCode, &source.HeardFrom); err != nil {
			return nil, err
		}
		sources = append(sources, source)
	}
	return sources, rows.Err()
}

// --- cache wrapper -----------------------------------------------------------

func (s *CachedInstallationStore) customerTraitStore() (CustomerTraitStore, error) {
	store, ok := s.store.(CustomerTraitStore)
	if !ok {
		return nil, errCustomersUnsupported
	}
	return store, nil
}

func (s *CachedInstallationStore) CustomerAttemptFacts(ctx context.Context, since time.Time) ([]CustomerAttemptFact, error) {
	store, err := s.customerTraitStore()
	if err != nil {
		return nil, err
	}
	return store.CustomerAttemptFacts(ctx, since)
}

func (s *CachedInstallationStore) CustomerSources(ctx context.Context) ([]CustomerSource, error) {
	store, err := s.customerTraitStore()
	if err != nil {
		return nil, err
	}
	return store.CustomerSources(ctx)
}
