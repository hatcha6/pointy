package control

import (
	"context"
	"encoding/json"
	"errors"
	"sort"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// «دفتر كروت» engagement: what the relay sends each customer and when, and
// what the operator decided about them.
//
//   - The push log is one row per customer per push, whatever sent it, so a
//     weekly cap on marketing pushes can count every one of them (an order's
//     ending, an offer, a segment notification, a nudge).
//   - Scheduled pushes wait for each customer's own hour.
//   - Nudge rules are the automatic pushes the operator can leave off, watch
//     in shadow (recorded, never sent) or turn live; the nudge log is what
//     each rule did, held-out customers included, to measure it.
//   - Queue marks are the operator's "handled" on a customer a persona put
//     in front of them (a refund that burned them, a possible reseller).

// Push classes. Only marketing counts against the weekly cap.
const (
	// PushTransactional answers something the customer did (an order ended,
	// a report replied to, an eSIM running low).
	PushTransactional = "transactional"
	// PushService reminds them of their own unfinished order.
	PushService = "service"
	// PushMarketing is everything sent to an audience: segments, personas,
	// offers, nudges.
	PushMarketing = "marketing"
	// PushManual is an operator writing to one customer.
	PushManual = "manual"
)

// CustomerPush is one push sent to one customer.
type CustomerPush struct {
	CustomerID string    `json:"customer_id"`
	Kind       string    `json:"kind"`
	Class      string    `json:"class"`
	Title      string    `json:"title"`
	At         time.Time `json:"at"`
}

// Scheduled push outcomes.
const (
	ScheduledPushWaiting   = ""
	ScheduledPushSent      = "sent"
	ScheduledPushCapped    = "capped"
	ScheduledPushNoDevices = "no_devices"
	ScheduledPushFailed    = "failed"
)

// ScheduledCustomerPush is a push waiting for its customer's hour.
type ScheduledCustomerPush struct {
	ID         string `json:"id"`
	CustomerID string `json:"customer_id"`
	// NotificationID is the notification log row its counts are added to.
	NotificationID string `json:"notification_id,omitempty"`
	Kind           string `json:"kind"`
	Class          string `json:"class"`
	Title          string `json:"title"`
	Body           string `json:"body"`
	// Texts is the push in the app's other languages; Title and Body are
	// the Arabic, sent to a device whose language has none.
	Texts     map[string]PushWords `json:"texts,omitempty"`
	Link      string               `json:"link,omitempty"`
	Campaign  string               `json:"campaign,omitempty"`
	DueAt     time.Time            `json:"due_at"`
	ClaimedAt *time.Time           `json:"claimed_at,omitempty"`
	Outcome   string               `json:"outcome,omitempty"`
}

// PushWords is a push's title and body in one language.
type PushWords struct {
	Title string `json:"title"`
	Body  string `json:"body"`
}

// Nudge rule modes.
const (
	NudgeOff    = "off"
	NudgeShadow = "shadow"
	NudgeLive   = "live"
)

// CustomerNudgeRule is the operator's setting for one automatic nudge.
type CustomerNudgeRule struct {
	Key       string    `json:"key"`
	Mode      string    `json:"mode"`
	UpdatedBy string    `json:"updated_by,omitempty"`
	UpdatedAt time.Time `json:"updated_at"`
}

// Nudge outcomes.
const (
	// NudgeOutcomeShadow: the rule would have sent it.
	NudgeOutcomeShadow = "shadow"
	// NudgeOutcomeScheduled: sent for the customer's hour.
	NudgeOutcomeScheduled = "scheduled"
	// NudgeOutcomeHeld: held out at random, to measure the rule.
	NudgeOutcomeHeld = "held"
)

// CustomerNudge is one customer a rule chose, and what became of it.
type CustomerNudge struct {
	ID         string    `json:"id"`
	Rule       string    `json:"rule"`
	CustomerID string    `json:"customer_id"`
	Brand      string    `json:"brand,omitempty"`
	Outcome    string    `json:"outcome"`
	CreatedAt  time.Time `json:"created_at"`
}

// CustomerQueueMark is an operator's "handled" on a customer in a queue.
type CustomerQueueMark struct {
	Queue      string    `json:"queue"`
	CustomerID string    `json:"customer_id"`
	Note       string    `json:"note,omitempty"`
	Actor      string    `json:"actor,omitempty"`
	HandledAt  time.Time `json:"handled_at"`
}

var ErrCustomerEngagementInvalid = errors.New("customer engagement invalid")

// CustomerEngagementStore is an optional store capability (type-asserted).
type CustomerEngagementStore interface {
	LogCustomerPushes(ctx context.Context, pushes []CustomerPush) error
	// CustomerPushCounts is how many pushes of class each listed customer
	// got since.
	CustomerPushCounts(ctx context.Context, customerIDs []string, class string, since time.Time) (map[string]int, error)
	ListCustomerPushes(ctx context.Context, customerID string, since time.Time) ([]CustomerPush, error)

	ScheduleCustomerPushes(ctx context.Context, pushes []ScheduledCustomerPush) error
	// ClaimDueCustomerPushes takes up to limit pushes due at now that no
	// one has claimed, and marks them claimed: each is sent once.
	ClaimDueCustomerPushes(ctx context.Context, now time.Time, limit int) ([]ScheduledCustomerPush, error)
	FinishScheduledCustomerPush(ctx context.Context, id, outcome string) error
	// AddCustomerNotificationCounts adds a scheduled push's answer to its
	// notification's devices, sent and failed.
	AddCustomerNotificationCounts(ctx context.Context, notificationID string, devices, sent, failed int) error

	CustomerNudgeRules(ctx context.Context) (map[string]CustomerNudgeRule, error)
	SetCustomerNudgeRule(ctx context.Context, rule CustomerNudgeRule) (CustomerNudgeRule, error)
	RecordCustomerNudges(ctx context.Context, nudges []CustomerNudge) error
	ListCustomerNudges(ctx context.Context, since time.Time, limit int) ([]CustomerNudge, error)

	CustomerQueueMarks(ctx context.Context, queue string) (map[string]CustomerQueueMark, error)
	MarkCustomerQueue(ctx context.Context, mark CustomerQueueMark) (CustomerQueueMark, error)
}

var (
	_ CustomerEngagementStore = (*FileStore)(nil)
	_ CustomerEngagementStore = (*PostgresStore)(nil)
	_ CustomerEngagementStore = (*CachedInstallationStore)(nil)
)

func validNudgeMode(mode string) bool {
	return mode == NudgeOff || mode == NudgeShadow || mode == NudgeLive
}

func normalizePushes(pushes []CustomerPush, now time.Time) []CustomerPush {
	out := make([]CustomerPush, 0, len(pushes))
	for _, push := range pushes {
		if push.CustomerID == "" {
			continue
		}
		if push.At.IsZero() {
			push.At = now
		}
		push.At = push.At.UTC()
		push.Title = truncateRunes(strings.TrimSpace(push.Title), 120)
		push.Kind = truncateRunes(strings.TrimSpace(push.Kind), 60)
		out = append(out, push)
	}
	return out
}

func normalizeScheduled(pushes []ScheduledCustomerPush) ([]ScheduledCustomerPush, error) {
	out := make([]ScheduledCustomerPush, 0, len(pushes))
	for _, push := range pushes {
		if push.CustomerID == "" || strings.TrimSpace(push.Title) == "" || strings.TrimSpace(push.Body) == "" {
			return nil, ErrCustomerEngagementInvalid
		}
		if push.ID == "" {
			id, err := NewInstallationID()
			if err != nil {
				return nil, err
			}
			push.ID = id
		}
		push.DueAt = push.DueAt.UTC()
		push.ClaimedAt, push.Outcome = nil, ScheduledPushWaiting
		out = append(out, push)
	}
	return out, nil
}

func normalizeNudges(nudges []CustomerNudge, now time.Time) ([]CustomerNudge, error) {
	out := make([]CustomerNudge, 0, len(nudges))
	for _, nudge := range nudges {
		if nudge.ID == "" {
			id, err := NewInstallationID()
			if err != nil {
				return nil, err
			}
			nudge.ID = id
		}
		if nudge.CreatedAt.IsZero() {
			nudge.CreatedAt = now
		}
		nudge.CreatedAt = nudge.CreatedAt.UTC()
		out = append(out, nudge)
	}
	return out, nil
}

// --- file store ------------------------------------------------------------

type fileCustomerEngagementData struct {
	Pushes    []CustomerPush               `json:"pushes,omitempty"`
	Scheduled []ScheduledCustomerPush      `json:"scheduled,omitempty"`
	Rules     map[string]CustomerNudgeRule `json:"rules,omitempty"`
	Nudges    []CustomerNudge              `json:"nudges,omitempty"`
	// Marks are keyed queue + "\x00" + customer id.
	Marks map[string]CustomerQueueMark `json:"marks,omitempty"`
}

func (s *FileStore) engagementLocked() *fileCustomerEngagementData {
	if s.data.CustomerEngagement == nil {
		s.data.CustomerEngagement = &fileCustomerEngagementData{}
	}
	e := s.data.CustomerEngagement
	if e.Rules == nil {
		e.Rules = map[string]CustomerNudgeRule{}
	}
	if e.Marks == nil {
		e.Marks = map[string]CustomerQueueMark{}
	}
	return e
}

func (s *FileStore) LogCustomerPushes(_ context.Context, pushes []CustomerPush) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	e := s.engagementLocked()
	e.Pushes = append(e.Pushes, normalizePushes(pushes, s.clock.Now().UTC())...)
	return s.saveLocked()
}

