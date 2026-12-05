package control

import (
	"context"
	"errors"
	"math/big"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

func TestFileStoreCustomerOrders(t *testing.T) {
	clock := &customerClock{now: time.Date(2026, 10, 24, 9, 0, 0, 0, time.UTC)}
	store, err := NewFileStore(filepath.Join(t.TempDir(), "relay.json"), clock)
	if err != nil {
		t.Fatal(err)
	}
	exerciseCustomerOrderStore(t, store, store, clock)
	exerciseReviewOrderFlag(t, store, store)
	exerciseOrderAccount(t, store, store)
	exerciseOrderPaymentError(t, store, store)
}

func TestCachedStoreKeepsCustomerOrderCapability(t *testing.T) {
	clock := &customerClock{now: time.Date(2026, 10, 24, 9, 0, 0, 0, time.UTC)}
	inner, err := NewFileStore(filepath.Join(t.TempDir(), "relay.json"), clock)
	if err != nil {
		t.Fatal(err)
	}
	var cached InstallationStore = NewCachedInstallationStore(inner, newMemoryInstallationCache(), clock, time.Minute)
	orders, ok := cached.(CustomerOrderStore)
	if !ok {
		t.Fatal("cached store must expose the customer order capability")
	}
	exerciseCustomerOrderStore(t, cached.(CustomerStore), orders, clock)
}

func TestPostgresStoreCustomerOrders(t *testing.T) {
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
	if _, err := pool.Exec(ctx, `DELETE FROM relay_customer_credit_entries; DELETE FROM relay_customer_orders;
		DELETE FROM relay_customer_sessions; DELETE FROM relay_customer_otps; DELETE FROM relay_customers`); err != nil {
		t.Fatal(err)
	}
	clock := &customerClock{now: time.Date(2026, 10, 24, 9, 0, 0, 0, time.UTC)}
	store := &PostgresStore{pool: pool, clock: clock}
	exerciseCustomerOrderStore(t, store, store, clock)
	exerciseReviewOrderFlag(t, store, store)
	exerciseOrderAccount(t, store, store)
	exerciseOrderPaymentError(t, store, store)
}

// exerciseOrderPaymentError: a refusal is kept apart from the order's own
// state, on any status, and only a different one replaces it.
func exerciseOrderPaymentError(t *testing.T, customers CustomerStore, store CustomerOrderStore) {
	t.Helper()
	ctx := context.Background()
	phone := "218910000077"
	if _, err := customers.IssueCustomerOTP(ctx, CustomerOTPRequest{Phone: phone, CodeHash: CustomerOTPCodeHash(phone, "135790"), TTL: time.Minute}); err != nil {
		t.Fatal(err)
	}
	customer, _, err := customers.VerifyCustomerOTP(ctx, phone, CustomerOTPCodeHash(phone, "135790"), "", 5)
	if err != nil {
		t.Fatal(err)
	}
	order, _, err := store.BeginCustomerOrder(ctx, CustomerOrder{
		CustomerID: customer.ID, IdempotencyKey: "refused-1", Channel: "ios", ItemKey: "libyana-10",
		Quantity: 1, UnitPrice: "10", Method: "dafa_moamalat",
	}, false)
	if err != nil {
		t.Fatal(err)
	}
	at := time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)
	noted, applied, err := store.NoteCustomerOrderPaymentError(ctx, order.ID, " DO_NOT_HONOUR · payer ", at)
	if err != nil || !applied || noted.PaymentError != "DO_NOT_HONOUR · payer" || !noted.PaymentErrorAt.Equal(at) {
		t.Fatalf("note: %+v %v %v", noted, applied, err)
	}
	if _, applied, _ := store.NoteCustomerOrderPaymentError(ctx, order.ID, "DO_NOT_HONOUR · payer", at); applied {
		t.Fatal("the same refusal was recorded twice")
	}
	closed, _, err := store.CloseCustomerOrder(ctx, order.ID, CustomerOrderExpired, "expired", "late")
	if err != nil || closed.PaymentError != "DO_NOT_HONOUR · payer" {
		t.Fatalf("closing lost the refusal: %+v %v", closed, err)
	}
	if _, applied, err := store.NoteCustomerOrderPaymentError(ctx, order.ID, "INSUFFICIENT_FUNDS", at.Add(time.Minute)); err != nil || !applied {
		t.Fatalf("a newer refusal on an expired order: %v %v", applied, err)
	}
	read, err := store.GetCustomerOrder(ctx, order.ID)
	if err != nil || read.PaymentError != "INSUFFICIENT_FUNDS" || read.Status != CustomerOrderExpired {
		t.Fatalf("read back: %+v %v", read, err)
	}
}

