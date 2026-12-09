package control

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

func checkCatalogTranslations(t *testing.T, store CatalogTranslationStore) {
	t.Helper()
	ctx := context.Background()
	if rows, err := store.CatalogTranslations(ctx); err != nil || len(rows) != 0 {
		t.Fatalf("empty store: %v %v", rows, err)
	}
	for _, bad := range []CatalogTranslation{
		{ID: "", Lang: "en", Text: "x"},
		{ID: "brand.name:a", Lang: "ar", Text: "x"},
		{ID: "brand.name:a", Lang: "en", Text: strings.Repeat("x", maxCatalogTranslationText+1)},
	} {
		if err := store.SetCatalogTranslations(ctx, []CatalogTranslation{bad}); !errors.Is(err, ErrInvalidCatalogTranslation) {
			t.Fatalf("%+v: %v", bad, err)
		}
	}
	if err := store.SetCatalogTranslations(ctx, []CatalogTranslation{
		{ID: "brand.name:a", Lang: "en", Text: " Libyana ", SourceHash: "h1", Actor: "ops"},
		{ID: "brand.name:a", Lang: "fr", Text: "Libyana", SourceHash: "h1"},
	}); err != nil {
		t.Fatal(err)
	}
	if err := store.SetCatalogTranslations(ctx, []CatalogTranslation{
		{ID: "brand.name:a", Lang: "en", Text: "Libyana Mobile", SourceHash: "h2"},
		{ID: "brand.name:a", Lang: "fr", Text: ""},
	}); err != nil {
		t.Fatal(err)
	}
	rows, err := store.CatalogTranslations(ctx)
	if err != nil || len(rows) != 1 {
		t.Fatalf("rows %+v %v", rows, err)
	}
	if row := rows[0]; row.Text != "Libyana Mobile" || row.SourceHash != "h2" || row.Lang != "en" || row.UpdatedAt.IsZero() {
		t.Fatalf("row %+v", row)
	}
}

func TestFileStoreCatalogTranslations(t *testing.T) {
	store, err := NewFileStore(filepath.Join(t.TempDir(), "relay.json"), &fixedClock{now: time.Now()})
	if err != nil {
		t.Fatal(err)
	}
	checkCatalogTranslations(t, store)
}

// Runs against a real PostgreSQL when POINTY_RELAY_TEST_DATABASE_URL names a
// scratch database.
func TestPostgresStoreCatalogTranslations(t *testing.T) {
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
	if _, err := pool.Exec(ctx, `DELETE FROM relay_catalog_translations`); err != nil {
		t.Fatal(err)
	}
	checkCatalogTranslations(t, &PostgresStore{pool: pool, clock: &fixedClock{now: time.Now()}})
}