func (s *FileStore) CustomerPushCounts(_ context.Context, customerIDs []string, class string, since time.Time) (map[string]int, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	wanted := map[string]bool{}
	for _, id := range customerIDs {
		wanted[id] = true
	}
	counts := map[string]int{}
	if s.data.CustomerEngagement == nil {
		return counts, nil
	}
	for _, push := range s.data.CustomerEngagement.Pushes {
		if wanted[push.CustomerID] && push.Class == class && !push.At.Before(since) {
			counts[push.CustomerID]++
		}
	}
	return counts, nil
}

func (s *FileStore) ListCustomerPushes(_ context.Context, customerID string, since time.Time) ([]CustomerPush, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	out := []CustomerPush{}
	if s.data.CustomerEngagement == nil {
		return out, nil
	}
	for _, push := range s.data.CustomerEngagement.Pushes {
		if push.CustomerID == customerID && !push.At.Before(since) {
			out = append(out, push)
		}
	}
	sort.SliceStable(out, func(i, j int) bool { return out[i].At.After(out[j].At) })
	return out, nil
}

func (s *FileStore) ScheduleCustomerPushes(_ context.Context, pushes []ScheduledCustomerPush) error {
	checked, err := normalizeScheduled(pushes)
	if err != nil {
		return err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	e := s.engagementLocked()
	e.Scheduled = append(e.Scheduled, checked...)
	return s.saveLocked()
}

func (s *FileStore) ClaimDueCustomerPushes(_ context.Context, now time.Time, limit int) ([]ScheduledCustomerPush, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	e := s.engagementLocked()
	out := []ScheduledCustomerPush{}
	claimed := now.UTC()
	for i := range e.Scheduled {
		if len(out) >= limit {
			break
		}
		push := &e.Scheduled[i]
		if push.ClaimedAt == nil && !push.DueAt.After(now) {
			push.ClaimedAt = &claimed
			out = append(out, *push)
		}
	}
	if len(out) == 0 {
		return out, nil
	}
	return out, s.saveLocked()
}

func (s *FileStore) FinishScheduledCustomerPush(_ context.Context, id, outcome string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	e := s.engagementLocked()
	for i := range e.Scheduled {
		if e.Scheduled[i].ID == id {
			e.Scheduled[i].Outcome = outcome
			return s.saveLocked()
		}
	}
	return nil
}

func (s *FileStore) AddCustomerNotificationCounts(_ context.Context, notificationID string, devices, sent, failed int) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.data.Customers == nil {
		return nil
	}
	for i := range s.data.Customers.Notifications {
		n := &s.data.Customers.Notifications[i]
		if n.ID == notificationID {
			n.Devices += devices
			n.Sent += sent
			n.Failed += failed
			return s.saveLocked()
		}
	}
	return nil
}

