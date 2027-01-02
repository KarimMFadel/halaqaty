package home

import (
	"cmp"
	"context"
	"fmt"
	"maps"
	"slices"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
)

func (s *Service) circles(ctx context.Context, userID string, f facts) (*Circles, error) {
	side := &Circles{
		Session:     nextSession(f, f.staffed),
		SessionDays: sessionDays(f, f.staffed),
		Waiting: Waiting{
			JoinRequests: countJoinRequests(f.joinRequests, f.staffed),
			Excuses:      countExcuses(f.reviews, f.staffed),
		},
	}
	sessionCircleID := ""
	if side.Session != nil {
		sessionCircleID = side.Session.CircleID
		readiness, err := s.from.Assignments.Readiness(ctx, userID, sessionCircleID)
		if err != nil {
			return nil, fmt.Errorf("home readiness: %w", err)
		}
		if readiness.StudentCount > 0 {
			side.Readiness = &readiness
		}
	}
	scope, err := s.from.StaffAccess.ResolveStaffCircles(ctx, userID)
	if err != nil {
		return nil, fmt.Errorf("home staff access: %w", err)
	}
	records, err := s.from.Records.StaffHome(ctx, scope, f.window.Zone, sessionCircleID)
	if err != nil {
		return nil, fmt.Errorf("home circles: %w", err)
	}
	names := circleSet{}
	for _, circle := range scope.Circles() {
		names[circle.ID] = circle.Name
		side.CanAssess = side.CanAssess || circle.IsTeacher
	}
	side.Waiting.Assessments = listAssessments(records.Complete, names)
	side.NeedsYou = listNeedsYou(records.Quiet, names, f)
	side.GoodNews = findGoodNews(records.Complete)
	side.LastSessions = nameLastSessions(records.LastSessions, names)
	side.SurahToWatch = nameSurahToWatch(records.SurahToWatch, names)
	return side, nil
}

func nameLastSessions(last progress.CircleSessions, names circleSet) *LastSessions {
	if len(last.Sessions) < minLastSessions {
		return nil
	}
	return &LastSessions{CircleID: last.CircleID, CircleName: names[last.CircleID], Sessions: last.Sessions}
}

func nameSurahToWatch(weak *progress.WeakSurah, names circleSet) *SurahToWatch {
	if weak == nil {
		return nil
	}
	return &SurahToWatch{
		CircleID: weak.CircleID, CircleName: names[weak.CircleID],
		SurahID: weak.SurahID, WeakGradeCount: weak.WeakGradeCount, StudentCount: weak.StudentCount,
	}
}

func countJoinRequests(counts map[string]int, circles circleSet) []CircleCount {
	waiting := []CircleCount{}
	for circleID, count := range counts {
		if name, ok := circles[circleID]; ok {
			waiting = append(waiting, CircleCount{CircleID: circleID, CircleName: name, Count: count})
		}
	}
	return sortCounts(waiting)
}

func countExcuses(reviews []attendance.ExcuseRequest, circles circleSet) []CircleCount {
	byCircle := map[string]CircleCount{}
	for _, request := range reviews {
		name, ok := circles[request.CircleID]
		if !ok {
			continue
		}
		waiting := CircleCount{CircleID: request.CircleID, CircleName: name, Count: byCircle[request.CircleID].Count + 1}
		if waiting.Count == 1 {
			waiting.RequestID = &request.ID
		}
		byCircle[request.CircleID] = waiting
	}
	waiting := slices.Collect(maps.Values(byCircle))
	if waiting == nil {
		waiting = []CircleCount{}
	}
	return sortCounts(waiting)
}

func sortCounts(counts []CircleCount) []CircleCount {
	slices.SortFunc(counts, func(a, b CircleCount) int {
		return cmp.Or(cmp.Compare(a.CircleName, b.CircleName), cmp.Compare(a.CircleID, b.CircleID))
	})
	return counts
}

func listAssessments(complete []progress.CompleteSurah, names circleSet) []Assessment {
	waiting := []Assessment{}
	for _, surah := range complete {
		if surah.WaitsForDecision {
			waiting = append(waiting, Assessment{CircleID: surah.CircleID, CircleName: names[surah.CircleID], Student: surah.HomeStudent, SurahID: surah.SurahID})
		}
	}
	return waiting
}

// listNeedsYou shows a student of two circles once, for the longer time.
func listNeedsYou(quiet []progress.QuietStudent, names circleSet, f facts) []NeedsYou {
	shown, seen := []NeedsYou{}, map[string]bool{}
	for _, student := range quiet {
		if len(shown) == needsYouLimit {
			break
		}
		if seen[student.ID] {
			continue
		}
		seen[student.ID] = true
		shown = append(shown, NeedsYou{
			CircleID: student.CircleID, CircleName: names[student.CircleID], Student: student.HomeStudent,
			DaysSince: progress.DaysSince(student.Since, f.now, f.window.Zone), HasRecited: student.HasRecited,
		})
	}
	return shown
}

// findGoodNews names each student once, with their latest completed Surah.
func findGoodNews(complete []progress.CompleteSurah) *GoodNews {
	news, seen := GoodNews{}, map[string]bool{}
	for _, surah := range complete {
		if !surah.IsGoodNews || seen[surah.ID] {
			continue
		}
		seen[surah.ID] = true
		if len(news.Students) < goodNewsLimit {
			news.Students = append(news.Students, Completion{CircleID: surah.CircleID, Student: surah.HomeStudent, SurahID: surah.SurahID})
		}
	}
	if len(seen) == 0 {
		return nil
	}
	news.StudentCount = len(seen)
	return &news
}
