package chat

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

// ReportReason is the closed list a reporter picks from (ADR-042).
type ReportReason string

const (
	ReportReasonSpam          ReportReason = "spam"
	ReportReasonHarassment    ReportReason = "harassment"
	ReportReasonInappropriate ReportReason = "inappropriate"
	ReportReasonOther         ReportReason = "other"
)

// MaxReportNoteLength bounds the optional note, in characters.
const MaxReportNoteLength = 300

var (
	// ErrSafetyTargetNotFound answers alike for a missing person or message,
	// one the caller cannot see, and the caller themself, so neither route
	// tells whether someone exists.
	ErrSafetyTargetNotFound = errors.New("chat: report or block target not found")
	// ErrInvalidReport rejects an unknown reason or a note that is too long.
	ErrInvalidReport = errors.New("chat: invalid report")
)

// BlockedPerson is one entry of the caller's block list. DisplayName is nil
// for a person erased without a kept name.
type BlockedPerson struct {
	UserID      uuid.UUID
	DisplayName *string
	BlockedAt   time.Time
}

// SafetyService stores reports for staff review and keeps the caller's
// blocks. What a block hides is applied by the chat queries themselves.
type SafetyService struct {
	repo        *Repository
	audit       *logging.AuditLogger
	staffNotice StaffReportNotice
	wrapTx      func(pgx.Tx) pgx.Tx
}

// StaffReportNotice writes the notice of a new report for one app staff member,
// in the reporting transaction.
type StaffReportNotice func(ctx context.Context, tx pgx.Tx, staffID, reportID uuid.UUID, now time.Time) error

// SetStaffNotice tells app staff of each new report (F-022). wrapTx enables the
// signals sent after the commit.
func (s *SafetyService) SetStaffNotice(notice StaffReportNotice, wrapTx func(pgx.Tx) pgx.Tx) {
	s.staffNotice, s.wrapTx = notice, wrapTx
}

// NewSafetyService constructs the report and block service.
func NewSafetyService(repo *Repository, audit *logging.AuditLogger) *SafetyService {
	return &SafetyService{repo: repo, audit: audit}
}

// ReportMessage stores one report about a message the reporter can see. A
// repeated report of the same message succeeds and stores nothing new.
func (s *SafetyService) ReportMessage(ctx context.Context, reporterID, messageID uuid.UUID, reason ReportReason, note string) error {
	cleanNote, err := validateReport(reason, note)
	if err != nil {
		return err
	}
	stored, err := s.insertOnce(ctx, insertMessageReportQuery, messageReportExistsQuery, reporterID, messageID, reason, cleanNote)
	if err != nil {
		return fmt.Errorf("report chat message: %w", err)
	}
	s.logReport(ctx, reporterID, stored, "message")
	return nil
}

// ReportPerson stores one open report about a person the reporter shares a
// circle with. A repeated report while one is open succeeds and stores
// nothing new.
func (s *SafetyService) ReportPerson(ctx context.Context, reporterID, personID uuid.UUID, reason ReportReason, note string) error {
	cleanNote, err := validateReport(reason, note)
	if err != nil {
		return err
	}
	stored, err := s.insertOnce(ctx, insertPersonReportQuery, openPersonReportExistsQuery, reporterID, personID, reason, cleanNote)
	if err != nil {
		return fmt.Errorf("report person: %w", err)
	}
	s.logReport(ctx, reporterID, stored, "person")
	return nil
}

// insertOnce runs an idempotent report insert. It returns the new report ID,
// or uuid.Nil when the same report was already stored.
func (s *SafetyService) insertOnce(ctx context.Context, insert, exists string, reporterID, targetID uuid.UUID, reason ReportReason, note *string) (uuid.UUID, error) {
	id, err := s.insertAndNotify(ctx, insert, reporterID, targetID, reason, note)
	if err == nil {
		return id, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return uuid.Nil, err
	}
	var found bool
	if err := s.repo.pool.QueryRow(ctx, exists, reporterID, targetID).Scan(&found); err != nil {
		return uuid.Nil, err
	}
	if !found {
		return uuid.Nil, ErrSafetyTargetNotFound
	}
	return uuid.Nil, nil
}

