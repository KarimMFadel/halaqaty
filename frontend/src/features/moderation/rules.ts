import type { Schema } from '@/api/client'
import { ApiError } from '@/api/errors'

export type StaffReport = Schema<'StaffReport'>
export type AccountAction = StaffReport['history'][number]
export type Reason = Schema<'AccountActionReason'>
export type Decision = Schema<'ReportDecision'>
export type ReportTab = 'open' | 'reviewed'

export const explanationLength = { min: 10, max: 500 }
export const reversalNoteLength = { min: 3, max: 500 }

/** Length as the server counts it: code points, without the spaces around the text. */
export const writtenLength = (text: string) => [...text.trim()].length
export const fits = (text: string, { min, max }: { min: number; max: number }) => writtenLength(text) >= min && writtenLength(text) <= max

const seriousReasons: ReadonlySet<Reason> = new Set<Reason>(['sexual_content', 'threats', 'child_safety'])
/** A serious reason allows closing the account without an earlier warning. */
export const isSerious = (reason: Reason) => seriousReasons.has(reason)

export const canCloseFor = (report: Pick<StaffReport, 'can_warn' | 'can_close_for_repeat'>, reason: Reason | null) =>
  report.can_warn && (report.can_close_for_repeat || (reason !== null && isSerious(reason)))

export const hasRemovableMessage = ({ message }: Pick<StaffReport, 'message'>) => message !== null && !message.deleted

/** The decisions a report offers now. */
export function decisionsFor(report: Pick<StaffReport, 'outcome' | 'can_warn' | 'message'>) {
  const isOpen = report.outcome === null
  return {
    breach: isOpen && report.can_warn,
    dismiss: isOpen,
    // Otherwise the form of the breach offers it.
    remove: hasRemovableMessage(report) && (!isOpen || !report.can_warn),
  }
}

const outdatedCodes: ReadonlySet<string> = new Set(['ERR_REPORT_REVIEWED', 'ERR_CLOSURE_NEEDS_WARNING', 'ERR_STAFF_ACCOUNT', 'ERR_ACCOUNT_CLOSED_BY_STAFF', 'ERR_ACTION_NOT_REVERSIBLE'])
/** The loaded report no longer matches the server, so sending the same form again cannot help. */
export const isReportOutdated = (error: unknown) => error instanceof ApiError && (outdatedCodes.has(error.code) || error.status === 403 || error.status === 404)
