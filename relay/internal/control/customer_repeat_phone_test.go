package control

import (
	"context"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type repeatPhoneTestStore interface {
	customerCampaignTestStore
	CustomerOfferStore
	CustomerInsightStore
}

func TestFileStoreRepeatPhone(t *testing.T) {
	clock := &customerClock{now: time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)}
	store, err := NewFileStore(filepath.Join(t.TempDir(), "relay.json"), clock)
	if err != nil {
		t.Fatal(err)
	}
	exerciseRepeatPhone(t, store, clock)
}

func TestPostgresStoreRepeatPhone(t *testing.T) {
	url := os.Getenv("POINTY_RELAY_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("POINTY_RELAY_TEST_DATABASE_URL not set")
	}
	ctx := context.Background()
	pool, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	if err := MigratePostgres(ctx, pool); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `DELETE FROM relay_customer_offer_recipients; DELETE FROM relay_customer_offers;
		DELETE FROM relay_customer_campaign_clicks; DELETE FROM relay_customer_campaigns;
		DELETE FROM relay_customer_notifications; DELETE FROM relay_customer_credit_entries;
		DELETE FROM relay_customer_orders; DELETE FROM relay_customer_sessions; DELETE FROM relay_customer_otps;
		DELETE FROM relay_customers`); err != nil {
		t.Fatal(err)
	}
	clock := &customerClock{now: time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)}
	exerciseRepeatPhone(t, &PostgresStore{pool: pool, clock: clock}, clock)
}

// exerciseRepeatPhone: deleting an account and signing up again on the same
// number makes an account that is not new. It takes no campaign reward and
// no offer for everyone that was already running; the first account took
// both. An offer that starts after it came back is its own.
func exerciseRepeatPhone(t *testing.T, store repeatPhoneTestStore, clock *customerClock) {
	t.Helper()
	ctx := context.Background()
	phone := "218917770001"
	signIn := func(code string) Customer {
		t.Helper()
		if _, err := store.IssueCustomerOTP(ctx, CustomerOTPRequest{Phone: phone, CodeHash: CustomerOTPCodeHash(phone, code), TTL: time.Minute}); err != nil {
			t.Fatal(err)
		}
		customer, _, err := store.VerifyCustomerOTP(ctx, phone, CustomerOTPCodeHash(phone, code), "", 5)
		if err != nil {
			t.Fatal(err)
		}
		return customer
	}
	campaign, err := store.CreateCustomerCampaign(ctx, CustomerCampaign{Code: "FBPEN", Name: "pen film", Kind: CampaignKindAd, Reward: "5"})
	if err != nil {
		t.Fatal(err)
	}
	offer, err := store.CreateCustomerOffer(ctx, CustomerOffer{
		Name: "first", Title: "خصم 2", Kind: CustomerOfferAmount, Value: "2", Audience: CustomerOfferForEveryone,
	}, nil)
	if err != nil {
		t.Fatal(err)
	}
	hasOffer := func(customer Customer, id string) bool {
		t.Helper()
		list, err := store.CustomerOffersFor(ctx, customer.ID, clock.Now())
		if err != nil {
			t.Fatal(err)
		}
		for _, o := range list {
			if o.ID == id {
				return true
			}
		}
		return false
	}

	clock.advance(time.Hour)
	first := signIn("111111")
	if first.RepeatPhone {
		t.Fatalf("a first account is new: %+v", first)
	}
	won, err := store.AttributeCustomer(ctx, first.ID, CustomerAttributionChange{CampaignCode: "FBPEN", CampaignVia: "link"})
	if err != nil || !won.Accepted || won.Reward == nil {
		t.Fatalf("the first account takes the reward: %+v %v", won, err)
	}
	if !hasOffer(first, offer.ID) {
		t.Fatal("the first account takes the running offer")
	}
	// Signing in again to the same account changes nothing.
	clock.advance(time.Minute)
	if again := signIn("222222"); again.ID != first.ID || again.RepeatPhone {
		t.Fatalf("signing in again: %+v", again)
	}

	if err := store.DeleteCustomer(ctx, first.ID); err != nil {
		t.Fatal(err)
	}
	clock.advance(time.Hour)
	second := signIn("333333")
	if second.ID == first.ID || !second.RepeatPhone {
		t.Fatalf("the reopened account must be marked: %+v", second)
	}
	again, err := store.AttributeCustomer(ctx, second.ID, CustomerAttributionChange{CampaignCode: "FBPEN", CampaignVia: "code"})
	if err != nil || again.Accepted || again.Reward != nil || again.Attribution.CampaignCode != "" {
		t.Fatalf("a reopened account takes a campaign: %+v %v", again, err)
	}
	if read, _ := store.GetCustomer(ctx, second.ID); !read.RepeatPhone {
		t.Fatalf("read back: %+v", read)
	}
	if hasOffer(second, offer.ID) {
		t.Fatal("a reopened account takes an offer that was running before it came back")
	}
	// Placing an order on it is refused too, not only hiding it.
	if _, _, err := store.BeginCustomerOrder(ctx, CustomerOrder{
		CustomerID: second.ID, IdempotencyKey: "repeat-offer", Channel: "ios", ItemKey: "libyana-10", BrandKey: "libyana",
		Quantity: 1, UnitPrice: "10", Method: "dafa_sadad", OfferID: offer.ID,
	}, false); err == nil {
		t.Fatal("a reopened account ordered on an offer that was running before it came back")
	}
	clock.advance(time.Minute)
	later, err := store.CreateCustomerOffer(ctx, CustomerOffer{
		Name: "later", Title: "خصم 3", Kind: CustomerOfferAmount, Value: "3", Audience: CustomerOfferForEveryone,
	}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if !hasOffer(second, later.ID) {
		t.Fatal("an offer that started after it came back is the reopened account's")
	}
	facts, err := store.CustomerFacts(ctx)
	if err != nil {
		t.Fatal(err)
	}
	for _, fact := range facts {
		if fact.ID == second.ID && !fact.RepeatPhone {
			t.Fatalf("segments must see a reopened account: %+v", fact)
		}
	}
	_ = campaign
}
