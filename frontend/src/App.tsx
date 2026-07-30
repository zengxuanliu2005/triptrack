import { useEffect, useState } from 'react'

type HealthState = 'checking' | 'healthy' | 'unreachable'

interface HealthResponse {
  status: 'ok'
  service: 'triptrack'
  version: string
}

const healthLabels: Record<HealthState, string> = {
  checking: '正在检查',
  healthy: '后端正常',
  unreachable: '后端不可达',
}

function isHealthResponse(value: unknown): value is HealthResponse {
  if (typeof value !== 'object' || value === null) {
    return false
  }

  const candidate = value as Record<string, unknown>
  return (
    candidate.status === 'ok' &&
    candidate.service === 'triptrack' &&
    typeof candidate.version === 'string' &&
    candidate.version.trim().length > 0
  )
}

export default function App() {
  const [healthState, setHealthState] = useState<HealthState>('checking')

  useEffect(() => {
    const controller = new AbortController()

    async function checkHealth() {
      try {
        const response = await fetch('/api/health', {
          headers: {
            Accept: 'application/json',
          },
          signal: controller.signal,
        })

        if (!response.ok) {
          throw new Error(`Health check returned ${response.status}`)
        }

        const payload: unknown = await response.json()
        if (!isHealthResponse(payload)) {
          throw new Error('Health check returned an unexpected payload')
        }

        setHealthState('healthy')
      } catch {
        if (!controller.signal.aborted) {
          setHealthState('unreachable')
        }
      }
    }

    void checkHealth()

    return () => {
      controller.abort()
    }
  }, [])

  return (
    <main className="app-shell">
      <section className="baseline-card" aria-labelledby="page-title">
        <p className="eyebrow">当前为开发基线</p>
        <h1 id="page-title">TripTrack</h1>
        <p className="summary">
          最小应用壳已就绪，后续里程碑将在这条基线上逐步交付旅行功能。
        </p>

        <div className="health-panel">
          <h2>后端健康状态</h2>
          <p
            className={`health-value health-value--${healthState}`}
            role="status"
            aria-live="polite"
          >
            <span className="status-dot" aria-hidden="true" />
            {healthLabels[healthState]}
          </p>
        </div>
      </section>
    </main>
  )
}
