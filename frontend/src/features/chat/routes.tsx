import type { RouteObject } from 'react-router'

const chatsPage = async () => ({ Component: (await import('./ChatsPage')).ChatsPage })

/** `/chats?circle=<id>` opens a circle's chat beside the list. */
export const chatRoutes: RouteObject[] = [
  { path: 'chats', lazy: chatsPage },
  { path: 'chats/:userId', lazy: chatsPage },
]

export const circleChatRoutes: RouteObject[] = [
  { path: 'chat', lazy: async () => ({ Component: (await import('./CircleChatPage')).CircleChatPage }) },
]
