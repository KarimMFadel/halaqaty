package progress

import (
	"slices"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

// staleAfter is how long a memorized Surah may go without revision.
const staleAfter = 30 * 24 * time.Hour

// pass is the part of a completed recitation that the calculations need.
type pass struct {
	Range       AyahRange
	Type        queue.RoundType
	Grade       *queue.Grade
	CompletedAt time.Time
}

// decision is the part of an assessment that the calculations need.
type decision struct {
	Outcome    AssessmentOutcome
	AssessedAt time.Time
}

// mergeRanges returns the distinct Ayahs as sorted, disjoint ranges.
func mergeRanges(ranges []AyahRange) []AyahRange {
	sorted := slices.Clone(ranges)
	slices.SortFunc(sorted, func(a, b AyahRange) int { return a.FromAyah - b.FromAyah })
	merged := []AyahRange{}
	for _, r := range sorted {
		last := len(merged) - 1
		if last >= 0 && r.FromAyah <= merged[last].ToAyah+1 {
			merged[last].ToAyah = max(merged[last].ToAyah, r.ToAyah)
			continue
		}
		merged = append(merged, r)
	}
	return merged
}

func coveredRanges(passes []pass) []AyahRange {
	ranges := make([]AyahRange, len(passes))
	for i, p := range passes {
		ranges[i] = p.Range
	}
	return mergeRanges(ranges)
}

// summarizeSurah derives one map row. Passes and decisions must be newest first.
func summarizeSurah(surah Surah, passes []pass, decisions []decision, now time.Time) SurahProgress {
	summary := SurahProgress{
		SurahID:            surah.ID,
		NameArabic:         surah.NameArabic,
		NameTransliterated: surah.NameTransliterated,
		AyahCount:          surah.AyahCount,
		RecitationCount:    len(passes),
	}
	for _, r := range coveredRanges(passes) {
		summary.CoveredAyahs += r.ToAyah - r.FromAyah + 1
	}
	summary.CoveragePercent = float64(summary.CoveredAyahs) * 100 / float64(surah.AyahCount)
	if len(passes) > 0 {
		summary.LastPracticedAt = &passes[0].CompletedAt
	}

	standing, revision := standingDecision(decisions), latestRevision(passes)
	summary.Status = surahStatus(standing, revision)
	if summary.Status == StatusMemorized {
		summary.LastRevision = lastRevision(standing, revision)
		summary.IsStale = now.Sub(summary.LastRevision.At) >= staleAfter
	}
	return summary
}

// standingDecision returns the newest decision that sets a status; deferring
// leaves the earlier decision in force.
func standingDecision(decisions []decision) *decision {
	for i := range decisions {
		if decisions[i].Outcome != OutcomeDeferred {
			return &decisions[i]
		}
	}
	return nil
}

func latestRevision(passes []pass) *pass {
	for i := range passes {
		if passes[i].Type != queue.RoundTypeTest {
			return &passes[i]
		}
	}
	return nil
}

// surahStatus lets a teacher's decision stand until a newer decision, whatever
// the student recites afterwards.
func surahStatus(standing *decision, revision *pass) SurahStatus {
	if standing != nil {
		if standing.Outcome == OutcomeMemorized {
			return StatusMemorized
		}
		return StatusNeedsRecap
	}
	if revision == nil {
		return StatusNotStarted
	}
	if revision.Grade != nil && (*revision.Grade == queue.GradeNeedsReview || *revision.Grade == queue.GradeRepeat) {
		return StatusNeedsRecap
	}
	if revision.Type == queue.RoundTypeRevision || revision.Type == queue.RoundTypeOldRevision {
		return StatusInRevision
	}
	return StatusInProgress
}

func lastRevision(approval *decision, revision *pass) *LastRevision {
	if revision != nil && revision.CompletedAt.After(approval.AssessedAt) {
		return &LastRevision{At: revision.CompletedAt, Source: RevisionSourceRecitation}
	}
	return &LastRevision{At: approval.AssessedAt, Source: RevisionSourceAssessment}
}

// shouldSuggestAssessment stays quiet once a teacher has decided anything,
// including to defer, since the latest recitation.
func shouldSuggestAssessment(summary SurahProgress, passes []pass, decisions []decision) bool {
	if summary.Status == StatusMemorized || summary.CoveredAyahs < summary.AyahCount || len(passes) == 0 {
		return false
	}
	return len(decisions) == 0 || !decisions[0].AssessedAt.After(passes[0].CompletedAt)
}
