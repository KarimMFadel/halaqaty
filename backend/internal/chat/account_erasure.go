package chat

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"
)

// EraseMessagesAndUploads removes the text of a person's messages, the names
// of their files, their blocks both ways and every report about them, and
// removes their ID and note from the reports they made, in the caller's
// transaction. The conversation then shows the
// messages as deleted. UploadPurger removes the files themselves after commit.
func EraseMessagesAndUploads(ctx context.Context, tx pgx.Tx, userID string) error {
	if _, err := tx.Exec(ctx, eraseMessagesQuery, userID); err != nil {
		return fmt.Errorf("erase chat messages: %w", err)
	}
	if _, err := tx.Exec(ctx, eraseUploadsQuery, userID); err != nil {
		return fmt.Errorf("erase chat uploads: %w", err)
	}
	if _, err := tx.Exec(ctx, eraseBlocksQuery, userID); err != nil {
		return fmt.Errorf("erase chat blocks: %w", err)
	}
	if _, err := tx.Exec(ctx, eraseReportsAboutQuery, userID); err != nil {
		return fmt.Errorf("erase chat reports: %w", err)
	}
	if _, err := tx.Exec(ctx, anonymizeReportsByQuery, userID); err != nil {
		return fmt.Errorf("anonymize chat reports: %w", err)
	}
	return nil
}

// UploadPurger removes the stored files of erased accounts, including the files
// of messages that were deleted earlier.
type UploadPurger struct {
	repo  *Repository
	store *MediaStore
}

// NewUploadPurger constructs the purger. store is nil when chat storage is not
// configured; files left from before then stay listed and every purge fails.
func NewUploadPurger(repo *Repository, store *MediaStore) *UploadPurger {
	return &UploadPurger{repo: repo, store: store}
}

// ListErasedUploads pages the uploads of erased accounts whose files are still
// stored, by upload ID.
func (p *UploadPurger) ListErasedUploads(ctx context.Context, afterID *string, limit int) ([]string, error) {
	return p.ids(ctx, listErasedUploadsQuery, afterID, limit)
}

// AccountsWithErasedUploads lists the erased accounts that still have a stored file.
func (p *UploadPurger) AccountsWithErasedUploads(ctx context.Context) ([]string, error) {
	return p.ids(ctx, accountsWithErasedUploadsQuery)
}

func (p *UploadPurger) ids(ctx context.Context, query string, args ...any) ([]string, error) {
	rows, err := p.repo.pool.Query(ctx, query, args...)
	if err != nil {
		return nil, fmt.Errorf("list erased uploads: %w", err)
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return nil, fmt.Errorf("read erased uploads: %w", err)
	}
	return ids, nil
}

// PurgeUpload deletes every stored version of one file of an erased account and
// then records it. A repeat after a crash between the two is safe.
func (p *UploadPurger) PurgeUpload(ctx context.Context, uploadID string) error {
	if p.store == nil {
		return errors.New("purge erased upload: chat storage is not configured")
	}
	var objectKey string
	if err := p.repo.pool.QueryRow(ctx, findErasedUploadKeyQuery, uploadID).Scan(&objectKey); err != nil {
		return fmt.Errorf("find erased upload: %w", err)
	}
	if err := p.store.DeleteAllVersions(ctx, objectKey); err != nil {
		return err
	}
	if _, err := p.repo.pool.Exec(ctx, markUploadPurgedQuery, uploadID); err != nil {
		return fmt.Errorf("record purged upload: %w", err)
	}
	return nil
}
