package home

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"maps"
	"slices"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
	"github.com/jackc/pgx/v5/pgxpool"
	"golang.org/x/sync/errgroup"
)

// The limits of the answer. The apps show no more, so nothing is hidden.
const (
	lookAheadDays   = 60
	sessionDayCount = 7
	needsYouLimit   = 3
	goodNewsLimit   = 3
	newsLimit       = 3
	// minLastSessions is how many sessions a chart needs to compare anything.
	minLastSessions = 2
	// maxParallelReads leaves connections for others: the pool has four on a
	// small server.
	maxParallelReads = 2
)

// Memberships knows the person's circles and what waits around joining them.
type Memberships interface {
	ListActiveMemberships(ctx context.Context, userID string) ([]rbac.ActiveMembership, error)
	CountStaffJoinRequests(ctx context.Context, staffID string) (map[string]int, error)
	ListPendingUserInvitations(ctx context.Context, userID string) ([]rbac.CircleInvitation, error)
	ListMyPendingJoinRequests(ctx context.Context, requesterID string) ([]rbac.JoinRequest, error)
}

// Calendar knows the planned sessions of all the person's circles.
type Calendar interface {
	Upcoming(ctx context.Context, viewerID string, now time.Time, days int) (scheduling.CalendarWindow, error)
}

// LiveSessions knows what is going on in the given circles.
type LiveSessions interface {
	ListActive(ctx context.Context, circleIDs []string) ([]sessions.ActiveSession, error)
}

// Assignments knows what students prepare.
type Assignments interface {
	ListMine(ctx context.Context, studentID string) (progress.MyAssignmentList, error)
	Readiness(ctx context.Context, callerID, circleID string) (progress.Readiness, error)
}

// StaffAccess decides which circles a person may read as staff.
type StaffAccess interface {
	ResolveStaffCircles(ctx context.Context, callerID string) (progress.StaffScope, error)
}

// Records reads recitations and grades.
type Records interface {
	StudentHome(ctx context.Context, studentID string, parts []progress.AssignmentPart) (progress.StudentHome, error)
	StaffHome(ctx context.Context, scope progress.StaffScope, zone *time.Location, sessionCircleID string) (progress.StaffHome, error)
	Recitation(ctx context.Context, scope progress.Scope, id string) (progress.Recitation, error)
}

// Excuses knows the requests that the person may read or answer.
type Excuses interface {
	ListPendingReviews(ctx context.Context, callerID string, circleIDs []string) ([]attendance.ExcuseRequest, error)
	Get(ctx context.Context, callerID, requestID string) (attendance.ExcuseRequest, error)
}

// Notices knows what the person has not read.
type Notices interface {
	ListUnread(ctx context.Context, userID string, leftOut []notifications.EventType, limit int) ([]notifications.Notice, error)
}

// Conversations knows the unread messages that the person may see.
type Conversations interface {
	ListUnreadConversations(ctx context.Context, userID string, limit int) ([]chat.UnreadConversation, error)
}

// Sources are the packages that Home reads from.
type Sources struct {
	Memberships   Memberships
	Calendar      Calendar
	LiveSessions  LiveSessions
	Assignments   Assignments
	StaffAccess   StaffAccess
	Records       Records
	Excuses       Excuses
	Notices       Notices
	Conversations Conversations
}

// Service composes Home. Each source reads on its own, so parts may differ by a
// moment; the page behind each of them is the truth.
type Service struct {
	from Sources
	now  func() time.Time
}

// NewService constructs the Home service.
func NewService(from Sources) *Service { return &Service{from: from, now: time.Now} }

// circleSet holds the names of some of the person's circles by ID.
type circleSet map[string]string

// facts is what the first round of reads found.
type facts struct {
	now               time.Time
	learning, staffed circleSet
	window            scheduling.CalendarWindow
	live              []sessions.ActiveSession
	assignments       []progress.MyAssignment
	joinRequests      map[string]int
	reviews           []attendance.ExcuseRequest
	notices           []notifications.Notice
	conversations     []chat.UnreadConversation
}

// Get returns the Home of the authenticated user. One failed source fails all of
// it: a Home without some parts would read as "nothing is waiting". A role that
// ends during the reads makes one refuse, and then the second try finds it gone.
func (s *Service) Get(ctx context.Context, userID string) (Home, error) {
	home, err := s.compose(ctx, userID)
	if errors.Is(err, progress.ErrForbidden) {
		return s.compose(ctx, userID)
	}
	return home, err
}

