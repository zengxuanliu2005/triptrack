import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'

import App from './App'

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

describe('App', () => {
  it('shows the development baseline while checking the backend', () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(() => new Promise<Response>(() => undefined)),
    )

    render(<App />)

    expect(screen.getByRole('heading', { name: 'TripTrack' })).toBeDefined()
    expect(screen.getByText('当前为开发基线')).toBeDefined()
    expect(screen.getByText('正在检查')).toBeDefined()
  })

  it('shows a healthy backend after a valid health response', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue(
        new Response(
          JSON.stringify({
            status: 'ok',
            service: 'triptrack',
            version: '0.0.0',
          }),
          {
            headers: {
              'Content-Type': 'application/json',
            },
            status: 200,
          },
        ),
      ),
    )

    render(<App />)

    expect(await screen.findByText('后端正常')).toBeDefined()
  })

  it('rejects a health response without a version', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue(
        new Response(
          JSON.stringify({
            status: 'ok',
            service: 'triptrack',
          }),
          {
            headers: {
              'Content-Type': 'application/json',
            },
            status: 200,
          },
        ),
      ),
    )

    render(<App />)

    expect(await screen.findByText('后端不可达')).toBeDefined()
  })

  it('shows an unreachable backend when the request fails', async () => {
    vi.stubGlobal('fetch', vi.fn().mockRejectedValue(new TypeError('offline')))

    render(<App />)

    expect(await screen.findByText('后端不可达')).toBeDefined()
  })
})
