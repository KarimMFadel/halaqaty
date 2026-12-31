import createClient, { type Middleware } from 'openapi-fetch'
import { firebaseAuth } from '@/lib/firebase'
import { ApiError } from './errors'
import type { components, paths } from './schema'

/** A type from the REST contract, by its schema name. */
export type Schema<Name extends keyof components['schemas']> = components['schemas'][Name]

export const apiBase = '/api/v1'
const sessionHeader = 'X-Halaqaty-Session-ID'

// Endpoints that open a session: they carry a Firebase token only, and a 401
// from them is an answer about the sign-in, not the end of an open session.
const openingPaths = new Set(['/auth/register', '/auth/sessions', '/auth/reactivation', '/auth/closed-account/deletion'])

let readSessionId: () => string | null = () => null
let onSessionEnded: (sessionId: string) => void = () => {}

/** Lets the auth store supply the open session without a circular import. */
export function connectSession(source: { sessionId: () => string | null; ended: (sessionId: string) => void }) {
  readSessionId = source.sessionId
  onSessionEnded = source.ended
}

/** The headers of a signed-in request, for the few calls that do not go through `api`. */
export async function authHeaders(): Promise<Record<string, string>> {
  const token = await firebaseAuth.currentUser?.getIdToken()
  const sessionId = readSessionId()
  return {
    ...(token ? { Authorization: `Bearer ${token}` } : {}),
    ...(sessionId ? { [sessionHeader]: sessionId } : {}),
  }
}

const session: Middleware = {
  async onRequest({ request, schemaPath }) {
    const headers = await authHeaders()
    if (openingPaths.has(schemaPath)) delete headers[sessionHeader]
    for (const [name, value] of Object.entries(headers)) request.headers.set(name, value)
    return request
  },
  onResponse({ request, response }) {
    const usedSession = request.headers.get(sessionHeader)
    // An answer to an older session must not close the one open now.
    if (response.status === 401 && usedSession && usedSession === readSessionId()) onSessionEnded(usedSession)
  },
}

/** The typed REST client. Wrap every call in `unwrap`. */
export const api = createClient<paths>({ baseUrl: apiBase })
api.use(session)

interface Result<T> {
  data?: T
  error?: unknown
  response: Response
}

/** Returns the body of a successful answer and throws `ApiError` for anything else. */
export async function unwrap<T>(call: Promise<Result<T>>): Promise<T> {
  let result: Result<T>
  try {
    result = await call
  } catch (error) {
    // The Firebase token could not be renewed, or the request never arrived.
    if ((error as { code?: string }).code?.startsWith('auth/')) throw error
    if ((error as Error).name === 'AbortError') throw error
    throw new ApiError(0, null)
  }
  if (!result.response.ok) throw new ApiError(result.response.status, result.error)
  return result.data as T
}