func (s *FileStore) CustomerNudgeRules(_ context.Context) (map[string]CustomerNudgeRule, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	out := map[string]CustomerNudgeRule{}
	if s.data.CustomerEngagement != nil {
		for key, rule := range s.data.CustomerEngagement.Rules {
			out[key] = rule
		}
	}
	return out, nil
}

func (s *FileStore) SetCustomerNudgeRule(_ context.Context, rule CustomerNudgeRule) (CustomerNudgeRule, error) {
	if rule.Key == "" || !validNudgeMode(rule.Mode) {
		return CustomerNudgeRule{}, ErrCustomerEngagementInvalid
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	rule.UpdatedAt = s.clock.Now().UTC()
	s.engagementLocked().Rules[rule.Key] = rule
	return rule, s.saveLocked()
}

func (s *FileStore) RecordCustomerNudges(_ context.Context, nudges []CustomerNudge) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	checked, err := normalizeNudges(nudges, s.clock.Now().UTC())
	if err != nil {
		return err
	}
	e := s.engagementLocked()
	e.Nudges = append(e.Nudges, checked...)
	return s.saveLocked()
}

func (s *FileStore) ListCustomerNudges(_ context.Context, since time.Time, limit int) ([]CustomerNudge, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	out := []CustomerNudge{}
	if s.data.CustomerEngagement == nil {
		return out, nil
	}
	for _, nudge := range s.data.CustomerEngagement.Nudges {
		if !nudge.CreatedAt.Before(since) {
			out = append(out, nudge)
		}
	}
	sort.SliceStable(out, func(i, j int) bool { return out[i].CreatedAt.After(out[j].CreatedAt) })
	if limit > 0 && len(out) > limit {
		out = out[:limit]
	}
	return out, nil
}

