package progress

import (
	"slices"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

// The limits of Home (F-024, Q1 and Q3).
const (
	// homeQuietDays is how many days without a recitation list a student under
	// "Who needs you", once the circle held homeQuietSessions since.
	homeQuietDays     = 14
	homeQuietSessions = 2
	// homeNewWindow is how long a completed Surah is good news.
	homeNewWindow = 7 * 24 * time.Hour
	// homeLastSessions is how many ended sessions the circle's chart shows.
	homeLastSessions = 6

	homeStepCount      = 3
	homeSteadyMinimum  = 3
	homeSteadyMaximum  = 10
	homeInsightMinimum = 2
)

// weakGrades counts from the lowest grade of gradeOrder.
const weakGrades = 2

var gradeOrder = []queue.Grade{queue.GradeRepeat, queue.GradeNeedsReview, queue.GradeAcceptable, queue.GradeGood, queue.GradeExcellent}

// Passage is one range that a student recited, with its grades oldest first.
type Passage struct {
	RecitationID string        `json:"recitation_id"`
	Range        AssignedRange `json:"range"`
	Steps        []GradeStep   `json:"steps"`
	Note         string        `json:"note,omitempty"`
}

// GradeStep is one grade of a passage.
type GradeStep struct {
	Grade       queue.Grade `json:"grade"`
	CompletedAt time.Time   `json:"completed_at"`
}

// Milestone is the Surah closest to being fully recited.
type Milestone struct {
	SurahID      int `json:"surah_id"`
	AyahCount    int `json:"ayah_count"`
	CoveredAyahs int `json:"covered_ayahs"`
}

// RevisionAges counts memorized Surahs by days since their last revision.
type RevisionAges struct {
	UpTo7   int `json:"up_to_7"`
	UpTo14  int `json:"up_to_14"`
	UpTo21  int `json:"up_to_21"`
	Under30 int `json:"under_30"`
	Stale   int `json:"stale"`
}

// gradedRecitation is one graded turn. First and Last number its Ayahs from the
// start of the Quran, so that ranges across Surahs compare like any other.
type gradedRecitation struct {
	ID          string
	Range       AssignedRange
	First, Last int
	Grade       queue.Grade
	Note        string
	CompletedAt time.Time
}

func (r gradedRecitation) rank() int { return slices.Index(gradeOrder, r.Grade) }

func (r gradedRecitation) isWeak() bool { return r.rank() < weakGrades }

func (r gradedRecitation) isRecent(now time.Time) bool {
	return now.Sub(r.CompletedAt) < recentWindow
}

// samePassage is true when the shared Ayahs are at least half of each range.
// Compare every recitation with one anchor: the relation does not chain.
func (r gradedRecitation) samePassage(other gradedRecitation) bool {
	shared := min(r.Last, other.Last) - max(r.First, other.First) + 1
	return 2*shared >= r.Last-r.First+1 && 2*shared >= other.Last-other.First+1
}

func (r gradedRecitation) contains(other gradedRecitation) bool {
	return r.First <= other.First && r.Last >= other.Last
}

func (r gradedRecitation) step() GradeStep {
	return GradeStep{Grade: r.Grade, CompletedAt: r.CompletedAt}
}

func (r gradedRecitation) passage(steps ...GradeStep) *Passage {
	return &Passage{RecitationID: r.ID, Range: r.Range, Steps: steps, Note: r.Note}
}

// recentSteps is the anchor's passage with the grades just before it. The rules
// below take recitations newest first, so those before are later in the list.
func recentSteps(anchor gradedRecitation, before []gradedRecitation) *Passage {
	steps := []GradeStep{anchor.step()}
	for _, earlier := range before {
		if len(steps) == homeStepCount {
			break
		}
		if earlier.samePassage(anchor) {
			steps = append(steps, earlier.step())
		}
	}
	slices.Reverse(steps)
	return anchor.passage(steps...)
}

func isLatestOfPassage(anchor gradedRecitation, later []gradedRecitation) bool {
	return !slices.ContainsFunc(later, anchor.samePassage)
}

// newestWeak returns the position of the newest weak grade that nothing made up
// for, or -1. A longer recitation that contains the passage makes up for it too.
func newestWeak(recitations []gradedRecitation, now time.Time) int {
	for i, anchor := range recitations {
		if !anchor.isRecent(now) {
			break
		}
		madeUp := func(later gradedRecitation) bool {
			return !later.isWeak() && (later.samePassage(anchor) || later.contains(anchor))
		}
		if anchor.isWeak() && !slices.ContainsFunc(recitations[:i], madeUp) {
			return i
		}
	}
	return -1
}

func findWeakGrade(recitations []gradedRecitation, now time.Time) *Passage {
	i := newestWeak(recitations, now)
	if i < 0 {
		return nil
	}
	return recentSteps(recitations[i], recitations[i+1:])
}

func findImprovement(recitations []gradedRecitation, now time.Time) *Passage {
	for i, anchor := range recitations {
		if !anchor.isRecent(now) {
			break
		}
		if anchor.isWeak() || !isLatestOfPassage(anchor, recitations[:i]) {
			continue
		}
		before := recitations[i+1:]
		previous := slices.IndexFunc(before, anchor.samePassage)
		if previous >= 0 && anchor.rank() > before[previous].rank() {
			return recentSteps(anchor, before)
		}
	}
	return nil
}

// findProof answers a weak grade with another passage that was weak once and is
// good or excellent now. Without a weak grade there is nothing to answer.
func findProof(recitations []gradedRecitation, now time.Time) *Passage {
	weak := newestWeak(recitations, now)
	if weak < 0 {
		return nil
	}
	for i, anchor := range recitations {
		if anchor.rank() < slices.Index(gradeOrder, queue.GradeGood) || anchor.samePassage(recitations[weak]) || !isLatestOfPassage(anchor, recitations[:i]) {
			continue
		}
		for _, earlier := range recitations[i+1:] {
			if earlier.isWeak() && earlier.samePassage(anchor) {
				return anchor.passage(earlier.step(), anchor.step())
			}
		}
	}
	return nil
}

// findMilestone leaves out the Surah that the open assignment completes, which
// the session block already names.
func findMilestone(surahs []SurahProgress, completes int) *Milestone {
	var best *SurahProgress
	for i := range surahs {
		surah := &surahs[i]
		if surah.CoveredAyahs == 0 || surah.CoveredAyahs >= surah.AyahCount || surah.Status == StatusMemorized || surah.SurahID == completes {
			continue
		}
		if best == nil || isNearerMilestone(surah, best) {
			best = surah
		}
	}
	if best == nil {
		return nil
	}
	return &Milestone{SurahID: best.SurahID, AyahCount: best.AyahCount, CoveredAyahs: best.CoveredAyahs}
}

// isNearerMilestone prefers half-recited Surahs, by the Ayahs left, and then
// the latest recitation.
func isNearerMilestone(a, b *SurahProgress) bool {
	halfA, halfB := 2*a.CoveredAyahs >= a.AyahCount, 2*b.CoveredAyahs >= b.AyahCount
	if halfA != halfB {
		return halfA
	}
	leftA, leftB := a.AyahCount-a.CoveredAyahs, b.AyahCount-b.CoveredAyahs
	if halfA && leftA != leftB {
		return leftA < leftB
	}
	return a.LastPracticedAt.After(*b.LastPracticedAt)
}

// completedSurah is the first Surah that is not fully recited, and would be if
// the open parts were. It is zero when there is none. Surahs are in order.
func completedSurah(surahs []Surah, passes map[int][]pass, parts []AssignmentPart) int {
	for _, surah := range surahs {
		recited, whole := coveredRanges(passes[surah.ID]), []AyahRange{{FromAyah: 1, ToAyah: surah.AyahCount}}
		if slices.Equal(recited, whole) {
			continue
		}
		for _, part := range parts {
			if assigned, ok := part.within(surah); ok {
				recited = append(recited, assigned)
			}
		}
		if slices.Equal(mergeRanges(recited), whole) {
			return surah.ID
		}
	}
	return 0
}

// within is what is left of the part in one Surah.
func (p AssignmentPart) within(surah Surah) (AyahRange, bool) {
	left := p.Range
	if p.Rest != nil {
		left = *p.Rest
	}
	last := left.SurahID
	if left.ToSurahID != nil {
		last = *left.ToSurahID
	}
	if surah.ID < left.SurahID || surah.ID > last {
		return AyahRange{}, false
	}
	ayahs := AyahRange{FromAyah: 1, ToAyah: surah.AyahCount}
	if surah.ID == left.SurahID {
		ayahs.FromAyah = left.FromAyah
	}
	if surah.ID == last {
		ayahs.ToAyah = left.ToAyah
	}
	return ayahs, true
}

// countRevisionAges returns nil without a memorized Surah.
func countRevisionAges(surahs []SurahProgress, now time.Time) *RevisionAges {
	var ages RevisionAges
	memorized := false
	for _, surah := range surahs {
		if surah.Status != StatusMemorized {
			continue
		}
		memorized = true
		// Whole days, as the page behind the card says them.
		days := int(now.Sub(surah.LastRevision.At).Hours() / 24)
		switch {
		case surah.IsStale:
			ages.Stale++
		case days <= 7:
			ages.UpTo7++
		case days <= 14:
			ages.UpTo14++
		case days <= 21:
			ages.UpTo21++
		default:
			ages.Under30++
		}
	}
	if !memorized {
		return nil
	}
	return &ages
}

// countSteadySessions counts the last attended sessions with a recitation. It
// is nil below the smallest number worth saying.
func countSteadySessions(oldestFirst []sessionFacts) *int {
	count := 0
	for _, session := range slices.Backward(oldestFirst) {
		if !session.Attended {
			continue
		}
		if session.RecitationCount == 0 || count == homeSteadyMaximum {
			break
		}
		count++
	}
	if count < homeSteadyMinimum {
		return nil
	}
	return &count
}
