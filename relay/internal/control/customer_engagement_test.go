package control

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type customerEngagementTestStore interface {
	CustomerEngagementStore
	CustomerAdminStore
}

func TestFileStoreCustomerEngagement(t *testing.T) {
	clock := &customerClock{now: time.Date(2026, 12, 7, 9, 0, 0, 0, time.UTC)}
	store, err := NewFileStore(filepath.Join(t.TempDir(), "relay.json"), clock)
	if err != nil {
		t.Fatal(err)
	}
	exerciseCustomerEngagement(t, store, clock)

	reloaded, err := NewFileStore(store.path, clock)
	if err != nil {
		t.Fatal(err)
	}
	rules, err := reloaded.CustomerNudgeRules(context.Background())
	if err != nil || rules["usual_again"].Mode != NudgeShadow {
		t.Fatalf("reloaded rules = %v, %v", rules, err)
	}
}

func TestPostgresStoreCustomerEngagement(t *testing.T) {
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
	if _, err := pool.Exec(ctx, `DELETE FROM relay_customer_pushes; DELETE FROM relay_customer_scheduled_pushes;
		DELETE FROM relay_customer_nudge_rules; DELETE FROM relay_customer_nudges; DELETE FROM relay_customer_queue_marks;
		DELETE FROM relay_customer_notifications`); err != nil {
		t.Fatal(err)
	}
	clock := &customerClock{now: time.Date(2026, 12, 7, 9, 0, 0, 0, time.UTC)}
	exerciseCustomerEngagement(t, &PostgresStore{pool: pool, clock: clock}, clock)
}

