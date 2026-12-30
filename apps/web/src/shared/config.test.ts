// @vitest-environment happy-dom
import { afterEach, describe, expect, it, vi } from 'vitest'

afterEach(() => {
  vi.unstubAllEnvs()
  vi.resetModules()
})

describe('remote backend configuration', () => {
  it('uses the page origin when VITE_THB_API is same-origin', async () => {
    vi.stubEnv('VITE_THB_API', 'same-origin')
    const config = await import('./config')
    expect(config.THB_REMOTE).toBe(true)
    expect(config.API_BASE).toBe(window.location.origin)
    expect(config.WS_BASE).toBe(window.location.origin.replace(/^http/, 'ws'))
  })

  it('keeps the explicit scheme of a remote URL', async () => {
    vi.stubEnv('VITE_THB_API', 'https://sim.example.com')
    const config = await import('./config')
    expect(config.THB_REMOTE).toBe(true)
    expect(config.API_BASE).toBe('https://sim.example.com')
    expect(config.WS_BASE).toBe('wss://sim.example.com')
  })
})
