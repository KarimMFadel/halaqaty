import { initializeApp } from 'firebase/app'
import { connectAuthEmulator, getAuth } from 'firebase/auth'

const env = import.meta.env

export const firebaseAuth = getAuth(
  initializeApp({
    apiKey: env.VITE_FIREBASE_API_KEY || 'unconfigured',
    authDomain: env.VITE_FIREBASE_AUTH_DOMAIN,
    projectId: env.VITE_FIREBASE_PROJECT_ID,
    appId: env.VITE_FIREBASE_APP_ID,
  }),
)

if (env.VITE_FIREBASE_AUTH_EMULATOR) {
  connectAuthEmulator(firebaseAuth, env.VITE_FIREBASE_AUTH_EMULATOR, { disableWarnings: true })
}
