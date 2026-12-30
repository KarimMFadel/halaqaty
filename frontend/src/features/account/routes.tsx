import type { RouteObject } from 'react-router'
import type { ClosureKind } from './closure/closeAccount'

const closureKinds: ClosureKind[] = ['deactivation', 'deletion']

/** Pages inside the frame of the site. */
export const accountRoutes: RouteObject[] = [
  { path: 'profile', lazy: async () => ({ Component: (await import('./ProfilePage')).ProfilePage }) },
  { path: 'profile/data-sources', lazy: async () => ({ Component: (await import('./DataSourcesPage')).DataSourcesPage }) },
]

/** Signed-in pages without the frame: the steps before the site opens, and closing the account, which needs none of them. */
export const gateRoutes: RouteObject[] = [
  { path: 'terms', lazy: async () => ({ Component: (await import('./TermsPage')).TermsPage }) },
  { path: 'complete-profile', lazy: async () => ({ Component: (await import('./CompleteProfilePage')).CompleteProfilePage }) },
  {
    path: 'account-closure',
    lazy: async () => ({ Component: (await import('./closure/ClosureLayout')).ClosureLayout }),
    children: [
      { index: true, lazy: async () => ({ Component: (await import('./closure/ClosureChoicePage')).ClosureChoicePage }) },
      ...closureKinds.flatMap((kind): RouteObject[] => [
        {
          path: kind,
          lazy: async () => {
            const { ClosureConfirmPage } = await import('./closure/ClosureConfirmPage')
            return { element: <ClosureConfirmPage key={kind} kind={kind} /> }
          },
        },
        {
          path: `${kind}/circles`,
          lazy: async () => {
            const { SettleCirclesPage } = await import('./closure/SettleCirclesPage')
            return { element: <SettleCirclesPage key={kind} kind={kind} /> }
          },
        },
      ]),
    ],
  },
]

/** A sign-in that worked, to an account that does not open. */
export const heldRoutes: RouteObject[] = [
  { path: 'account-return', lazy: async () => ({ Component: (await import('./AccountReturnPage')).AccountReturnPage }) },
  { path: 'account-closed', lazy: async () => ({ Component: (await import('./StaffClosurePage')).StaffClosurePage }) },
]

export const legalRoutes: RouteObject[] = [
  { path: 'legal/:text', lazy: async () => ({ Component: (await import('./LegalTextPage')).LegalTextPage }) },
]

export const visitorRoutes: RouteObject[] = [
  { path: 'welcome', lazy: async () => ({ Component: (await import('./WelcomePage')).WelcomePage }) },
  { path: 'login', lazy: async () => ({ Component: (await import('./LoginPage')).LoginPage }) },
  { path: 'register', lazy: async () => ({ Component: (await import('./RegisterPage')).RegisterPage }) },
  { path: 'password-reset', lazy: async () => ({ Component: (await import('./PasswordResetPage')).PasswordResetPage }) },
]
