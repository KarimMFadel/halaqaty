import { useMutation, useQueryClient } from '@tanstack/react-query'
import { api, unwrap } from '@/api/client'
import { reportQuery } from './queries'
import { isReportOutdated, type Decision } from './rules'

/** Records a decision on a report. A refusal that means the report changed reads it again. */
export function useDecision(reportId: string) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (decision: Decision) => unwrap(api.POST('/staff/reports/{reportId}/decision', { params: { path: { reportId } }, body: decision })),
    onSuccess: (report) => {
      client.setQueryData(reportQuery(reportId).queryKey, report)
      void client.invalidateQueries({ queryKey: ['staff-reports'] })
    },
    onError: (error) => { if (isReportOutdated(error)) void client.invalidateQueries({ queryKey: ['staff-reports'] }) },
  })
}

/** Withdraws a warning or reopens an account, which can also reopen other reports about the person. */
export function useReversal(actionId: string) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (note: string) => unwrap(api.POST('/staff/account-actions/{actionId}/reversal', { params: { path: { actionId } }, body: { note } })),
    onSuccess: () => client.invalidateQueries({ queryKey: ['staff-reports'] }),
    onError: (error) => { if (isReportOutdated(error)) void client.invalidateQueries({ queryKey: ['staff-reports'] }) },
  })
}
