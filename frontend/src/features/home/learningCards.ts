import type { Schema } from '@/api/client'

export type LearningCard = 'weak' | 'milestone' | 'improvement' | 'revision'

/** The cards of the learning side, the message first: the first that exists of FR-011. */
export function learningCards({ weak_grade, milestone, improvement, revision }: Schema<'HomeLearning'>): LearningCard[] {
  const has: Record<LearningCard, boolean> = {
    weak: weak_grade !== undefined, milestone: milestone !== undefined, improvement: improvement !== undefined, revision: revision !== undefined,
  }
  const cards = (['weak', 'milestone', 'improvement', 'revision'] as const).filter((card) => has[card])
  const isRevisionTheMessage = revision !== undefined && revision.stale > 0 && !has.weak && !has.milestone
  return isRevisionTheMessage ? ['revision', ...cards.filter((card) => card !== 'revision')] : cards
}
