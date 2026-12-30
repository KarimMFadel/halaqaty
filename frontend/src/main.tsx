import { QueryClientProvider } from '@tanstack/react-query'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { RouterProvider } from 'react-router/dom'
import { queryClient } from './app/queryClient'
import { createRouter } from './app/routes'
import { startAuth } from './auth/store'
import { LocaleProvider } from './i18n/locale'
import './styles.css'
import { Toasts } from './ui/Toasts'

void startAuth()

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <QueryClientProvider client={queryClient}>
      <LocaleProvider>
        <RouterProvider router={createRouter()} />
        <Toasts />
      </LocaleProvider>
    </QueryClientProvider>
  </StrictMode>,
)