func (s *Service) compose(ctx context.Context, userID string) (Home, error) {
	memberships, err := s.from.Memberships.ListActiveMemberships(ctx, userID)
	if err != nil {
		return Home{}, fmt.Errorf("home memberships: %w", err)
	}
	f, err := s.readFacts(ctx, userID, memberships)
	if err != nil {
		return Home{}, err
	}
	home := Home{GeneratedAt: f.now.UTC()}
	group, ctx := errgroup.WithContext(ctx)
	group.SetLimit(maxParallelReads)
	if len(f.learning) > 0 {
		group.Go(func() (err error) { home.Learning, err = s.learning(ctx, userID, f); return err })
	}
	if len(f.staffed) > 0 {
		group.Go(func() (err error) { home.Circles, err = s.circles(ctx, userID, f); return err })
	}
	if len(memberships) == 0 {
		group.Go(func() (err error) { home.Start, err = s.start(ctx, userID); return err })
	}
	group.Go(func() (err error) { home.News, err = s.news(ctx, userID, f); return err })
	if err := group.Wait(); err != nil {
		return Home{}, err
	}
	return home, nil
}

// readFacts reads what does not depend on other answers.
func (s *Service) readFacts(ctx context.Context, userID string, memberships []rbac.ActiveMembership) (facts, error) {
	f := facts{now: s.now(), learning: circleSet{}, staffed: circleSet{}}
	circleIDs := make([]string, len(memberships))
	for i, membership := range memberships {
		circleIDs[i] = membership.CircleID
		side := f.staffed
		if membership.Role == rbac.RoleStudent {
			side = f.learning
		}
		side[membership.CircleID] = membership.CircleName
	}
	group, ctx := errgroup.WithContext(ctx)
	group.SetLimit(maxParallelReads)
	read := func(name string, wanted bool, query func() error) {
		if !wanted {
			return
		}
		group.Go(func() error {
			if err := query(); err != nil {
				return fmt.Errorf("home %s: %w", name, err)
			}
			return nil
		})
	}
	read("calendar", len(memberships) > 0, func() (err error) {
		f.window, err = s.from.Calendar.Upcoming(ctx, userID, f.now, lookAheadDays)
		slices.SortStableFunc(f.window.Items, func(a, b scheduling.CalendarItem) int {
			return cmp.Or(a.StartsAt.Compare(b.StartsAt), cmp.Compare(a.CircleName, b.CircleName))
		})
		return err
	})
	read("live sessions", len(memberships) > 0, func() (err error) {
		f.live, err = s.from.LiveSessions.ListActive(ctx, circleIDs)
		return err
	})
	read("assignments", len(f.learning) > 0, func() error {
		list, err := s.from.Assignments.ListMine(ctx, userID)
		f.assignments = list.Data
		return err
	})
	read("join requests", len(f.staffed) > 0, func() (err error) {
		f.joinRequests, err = s.from.Memberships.CountStaffJoinRequests(ctx, userID)
		return err
	})
	read("excuses", len(f.staffed) > 0, func() (err error) {
		f.reviews, err = s.from.Excuses.ListPendingReviews(ctx, userID, slices.Collect(maps.Keys(f.staffed)))
		return err
	})
	read("notices", true, func() (err error) {
		f.notices, err = s.from.Notices.ListUnread(ctx, userID, leftOutOfNews(len(f.staffed) > 0), newsLimit)
		return err
	})
	read("conversations", true, func() (err error) {
		f.conversations, err = s.from.Conversations.ListUnreadConversations(ctx, userID, newsLimit)
		return err
	})
	if err := group.Wait(); err != nil {
		return facts{}, err
	}
	return f, nil
}

func (s *Service) start(ctx context.Context, userID string) (*Start, error) {
	invitations, err := s.from.Memberships.ListPendingUserInvitations(ctx, userID)
	if err != nil {
		return nil, fmt.Errorf("home invitations: %w", err)
	}
	requests, err := s.from.Memberships.ListMyPendingJoinRequests(ctx, userID)
	if err != nil {
		return nil, fmt.Errorf("home own join requests: %w", err)
	}
	records, err := s.from.Records.StudentHome(ctx, userID, nil)
	if err != nil {
		return nil, fmt.Errorf("home journey: %w", err)
	}
	return &Start{Invitations: len(invitations), JoinRequests: len(requests), Journey: records.Journey}, nil
}

// NewSources reads everything from one PostgreSQL pool.
func NewSources(pool *pgxpool.Pool) Sources {
	return Sources{
		Memberships:   rbac.NewRepository(pool),
		Calendar:      scheduling.NewCalendarService(scheduling.NewScheduleRepository(pool)),
		LiveSessions:  sessions.NewSessionRepository(pool),
		Assignments:   progress.NewAssignments(pool),
		StaffAccess:   progress.NewResolver(pool),
		Records:       progress.NewReader(pool),
		Excuses:       attendance.NewExcuseRepository(pool),
		Notices:       notifications.NewRepository(pool),
		Conversations: chat.NewRepository(pool),
	}
}
