package control

import (
	"context"
	"errors"
	"sort"
	"strings"
	"time"
)

// The «دفتر كروت» catalog in English and French. Arabic stays the source:
// the operator's catalog document is not touched, and what an older app reads
// from GET /v1/customers/catalog is unchanged. A translation is a row per
// string and language, written by an operator in the console (never by a
// machine). Each row keeps a hash of the Arabic it was written from, so an
// edit to the Arabic marks it out of date and the app falls back until it is
// written again (relay/catalog_strings.go).

// CatalogLanguages are the languages a catalog string is translated into.
var CatalogLanguages = []string{"en", "fr"}

// ErrInvalidCatalogTranslation is a row with no string, an unknown language
// or a text too long.
var ErrInvalidCatalogTranslation = errors.New("invalid catalog translation")

// maxCatalogTranslationText bounds one translated string (runes): the longest
// Arabic field (a redeem hint) is bounded at 300.
const maxCatalogTranslationText = 600

// maxCatalogTranslationID bounds a string's identifier.
const maxCatalogTranslationID = 300

// CatalogTranslation is one string in one language.
type CatalogTranslation struct {
	ID   string `json:"id"`
	Lang string `json:"lang"`
	// Text is the translation; an empty one deletes the row.
	Text string `json:"text"`
	// SourceHash is the hash of the Arabic it was translated from.
	SourceHash string    `json:"source_hash"`
	Actor      string    `json:"actor,omitempty"`
	UpdatedAt  time.Time `json:"updated_at"`
}

// CatalogTranslationStore is an optional store capability (type-asserted,
// like CustomerShelfStore) for catalog translations.
type CatalogTranslationStore interface {
	// CatalogTranslations is every stored row, by id then language.
	CatalogTranslations(ctx context.Context) ([]CatalogTranslation, error)
	// SetCatalogTranslations writes rows in one go: an empty text deletes.
	SetCatalogTranslations(ctx context.Context, rows []CatalogTranslation) error
}

var (
	_ CatalogTranslationStore = (*FileStore)(nil)
	_ CatalogTranslationStore = (*PostgresStore)(nil)
	_ CatalogTranslationStore = (*CachedInstallationStore)(nil)
)

// ValidCatalogLanguage reports whether a language is one strings are
// translated into.
func ValidCatalogLanguage(lang string) bool {
	for _, known := range CatalogLanguages {
		if lang == known {
			return true
		}
	}
	return false
}

func normalizeCatalogTranslations(rows []CatalogTranslation, now time.Time) ([]CatalogTranslation, error) {
	out := make([]CatalogTranslation, 0, len(rows))
	for _, row := range rows {
		row.ID = strings.TrimSpace(row.ID)
		row.Lang = strings.TrimSpace(row.Lang)
		row.Text = strings.TrimSpace(row.Text)
		row.SourceHash = strings.TrimSpace(row.SourceHash)
		if row.ID == "" || len([]rune(row.ID)) > maxCatalogTranslationID || !ValidCatalogLanguage(row.Lang) ||
			len([]rune(row.Text)) > maxCatalogTranslationText {
			return nil, ErrInvalidCatalogTranslation
		}
		row.Actor = truncateRunes(strings.TrimSpace(row.Actor), maxIntegrationSwitchText)
		row.UpdatedAt = now
		out = append(out, row)
	}
	return out, nil
}

func catalogTranslationKey(id, lang string) string { return lang + "\x00" + id }

func sortCatalogTranslations(rows []CatalogTranslation) {
	sort.Slice(rows, func(a, b int) bool {
		if rows[a].ID != rows[b].ID {
			return rows[a].ID < rows[b].ID
		}
		return rows[a].Lang < rows[b].Lang
	})
}

// --- file store ------------------------------------------------------------

func (s *FileStore) CatalogTranslations(_ context.Context) ([]CatalogTranslation, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	rows := make([]CatalogTranslation, 0, len(s.data.CatalogTranslations))
	for _, row := range s.data.CatalogTranslations {
		rows = append(rows, row)
	}
	sortCatalogTranslations(rows)
	return rows, nil
}

func (s *FileStore) SetCatalogTranslations(_ context.Context, rows []CatalogTranslation) error {
	rows, err := normalizeCatalogTranslations(rows, s.clock.Now())
	if err != nil {
		return err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	previous := make(map[string]CatalogTranslation, len(s.data.CatalogTranslations))
	for key, row := range s.data.CatalogTranslations {
		previous[key] = row
	}
	if s.data.CatalogTranslations == nil {
		s.data.CatalogTranslations = map[string]CatalogTranslation{}
	}
	for _, row := range rows {
		key := catalogTranslationKey(row.ID, row.Lang)
		if row.Text == "" {
			delete(s.data.CatalogTranslations, key)
			continue
		}
		s.data.CatalogTranslations[key] = row
	}
	if err := s.saveLocked(); err != nil {
		s.data.CatalogTranslations = previous
		return err
	}
	return nil
}

// --- postgres store --------------------------------------------------------

func (s *PostgresStore) CatalogTranslations(ctx context.Context) ([]CatalogTranslation, error) {
	rows, err := s.pool.Query(ctx,
		`SELECT id, lang, text, source_hash, actor, updated_at
		FROM relay_catalog_translations ORDER BY id, lang`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []CatalogTranslation{}
	for rows.Next() {
		var row CatalogTranslation
		if err := rows.Scan(&row.ID, &row.Lang, &row.Text, &row.SourceHash, &row.Actor, &row.UpdatedAt); err != nil {
			return nil, err
		}
		out = append(out, row)
	}
	return out, rows.Err()
}

func (s *PostgresStore) SetCatalogTranslations(ctx context.Context, rows []CatalogTranslation) error {
	rows, err := normalizeCatalogTranslations(rows, s.clock.Now())
	if err != nil {
		return err
	}
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	for _, row := range rows {
		if row.Text == "" {
			if _, err := tx.Exec(ctx,
				`DELETE FROM relay_catalog_translations WHERE id = $1 AND lang = $2`, row.ID, row.Lang,
			); err != nil {
				return err
			}
			continue
		}
		if _, err := tx.Exec(ctx,
			`INSERT INTO relay_catalog_translations (id, lang, text, source_hash, actor, updated_at)
			VALUES ($1, $2, $3, $4, $5, $6::timestamptz)
			ON CONFLICT (id, lang) DO UPDATE SET
				text = EXCLUDED.text,
				source_hash = EXCLUDED.source_hash,
				actor = EXCLUDED.actor,
				updated_at = EXCLUDED.updated_at`,
			row.ID, row.Lang, row.Text, row.SourceHash, row.Actor, row.UpdatedAt,
		); err != nil {
			return err
		}
	}
	return tx.Commit(ctx)
}

// --- cached store ------------------------------------------------------------

func (s *CachedInstallationStore) catalogTranslationStore() (CatalogTranslationStore, error) {
	store, ok := s.store.(CatalogTranslationStore)
	if !ok {
		return nil, errCustomersUnsupported
	}
	return store, nil
}

func (s *CachedInstallationStore) CatalogTranslations(ctx context.Context) ([]CatalogTranslation, error) {
	store, err := s.catalogTranslationStore()
	if err != nil {
		return nil, err
	}
	return store.CatalogTranslations(ctx)
}

func (s *CachedInstallationStore) SetCatalogTranslations(ctx context.Context, rows []CatalogTranslation) error {
	store, err := s.catalogTranslationStore()
	if err != nil {
		return err
	}
	return store.SetCatalogTranslations(ctx, rows)
}
