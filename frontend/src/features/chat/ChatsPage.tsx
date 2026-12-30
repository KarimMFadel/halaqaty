import { useQuery } from '@tanstack/react-query'
import { MessagesSquare, Users } from 'lucide-react'
import type { ReactNode } from 'react'
import { Link, useParams, useSearchParams } from 'react-router'
import { myCirclesQuery } from '@/features/circles/useCircle'
import { roleText } from '@/features/circles/labels'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { cx, EmptyState, LoadError, Loading, PageHeader, PersonInitial, Spinner } from '@/ui'
import { CircleConversation, DirectConversation } from './ConversationView'
import { useDirectPeople } from './useDirectPeople'
import { useFillHeight } from './useFillHeight'

/** All chats. A wide screen shows the open one beside the list, a narrow screen one of the two. */
export function ChatsPage() {
  const { t, pick } = useLocale()
  const { userId } = useParams()
  const circleId = useSearchParams()[0].get('circle')
  const circles = useQuery(myCirclesQuery)
  const direct = useDirectPeople()
  const pane = useFillHeight<HTMLDivElement>()
  const isOpen = Boolean(userId ?? circleId)
  const peerName = direct.people.find((person) => person.userId === userId)?.name

  return (
    <>
      <div className={cx(isOpen && 'max-lg:sr-only')}><PageHeader title={t('المحادثات', 'Chats')} /></div>
      <div ref={pane} className="grid grid-rows-[minmax(0,1fr)] gap-4 lg:grid-cols-[20rem_minmax(0,1fr)]">
        <nav aria-label={t('المحادثات', 'Chats')} className={cx('overflow-y-auto rounded-xl border border-line bg-surface p-2', isOpen && 'max-lg:hidden')}>
          {circles.isPending && <Loading label={t('جارٍ تحميل المحادثات...', 'Loading chats...')} />}
          {circles.isError && <LoadError error={circles.error} onRetry={() => void circles.refetch()} />}
          {circles.data?.length === 0 && <EmptyState icon={MessagesSquare} title={t('لا توجد محادثات', 'No chats yet')} hint={t('انضم إلى حلقة لتظهر محادثتها هنا', 'Join a circle to see its group chat here')} />}
          {circles.data && circles.data.length > 0 && (
            <>
              <ListSection title={t('الحلقات', 'Circles')}>
                {circles.data.map(({ id, name }) => (
                  <ChatLink key={id} to={`/chats?circle=${id}`} isCurrent={id === circleId} name={name} avatar={<span className={cx('grid size-10 shrink-0 place-items-center rounded-xl text-on-soft', id === circleId ? 'bg-surface' : 'bg-soft')}><Users className="size-5" aria-hidden /></span>} />
                ))}
              </ListSection>
              {(direct.people.length > 0 || direct.isLoading || direct.error) && (
                <ListSection title={t('محادثات مباشرة', 'Direct chats')}>
                  {direct.people.map((person) => (
                    <ChatLink key={person.userId} to={`/chats/${person.userId}`} isCurrent={person.userId === userId} name={pick(personName(person.name))} detail={pick(roleText[person.role])} avatar={<PersonInitial name={pick(personName(person.name))} className={cx(person.userId === userId && 'bg-surface!')} />} />
                  ))}
                  {direct.isLoading && <li className="grid place-items-center p-3 text-muted"><Spinner /></li>}
                  {direct.error && <li><LoadError error={direct.error} onRetry={direct.retry} /></li>}
                </ListSection>
              )}
            </>
          )}
        </nav>
        <div className={cx('flex min-w-0 flex-col overflow-hidden rounded-xl border border-line bg-surface', !isOpen && 'max-lg:hidden')}>
          {userId && <DirectConversation key={userId} userId={userId} back="/chats" title={peerName ? pick(personName(peerName)) : t('محادثة مباشرة', 'Direct chat')} />}
          {!userId && circleId && <CircleConversation key={circleId} circleId={circleId} back="/chats" title={circles.data?.find(({ id }) => id === circleId)?.name} />}
          {!isOpen && (
            <div className="m-auto flex flex-col items-center gap-3 p-6 text-center text-muted">
              <MessagesSquare className="size-10" aria-hidden />
              <p>{t('اختر محادثة من القائمة', 'Choose a chat from the list')}</p>
            </div>
          )}
        </div>
      </div>
    </>
  )
}

function ListSection({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="mb-3">
      <h2 className="px-3 py-2 text-sm font-semibold text-muted">{title}</h2>
      <ul className="flex flex-col gap-1">{children}</ul>
    </section>
  )
}

function ChatLink({ to, isCurrent, name, detail, avatar }: { to: string; isCurrent: boolean; name?: string; detail?: string; avatar: ReactNode }) {
  return (
    <li>
      <Link to={to} aria-current={isCurrent ? 'page' : undefined} className={cx('flex min-h-14 items-center gap-3 rounded-xl px-3 py-2', isCurrent ? 'bg-soft text-on-soft' : 'hover:bg-soft/60')}>
        {avatar}
        <span className="min-w-0">
          <bdi className="block truncate font-semibold">{name}</bdi>
          {detail && <span className="block text-sm text-muted">{detail}</span>}
        </span>
      </Link>
    </li>
  )
}