// exerciseReviewOrderFlag: a review order stays one when it is read back and
// as it moves on, so it never turns real if the review account changes.
func exerciseReviewOrderFlag(t *testing.T, customers CustomerStore, store CustomerOrderStore) {
	t.Helper()
	ctx := context.Background()
	phone := "218910000001"
	if _, err := customers.IssueCustomerOTP(ctx, CustomerOTPRequest{Phone: phone, CodeHash: CustomerOTPCodeHash(phone, "246810"), TTL: time.Minute}); err != nil {
		t.Fatal(err)
	}
	customer, _, err := customers.VerifyCustomerOTP(ctx, phone, CustomerOTPCodeHash(phone, "246810"), "", 5)
	if err != nil {
		t.Fatal(err)
	}
	order, created, err := store.BeginCustomerOrder(ctx, CustomerOrder{
		CustomerID: customer.ID, IdempotencyKey: "review-1", Channel: "ios", ItemKey: "libyana-10",
		Quantity: 1, UnitPrice: "10", Method: "dafa_sadad", TestMode: true, Review: true,
	}, false)
	if err != nil || !created || !order.Review {
		t.Fatalf("review order = %+v created=%v err=%v", order, created, err)
	}
	if _, err := store.AttachCustomerOrderPayment(ctx, order.ID, "review-"+order.ID, ""); err != nil {
		t.Fatal(err)
	}
	paid, _, err := store.PayCustomerOrder(ctx, order.ID, "review-"+order.ID)
	if err != nil || !paid.Review || paid.Status != CustomerOrderPaid {
		t.Fatalf("paid review order = %+v err=%v", paid, err)
	}
	read, err := store.GetCustomerOrder(ctx, order.ID)
	if err != nil || !read.Review || !read.TestMode {
		t.Fatalf("read back = %+v err=%v", read, err)
	}
}

// exerciseOrderAccount: a card sent to an account keeps the account until it
// is bought, a replay for another account is another order, and a closed
// order forgets it when its customer deletes their account.
func exerciseOrderAccount(t *testing.T, customers CustomerStore, store CustomerOrderStore) {
	t.Helper()
	ctx := context.Background()
	phone := "218910000002"
	if _, err := customers.IssueCustomerOTP(ctx, CustomerOTPRequest{Phone: phone, CodeHash: CustomerOTPCodeHash(phone, "135790"), TTL: time.Minute}); err != nil {
		t.Fatal(err)
	}
	customer, _, err := customers.VerifyCustomerOTP(ctx, phone, CustomerOTPCodeHash(phone, "135790"), "", 5)
	if err != nil {
		t.Fatal(err)
	}
	place := func(key string, account map[string]string) (CustomerOrder, bool, error) {
		return store.BeginCustomerOrder(ctx, CustomerOrder{
			CustomerID: customer.ID, IdempotencyKey: key, Channel: "apk", ItemKey: "pubg-60",
			Quantity: 1, UnitPrice: "11", Method: "dafa_sadad", Account: account,
		}, false)
	}
	open, created, err := place("acct-1", map[string]string{"player_id": " 5123456789 ", "zone": ""})
	if err != nil || !created || open.Account["player_id"] != "5123456789" || len(open.Account) != 1 {
		t.Fatalf("order = %+v created=%v err=%v", open, created, err)
	}
	if _, _, err := place("acct-1", map[string]string{"player_id": "999"}); !errors.Is(err, ErrCustomerOrderKeyReused) {
		t.Fatalf("a key reused for another account: %v", err)
	}
	if again, created, err := place("acct-1", map[string]string{"player_id": "5123456789"}); err != nil || created || again.ID != open.ID {
		t.Fatalf("a replay: %+v created=%v err=%v", again, created, err)
	}
	closed, _, err := place("acct-2", map[string]string{"player_id": "777"})
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err := store.CloseCustomerOrder(ctx, closed.ID, CustomerOrderCancelled, "cancelled", ""); err != nil {
		t.Fatal(err)
	}
	if read, err := store.GetCustomerOrder(ctx, open.ID); err != nil || read.Account["player_id"] != "5123456789" {
		t.Fatalf("read back = %+v err=%v", read, err)
	}
	if err := customers.DeleteCustomer(ctx, customer.ID); err != nil {
		t.Fatal(err)
	}
	if read, _ := store.GetCustomerOrder(ctx, closed.ID); len(read.Account) != 0 {
		t.Fatalf("a closed order keeps the account of a deleted customer: %+v", read.Account)
	}
	if read, _ := store.GetCustomerOrder(ctx, open.ID); read.Account["player_id"] != "5123456789" {
		t.Fatalf("an open order lost the account it is still to be bought for: %+v", read.Account)
	}
}