// insertAndNotify stores the report and tells app staff in one transaction. It
// returns pgx.ErrNoRows when nothing was stored.
func (s *SafetyService) insertAndNotify(ctx context.Context, insert string, reporterID, targetID uuid.UUID, reason ReportReason, note *string) (uuid.UUID, error) {
	tx, err := s.repo.pool.Begin(ctx)
	if err != nil {
		return uuid.Nil, fmt.Errorf("begin report: %w", err)
	}
	if s.wrapTx != nil {
		tx = s.wrapTx(tx)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	var id, reported uuid.UUID
	if err := tx.QueryRow(ctx, insert, reporterID, targetID, string(reason), note).Scan(&id, &reported); err != nil {
		return uuid.Nil, err
	}
	if s.staffNotice != nil {
		rows, err := tx.Query(ctx, staffToNotifyQuery, reported)
		if err != nil {
			return uuid.Nil, fmt.Errorf("list app staff: %w", err)
		}
		staff, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
		if err != nil {
			return uuid.Nil, fmt.Errorf("read app staff: %w", err)
		}
		now := time.Now().UTC()
		for _, member := range staff {
			if err := s.staffNotice(ctx, tx, member, id, now); err != nil {
				return uuid.Nil, fmt.Errorf("notify app staff: %w", err)
			}
		}
	}
	if err := tx.Commit(ctx); err != nil {
		return uuid.Nil, fmt.Errorf("commit report: %w", err)
	}
	return id, nil
}

// logReport tells staff a report is waiting; the record holds IDs only.
func (s *SafetyService) logReport(ctx context.Context, reporterID, reportID uuid.UUID, target string) {
	if s.audit == nil || reportID == uuid.Nil {
		return
	}
	s.audit.LogChat(ctx, logging.ChatReportAuditEvent(reporterID.String(), reportID.String(), target))
}

// Block stops the caller seeing the person's group messages and stops direct
// messages between them both ways. The person must share a circle with the
// caller; repeating an existing block succeeds.
func (s *SafetyService) Block(ctx context.Context, blockerID, blockedID uuid.UUID) error {
	var created time.Time
	err := s.repo.pool.QueryRow(ctx, insertBlockQuery, blockerID, blockedID).Scan(&created)
	if errors.Is(err, pgx.ErrNoRows) {
		blocked, checkErr := s.repo.IsBlocked(ctx, blockerID, blockedID)
		if checkErr != nil {
			return fmt.Errorf("block person: %w", checkErr)
		}
		if !blocked {
			return ErrSafetyTargetNotFound
		}
		return nil
	}
	if err != nil {
		return fmt.Errorf("block person: %w", err)
	}
	if s.audit != nil {
		s.audit.LogChat(ctx, logging.ChatBlockAuditEvent(blockerID.String(), blockedID.String(), true))
	}
	return nil
}

// Unblock undoes a block. Unblocking someone not blocked succeeds.
func (s *SafetyService) Unblock(ctx context.Context, blockerID, blockedID uuid.UUID) error {
	tag, err := s.repo.pool.Exec(ctx, deleteBlockQuery, blockerID, blockedID)
	if err != nil {
		return fmt.Errorf("unblock person: %w", err)
	}
	if tag.RowsAffected() > 0 && s.audit != nil {
		s.audit.LogChat(ctx, logging.ChatBlockAuditEvent(blockerID.String(), blockedID.String(), false))
	}
	return nil
}

// ListBlocks returns the caller's blocks, newest first.
func (s *SafetyService) ListBlocks(ctx context.Context, blockerID uuid.UUID) ([]BlockedPerson, error) {
	rows, err := s.repo.pool.Query(ctx, listBlocksQuery, blockerID)
	if err != nil {
		return nil, fmt.Errorf("list blocks: %w", err)
	}
	blocks, err := pgx.CollectRows(rows, pgx.RowToStructByPos[BlockedPerson])
	if err != nil {
		return nil, fmt.Errorf("scan blocks: %w", err)
	}
	return blocks, nil
}

// IsBlocked reports whether blocker has blocked blocked.
func (r *Repository) IsBlocked(ctx context.Context, blockerID, blockedID uuid.UUID) (bool, error) {
	var blocked bool
	if err := r.pool.QueryRow(ctx, isBlockedQuery, blockerID, blockedID).Scan(&blocked); err != nil {
		return false, fmt.Errorf("check block: %w", err)
	}
	return blocked, nil
}

// validateReport checks the reason and returns the trimmed note, or nil when
// none was given.
func validateReport(reason ReportReason, note string) (*string, error) {
	switch reason {
	case ReportReasonSpam, ReportReasonHarassment, ReportReasonInappropriate, ReportReasonOther:
	default:
		return nil, ErrInvalidReport
	}
	trimmed := strings.TrimSpace(note)
	if !utf8.ValidString(trimmed) || strings.ContainsRune(trimmed, 0) ||
		utf8.RuneCountInString(trimmed) > MaxReportNoteLength {
		return nil, ErrInvalidReport
	}
	if trimmed == "" {
		return nil, nil
	}
	return &trimmed, nil
}
