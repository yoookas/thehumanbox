interface RemoteTarget {
  host: string
  scheme?: 'http' | 'https'
}

/**
 * A hosted simulation backend the browser can play against, without the desktop app. Set at build time
 * (`VITE_THB_API`: `sim.example.com`, `https://sim.example.com`, or `same-origin` when the page and the
 * server share one origin) or per page (`?api=sim.example.com`). Empty means the default: the desktop app's
 * local sim on 127.0.0.1:8000, or the browser's own WebAssembly world.
 */
function parseRemoteTarget(raw: string): RemoteTarget | null {
  const value = raw.trim().replace(/\/+$/, '')
  if (!value) return null
  if (value === 'same-origin') {
    if (typeof window === 'undefined') return null
    return {
      host: window.location.host,
      scheme: window.location.protocol === 'https:' ? 'https' : 'http',
    }
  }
  if (/^https?:\/\//i.test(value)) {
    try {
      const url = new URL(value)
      return {
        host: url.host,
        scheme: url.protocol === 'https:' ? 'https' : 'http',
      }
    } catch {
      return null
    }
  }
  if (/^[A-Za-z0-9.-]+(?::\d+)?$/.test(value)) return { host: value }
  return null
}

function readRemoteTarget(): RemoteTarget | null {
  const fromEnv = (import.meta.env.VITE_THB_API as string | undefined)?.trim()
  if (fromEnv) return parseRemoteTarget(fromEnv)
  if (typeof window === 'undefined') return null
  // The desktop app owns `?api=` for its bundled local sim (see readRuntimeOverride).
  if (window.thbDesktop) return null
  try {
    const api = new URLSearchParams(window.location.search).get('api')?.trim()
    if (api) return parseRemoteTarget(api)
  } catch {
    /* file:// without search support, ignore */
  }
  return null
}

const REMOTE_TARGET = readRemoteTarget()
/** Whether the page talks to a backend of its own (a hosted, LAN, or same-origin server) from the browser. */
export const THB_REMOTE = REMOTE_TARGET !== null

function readRuntimeOverride(): string | null {
  if (typeof window === 'undefined' || !window.thbDesktop) return null
  try {
    const params = new URLSearchParams(window.location.search)
    const api = params.get('api')
    const candidate = api?.trim() ?? ''
    if (/^(?:localhost|127\.0\.0\.1|\[::1\]):\d+$/.test(candidate)) return candidate
  } catch {
    /* file:// without search support, ignore */
  }
  return null
}

/**
 * The desktop app's per-launch secret for the local sim, passed in the renderer URL. The sim requires it
 * on mutating requests from this `file://` page (whose `Origin: null` any sandboxed iframe shares).
 */
function readCommandToken(): string | null {
  if (typeof window === 'undefined' || !window.thbDesktop) return null
  try {
    return new URLSearchParams(window.location.search).get('token')?.trim() || null
  } catch {
    return null
  }
}

const COMMAND_TOKEN = readCommandToken()

/** Headers for the local sim's mutating routes (`/command`, `POST /runtime`, `/save`). */
export function sandboxHeaders(extra: Record<string, string> = {}): Record<string, string> {
  return COMMAND_TOKEN ? { ...extra, 'x-thb-token': COMMAND_TOKEN } : extra
}

const RAW_BASE = (REMOTE_TARGET?.host ?? readRuntimeOverride() ?? '127.0.0.1:8000')
  .replace(/^https?:\/\//, '')
  .replace(/^wss?:\/\//, '')
  .replace(/\/$/, '')

const isLocal = /^(localhost|127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/.test(RAW_BASE)
const httpScheme = REMOTE_TARGET?.scheme ?? (isLocal ? 'http' : 'https')
const wsScheme = httpScheme === 'https' ? 'wss' : 'ws'

export const API_BASE = `${httpScheme}://${RAW_BASE}`
export const WS_BASE = `${wsScheme}://${RAW_BASE}`
export const IS_LOCAL_SERVER = isLocal
