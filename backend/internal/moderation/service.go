package moderation

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/url"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/pgtx"
)

const (
	mediaURLTTL     = 15 * time.Minute
	closureAttempts = 3
)

// AccountCloser closes and opens accounts. The auth package owns the rules.
type AccountCloser interface {
	CloseByStaffInTx(ctx context.Context, tx pgx.Tx, userID string) ([]uuid.UUID, error)
	ReopenByStaffInTx(ctx context.Context, tx pgx.Tx, userID string, circles []uuid.UUID) ([]uuid.UUID, error)
}

// MessageRemover deletes a reported message in the deciding transaction.
type MessageRemover interface {
	RemoveForStaffInTx(ctx context.Context, tx pgx.Tx, staffID, messageID uuid.UUID) error
}

// MediaLinker signs a short link to a reported file.
type MediaLinker interface {
	PresignGet(ctx context.Context, objectKey string, ttl time.Duration) (*url.URL, error)
}

// SessionEnder ends the live session of a circle that a closure archived.
type SessionEnder interface {
	EndCircleSession(ctx context.Context, circleID string) error
}

// Notice writes one notification in the deciding transaction. subjectID is the
// account action or the circle it is about.
type Notice func(ctx context.Context, tx pgx.Tx, recipientID, subjectID uuid.UUID, now time.Time) error

// Config holds what Service needs from other features. Media and Sessions are
// nil when chat storage or live sessions are not configured.
type Config struct {
	Pool           *pgxpool.Pool
	Accounts       AccountCloser
	Messages       MessageRemover
	Media          MediaLinker
	Sessions       SessionEnder
	WarningNotice  Notice
	ReopenedNotice Notice
	// WrapTx enables the notification signals sent after a commit.
	WrapTx func(pgx.Tx) pgx.Tx
	Audit  *logging.AuditLogger
	Logger *slog.Logger
}

// Service holds the review rules.
type Service struct{ Config }

// NewService constructs the review service.
func NewService(cfg Config) *Service {
	if cfg.Logger == nil {
		cfg.Logger = slog.Default()
	}
	if cfg.Audit == nil {
		cfg.Audit = logging.NewAuditLogger(cfg.Logger)
	}
	return &Service{Config: cfg}
}

// IsStaff tells whether the person is app staff now.
func (s *Service) IsStaff(ctx context.Context, userID uuid.UUID) (bool, error) {
	var staff bool
	if err := s.Pool.QueryRow(ctx, isStaffQuery, userID).Scan(&staff); err != nil {
		return false, fmt.Errorf("check app staff: %w", err)
	}
	return staff, nil
}

// ListReports pages the open reports, oldest first, or the reviewed ones,
// newest first.
func (s *Service) ListReports(ctx context.Context, staffID uuid.UUID, reviewed bool, after *cursor, limit int) (ReportPage, error) {
	query := listOpenReportsQuery
	if reviewed {
		query = listReviewedReportsQuery
	}
	var afterAt, afterID any
	if after != nil {
		afterAt, afterID = after.at, after.id
	}
	rows, err := s.Pool.Query(ctx, query, staffID, afterAt, afterID, limit+1)
	if err != nil {
		return ReportPage{}, fmt.Errorf("list reports: %w", err)
	}
	var positions []time.Time
	reports, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (ReportSummary, error) {
		var report ReportSummary
		var position time.Time
		var aboutMessage bool
		err := row.Scan(&report.ID, &position, &report.CreatedAt, &report.Reason, &aboutMessage,
			&report.Reported.UserID, &report.Reported.DisplayName, &report.ReporterRole, &report.Outcome)
		report.CreatedAt, report.Target = report.CreatedAt.UTC(), targetName(aboutMessage)
		positions = append(positions, position)
		return report, err
	})
	if err != nil {
		return ReportPage{}, fmt.Errorf("read reports: %w", err)
	}
	page := ReportPage{Data: reports}
	if len(reports) > limit {
		next := cursor{at: positions[limit-1], id: reports[limit-1].ID}.String()
		page.Data, page.NextCursor = reports[:limit], &next
	}
	return page, nil
}

