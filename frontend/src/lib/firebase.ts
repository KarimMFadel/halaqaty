import { initializeApp } from 'firebase/app'
import { browserLocalPersistence, connectAuthEmulator, indexedDBLocalPersistence, initializeAuth } from 'firebase/auth'

const env = import.meta.env

// Not `getAuth`: it also loads Google's pop-up sign-in scripts, which this site does not use.
export const firebaseAuth = initializeAuth(
  initializeApp({
    apiKey: env.VITE_FIREBASE_API_KEY || 'unconfigured',
    authDomain: env.VITE_FIREBASE_AUTH_DOMAIN,
    projectId: env.VITE_FIREBASE_PROJECT_ID,
    appId: env.VITE_FIREBASE_APP_ID,
  }),
  { persistence: [indexedDBLocalPersistence, browserLocalPersistence] },
)

if (env.VITE_FIREBASE_AUTH_EMULATOR) {
  connectAuthEmulator(firebaseAuth, env.VITE_FIREBASE_AUTH_EMULATOR, { disableWarnings: true })
}