func (s *FileStore) CustomerQueueMarks(_ context.Context, queue string) (map[string]CustomerQueueMark, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	out := map[string]CustomerQueueMark{}
	if s.data.CustomerEngagement == nil {
		return out, nil
	}
	for _, mark := range s.data.CustomerEngagement.Marks {
		if mark.Queue == queue {
			out[mark.CustomerID] = mark
		}
	}
	return out, nil
}

func (s *FileStore) MarkCustomerQueue(_ context.Context, mark CustomerQueueMark) (CustomerQueueMark, error) {
	if mark.Queue == "" || mark.CustomerID == "" {
		return CustomerQueueMark{}, ErrCustomerEngagementInvalid
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	mark.Note = truncateRunes(strings.TrimSpace(mark.Note), 500)
	mark.HandledAt = s.clock.Now().UTC()
	s.engagementLocked().Marks[mark.Queue+"\x00"+mark.CustomerID] = mark
	return mark, s.saveLocked()
}

// --- postgres ----------------------------------------------------------------

func (s *PostgresStore) LogCustomerPushes(ctx context.Context, pushes []CustomerPush) error {
	pushes = normalizePushes(pushes, s.clock.Now().UTC())
	if len(pushes) == 0 {
		return nil
	}
	rows := make([][]any, 0, len(pushes))
	for _, push := range pushes {
		rows = append(rows, []any{push.CustomerID, push.Kind, push.Class, push.Title, push.At})
	}
	_, err := s.pool.CopyFrom(ctx, pgx.Identifier{"relay_customer_pushes"},
		[]string{"customer_id", "kind", "class", "title", "at"}, pgx.CopyFromRows(rows))
	return err
}

func (s *PostgresStore) CustomerPushCounts(ctx context.Context, customerIDs []string, class string, since time.Time) (map[string]int, error) {
	counts := map[string]int{}
	if len(customerIDs) == 0 {
		return counts, nil
	}
	rows, err := s.pool.Query(ctx, `
SELECT customer_id, count(*) FROM relay_customer_pushes
WHERE customer_id = ANY($1) AND class = $2 AND at >= $3
GROUP BY customer_id`, customerIDs, class, since.UTC())
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id string
		var n int
		if err := rows.Scan(&id, &n); err != nil {
			return nil, err
		}
		counts[id] = n
	}
	return counts, rows.Err()
}