func targetName(aboutMessage bool) string {
	if aboutMessage {
		return "message"
	}
	return "person"
}

// OpenReport reads one report for app staff and records who read it.
func (s *Service) OpenReport(ctx context.Context, staffID, reportID uuid.UUID) (Report, error) {
	report, err := s.readReport(ctx, staffID, reportID)
	if err != nil {
		return Report{}, err
	}
	s.Audit.Log(ctx, logging.ReportReadEvent(staffID.String(), reportID.String()))
	return report, nil
}

func (s *Service) readReport(ctx context.Context, staffID, reportID uuid.UUID) (Report, error) {
	var report Report
	var reporterID, messageID *uuid.UUID
	var reporterName, messageType, content, fileName, mimeType *string
	var sentAt *time.Time
	var deleted bool
	err := s.Pool.QueryRow(ctx, getReportQuery, reportID, staffID).Scan(
		&report.ID, &report.CreatedAt, &report.Reason, &report.Note, &report.Outcome, &report.ReviewedAt, &report.ReporterRole,
		&reporterID, &reporterName, &report.Reported.UserID, &report.Reported.DisplayName,
		&messageID, &messageType, &content, &sentAt, &deleted,
		&report.objectKey, &fileName, &mimeType,
		&report.OtherReports, &report.OwnedCircles, &report.CanWarn, &report.CanCloseForRepeat)
	if errors.Is(err, pgx.ErrNoRows) {
		return Report{}, ErrNotFound
	}
	if err != nil {
		return Report{}, fmt.Errorf("read report: %w", err)
	}
	report.CreatedAt, report.Target = report.CreatedAt.UTC(), targetName(messageID != nil)
	report.CanCloseForRepeat = report.CanCloseForRepeat && report.CanWarn
	if reporterID != nil {
		report.Reporter = &Person{UserID: *reporterID, DisplayName: reporterName}
	}
	if messageID != nil {
		report.Message = &ReportedMessage{ID: *messageID, Type: *messageType, Content: content, SentAt: sentAt.UTC(), Deleted: deleted,
			MediaURL: s.mediaLink(ctx, report.objectKey, deleted), FileName: fileName, MIMEType: mimeType}
	}
	rows, err := s.Pool.Query(ctx, listHistoryQuery, report.Reported.UserID, reportID)
	if err != nil {
		return Report{}, fmt.Errorf("list earlier decisions: %w", err)
	}
	report.History, err = pgx.CollectRows(rows, pgx.RowToStructByPos[PastAction])
	if err != nil {
		return Report{}, fmt.Errorf("read earlier decisions: %w", err)
	}
	return report, nil
}

// mediaLink returns nil when there is no file to show. A storage failure hides
// the file but not the report.
func (s *Service) mediaLink(ctx context.Context, objectKey *string, deleted bool) *string {
	if objectKey == nil || deleted || s.Media == nil {
		return nil
	}
	signed, err := s.Media.PresignGet(ctx, *objectKey, mediaURLTTL)
	if err != nil {
		s.Logger.WarnContext(ctx, "reported file link failed", "error", logging.SafeError(err))
		return nil
	}
	link := signed.String()
	return &link
}

// validate trims the explanation and checks the decision.
func (d *Decision) validate() error {
	if d.Decision == decisionDismiss || d.Decision == decisionRemove {
		if d.Reason != "" || d.Explanation != "" || d.RemoveMessage {
			return ErrInvalidDecision
		}
		return nil
	}
	if (d.Decision != decisionWarn && d.Decision != decisionClose) || !isReason(d.Reason) {
		return ErrInvalidDecision
	}
	var ok bool
	if d.Explanation, ok = cleanText(d.Explanation, explanationMinLength); !ok {
		return ErrInvalidDecision
	}
	return nil
}

func cleanText(text string, minLength int) (string, bool) {
	text = strings.TrimSpace(text)
	length := utf8.RuneCountInString(text)
	return text, utf8.ValidString(text) && !strings.ContainsRune(text, 0) && length >= minLength && length <= textMaxLength
}

