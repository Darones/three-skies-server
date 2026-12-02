package main

import (
	"context"
	"database/sql"
)

// ensureStatsSchema adds the column the analytics dashboard needs to tell new
// profiles apart from veterans. It is additive and idempotent, so it runs on
// every start. Legacy rows are marked old first: when the column appears for
// the first time the dashboard must not report every existing player as new.
func ensureStatsSchema(ctx context.Context, db *sql.DB) error {
	if _, err := db.ExecContext(ctx,
		`ALTER TABLE players ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ`); err != nil {
		return err
	}
	if _, err := db.ExecContext(ctx, `
		UPDATE players SET created_at = '1970-01-01 00:00:00+00'
		WHERE created_at IS NULL
	`); err != nil {
		return err
	}
	return nil
}
