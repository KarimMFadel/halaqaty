import { initializeApp } from 'firebase/app'
import {
  browserLocalPersistence,
  connectAuthEmulator,
  createUserWithEmailAndPassword,
  EmailAuthProvider,
  indexedDBLocalPersistence,
  initializeAuth,
  onAuthStateChanged,
  reauthenticateWithCredential,
  sendPasswordResetEmail,
  signInWithEmailAndPassword,
  signOut as providerSignOut,
} from 'firebase/auth'

// The only file that knows the sign-in provider: its library and its error codes (ADR-049).

const env = import.meta.env

// Not `getAuth`: it also loads Google's pop-up sign-in scripts, which this site does not use.
const auth = initializeAuth(
  initializeApp({
    apiKey: env.VITE_FIREBASE_API_KEY || 'unconfigured',
    authDomain: env.VITE_FIREBASE_AUTH_DOMAIN,
    projectId: env.VITE_FIREBASE_PROJECT_ID,
    appId: env.VITE_FIREBASE_APP_ID,
  }),
  { persistence: [indexedDBLocalPersistence, browserLocalPersistence] },
)

if (env.VITE_FIREBASE_AUTH_EMULATOR) {
  connectAuthEmulator(auth, env.VITE_FIREBASE_AUTH_EMULATOR, { disableWarnings: true })
}

export type IdentityFailureKind =
  | 'offline'
  | 'wrongCredentials'
  | 'invalidEmail'
  | 'weakPassword'
  | 'emailInUse'
  | 'tooManyRequests'
  | 'disabled'
  /** The stored sign-in is over. */
  | 'ended'
  | 'otherAccount'
  | 'unknown'

/** A sign-in action that failed. `code` is what `errorText` understands. */
export class IdentityFailure extends Error {
  readonly code: IdentityFailureKind

  constructor(code: IdentityFailureKind) {
    super(code)
    this.name = 'IdentityFailure'
    this.code = code
  }
}

const kinds: Record<string, IdentityFailureKind> = {
  'auth/network-request-failed': 'offline',
  'auth/invalid-credential': 'wrongCredentials',
  'auth/invalid-login-credentials': 'wrongCredentials',
  'auth/wrong-password': 'wrongCredentials',
  'auth/invalid-email': 'invalidEmail',
  'auth/weak-password': 'weakPassword',
  'auth/email-already-in-use': 'emailInUse',
  'auth/too-many-requests': 'tooManyRequests',
  'auth/user-disabled': 'disabled',
  'auth/user-not-found': 'ended',
  'auth/user-token-expired': 'ended',
  'auth/invalid-user-token': 'ended',
  'auth/user-mismatch': 'otherAccount',
}

/** Runs an action of the provider. `special` names the codes that mean something else in this action. */
async function attempt<T>(action: () => Promise<T>, special: Record<string, IdentityFailureKind> = {}): Promise<T> {
  try {
    return await action()
  } catch (error) {
    const code = (error as { code?: unknown } | null)?.code
    // Not an answer of the provider, such as a failure of the browser's storage.
    if (typeof code !== 'string' || !code.startsWith('auth/')) throw error
    const kind = special[code] ?? kinds[code] ?? 'unknown'
    // Only the code: the error itself can carry the email or a token.
    if (kind === 'unknown') console.debug('Sign-in provider:', code)
    throw new IdentityFailure(kind)
  }
}

/** Resolves once the stored sign-in, if any, has been read. */
export const identityReady = () => auth.authStateReady()

export const hasIdentity = () => auth.currentUser !== null

/** Calls back with whether somebody is signed in, now and after every change. */
export const onIdentityChange = (listener: (isSignedIn: boolean) => void) => onAuthStateChanged(auth, (user) => listener(user !== null))

/** The bearer token for our server, or undefined when nobody is signed in. */
export const identityToken = async () => attempt(async () => auth.currentUser?.getIdToken())

// An unknown email reads as a wrong password, so the form never tells which accounts exist.
export const signInWithPassword = (email: string, password: string) =>
  attempt(async () => void (await signInWithEmailAndPassword(auth, email, password)), { 'auth/user-not-found': 'wrongCredentials' })

export const registerWithPassword = (email: string, password: string) =>
  attempt(async () => void (await createUserWithEmailAndPassword(auth, email, password)))

export const sendPasswordReset = (email: string, language: string) =>
  attempt(async () => {
    auth.languageCode = language
    await sendPasswordResetEmail(auth, email)
  })

/** Signs in again as the same person, so that the server gets a fresh sign-in. */
export const confirmWithPassword = (password: string) =>
  attempt(async () => {
    const user = auth.currentUser
    if (!user) throw { code: 'auth/user-token-expired' }
    await reauthenticateWithCredential(user, EmailAuthProvider.credential(user.email ?? '', password))
    await user.getIdToken(true)
  })

export const signOutIdentity = () => attempt(() => providerSignOut(auth))
