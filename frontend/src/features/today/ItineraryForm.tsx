import { type FormEvent, useState } from 'react'

import type {
  EditableItemPayload,
  ItineraryItem,
  Place,
  Priority,
  TimeMode,
} from './types'

interface FormDraft {
  placeId: string
  title: string
  itemType: string
  plannedStart: string
  plannedEnd: string
  durationMinutes: string
  timeMode: TimeMode
  priority: Priority
  description: string
  userNote: string
}

interface ItineraryFormProps {
  item?: ItineraryItem
  places: Place[]
  isSaving: boolean
  isRetry: boolean
  errorMessage?: string
  onCancel: () => void
  onSubmit: (payload: EditableItemPayload) => Promise<void>
}

const knownItemTypes = [
  { value: 'place', label: '地点' },
  { value: 'task', label: '任务' },
  { value: 'transport', label: '交通' },
]

function initialDraft(item?: ItineraryItem): FormDraft {
  return {
    placeId: item?.place_id ?? '',
    title: item?.title ?? '',
    itemType: item?.item_type ?? 'task',
    plannedStart: item?.planned_start ?? '',
    plannedEnd: item?.planned_end ?? '',
    durationMinutes:
      item?.duration_minutes === null || item?.duration_minutes === undefined
        ? ''
        : String(item.duration_minutes),
    timeMode: item?.time_mode ?? 'flexible',
    priority: item?.priority ?? 'core',
    description: item?.description ?? '',
    userNote: item?.user_note ?? '',
  }
}

function canonicalTime(value: string): string | null {
  if (!value) {
    return null
  }
  return value.length === 5 ? `${value}:00` : value
}

function optionalText(value: string): string | null {
  return value.trim().length > 0 ? value : null
}

export default function ItineraryForm({
  item,
  places,
  isSaving,
  isRetry,
  errorMessage,
  onCancel,
  onSubmit,
}: ItineraryFormProps) {
  const [draft, setDraft] = useState<FormDraft>(() => initialDraft(item))
  const [localError, setLocalError] = useState<string | null>(null)
  const isKnownType = knownItemTypes.some(
    (itemType) => itemType.value === draft.itemType,
  )

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const duration = draft.durationMinutes
      ? Number(draft.durationMinutes)
      : null
    if (
      duration !== null &&
      (!Number.isInteger(duration) || duration < 0)
    ) {
      setLocalError('预计停留时间必须是大于或等于 0 的整数。')
      return
    }

    const plannedStart = canonicalTime(draft.plannedStart)
    const plannedEnd = canonicalTime(draft.plannedEnd)
    if (
      plannedStart !== null &&
      plannedEnd !== null &&
      plannedStart > plannedEnd
    ) {
      setLocalError('结束时间不能早于开始时间。')
      return
    }

    setLocalError(null)
    await onSubmit({
      place_id: draft.placeId || null,
      title: draft.title.trim(),
      item_type: draft.itemType.trim(),
      planned_start: plannedStart,
      planned_end: plannedEnd,
      duration_minutes: duration,
      time_mode: draft.timeMode,
      priority: draft.priority,
      description: optionalText(draft.description),
      user_note: optionalText(draft.userNote),
    })
  }

  return (
    <form className="item-form" onSubmit={(event) => void handleSubmit(event)}>
      <div className="section-heading">
        <div>
          <p className="eyebrow">{item ? '编辑安排' : '新增安排'}</p>
          <h2>{item ? item.title : '添加到当天末尾'}</h2>
        </div>
        <button
          className="button button--quiet"
          type="button"
          onClick={onCancel}
          disabled={isSaving}
        >
          取消
        </button>
      </div>

      <div className="form-grid">
        <label className="field field--wide">
          <span>标题</span>
          <input
            required
            value={draft.title}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                title: event.target.value,
              }))
            }
            placeholder="例如：退房并寄存行李"
            disabled={isSaving}
          />
        </label>

        <label className="field">
          <span>类型</span>
          <select
            value={draft.itemType}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                itemType: event.target.value,
              }))
            }
            disabled={isSaving}
          >
            {!isKnownType && (
              <option value={draft.itemType}>{draft.itemType}</option>
            )}
            {knownItemTypes.map((itemType) => (
              <option key={itemType.value} value={itemType.value}>
                {itemType.label}
              </option>
            ))}
          </select>
        </label>

        <label className="field">
          <span>关联地点（可选）</span>
          <select
            value={draft.placeId}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                placeId: event.target.value,
              }))
            }
            disabled={isSaving}
          >
            <option value="">无地点任务</option>
            {places.map((place) => (
              <option key={place.id} value={place.id}>
                {place.name}
              </option>
            ))}
          </select>
        </label>

        <label className="field">
          <span>时间模式</span>
          <select
            value={draft.timeMode}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                timeMode: event.target.value as TimeMode,
              }))
            }
            disabled={isSaving}
          >
            <option value="flexible">弹性顺序</option>
            <option value="suggested">建议时间</option>
            <option value="fixed">固定时间</option>
          </select>
        </label>

        <label className="field">
          <span>优先级</span>
          <select
            value={draft.priority}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                priority: event.target.value as Priority,
              }))
            }
            disabled={isSaving}
          >
            <option value="core">核心</option>
            <option value="optional">可选</option>
          </select>
        </label>

        <label className="field">
          <span>开始时间（可选）</span>
          <input
            type="time"
            step="1"
            value={draft.plannedStart}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                plannedStart: event.target.value,
              }))
            }
            disabled={isSaving}
          />
        </label>

        <label className="field">
          <span>结束时间（可选）</span>
          <input
            type="time"
            step="1"
            value={draft.plannedEnd}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                plannedEnd: event.target.value,
              }))
            }
            disabled={isSaving}
          />
        </label>

        <label className="field">
          <span>预计停留（分钟）</span>
          <input
            type="number"
            min="0"
            step="1"
            inputMode="numeric"
            value={draft.durationMinutes}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                durationMinutes: event.target.value,
              }))
            }
            disabled={isSaving}
          />
        </label>

        <label className="field field--wide">
          <span>说明（可选）</span>
          <textarea
            rows={3}
            value={draft.description}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                description: event.target.value,
              }))
            }
            disabled={isSaving}
          />
        </label>

        <label className="field field--wide">
          <span>我的备注（可选）</span>
          <textarea
            rows={3}
            value={draft.userNote}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                userNote: event.target.value,
              }))
            }
            disabled={isSaving}
          />
        </label>
      </div>

      {(localError || errorMessage) && (
        <p className="form-error" role="alert">
          {localError ?? errorMessage}
        </p>
      )}

      <button
        className="button button--primary button--full"
        type="submit"
        disabled={isSaving}
      >
        {isSaving ? '保存中…' : isRetry ? '重试保存' : '保存行程'}
      </button>
    </form>
  )
}