func exerciseCustomerEngagement(t *testing.T, store customerEngagementTestStore, clock *customerClock) {
	t.Helper()
	ctx := context.Background()
	now := clock.now

	// The push log counts one class, since a time, per customer.
	if err := store.LogCustomerPushes(ctx, []CustomerPush{
		{CustomerID: "c1", Kind: "audience", Class: PushMarketing, Title: "أ", At: now.Add(-8 * 24 * time.Hour)},
		{CustomerID: "c1", Kind: "audience", Class: PushMarketing, Title: "ب", At: now.Add(-time.Hour)},
		{CustomerID: "c1", Kind: "order_ended", Class: PushTransactional, Title: "ج", At: now.Add(-time.Minute)},
		{CustomerID: "c2", Kind: "offer_notice", Class: PushMarketing, Title: "د"},
		{CustomerID: "", Kind: "audience", Class: PushMarketing},
	}); err != nil {
		t.Fatal(err)
	}
	counts, err := store.CustomerPushCounts(ctx, []string{"c1", "c2", "c3"}, PushMarketing, now.Add(-7*24*time.Hour))
	if err != nil || counts["c1"] != 1 || counts["c2"] != 1 || counts["c3"] != 0 {
		t.Fatalf("marketing counts = %v, %v", counts, err)
	}
	pushes, err := store.ListCustomerPushes(ctx, "c1", now.Add(-30*24*time.Hour))
	if err != nil || len(pushes) != 3 || pushes[0].Kind != "order_ended" {
		t.Fatalf("c1 pushes = %+v, %v", pushes, err)
	}

	// A notification's scheduled sends add up on its row.
	note, err := store.RecordCustomerNotification(ctx, CustomerNotification{
		Audience: "segments:loyal", Title: "مرحبا", Body: "نص", Scheduled: 2, Capped: 1,
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := store.ScheduleCustomerPushes(ctx, []ScheduledCustomerPush{
		{CustomerID: "c1", NotificationID: note.ID, Kind: "audience", Class: PushMarketing, Title: "مرحبا", Body: "نص", DueAt: now.Add(-time.Minute),
			Texts: map[string]PushWords{"en": {Title: "Hello", Body: "Text"}}},
		{CustomerID: "c2", NotificationID: note.ID, Kind: "audience", Class: PushMarketing, Title: "مرحبا", Body: "نص", DueAt: now.Add(3 * time.Hour)},
	}); err != nil {
		t.Fatal(err)
	}
	if err := store.ScheduleCustomerPushes(ctx, []ScheduledCustomerPush{{CustomerID: "c1"}}); !errors.Is(err, ErrCustomerEngagementInvalid) {
		t.Fatalf("a push with no words: %v", err)
	}
	due, err := store.ClaimDueCustomerPushes(ctx, now, 10)
	if err != nil || len(due) != 1 || due[0].CustomerID != "c1" || due[0].ClaimedAt == nil {
		t.Fatalf("due = %+v, %v", due, err)
	}
	if words := due[0].Texts["en"]; words.Title != "Hello" || words.Body != "Text" {
		t.Fatalf("the other languages were lost: %+v", due[0].Texts)
	}
	again, err := store.ClaimDueCustomerPushes(ctx, now, 10)
	if err != nil || len(again) != 0 {
		t.Fatalf("claimed twice: %+v, %v", again, err)
	}
	later, err := store.ClaimDueCustomerPushes(ctx, now.Add(4*time.Hour), 10)
	if err != nil || len(later) != 1 || later[0].CustomerID != "c2" {
		t.Fatalf("later = %+v, %v", later, err)
	}
	if err := store.FinishScheduledCustomerPush(ctx, due[0].ID, ScheduledPushSent); err != nil {
		t.Fatal(err)
	}
	if err := store.AddCustomerNotificationCounts(ctx, note.ID, 2, 1, 1); err != nil {
		t.Fatal(err)
	}
	notes, err := store.ListCustomerNotifications(ctx, CustomerNotificationFilter{})
	if err != nil || len(notes) != 1 {
		t.Fatalf("notifications = %v, %v", notes, err)
	}
	if got := notes[0]; got.Devices != 2 || got.Sent != 1 || got.Failed != 1 || got.Scheduled != 2 || got.Capped != 1 {
		t.Fatalf("notification counts = %+v", got)
	}

	// Nudge rules: a mode each, and nothing but off, shadow or live.
	if _, err := store.SetCustomerNudgeRule(ctx, CustomerNudgeRule{Key: "usual_again", Mode: "loud"}); !errors.Is(err, ErrCustomerEngagementInvalid) {
		t.Fatalf("bad mode: %v", err)
	}
	if _, err := store.SetCustomerNudgeRule(ctx, CustomerNudgeRule{Key: "usual_again", Mode: NudgeLive, UpdatedBy: "a"}); err != nil {
		t.Fatal(err)
	}
	if _, err := store.SetCustomerNudgeRule(ctx, CustomerNudgeRule{Key: "usual_again", Mode: NudgeShadow, UpdatedBy: "b"}); err != nil {
		t.Fatal(err)
	}
	rules, err := store.CustomerNudgeRules(ctx)
	if err != nil || len(rules) != 1 || rules["usual_again"].Mode != NudgeShadow || rules["usual_again"].UpdatedBy != "b" {
		t.Fatalf("rules = %+v, %v", rules, err)
	}
	if err := store.RecordCustomerNudges(ctx, []CustomerNudge{
		{Rule: "usual_again", CustomerID: "c1", Brand: "pubg", Outcome: NudgeOutcomeShadow, CreatedAt: now.Add(-20 * 24 * time.Hour)},
		{Rule: "usual_again", CustomerID: "c2", Brand: "pubg", Outcome: NudgeOutcomeHeld},
	}); err != nil {
		t.Fatal(err)
	}
	nudges, err := store.ListCustomerNudges(ctx, now.Add(-14*24*time.Hour), 0)
	if err != nil || len(nudges) != 1 || nudges[0].CustomerID != "c2" || nudges[0].ID == "" {
		t.Fatalf("recent nudges = %+v, %v", nudges, err)
	}

	// Queue marks: one per customer per queue, the latest kept.
	if _, err := store.MarkCustomerQueue(ctx, CustomerQueueMark{Queue: "burned", CustomerID: "c1", Note: "اعتذرنا", Actor: "a"}); err != nil {
		t.Fatal(err)
	}
	clock.now = now.Add(time.Hour)
	if _, err := store.MarkCustomerQueue(ctx, CustomerQueueMark{Queue: "burned", CustomerID: "c1", Note: "أضفنا رصيداً", Actor: "b"}); err != nil {
		t.Fatal(err)
	}
	if _, err := store.MarkCustomerQueue(ctx, CustomerQueueMark{Queue: "burned"}); !errors.Is(err, ErrCustomerEngagementInvalid) {
		t.Fatalf("a mark with no customer: %v", err)
	}
	marks, err := store.CustomerQueueMarks(ctx, "burned")
	if err != nil || len(marks) != 1 || marks["c1"].Note != "أضفنا رصيداً" || !marks["c1"].HandledAt.Equal(now.Add(time.Hour)) {
		t.Fatalf("marks = %+v, %v", marks, err)
	}
	if other, err := store.CustomerQueueMarks(ctx, "resellers"); err != nil || len(other) != 0 {
		t.Fatalf("another queue's marks = %+v, %v", other, err)
	}
	clock.now = now
}
