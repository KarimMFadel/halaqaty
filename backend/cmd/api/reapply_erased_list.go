package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"os"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

// reapplyErasedListCommand is restore step 4 (DEPLOYMENT.md section 8): the
// API binary run with this argument reads the joined erased lists on stdin,
// re-applies them and exits. It needs only DATABASE_URL.
const reapplyErasedListCommand = "reapply-erased-list"

const reapplyErasedListTimeout = 10 * time.Minute

type erasedListReapplier interface {
	ReapplyErasedList(ctx context.Context, lists auth.ErasedLists) (auth.ErasedListRestore, error)
}

// runReapplyErasedList connects, runs the step and returns the exit code.
func runReapplyErasedList(logger *slog.Logger) int {
	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		logger.Error("DATABASE_URL is required")
		return 1
	}
	ctx, cancel := context.WithTimeout(context.Background(), reapplyErasedListTimeout)
	defer cancel()
	pool, err := pgxpool.New(ctx, dbURL)
	if err != nil {
		logger.Error("failed to connect to database", "error", err)
		return 1
	}
	defer pool.Close()
	repo := auth.NewSessionRepository(pool)
	repo.EnableStaffClosure(notifications.ProjectAccountClosureNotice)
	repo.EnableCircleTakeoverNotices(notifications.ProjectCircleTakeoverAvailable)
	if err := reapplyErasedList(ctx, repo, os.Stdin, logging.NewAuditLogger(logger), os.Stdout); err != nil {
		logger.Error("re-applying the erased list failed; nothing was changed", "error", err)
		return 1
	}
	return 0
}

// reapplyErasedList parses the lists, re-applies them in one transaction, then
// audits each archived circle and prints counts only.
func reapplyErasedList(ctx context.Context, repo erasedListReapplier, in io.Reader, audit auth.AuditLogger, out io.Writer) error {
	lists, err := auth.ParseErasedLists(in)
	if err != nil {
		return err
	}
	if len(lists.Entries) == 0 && len(lists.Cancelled) == 0 {
		return errors.New("the erased list is empty: check the file names")
	}
	result, err := repo.ReapplyErasedList(ctx, lists)
	if err != nil {
		return err
	}
	for _, circle := range result.ArchivedCircles {
		audit.Log(ctx, logging.CircleArchiveEvent(circle.OwnerID.String(), circle.CircleID.String()))
	}
	_, err = fmt.Fprintf(out, "listed=%d reapplied=%d cancelled=%d reopened=%d archived_circles=%d\n",
		len(lists.Entries), result.Reapplied, len(lists.Cancelled), result.Reopened, len(result.ArchivedCircles))
	return err
}