func (s *PostgresStore) ListCustomerPushes(ctx context.Context, customerID string, since time.Time) ([]CustomerPush, error) {
	rows, err := s.pool.Query(ctx, `
SELECT customer_id, kind, class, title, at FROM relay_customer_pushes
WHERE customer_id = $1 AND at >= $2 ORDER BY at DESC LIMIT 200`, customerID, since.UTC())
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []CustomerPush{}
	for rows.Next() {
		var push CustomerPush
		if err := rows.Scan(&push.CustomerID, &push.Kind, &push.Class, &push.Title, &push.At); err != nil {
			return nil, err
		}
		push.At = push.At.UTC()
		out = append(out, push)
	}
	return out, rows.Err()
}

func (s *PostgresStore) ScheduleCustomerPushes(ctx context.Context, pushes []ScheduledCustomerPush) error {
	checked, err := normalizeScheduled(pushes)
	if err != nil || len(checked) == 0 {
		return err
	}
	rows := make([][]any, 0, len(checked))
	for _, push := range checked {
		texts, err := json.Marshal(push.Texts)
		if err != nil || push.Texts == nil {
			texts = []byte("{}")
		}
		rows = append(rows, []any{push.ID, push.CustomerID, push.NotificationID, push.Kind, push.Class, push.Title,
			push.Body, string(texts), push.Link, push.Campaign, push.DueAt})
	}
	_, err = s.pool.CopyFrom(ctx, pgx.Identifier{"relay_customer_scheduled_pushes"},
		[]string{"id", "customer_id", "notification_id", "kind", "class", "title", "body", "texts", "link", "campaign", "due_at"},
		pgx.CopyFromRows(rows))
	return err
}