// outcome is what one committed decision did.
type outcome struct {
	action   string
	userID   uuid.UUID
	archived []uuid.UUID
	// messages are the reported messages to remove at the end.
	messages []uuid.UUID
}

// Decide records the one decision on a report and carries it out in one
// transaction. Live sessions of archived circles end after the commit.
func (s *Service) Decide(ctx context.Context, staffID, reportID uuid.UUID, decision Decision) (Report, error) {
	if err := decision.validate(); err != nil {
		return Report{}, err
	}
	var done outcome
	err := auth.ErrOwnedCirclesChanged
	for attempt := 0; attempt < closureAttempts && errors.Is(err, auth.ErrOwnedCirclesChanged); attempt++ {
		done, err = pgtx.RetryDeadlock(func() (outcome, error) {
			return inTx(ctx, s, func(tx pgx.Tx) (outcome, error) { return s.decideInTx(ctx, tx, staffID, reportID, decision) })
		})
	}
	if err != nil {
		return Report{}, fmt.Errorf("decide report: %w", err)
	}
	s.Audit.Log(ctx, logging.StaffDecisionEvent(done.action, staffID.String(), done.userID.String(), "report_id", reportID.String()))
	s.endLiveSessions(ctx, staffID, done)
	return s.readReport(ctx, staffID, reportID)
}

// inTx runs one decision in a transaction whose notices are signalled after the
// commit.
func inTx[T any](ctx context.Context, s *Service, decide func(pgx.Tx) (T, error)) (T, error) {
	var none T
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		return none, fmt.Errorf("begin decision: %w", err)
	}
	if s.WrapTx != nil {
		tx = s.WrapTx(tx)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	result, err := decide(tx)
	if err != nil {
		return none, err
	}
	if err := tx.Commit(ctx); err != nil {
		return none, fmt.Errorf("commit decision: %w", err)
	}
	return result, nil
}

func (s *Service) decideInTx(ctx context.Context, tx pgx.Tx, staffID, reportID uuid.UUID, decision Decision) (outcome, error) {
	var userID uuid.UUID
	var messageID *uuid.UUID
	var reviewed bool
	if _, err := tx.Exec(ctx, lockReportedPersonQuery, reportID, staffID); err != nil {
		return outcome{}, fmt.Errorf("lock reported person: %w", err)
	}
	err := tx.QueryRow(ctx, lockReportQuery, reportID, staffID).Scan(&userID, &messageID, &reviewed)
	if errors.Is(err, pgx.ErrNoRows) {
		return outcome{}, ErrNotFound
	}
	if err != nil {
		return outcome{}, fmt.Errorf("lock report: %w", err)
	}
	// A decided report can still lose its message; the decision stays.
	if reviewed && decision.Decision != decisionRemove {
		return outcome{}, ErrReportReviewed
	}
	done := outcome{userID: userID}
	var reportOutcome string
	switch decision.Decision {
	case decisionWarn:
		done.action, reportOutcome = logging.ActionAccountWarn, "warned"
		err = s.warn(ctx, tx, staffID, reportID, userID, decision)
	case decisionClose:
		done.action, reportOutcome = logging.ActionAccountCloseByStaff, "closed"
		done.archived, done.messages, err = s.closeAccount(ctx, tx, staffID, reportID, userID, decision)
	case decisionRemove:
		done.action, reportOutcome = logging.ActionReportRemoveMessage, "removed"
		if messageID == nil {
			err = ErrInvalidDecision
		}
	default:
		done.action, reportOutcome = logging.ActionReportDismiss, "dismissed"
	}
	if err != nil {
		return outcome{}, err
	}
	if !reviewed {
		if _, err := tx.Exec(ctx, reviewReportQuery, reportID, reportOutcome, staffID); err != nil {
			return outcome{}, fmt.Errorf("mark report reviewed: %w", err)
		}
	}
	if !decision.RemoveMessage && decision.Decision != decisionRemove {
		return done, nil
	}
	if messageID != nil {
		done.messages = append(done.messages, *messageID)
	}
	for _, id := range done.messages {
		if err := s.Messages.RemoveForStaffInTx(ctx, tx, staffID, id); err != nil {
			return outcome{}, fmt.Errorf("remove reported message: %w", err)
		}
	}
	return done, nil
}