func exerciseCustomerOrderStore(t *testing.T, customers CustomerStore, store CustomerOrderStore, clock *customerClock) {
	t.Helper()
	ctx := context.Background()
	phone := "218911234567"
	if _, err := customers.IssueCustomerOTP(ctx, CustomerOTPRequest{Phone: phone, CodeHash: CustomerOTPCodeHash(phone, "123456"), TTL: time.Minute}); err != nil {
		t.Fatal(err)
	}
	customer, _, err := customers.VerifyCustomerOTP(ctx, phone, CustomerOTPCodeHash(phone, "123456"), "", 5)
	if err != nil {
		t.Fatal(err)
	}
	place := func(key string, quantity int, useCredit bool) CustomerOrder {
		t.Helper()
		order, created, err := store.BeginCustomerOrder(ctx, CustomerOrder{
			CustomerID: customer.ID, IdempotencyKey: key, Channel: "apk", ItemKey: "libyana-10",
			Quantity: quantity, UnitPrice: "10", Method: "dafa_sadad",
		}, useCredit)
		if err != nil || !created {
			t.Fatalf("place %s: %+v %v %v", key, order, created, err)
		}
		return order
	}
	balance := func() string {
		t.Helper()
		value, _, err := store.CustomerCredit(ctx, customer.ID, 10)
		if err != nil {
			t.Fatal(err)
		}
		return value
	}

	// An order Dafa pays, then a card that never comes: all of it is credit.
	first := place("k1", 3, false)
	if first.Total != "30.000" || first.AmountDue != "30.000" || first.Status != CustomerOrderAwaitingPayment {
		t.Fatalf("first = %+v", first)
	}
	if replay, created, err := store.BeginCustomerOrder(ctx, CustomerOrder{CustomerID: customer.ID, IdempotencyKey: "k1",
		ItemKey: "libyana-10", Quantity: 3, UnitPrice: "10"}, false); err != nil || created || replay.ID != first.ID {
		t.Fatalf("replay = %+v %v %v", replay, created, err)
	}
	if _, _, err := store.BeginCustomerOrder(ctx, CustomerOrder{CustomerID: customer.ID, IdempotencyKey: "k1",
		ItemKey: "libyana-10", Quantity: 1, UnitPrice: "10"}, false); !errors.Is(err, ErrCustomerOrderKeyReused) {
		t.Fatalf("reused key = %v", err)
	}
	if found, err := store.FindCustomerOrderByKey(ctx, customer.ID, "k1"); err != nil || found.ID != first.ID {
		t.Fatalf("by key = %+v %v", found, err)
	}
	if attached, err := store.AttachCustomerOrderPayment(ctx, first.ID, "pay-1", ""); err != nil || attached.PaymentID != "pay-1" {
		t.Fatalf("attach = %+v %v", attached, err)
	}
	for i := 0; i < 3; i++ {
		_, recorded, _ := store.RecordCustomerOrderOTPAttempt(ctx, first.ID, 2)
		if recorded != (i < 2) {
			t.Fatalf("attempt %d recorded = %v", i, recorded)
		}
	}
	if _, applied, err := store.PayCustomerOrder(ctx, first.ID, "pay-other"); err != nil || applied {
		t.Fatalf("another payment paid the order: %v %v", applied, err)
	}
	paid, applied, err := store.PayCustomerOrder(ctx, first.ID, "pay-1")
	if err != nil || !applied || paid.Status != CustomerOrderPaid || paid.PaidAt == nil {
		t.Fatalf("pay = %+v %v %v", paid, applied, err)
	}
	if _, applied, _ := store.PayCustomerOrder(ctx, first.ID, "pay-1"); applied {
		t.Fatal("paid twice")
	}
	if _, applied, _ := store.CloseCustomerOrder(ctx, first.ID, CustomerOrderCancelled, "x", "y"); applied {
		t.Fatal("a paid order was cancelled")
	}
	if started, err := store.StartCustomerOrderFulfilment(ctx, first.ID, "purchase-1"); err != nil || started.Status != CustomerOrderFulfilling {
		t.Fatalf("fulfil = %+v %v", started, err)
	}
	refunded, applied, err := store.FinishCustomerOrder(ctx, first.ID, false, "supplier_out_of_stock", "no cards")
	if err != nil || !applied || refunded.Status != CustomerOrderRefunded || balance() != "30.000" {
		t.Fatalf("refund = %+v %v %v, balance %s", refunded, applied, err, balance())
	}
	if _, applied, _ := store.FinishCustomerOrder(ctx, first.ID, false, "again", ""); applied || balance() != "30.000" {
		t.Fatal("refunded twice")
	}

	// Credit covers an order whole: paid at once, no method.
	clock.advance(time.Second)
	covered := place("k2", 2, true)
	if covered.Status != CustomerOrderPaid || covered.CreditUsed != "20.000" || covered.AmountDue != "0.000" ||
		covered.Method != "" || balance() != "10.000" {
		t.Fatalf("covered = %+v, balance %s", covered, balance())
	}
	if delivered, applied, err := store.FinishCustomerOrder(ctx, covered.ID, true, "", ""); err != nil || !applied ||
		delivered.Status != CustomerOrderDelivered || balance() != "10.000" {
		t.Fatalf("deliver = %+v %v %v", delivered, applied, err)
	}

	// Credit pays part; the order expires unpaid and gives it back; Dafa
	// proves the payment later and that becomes credit too.
	clock.advance(time.Second)
	partial := place("k3", 5, true)
	if partial.CreditUsed != "10.000" || partial.AmountDue != "40.000" || balance() != "0.000" {
		t.Fatalf("partial = %+v, balance %s", partial, balance())
	}
	store.AttachCustomerOrderPayment(ctx, partial.ID, "pay-3", "https://pay")
	clock.advance(time.Hour)
	if count, err := store.ExpireCustomerOrders(ctx, clock.Now().Add(-30*time.Minute)); err != nil || count != 1 || balance() != "10.000" {
		t.Fatalf("expire = %d %v, balance %s", count, err, balance())
	}
	late, applied, err := store.PayCustomerOrder(ctx, partial.ID, "pay-3")
	if err != nil || !applied || !late.LatePaid || late.Status != CustomerOrderExpired || balance() != "50.000" {
		t.Fatalf("late = %+v %v %v, balance %s", late, applied, err, balance())
	}
	if _, applied, _ := store.PayCustomerOrder(ctx, partial.ID, "pay-3"); applied || balance() != "50.000" {
		t.Fatal("a late payment was credited twice")
	}

	// An order cancelled before any payment started never late-pays.
	clock.advance(time.Second)
	cancelled := place("k4", 1, false)
	if _, applied, err := store.CloseCustomerOrder(ctx, cancelled.ID, CustomerOrderCancelled, "canceled", ""); err != nil || !applied {
		t.Fatal(err)
	}
	if _, applied, _ := store.PayCustomerOrder(ctx, cancelled.ID, ""); applied {
		t.Fatal("an order without a payment was paid late")
	}

	// The sweep sees the open order and nothing settled, held or unpayable:
	// k1 refunded, k2 delivered, k3 late-paid, k4 cancelled before paying.
	if swept, err := store.ListCustomerOrders(ctx, CustomerOrderFilter{Sweep: true}); err != nil || len(swept) != 0 {
		t.Fatalf("swept before k5 = %d %v", len(swept), err)
	}
	open, err := store.ListCustomerOrders(ctx, CustomerOrderFilter{Open: true})
	if err != nil || len(open) != 0 {
		t.Fatalf("open = %+v %v", open, err)
	}
	mine, err := store.ListCustomerOrders(ctx, CustomerOrderFilter{CustomerID: customer.ID, Limit: 2})
	if err != nil || len(mine) != 2 || mine[0].ID != cancelled.ID {
		t.Fatalf("mine = %d %v", len(mine), err)
	}
	_, entries, err := store.CustomerCredit(ctx, customer.ID, 100)
	if err != nil || len(entries) != 5 {
		t.Fatalf("entries = %+v %v", entries, err)
	}

	// The fee is stored and read back with the order.
	clock.advance(time.Second)
	withFee, _, err := store.BeginCustomerOrder(ctx, CustomerOrder{CustomerID: customer.ID, IdempotencyKey: "k5",
		ItemKey: "libyana-10", Quantity: 1, UnitPrice: "10", Method: "dafa_sadad", FeePercent: "2", GatewayPercent: "2"}, false)
	if err != nil {
		t.Fatal(err)
	}
	if read, err := store.GetCustomerOrder(ctx, withFee.ID); err != nil || read.Fee != "0.210" || CustomerOrderCharge(read) != "10.210" ||
		read.GatewayFee != "0.205" || CustomerOrderAbsorbedFee(read) != "0.000" {
		t.Fatalf("fee read back = %+v %v", read, err)
	}
	// Dafa collects it: the fee is booked beside the top-up fees.
	store.AttachCustomerOrderPayment(ctx, withFee.ID, "pay-5", "")
	if _, applied, err := store.PayCustomerOrder(ctx, withFee.ID, "pay-5"); err != nil || !applied {
		t.Fatal(err)
	}
	// The customer fee switched off, then back on at half, in the same month:
	// each order keeps what it was placed with. Off: the company pays all of
	// Dafa's cut (10 × 2% = 0.200). Half: the customer pays 0.110 on top of
	// 10.110, Dafa keeps 0.203, the company 0.093.
	absorbedID := ""
	for _, step := range []struct{ key, percent, fee, gateway, absorbed string }{
		{"k6", "0", "0.000", "0.200", "0.200"},
		{"k7", "1", "0.110", "0.203", "0.093"},
	} {
		clock.advance(time.Second)
		order, _, err := store.BeginCustomerOrder(ctx, CustomerOrder{CustomerID: customer.ID, IdempotencyKey: step.key,
			ItemKey: "libyana-10", Quantity: 1, UnitPrice: "10", Method: "dafa_sadad", FeePercent: step.percent, GatewayPercent: "2"}, false)
		if err != nil {
			t.Fatal(err)
		}
		read, err := store.GetCustomerOrder(ctx, order.ID)
		if err != nil || read.Fee != step.fee || read.GatewayFee != step.gateway || CustomerOrderAbsorbedFee(read) != step.absorbed {
			t.Fatalf("%s read back = %+v %v", step.key, read, err)
		}
		if step.key == "k6" {
			absorbedID = order.ID
		}
		store.AttachCustomerOrderPayment(ctx, order.ID, "pay-"+step.key, "")
		if _, applied, err := store.PayCustomerOrder(ctx, order.ID, "pay-"+step.key); err != nil || !applied {
			t.Fatal(err)
		}
	}

	// Only the delivered order is a sale on the books.
	if finance, ok := store.(FinanceStore); ok {
		months, err := finance.FinanceTracked(ctx, time.Date(2026, 10, 1, 0, 0, 0, 0, time.UTC), time.Date(2026, 11, 1, 0, 0, 0, 0, time.UTC))
		if err != nil || len(months) != 1 || months[0].Revenue[FinanceServiceCardsApp] != "20.000" ||
			months[0].TopUpFees != "0.320" || months[0].AbsorbedGatewayFees != "0.293" {
			t.Fatalf("books = %+v %v", months, err)
		}
	}
	// The customer segments count Dafa's cut the company paid as the order's
	// cost.
	if insights, ok := store.(CustomerInsightStore); ok {
		if _, _, err := store.FinishCustomerOrder(ctx, absorbedID, true, "", ""); err != nil {
			t.Fatal(err)
		}
		facts, err := insights.CustomerOrderFacts(ctx)
		found := false
		for _, fact := range facts {
			if fact.ID == absorbedID {
				found = fact.AbsorbedFee == "0.200"
			}
		}
		if err != nil || !found {
			t.Fatalf("segment facts = %+v %v", facts, err)
		}
	}
}

