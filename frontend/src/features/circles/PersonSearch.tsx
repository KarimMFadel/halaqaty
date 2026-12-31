import { keepPreviousData, useQuery } from '@tanstack/react-query'
import { useEffect, useState, type ReactNode } from 'react'
import { api, unwrap, type Schema } from '@/api/client'
import { errorText } from '@/api/errors'
import { useUser } from '@/auth/store'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { PersonInitial, TextField } from '@/ui'

export type FoundPerson = Schema<'UserSearchResult'>

const shortestQuery = 2

/** The text once typing pauses: the server limits how often one person may search. */
function useSettled(text: string) {
  const [settled, setSettled] = useState(text)
  useEffect(() => {
    const timer = setTimeout(() => setSettled(text), 350)
    return () => clearTimeout(timer)
  }, [text])
  return settled
}

/** Finds registered people by name. `action` is what can be done with each one. */
export function PersonSearch({ label, action }: { label: string; action: (person: FoundPerson) => ReactNode }) {
  const { t, pick } = useLocale()
  const me = useUser()
  const [typed, setTyped] = useState('')
  const query = useSettled(typed.trim())
  const isLongEnough = query.length >= shortestQuery && typed.trim().length >= shortestQuery
  const search = useQuery({
    queryKey: ['circles', 'people', query],
    queryFn: async () => (await unwrap(api.GET('/users/search', { params: { query: { q: query } } }))).data,
    enabled: isLongEnough,
    placeholderData: keepPreviousData,
  })
  const people = isLongEnough ? search.data?.filter((person) => person.id !== me.id) : undefined
  return (
    <div>
      <TextField type="search" label={label} hint={t('اكتب حرفين على الأقل', 'Enter at least 2 characters')} maxLength={100} autoComplete="off" value={typed} onChange={(event) => setTyped(event.target.value)} onKeyDown={(event) => event.key === 'Enter' && event.preventDefault()} />
      <div role="status" className="text-sm text-muted">
        {isLongEnough && search.isFetching && <p className="mt-2">{t('جارٍ البحث', 'Searching')}</p>}
        {people?.length === 0 && !search.isFetching && <p className="mt-2">{t('لا توجد نتائج', 'No results')}</p>}
      </div>
      {isLongEnough && search.error && <p role="alert" className="mt-2 text-sm text-danger">{pick(errorText(search.error))}</p>}
      {(people?.length ?? 0) > 0 && (
        <ul className="mt-2 max-h-80 divide-y divide-line overflow-y-auto rounded-xl border border-line">
          {people!.map((person) => (
            <li key={person.id} className="flex items-center gap-3 px-3 py-2">
              <PersonInitial name={person.display_name} />
              <span className="min-w-0 flex-1 break-words">{pick(personName(person.display_name))}</span>
              {action(person)}
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}