func (s *Service) warn(ctx context.Context, tx pgx.Tx, staffID, reportID, userID uuid.UUID, decision Decision) error {
	var staff, closed bool
	if err := tx.QueryRow(ctx, lockWarnedPersonQuery, userID).Scan(&staff, &closed); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrNotFound
		}
		return fmt.Errorf("lock person to warn: %w", err)
	}
	if staff {
		return auth.ErrStaffAccount
	}
	if closed {
		return auth.ErrAlreadyClosedByStaff
	}
	var actionID uuid.UUID
	if err := tx.QueryRow(ctx, insertWarningQuery, userID, reportID, decision.Reason, decision.Explanation, staffID).Scan(&actionID); err != nil {
		return fmt.Errorf("store warning: %w", err)
	}
	return s.WarningNotice(ctx, tx, userID, actionID, time.Now().UTC())
}

// closeAccount closes first and then checks the rule, because the rule needs
// the person's lock and a refusal rolls everything back. It also reviews the
// other open reports about the person and returns their messages.
func (s *Service) closeAccount(ctx context.Context, tx pgx.Tx, staffID, reportID, userID uuid.UUID, decision Decision) (circles, messages []uuid.UUID, err error) {
	circles, err = s.Accounts.CloseByStaffInTx(ctx, tx, userID.String())
	if err != nil {
		return nil, nil, err
	}
	if !isSerious(decision.Reason) {
		var repeated bool
		if err := tx.QueryRow(ctx, repeatedAfterWarningQuery, reportID).Scan(&repeated); err != nil {
			return nil, nil, fmt.Errorf("check earlier warning: %w", err)
		}
		if !repeated {
			return nil, nil, ErrClosureNeedsWarning
		}
	}
	if circles == nil {
		circles = []uuid.UUID{}
	}
	var actionID uuid.UUID
	if err := tx.QueryRow(ctx, insertClosureQuery, userID, reportID, decision.Reason, decision.Explanation, staffID, circles).Scan(&actionID); err != nil {
		return nil, nil, fmt.Errorf("store closure: %w", err)
	}
	rows, err := tx.Query(ctx, reviewOtherReportsQuery, userID, staffID)
	if err != nil {
		return nil, nil, fmt.Errorf("review other reports: %w", err)
	}
	reported, err := pgx.CollectRows(rows, pgx.RowTo[*uuid.UUID])
	if err != nil {
		return nil, nil, fmt.Errorf("read other reports: %w", err)
	}
	for _, id := range reported {
		if id != nil {
			messages = append(messages, *id)
		}
	}
	return circles, messages, nil
}

// endLiveSessions is best effort: the presence sweep still removes the closed
// person within a minute.
func (s *Service) endLiveSessions(ctx context.Context, staffID uuid.UUID, done outcome) {
	ctx = context.WithoutCancel(ctx)
	for _, circleID := range done.archived {
		s.Audit.Log(ctx, logging.CircleArchiveEvent(staffID.String(), circleID.String()))
		if s.Sessions == nil {
			continue
		}
		if err := s.Sessions.EndCircleSession(ctx, circleID.String()); err != nil {
			s.Logger.ErrorContext(ctx, "live session of archived circle not ended", "circle_id", circleID, "error", logging.SafeError(err))
		}
	}
}