func (s *PostgresStore) ClaimDueCustomerPushes(ctx context.Context, now time.Time, limit int) ([]ScheduledCustomerPush, error) {
	rows, err := s.pool.Query(ctx, `
UPDATE relay_customer_scheduled_pushes SET claimed_at = $1
WHERE id IN (
	SELECT id FROM relay_customer_scheduled_pushes
	WHERE claimed_at IS NULL AND due_at <= $1
	ORDER BY due_at, id LIMIT $2
	FOR UPDATE SKIP LOCKED)
RETURNING id, customer_id, notification_id, kind, class, title, body, texts::text, link, campaign, due_at, claimed_at, outcome`,
		now.UTC(), limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []ScheduledCustomerPush{}
	for rows.Next() {
		var push ScheduledCustomerPush
		var texts string
		if err := rows.Scan(&push.ID, &push.CustomerID, &push.NotificationID, &push.Kind, &push.Class, &push.Title,
			&push.Body, &texts, &push.Link, &push.Campaign, &push.DueAt, &push.ClaimedAt, &push.Outcome); err != nil {
			return nil, err
		}
		if texts != "" && texts != "{}" {
			_ = json.Unmarshal([]byte(texts), &push.Texts)
		}
		push.DueAt = push.DueAt.UTC()
		out = append(out, push)
	}
	return out, rows.Err()
}

func (s *PostgresStore) FinishScheduledCustomerPush(ctx context.Context, id, outcome string) error {
	_, err := s.pool.Exec(ctx, `UPDATE relay_customer_scheduled_pushes SET outcome = $2 WHERE id = $1`, id, outcome)
	return err
}

func (s *PostgresStore) AddCustomerNotificationCounts(ctx context.Context, notificationID string, devices, sent, failed int) error {
	_, err := s.pool.Exec(ctx, `
UPDATE relay_customer_notifications SET devices = devices + $2, sent = sent + $3, failed = failed + $4
WHERE id = $1`, notificationID, devices, sent, failed)
	return err
}

func (s *PostgresStore) CustomerNudgeRules(ctx context.Context) (map[string]CustomerNudgeRule, error) {
	rows, err := s.pool.Query(ctx, `SELECT key, mode, updated_by, updated_at FROM relay_customer_nudge_rules`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[string]CustomerNudgeRule{}
	for rows.Next() {
		var rule CustomerNudgeRule
		if err := rows.Scan(&rule.Key, &rule.Mode, &rule.UpdatedBy, &rule.UpdatedAt); err != nil {
			return nil, err
		}
		rule.UpdatedAt = rule.UpdatedAt.UTC()
		out[rule.Key] = rule
	}
	return out, rows.Err()
}

func (s *PostgresStore) SetCustomerNudgeRule(ctx context.Context, rule CustomerNudgeRule) (CustomerNudgeRule, error) {
	if rule.Key == "" || !validNudgeMode(rule.Mode) {
		return CustomerNudgeRule{}, ErrCustomerEngagementInvalid
	}
	rule.UpdatedAt = s.clock.Now().UTC()
	_, err := s.pool.Exec(ctx, `
INSERT INTO relay_customer_nudge_rules (key, mode, updated_by, updated_at) VALUES ($1, $2, $3, $4)
ON CONFLICT (key) DO UPDATE SET mode = EXCLUDED.mode, updated_by = EXCLUDED.updated_by, updated_at = EXCLUDED.updated_at`,
		rule.Key, rule.Mode, rule.UpdatedBy, rule.UpdatedAt)
	return rule, err
}

func (s *PostgresStore) RecordCustomerNudges(ctx context.Context, nudges []CustomerNudge) error {
	checked, err := normalizeNudges(nudges, s.clock.Now().UTC())
	if err != nil || len(checked) == 0 {
		return err
	}
	rows := make([][]any, 0, len(checked))
	for _, nudge := range checked {
		rows = append(rows, []any{nudge.ID, nudge.Rule, nudge.CustomerID, nudge.Brand, nudge.Outcome, nudge.CreatedAt})
	}
	_, err = s.pool.CopyFrom(ctx, pgx.Identifier{"relay_customer_nudges"},
		[]string{"id", "rule", "customer_id", "brand", "outcome", "created_at"}, pgx.CopyFromRows(rows))
	return err
}

func (s *PostgresStore) ListCustomerNudges(ctx context.Context, since time.Time, limit int) ([]CustomerNudge, error) {
	if limit <= 0 || limit > 5000 {
		limit = 5000
	}
	rows, err := s.pool.Query(ctx, `
SELECT id, rule, customer_id, brand, outcome, created_at FROM relay_customer_nudges
WHERE created_at >= $1 ORDER BY created_at DESC, id DESC LIMIT $2`, since.UTC(), limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []CustomerNudge{}
	for rows.Next() {
		var nudge CustomerNudge
		if err := rows.Scan(&nudge.ID, &nudge.Rule, &nudge.CustomerID, &nudge.Brand, &nudge.Outcome, &nudge.CreatedAt); err != nil {
			return nil, err
		}
		nudge.CreatedAt = nudge.CreatedAt.UTC()
		out = append(out, nudge)
	}
	return out, rows.Err()
}

func (s *PostgresStore) CustomerQueueMarks(ctx context.Context, queue string) (map[string]CustomerQueueMark, error) {
	rows, err := s.pool.Query(ctx, `
SELECT queue, customer_id, note, actor, handled_at FROM relay_customer_queue_marks WHERE queue = $1`, queue)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[string]CustomerQueueMark{}
	for rows.Next() {
		var mark CustomerQueueMark
		if err := rows.Scan(&mark.Queue, &mark.CustomerID, &mark.Note, &mark.Actor, &mark.HandledAt); err != nil {
			return nil, err
		}
		mark.HandledAt = mark.HandledAt.UTC()
		out[mark.CustomerID] = mark
	}
	return out, rows.Err()
}

func (s *PostgresStore) MarkCustomerQueue(ctx context.Context, mark CustomerQueueMark) (CustomerQueueMark, error) {
	if mark.Queue == "" || mark.CustomerID == "" {
		return CustomerQueueMark{}, ErrCustomerEngagementInvalid
	}
	mark.Note = truncateRunes(strings.TrimSpace(mark.Note), 500)
	mark.HandledAt = s.clock.Now().UTC()
	_, err := s.pool.Exec(ctx, `
INSERT INTO relay_customer_queue_marks (queue, customer_id, note, actor, handled_at) VALUES ($1, $2, $3, $4, $5)
ON CONFLICT (queue, customer_id) DO UPDATE SET note = EXCLUDED.note, actor = EXCLUDED.actor, handled_at = EXCLUDED.handled_at`,
		mark.Queue, mark.CustomerID, mark.Note, mark.Actor, mark.HandledAt)
	return mark, err
}

// --- cache wrapper -----------------------------------------------------------

func (s *CachedInstallationStore) engagementStore() (CustomerEngagementStore, error) {
	store, ok := s.store.(CustomerEngagementStore)
	if !ok {
		return nil, errCustomersUnsupported
	}
	return store, nil
}

func (s *CachedInstallationStore) LogCustomerPushes(ctx context.Context, pushes []CustomerPush) error {
	store, err := s.engagementStore()
	if err != nil {
		return err
	}
	return store.LogCustomerPushes(ctx, pushes)
}

func (s *CachedInstallationStore) CustomerPushCounts(ctx context.Context, ids []string, class string, since time.Time) (map[string]int, error) {
	store, err := s.engagementStore()
	if err != nil {
		return nil, err
	}
	return store.CustomerPushCounts(ctx, ids, class, since)
}

func (s *CachedInstallationStore) ListCustomerPushes(ctx context.Context, customerID string, since time.Time) ([]CustomerPush, error) {
	store, err := s.engagementStore()
	if err != nil {
		return nil, err
	}
	return store.ListCustomerPushes(ctx, customerID, since)
}

func (s *CachedInstallationStore) ScheduleCustomerPushes(ctx context.Context, pushes []ScheduledCustomerPush) error {
	store, err := s.engagementStore()
	if err != nil {
		return err
	}
	return store.ScheduleCustomerPushes(ctx, pushes)
}

func (s *CachedInstallationStore) ClaimDueCustomerPushes(ctx context.Context, now time.Time, limit int) ([]ScheduledCustomerPush, error) {
	store, err := s.engagementStore()
	if err != nil {
		return nil, err
	}
	return store.ClaimDueCustomerPushes(ctx, now, limit)
}

func (s *CachedInstallationStore) FinishScheduledCustomerPush(ctx context.Context, id, outcome string) error {
	store, err := s.engagementStore()
	if err != nil {
		return err
	}
	return store.FinishScheduledCustomerPush(ctx, id, outcome)
}

func (s *CachedInstallationStore) AddCustomerNotificationCounts(ctx context.Context, id string, devices, sent, failed int) error {
	store, err := s.engagementStore()
	if err != nil {
		return err
	}
	return store.AddCustomerNotificationCounts(ctx, id, devices, sent, failed)
}

func (s *CachedInstallationStore) CustomerNudgeRules(ctx context.Context) (map[string]CustomerNudgeRule, error) {
	store, err := s.engagementStore()
	if err != nil {
		return nil, err
	}
	return store.CustomerNudgeRules(ctx)
}

func (s *CachedInstallationStore) SetCustomerNudgeRule(ctx context.Context, rule CustomerNudgeRule) (CustomerNudgeRule, error) {
	store, err := s.engagementStore()
	if err != nil {
		return CustomerNudgeRule{}, err
	}
	return store.SetCustomerNudgeRule(ctx, rule)
}

func (s *CachedInstallationStore) RecordCustomerNudges(ctx context.Context, nudges []CustomerNudge) error {
	store, err := s.engagementStore()
	if err != nil {
		return err
	}
	return store.RecordCustomerNudges(ctx, nudges)
}

func (s *CachedInstallationStore) ListCustomerNudges(ctx context.Context, since time.Time, limit int) ([]CustomerNudge, error) {
	store, err := s.engagementStore()
	if err != nil {
		return nil, err
	}
	return store.ListCustomerNudges(ctx, since, limit)
}

func (s *CachedInstallationStore) CustomerQueueMarks(ctx context.Context, queue string) (map[string]CustomerQueueMark, error) {
	store, err := s.engagementStore()
	if err != nil {
		return nil, err
	}
	return store.CustomerQueueMarks(ctx, queue)
}

func (s *CachedInstallationStore) MarkCustomerQueue(ctx context.Context, mark CustomerQueueMark) (CustomerQueueMark, error) {
	store, err := s.engagementStore()
	if err != nil {
		return CustomerQueueMark{}, err
	}
	return store.MarkCustomerQueue(ctx, mark)
}