func TestCustomerGatewayFeeIsRoundedUp(t *testing.T) {
	for _, tc := range []struct{ charge, percent, fee string }{
		{"10", "2", "0.200"},
		{"10.21", "2", "0.205"}, // 0.2042 → up
		{"10", "0", "0.000"},
		{"10", "", "0.000"}, // old relay: nothing recorded
		{"0", "2", "0.000"},
	} {
		charge, _ := ParseWalletAmount(tc.charge)
		if got := FormatWalletAmount(customerGatewayFee(charge, tc.percent)); got != tc.fee {
			t.Errorf("gateway fee on %s at %s%% = %s, want %s", tc.charge, tc.percent, got, tc.fee)
		}
	}
	// The forecast a bundle's margin uses matches what an order then books.
	for _, tc := range []struct{ customer, absorbed string }{{"0", "0.200"}, {"1", "0.093"}, {"2", "0.000"}, {"", "0.200"}} {
		if got := FormatWalletAmount(CustomerAbsorbedFeeOn(big.NewRat(10, 1), tc.customer, "2")); got != tc.absorbed {
			t.Errorf("absorbed at customer %q%% = %s, want %s", tc.customer, got, tc.absorbed)
		}
	}
	// An order from before it was recorded books nothing new.
	if got := CustomerOrderAbsorbedFee(CustomerOrder{Fee: "0.210"}); got != "0.000" {
		t.Errorf("old order absorbed = %s", got)
	}
}

