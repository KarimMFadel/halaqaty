import { useCircle } from '@/features/circles/useCircle'
import { CircleConversation } from './ConversationView'
import { useFillHeight } from './useFillHeight'

/** The chat tab of a circle. */
export function CircleChatPage() {
  const circle = useCircle()
  const pane = useFillHeight<HTMLDivElement>()
  return (
    <div ref={pane} className="flex flex-col overflow-hidden rounded-xl border border-line bg-surface">
      <CircleConversation key={circle.id} circleId={circle.id} />
    </div>
  )
}
