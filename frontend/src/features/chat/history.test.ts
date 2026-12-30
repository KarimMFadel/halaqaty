import { describe, expect, it } from 'vitest'
import { withoutSender, withPins, addMessage, appendOlder, applyEvent, isMessageOf, reconcile, removeContent, type History, type Message } from './history'

const me = 'me'
const circle = { kind: 'circle', id: 'c1' } as const
const direct = { kind: 'direct', id: 'peer' } as const

const message = (id: string, second: number, more: Partial<Message> = {}): Message => ({
  id, sender_id: 'peer', sender_name: 'Bilal', circle_id: 'c1', message_type: 'text', content: id,
  sent_at: `2026-01-01T10:00:${String(second).padStart(2, '0')}Z`, delivery_status: 'delivered', ...more,
})
const history = (...messages: Message[]): History => ({ messages, hasMore: false, nextBefore: null })
const ids = ({ messages }: History) => messages.map(({ id }) => id)

describe('message order', () => {
  it('sorts by time first, although the server drops zeros at the end of a fraction', () => {
    const early = message('early', 0, { sent_at: '2026-01-01T10:00:00Z' })
    const middle = message('middle', 0, { sent_at: '2026-01-01T10:00:00.12Z' })
    const late = message('late', 0, { sent_at: '2026-01-01T10:00:00.123456Z' })
    expect(ids([middle, late, early].reduce(addMessage, history()))).toEqual(['late', 'middle', 'early'])
  })

  it('puts equal times in the order of their IDs', () => {
    expect(ids(addMessage(history(message('b', 1)), message('a', 1)))).toEqual(['b', 'a'])
  })
})

describe('reconcile', () => {
  it('drops a loaded message that the covered stretch no longer has, and keeps older ones', () => {
    const loaded = { ...history(message('d', 4), message('c', 3), message('b', 2), message('a', 1)), hasMore: true, nextBefore: 'a' }
    const page = { ...history(message('d', 4), message('b', 2)), hasMore: true, nextBefore: 'b' }
    const joined = reconcile(loaded, page)
    expect(ids(joined)).toEqual(['d', 'b', 'a'])
    expect(joined.nextBefore).toBe('a')
  })

  it('starts over when messages between the page and the loaded history are unknown', () => {
    const page = { ...history(message('z', 9)), hasMore: true, nextBefore: 'z' }
    expect(reconcile(history(message('a', 1)), page)).toEqual(page)
  })

  it('takes a page with nothing before it as the whole conversation', () => {
    const loaded = history(message('c', 3), message('b', 2), message('a', 1))
    expect(ids(reconcile(loaded, history(message('c', 3))))).toEqual(['c'])
  })

  it('marks as pinned what the pinned list holds', () => {
    const pinnedAt = '2026-01-01T11:00:00Z'
    const loaded = history(message('b', 2, { pinned_at: pinnedAt }), message('a', 1))
    const joined = withPins(loaded, [message('a', 1, { pinned_at: pinnedAt })])
    expect(joined.messages.map(({ pinned_at }) => pinned_at)).toEqual([null, pinnedAt])
  })

  it('drops a blocked person from older pages too', () => {
    const loaded = history(message('b', 2, { sender_id: 'me', reply_to_id: 'a', reply_preview: { preview: 'a' } }), message('a', 1))
    const left = withoutSender(loaded, 'peer')
    expect(ids(left)).toEqual(['b'])
    expect(left.messages[0]?.reply_preview).toBeNull()
  })

  it('shows an empty page as empty', () => {
    expect(ids(reconcile(history(message('a', 1)), history()))).toEqual([])
  })
})

it('joins an older page once and moves its cursor', () => {
  const loaded = { ...history(message('c', 3), message('b', 2)), hasMore: true, nextBefore: 'b' }
  const joined = appendOlder(loaded, history(message('b', 2), message('a', 1)))
  expect(ids(joined)).toEqual(['c', 'b', 'a'])
  expect(joined.hasMore).toBe(false)
})

describe('live events', () => {
  const live = { id: 'a', circle_id: 'c1', dm_peer_id: null, sender_id: 'peer', message_type: 'text', content: 'a', sent_at: '2026-01-01T10:00:01Z', delivery_status: 'delivered' }

  it('keeps the name, quote and read mark that the event does not carry', () => {
    const known = message('a', 1, { reply_to_id: 'q', delivery_status: 'read' })
    const [shown] = applyEvent(history(known), { type: 'chat.message', payload: live }, circle, me).messages
    expect(shown).toMatchObject({ sender_name: 'Bilal', reply_to_id: 'q', delivery_status: 'read' })
  })

  it('ignores messages of other conversations', () => {
    const other = { type: 'chat.message', payload: { ...live, circle_id: 'c2' } }
    expect(ids(applyEvent(history(), other, circle, me))).toEqual([])
  })

  it('knows both directions of a private chat', () => {
    const dm = { ...message('a', 1), circle_id: null }
    expect(isMessageOf(direct, { ...dm, dm_peer_id: me }, me)).toBe(true)
    expect(isMessageOf(direct, { ...dm, sender_id: me, dm_peer_id: 'peer' }, me)).toBe(true)
    expect(isMessageOf(direct, { ...dm, sender_id: me, dm_peer_id: 'someone' }, me)).toBe(false)
    expect(isMessageOf(direct, { ...dm, sender_id: 'someone', dm_peer_id: me }, me)).toBe(false)
  })

  it('counts a reader once', () => {
    const read = { type: 'chat.message_read', payload: { message_id: 'a', message_ids: ['a', 'b'], reader_id: 'peer', read_at: '2026-01-01T10:01:00Z' } }
    const once = applyEvent(history(message('b', 2), message('a', 1)), read, circle, me)
    const twice = applyEvent(once, read, circle, me)
    expect(twice.messages.map(({ delivery_status, read_receipts }) => [delivery_status, read_receipts?.length])).toEqual([['read', 1], ['read', 1]])
  })
})

describe('deletion', () => {
  const quoting = message('b', 2, { reply_to_id: 'a', reply_preview: { sender_name: 'Bilal', preview: 'secret', deleted: false } })
  const deleted = removeContent(history(quoting, message('a', 1, { content: 'secret' })), 'a', '2026-01-01T10:02:00Z')

  it('removes the words from the message and from its quotes', () => {
    expect(JSON.stringify(deleted)).not.toContain('secret')
    expect(deleted.messages[0]?.reply_preview?.deleted).toBe(true)
  })

  it('is not undone by a late copy of the message', () => {
    expect(addMessage(deleted, message('a', 1, { content: 'secret' }))).toBe(deleted)
  })
})
