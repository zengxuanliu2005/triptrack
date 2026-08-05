import { useEffect, useMemo, useRef, useState } from 'react'

import {
  ApiRequestError,
  createItineraryItem,
  deleteItineraryItem,
  getCurrentTrip,
  getDayItinerary,
  getPlaces,
  getTripDays,
  updateItineraryItem,
} from './api'
import ItineraryForm from './ItineraryForm'
import { amapNavigationUrl } from './navigation'
import type {
  Day,
  DayItinerary,
  EditableItemPayload,
  ItineraryItem,
  Place,
  Trip,
} from './types'

interface TodayPageProps {
  today?: string
  createId?: () => string
}

interface Overview {
  trip: Trip
  days: Day[]
  places: Place[]
}

type OverviewState =
  | { phase: 'loading' }
  | { phase: 'empty' }
  | { phase: 'error'; message: string }
  | { phase: 'ready'; data: Overview }

type ItineraryState =
  | { phase: 'idle' }
  | { phase: 'loading' }
  | { phase: 'error'; message: string }
  | { phase: 'ready'; data: DayItinerary }

type ActiveForm =
  | { kind: 'create'; itemId: string }
  | { kind: 'edit'; item: ItineraryItem }

interface DeleteTarget {
  dayId: string
  item: ItineraryItem
}

interface DeleteOperation extends DeleteTarget {
  operationGeneration: number
  selectionGeneration: number
}

type SaveState =
  | { phase: 'idle' }
  | {
      phase: 'pending'
      message: string
      operation: 'save' | 'delete' | 'reconcile-delete'
    }
  | { phase: 'success'; message: string }
  | {
      phase: 'error'
      message: string
      failedDelete: DeleteTarget | null
      canReconcileDelete: boolean
    }

function localToday(): string {
  const now = new Date()
  const year = String(now.getFullYear()).padStart(4, '0')
  const month = String(now.getMonth() + 1).padStart(2, '0')
  const day = String(now.getDate()).padStart(2, '0')
  return `${year}-${month}-${day}`
}

function defaultCreateId(): string {
  return crypto.randomUUID()
}

function errorMessage(error: unknown): string {
  return error instanceof ApiRequestError
    ? error.message
    : '操作失败，请稍后重试。'
}

function formatDate(value: string): string {
  return new Intl.DateTimeFormat('zh-CN', {
    month: 'long',
    day: 'numeric',
    weekday: 'short',
  }).format(new Date(`${value}T00:00:00`))
}

function shortTime(value: string | null): string | null {
  return value === null ? null : value.slice(0, 5)
}

function timeRange(item: ItineraryItem): string {
  const start = shortTime(item.planned_start)
  const end = shortTime(item.planned_end)
  if (start !== null && end !== null) {
    return `${start}–${end}`
  }
  return start ?? end ?? '时间待定'
}

function statusLabel(item: ItineraryItem): string {
  if (item.status === 'completed') {
    return '已完成'
  }
  if (item.status === 'skipped') {
    return '已跳过'
  }
  return '未开始'
}

function navigationUnavailableReason(item: ItineraryItem): string | null {
  if (item.place === null) {
    return null
  }
  if (item.place.needs_location_review) {
    return '位置待人工核实，暂不可导航'
  }
  if (item.place.longitude === null || item.place.latitude === null) {
    return '缺少精确坐标，暂不可导航'
  }
  return null
}

function NavigationAction({ item }: { item: ItineraryItem }) {
  const navigationUrl = amapNavigationUrl(item)
  const unavailableReason = navigationUnavailableReason(item)

  if (navigationUrl !== null) {
    return (
      <a
        className="button button--navigation"
        href={navigationUrl}
        target="_blank"
        rel="noreferrer"
      >
        打开高德导航
      </a>
    )
  }
  if (unavailableReason !== null) {
    return <p className="navigation-unavailable">{unavailableReason}</p>
  }
  return null
}

function LoadingCard({ message }: { message: string }) {
  return (
    <section className="state-card" aria-live="polite">
      <span className="loading-dot" aria-hidden="true" />
      <p>{message}</p>
    </section>
  )
}