// Reverse undoes a warning or a closure. A closure opens the account and the
// circles it archived that the person still owns.
func (s *Service) Reverse(ctx context.Context, staffID, actionID uuid.UUID, note string) error {
	note, ok := cleanText(note, reversalMinLength)
	if !ok {
		return ErrInvalidDecision
	}
	done, err := pgtx.RetryDeadlock(func() (reversal, error) {
		return inTx(ctx, s, func(tx pgx.Tx) (reversal, error) { return s.reverseInTx(ctx, tx, staffID, actionID, note) })
	})
	if err != nil {
		return fmt.Errorf("reverse decision: %w", err)
	}
	event := logging.StaffDecisionEvent(logging.ActionAccountActionReverse, staffID.String(), done.userID.String(), "action_id", actionID.String())
	// A restore repeats a closure unless a closure was reversed (DEPLOYMENT.md 8).
	event.Metadata["kind"] = done.kind
	s.Audit.Log(ctx, event)
	return nil
}

// reversal is what a finished reversal writes in the audit log.
type reversal struct {
	userID uuid.UUID
	kind   string
}

func (s *Service) reverseInTx(ctx context.Context, tx pgx.Tx, staffID, actionID uuid.UUID, note string) (reversal, error) {
	var userID uuid.UUID
	var kind string
	var circles []uuid.UUID
	var reversed bool
	err := tx.QueryRow(ctx, lockActionQuery, actionID, staffID).Scan(&userID, &kind, &circles, &reversed)
	if errors.Is(err, pgx.ErrNoRows) {
		return reversal{}, ErrNotFound
	}
	if err != nil {
		return reversal{}, fmt.Errorf("lock decision: %w", err)
	}
	if reversed {
		return reversal{}, ErrNotReversible
	}
	if kind == kindClosure {
		reopened, err := s.Accounts.ReopenByStaffInTx(ctx, tx, userID.String(), circles)
		if errors.Is(err, auth.ErrNotClosedByStaff) || errors.Is(err, auth.ErrAccountDeleted) {
			return reversal{}, ErrNotReversible
		}
		if err != nil {
			return reversal{}, err
		}
		if err := s.tellMembers(ctx, tx, userID, reopened); err != nil {
			return reversal{}, err
		}
		if _, err := tx.Exec(ctx, reopenSweptReportsQuery, actionID); err != nil {
			return reversal{}, fmt.Errorf("reopen other reports: %w", err)
		}
	}
	if _, err := tx.Exec(ctx, reverseActionQuery, actionID, staffID, note); err != nil {
		return reversal{}, fmt.Errorf("store reversal: %w", err)
	}
	return reversal{userID: userID, kind: kind}, nil
}

func (s *Service) tellMembers(ctx context.Context, tx pgx.Tx, ownerID uuid.UUID, circles []uuid.UUID) error {
	rows, err := tx.Query(ctx, circleMembersToTellQuery, circles, ownerID)
	if err != nil {
		return fmt.Errorf("list members of reopened circles: %w", err)
	}
	type membership struct{ CircleID, UserID uuid.UUID }
	members, err := pgx.CollectRows(rows, pgx.RowToStructByPos[membership])
	if err != nil {
		return fmt.Errorf("read members of reopened circles: %w", err)
	}
	now := time.Now().UTC()
	for _, member := range members {
		if err := s.ReopenedNotice(ctx, tx, member.UserID, member.CircleID, now); err != nil {
			return err
		}
	}
	return nil
}

// ListWarnings returns the person's own warnings that still count.
func (s *Service) ListWarnings(ctx context.Context, userID uuid.UUID) ([]Warning, error) {
	rows, err := s.Pool.Query(ctx, listWarningsQuery, userID)
	if err != nil {
		return nil, fmt.Errorf("list warnings: %w", err)
	}
	warnings, err := pgx.CollectRows(rows, pgx.RowToStructByPos[Warning])
	if err != nil {
		return nil, fmt.Errorf("read warnings: %w", err)
	}
	return warnings, nil
}

// AcknowledgeWarning records when the person confirmed reading their warning.
func (s *Service) AcknowledgeWarning(ctx context.Context, userID, warningID uuid.UUID) error {
	tag, err := s.Pool.Exec(ctx, acknowledgeWarningQuery, warningID, userID)
	if err != nil {
		return fmt.Errorf("acknowledge warning: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return nil
}