func TestCustomerPaymentFeeCoversTheGatewayShare(t *testing.T) {
	for _, tc := range []struct{ due, percent, fee string }{
		{"10", "2", "0.210"},    // 10 / 0.98 = 10.2040… → 10.21
		{"20", "2", "0.410"},    // 20.4081… → 20.41
		{"49.99", "2", "1.030"}, // 51.0102… → 51.02
		{"98", "2", "2.000"},    // exactly 100.00
		{"10", "0", "0.000"},    // no fee configured
		{"10", "", "0.000"},     // unreadable: none
		{"0", "2", "0.000"},     // credit paid everything
		{"10", "100", "0.000"},  // nonsense share: none
	} {
		due, _ := ParseWalletAmount(tc.due)
		if got := FormatWalletAmount(customerPaymentFee(due, tc.percent)); got != tc.fee {
			t.Errorf("fee on %s at %s%% = %s, want %s", tc.due, tc.percent, got, tc.fee)
		}
	}
}

func TestCustomerOrderFeeIsOnlyOnWhatDafaCollects(t *testing.T) {
	clock := &customerClock{now: time.Date(2026, 10, 24, 9, 0, 0, 0, time.UTC)}
	store, err := NewFileStore(filepath.Join(t.TempDir(), "relay.json"), clock)
	if err != nil {
		t.Fatal(err)
	}
	ctx := context.Background()
	phone := "218911234567"
	store.IssueCustomerOTP(ctx, CustomerOTPRequest{Phone: phone, CodeHash: CustomerOTPCodeHash(phone, "123456"), TTL: time.Minute})
	customer, _, _ := store.VerifyCustomerOTP(ctx, phone, CustomerOTPCodeHash(phone, "123456"), "", 5)
	place := func(key string, useCredit bool) CustomerOrder {
		order, _, err := store.BeginCustomerOrder(ctx, CustomerOrder{
			CustomerID: customer.ID, IdempotencyKey: key, ItemKey: "x", Quantity: 1, UnitPrice: "10", FeePercent: "2",
		}, useCredit)
		if err != nil {
			t.Fatal(err)
		}
		return order
	}
	first := place("k1", false)
	if first.Fee != "0.210" || CustomerOrderCharge(first) != "10.210" {
		t.Fatalf("first = %+v", first)
	}
	// Paid, then no card: the price comes back as credit, the fee does not
	// (Dafa kept it).
	store.AttachCustomerOrderPayment(ctx, first.ID, "pay-1", "")
	store.PayCustomerOrder(ctx, first.ID, "pay-1")
	store.FinishCustomerOrder(ctx, first.ID, false, "x", "")
	if balance, _, _ := store.CustomerCredit(ctx, customer.ID, 10); balance != "10.000" {
		t.Fatalf("credit after refund = %s", balance)
	}
	// The credit covers the next one: no Dafa, no fee.
	covered := place("k2", true)
	if covered.Fee != "0.000" || CustomerOrderCharge(covered) != "0.000" || covered.Status != CustomerOrderPaid {
		t.Fatalf("covered = %+v", covered)
	}
}
