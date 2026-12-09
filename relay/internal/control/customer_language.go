package control

import (
	"context"
	"strings"
)

// CustomerLanguages are the languages the Daftar Cards app speaks. Arabic is
// first and is the answer for every device that never said (older builds).
var CustomerLanguages = []string{"ar", "en", "fr"}

// CustomerLanguage is lang when the app speaks it, else Arabic.
func CustomerLanguage(lang string) string {
	lang = strings.ToLower(strings.TrimSpace(lang))
	for _, known := range CustomerLanguages {
		if lang == known {
			return lang
		}
	}
	return "ar"
}

// CustomerLanguageStore keeps the language each signed-in device uses, so
// what the relay writes to it later (pushes) is in that language. Optional
// store capability (type-asserted).
type CustomerLanguageStore interface {
	SetCustomerSessionLanguage(ctx context.Context, customerID, sessionID, lang string) error
}

var (
	_ CustomerLanguageStore = (*FileStore)(nil)
	_ CustomerLanguageStore = (*PostgresStore)(nil)
	_ CustomerLanguageStore = (*CachedInstallationStore)(nil)
)

func (s *FileStore) SetCustomerSessionLanguage(_ context.Context, customerID, sessionID, lang string) error {
	lang = CustomerLanguage(lang)
	s.mu.Lock()
	defer s.mu.Unlock()
	c := s.customersLocked()
	session, ok := c.Sessions[sessionID]
	if !ok || session.CustomerID != customerID {
		return ErrCustomerSessionNotFound
	}
	if session.Language == lang {
		return nil
	}
	session.Language = lang
	c.Sessions[sessionID] = session
	return s.saveLocked()
}

func (s *PostgresStore) SetCustomerSessionLanguage(ctx context.Context, customerID, sessionID, lang string) error {
	tag, err := s.pool.Exec(ctx,
		`UPDATE relay_customer_sessions SET language = $3 WHERE id = $1 AND customer_id = $2`,
		sessionID, customerID, CustomerLanguage(lang))
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrCustomerSessionNotFound
	}
	return nil
}

func (s *CachedInstallationStore) SetCustomerSessionLanguage(ctx context.Context, customerID, sessionID, lang string) error {
	store, ok := s.store.(CustomerLanguageStore)
	if !ok {
		return errCustomersUnsupported
	}
	return store.SetCustomerSessionLanguage(ctx, customerID, sessionID, lang)
}