export default function TodayPage({
  today = localToday(),
  createId = defaultCreateId,
}: TodayPageProps) {
  const [overviewAttempt, setOverviewAttempt] = useState(0)
  const [itineraryAttempt, setItineraryAttempt] = useState(0)
  const [overview, setOverview] = useState<OverviewState>({
    phase: 'loading',
  })
  const [selectedDayId, setSelectedDayId] = useState('')
  const [itinerary, setItinerary] = useState<ItineraryState>({
    phase: 'idle',
  })
  const [activeForm, setActiveForm] = useState<ActiveForm | null>(null)
  const [saveState, setSaveState] = useState<SaveState>({ phase: 'idle' })
  const selectedDayRef = useRef('')
  const selectionGenerationRef = useRef(0)
  const deleteOperationGenerationRef = useRef(0)

  useEffect(() => {
    const controller = new AbortController()

    async function loadOverview() {
      setOverview({ phase: 'loading' })
      setItinerary({ phase: 'idle' })
      selectionGenerationRef.current += 1
      selectedDayRef.current = ''
      setSelectedDayId('')
      try {
        const trip = await getCurrentTrip(controller.signal)
        const [days, places] = await Promise.all([
          getTripDays(trip.id, controller.signal),
          getPlaces(controller.signal),
        ])
        if (controller.signal.aborted) {
          return
        }
        setOverview({ phase: 'ready', data: { trip, days, places } })
        const initialDayId = days.find((day) => day.date === today)?.id ?? ''
        selectionGenerationRef.current += 1
        selectedDayRef.current = initialDayId
        setSelectedDayId(initialDayId)
      } catch (error) {
        if (controller.signal.aborted) {
          return
        }
        if (error instanceof ApiRequestError && error.code === 'not_found') {
          setOverview({ phase: 'empty' })
          return
        }
        setOverview({ phase: 'error', message: errorMessage(error) })
      }
    }

    void loadOverview()
    return () => controller.abort()
  }, [overviewAttempt, today])

  useEffect(() => {
    if (!selectedDayId) {
      return
    }

    const controller = new AbortController()
    async function loadItinerary() {
      setItinerary({ phase: 'loading' })
      try {
        const data = await getDayItinerary(selectedDayId, controller.signal)
        if (!controller.signal.aborted) {
          setItinerary({ phase: 'ready', data })
        }
      } catch (error) {
        if (!controller.signal.aborted) {
          setItinerary({ phase: 'error', message: errorMessage(error) })
        }
      }
    }

    void loadItinerary()
    return () => controller.abort()
  }, [itineraryAttempt, selectedDayId])

  const itineraryData = itinerary.phase === 'ready' ? itinerary.data : null
  const completedCount =
    itineraryData?.items.filter((item) => item.status === 'completed').length ??
    0
  const totalCount = itineraryData?.items.length ?? 0
  const progress = totalCount === 0 ? 0 : (completedCount / totalCount) * 100
  const nextItem =
    itineraryData?.items.find((item) => item.status === 'planned') ?? null
  const fixedItems =
    itineraryData?.items.filter((item) => item.time_mode === 'fixed') ?? []
  const selectedDay = useMemo(() => {
    if (itineraryData !== null) {
      return itineraryData.day
    }
    if (overview.phase !== 'ready') {
      return null
    }
    return overview.data.days.find((day) => day.id === selectedDayId) ?? null
  }, [itineraryData, overview, selectedDayId])
  const isPending = saveState.phase === 'pending'
  const isFormSaving =
    saveState.phase === 'pending' && saveState.operation === 'save'
  const failedDelete =
    saveState.phase === 'error' ? saveState.failedDelete : null
  const canReconcileDelete =
    saveState.phase === 'error' && saveState.canReconcileDelete

  function chooseDay(dayId: string) {
    selectionGenerationRef.current += 1
    selectedDayRef.current = dayId
    setActiveForm(null)
    setSaveState({ phase: 'idle' })
    if (!dayId) {
      setItinerary({ phase: 'idle' })
    }
    setSelectedDayId(dayId)
  }

  function openCreateForm() {
    try {
      setActiveForm({ kind: 'create', itemId: createId() })
      setSaveState({ phase: 'idle' })
    } catch {
      setSaveState({
        phase: 'error',
        message: '无法生成新的行程编号，请刷新页面后重试。',
        failedDelete: null,
        canReconcileDelete: false,
      })
    }
  }

  async function saveItem(payload: EditableItemPayload) {
    if (activeForm === null || !selectedDayId) {
      return
    }
    const currentForm = activeForm
    setSaveState({
      phase: 'pending',
      message: '正在保存…',
      operation: 'save',
    })
    try {
      const result =
        currentForm.kind === 'create'
          ? await createItineraryItem(selectedDayId, {
              ...payload,
              id: currentForm.itemId,
            })
          : await updateItineraryItem(
              selectedDayId,
              currentForm.item.id,
              payload,
            )
      setItinerary({ phase: 'ready', data: result.itinerary })
      setActiveForm(null)
      setSaveState({ phase: 'success', message: '行程已保存。' })
    } catch (error) {
      setSaveState({
        phase: 'error',
        message: errorMessage(error),
        failedDelete: null,
        canReconcileDelete: false,
      })
    }
  }

  function beginDeleteOperation(target: DeleteTarget): DeleteOperation {
    deleteOperationGenerationRef.current += 1
    return {
      ...target,
      operationGeneration: deleteOperationGenerationRef.current,
      selectionGeneration: selectionGenerationRef.current,
    }
  }

  function deleteOperationIsCurrent(operation: DeleteOperation): boolean {
    return (
      operation.operationGeneration === deleteOperationGenerationRef.current &&
      operation.selectionGeneration === selectionGenerationRef.current &&
      operation.dayId === selectedDayRef.current
    )
  }

  function settleDeleteFromSnapshot(
    operation: DeleteOperation,
    snapshot: DayItinerary,
  ) {
    if (!deleteOperationIsCurrent(operation)) {
      return
    }
    if (snapshot.day.id !== operation.dayId) {
      setSaveState({
        phase: 'error',
        message: '无法核对服务器状态，请重新同步或重试删除。',
        failedDelete: { dayId: operation.dayId, item: operation.item },
        canReconcileDelete: true,
      })
      return
    }

    setItinerary({ phase: 'ready', data: snapshot })
    if (snapshot.items.some((item) => item.id === operation.item.id)) {
      setSaveState({
        phase: 'error',
        message: '服务器仍保留这条安排，删除未完成，可重试。',
        failedDelete: { dayId: operation.dayId, item: operation.item },
        canReconcileDelete: false,
      })
      return
    }

    setActiveForm(null)
    setSaveState({
      phase: 'success',
      message: '删除已确认，地点仍保留。',
    })
  }

  async function reconcileDelete(operation: DeleteOperation) {
    if (deleteOperationIsCurrent(operation)) {
      setSaveState({
        phase: 'pending',
        message: '正在核对服务器状态…',
        operation: 'reconcile-delete',
      })
    }

    try {
      const snapshot = await getDayItinerary(operation.dayId)
      settleDeleteFromSnapshot(operation, snapshot)
    } catch (error) {
      if (!deleteOperationIsCurrent(operation)) {
        return
      }
      setSaveState({
        phase: 'error',
        message: `无法核对服务器状态：${errorMessage(error)}`,
        failedDelete: { dayId: operation.dayId, item: operation.item },
        canReconcileDelete: true,
      })
    }
  }

  async function removeItem(
    target: DeleteTarget,
    requireConfirmation: boolean,
  ) {
    if (!target.dayId || target.dayId !== selectedDayRef.current) {
      return
    }
    if (
      requireConfirmation &&
      !window.confirm(
        `确认删除“${target.item.title}”吗？地点资料不会被删除。`,
      )
    ) {
      return
    }

    const operation = beginDeleteOperation(target)
    setSaveState({
      phase: 'pending',
      message: '正在删除…',
      operation: 'delete',
    })
    try {
      const result = await deleteItineraryItem(
        operation.dayId,
        operation.item.id,
      )
      settleDeleteFromSnapshot(operation, result.itinerary)
    } catch {
      await reconcileDelete(operation)
    }
  }

  function recheckDelete(target: DeleteTarget) {
    if (!target.dayId || target.dayId !== selectedDayRef.current) {
      return
    }
    void reconcileDelete(beginDeleteOperation(target))
  }

  if (overview.phase === 'loading') {
    return (
      <main className="today-shell">
        <LoadingCard message="正在加载今日行程…" />
      </main>
    )
  }

  if (overview.phase === 'empty') {
    return (
      <main className="today-shell">
        <section className="state-card state-card--large">
          <p className="eyebrow">TripTrack</p>
          <h1>还没有可用的旅行</h1>
          <p>数据库已连接，但当前没有可选择的旅行数据。</p>
          <button
            className="button button--primary"
            type="button"
            onClick={() => setOverviewAttempt((attempt) => attempt + 1)}
          >
            重新加载
          </button>
        </section>
      </main>
    )
  }

  if (overview.phase === 'error') {
    return (
      <main className="today-shell">
        <section className="state-card state-card--large" role="alert">
          <p className="eyebrow">加载失败</p>
          <h1>暂时无法读取行程</h1>
          <p>{overview.message}</p>
          <button
            className="button button--primary"
            type="button"
            onClick={() => setOverviewAttempt((attempt) => attempt + 1)}
          >
            重试
          </button>
        </section>
      </main>
    )
  }

  const { trip, days, places } = overview.data
  const firstDay = days[0] ?? null
  const todayIsOutsideTrip = today < trip.start_date || today > trip.end_date

  return (
    <main className="today-shell">
      <header className="today-header">
        <div>
          <p className="eyebrow">今日 · TripTrack</p>
          <h1>{trip.name}</h1>
          {trip.summary && <p className="trip-summary">{trip.summary}</p>}
        </div>
        <label className="date-picker">
          <span>查看日期</span>
          <select
            aria-label="查看日期"
            value={selectedDayId}
            onChange={(event) => chooseDay(event.target.value)}
            disabled={isFormSaving}
          >
            <option value="">选择旅行日</option>
            {days.map((day) => (
              <option key={day.id} value={day.id}>
                {day.date} · {day.title}
              </option>
            ))}
          </select>
        </label>
      </header>

      {!selectedDayId && (
        <section className="state-card state-card--large">
          <p className="eyebrow">{formatDate(today)}</p>
          <h2>
            {todayIsOutsideTrip
              ? '今天不在旅行日期内'
              : '今天还没有对应的旅行日'}
          </h2>
          <p>请选择一个已有旅行日，或从第一天开始查看。</p>
          {firstDay !== null && (
            <button
              className="button button--primary"
              type="button"
              onClick={() => chooseDay(firstDay.id)}
            >
              前往第一天 · {formatDate(firstDay.date)}
            </button>
          )}
        </section>
      )}

      {selectedDayId && itinerary.phase === 'loading' && (
        <LoadingCard message="正在加载这一天…" />
      )}

      {selectedDayId && itinerary.phase === 'error' && (
        <section className="state-card" role="alert">
          <h2>这一天加载失败</h2>
          <p>{itinerary.message}</p>
          <button
            className="button button--primary"
            type="button"
            onClick={() => setItineraryAttempt((attempt) => attempt + 1)}
          >
            重试加载
          </button>
        </section>
      )}

      {itineraryData !== null && selectedDay !== null && (
        <>
          <section className="day-intro" aria-labelledby="day-title">
            <p className="day-date">{formatDate(selectedDay.date)}</p>
            <h2 id="day-title">{selectedDay.title}</h2>
            {selectedDay.summary && <p>{selectedDay.summary}</p>}
          </section>

          <section className="today-dashboard" aria-label="今日概览">
            <article className="progress-card">
              <div className="metric-heading">
                <span>完成进度</span>
                <strong>
                  {completedCount} / {totalCount}
                </strong>
              </div>
              <div
                className="progress-track"
                role="progressbar"
                aria-label="完成进度"
                aria-valuemin={0}
                aria-valuemax={100}
                aria-valuenow={Math.round(progress)}
              >
                <span style={{ width: `${progress}%` }} />
              </div>
            </article>

            <article className="next-card">
              <p className="eyebrow">下一站</p>
              {nextItem === null ? (
                <p className="next-empty">当天没有未开始的安排。</p>
              ) : (
                <>
                  <h3>{nextItem.title}</h3>
                  <p className="next-time">{timeRange(nextItem)}</p>
                  {nextItem.place?.address && <p>{nextItem.place.address}</p>}
                  <NavigationAction item={nextItem} />
                </>
              )}
            </article>
          </section>

          {fixedItems.length > 0 && (
            <section className="fixed-times" aria-labelledby="fixed-title">
              <div className="section-heading">
                <div>
                  <p className="eyebrow">请勿错过</p>
                  <h2 id="fixed-title">重要固定时间</h2>
                </div>
              </div>
              <ul>
                {fixedItems.map((item) => (
                  <li key={item.id}>
                    <strong>{timeRange(item)}</strong>
                    <span>{item.title}</span>
                  </li>
                ))}
              </ul>
            </section>
          )}

          {saveState.phase !== 'idle' && (
            <section
              className={`save-feedback save-feedback--${saveState.phase}`}
              role={saveState.phase === 'error' ? 'alert' : 'status'}
              aria-live="polite"
            >
              <p>{saveState.message}</p>
              {failedDelete !== null && (
                <div className="save-feedback__actions">
                  {canReconcileDelete && (
                    <button
                      className="button button--quiet"
                      type="button"
                      onClick={() => recheckDelete(failedDelete)}
                      disabled={isPending}
                    >
                      重新核对
                    </button>
                  )}
                  <button
                    className="button button--quiet"
                    type="button"
                    onClick={() =>
                      void removeItem(failedDelete, false)
                    }
                    disabled={isPending}
                  >
                    重试删除
                  </button>
                </div>
                )}
            </section>
          )}

          <section className="timeline-section" aria-labelledby="timeline-title">
            <div className="section-heading">
              <div>
                <p className="eyebrow">按顺序执行</p>
                <h2 id="timeline-title">当天时间线</h2>
              </div>
              <span className="order-version">
                顺序版本 {itineraryData.order_version}
              </span>
            </div>

            {itineraryData.items.length === 0 ? (
              <div className="timeline-empty">
                <p>这一天还没有安排。</p>
              </div>
            ) : (
              <ol className="timeline-list">
                {itineraryData.items.map((item) => (
                  <li
                    className={`timeline-item timeline-item--${item.time_mode}`}
                    key={item.id}
                  >
                    <span className="timeline-number" aria-hidden="true">
                      {item.position + 1}
                    </span>
                    <article>
                      <div className="timeline-meta">
                        <strong
                          className={
                            item.time_mode === 'fixed' ? 'fixed-time' : ''
                          }
                        >
                          {item.time_mode === 'fixed' && '固定 · '}
                          {timeRange(item)}
                        </strong>
                        <span className={`status status--${item.status}`}>
                          {statusLabel(item)}
                        </span>
                      </div>
                      <h3>{item.title}</h3>
                      {item.place && (
                        <p className="place-line">
                          {item.place.name}
                          {item.place.address ? ` · ${item.place.address}` : ''}
                        </p>
                      )}
                      {item.description && <p>{item.description}</p>}
                      {item.user_note && (
                        <p className="user-note">备注：{item.user_note}</p>
                      )}
                      <NavigationAction item={item} />
                      <div className="item-actions">
                        <button
                          className="button button--quiet"
                          type="button"
                          onClick={() => {
                            setActiveForm({ kind: 'edit', item })
                            setSaveState({ phase: 'idle' })
                          }}
                          disabled={isPending}
                        >
                          编辑
                        </button>
                        <button
                          className="button button--danger"
                          type="button"
                          onClick={() =>
                            void removeItem(
                              { dayId: selectedDayId, item },
                              true,
                            )
                          }
                          disabled={isPending}
                        >
                          删除
                        </button>
                      </div>
                    </article>
                  </li>
                ))}
              </ol>
            )}

            <button
              className="button button--primary button--full"
              type="button"
              onClick={openCreateForm}
              disabled={isPending || activeForm !== null}
            >
              添加到当天末尾
            </button>
          </section>

          {activeForm !== null && (
            <section className="form-section" aria-label="行程编辑表单">
              <ItineraryForm
                key={
                  activeForm.kind === 'create'
                    ? activeForm.itemId
                    : activeForm.item.id
                }
                item={activeForm.kind === 'edit' ? activeForm.item : undefined}
                places={places}
                isSaving={isPending}
                isRetry={saveState.phase === 'error'}
                errorMessage={
                  saveState.phase === 'error' ? saveState.message : undefined
                }
                onCancel={() => {
                  setActiveForm(null)
                  setSaveState({ phase: 'idle' })
                }}
                onSubmit={saveItem}
              />
            </section>
          )}
        </>
      )}
    </main>
  )
}
