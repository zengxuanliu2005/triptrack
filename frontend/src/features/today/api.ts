import type {
  CreateItemPayload,
  Day,
  DayItinerary,
  EditableItemPayload,
  ItineraryItem,
  ItineraryMutation,
  Place,
  Priority,
  TimeMode,
  Trip,
} from './types'

type JsonRecord = Record<string, unknown>

const timeModes = new Set<TimeMode>(['fixed', 'suggested', 'flexible'])
const priorities = new Set<Priority>(['core', 'optional'])
const statuses = new Set(['planned', 'completed', 'skipped'])

export class ApiRequestError extends Error {
  readonly code: string
  readonly retryable: boolean
  readonly status: number | null

  constructor(
    message: string,
    options: {
      code: string
      retryable: boolean
      status: number | null
    },
  ) {
    super(message)
    this.name = 'ApiRequestError'
    this.code = options.code
    this.retryable = options.retryable
    this.status = options.status
  }
}

function isRecord(value: unknown): value is JsonRecord {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

function isNullableString(value: unknown): value is string | null {
  return value === null || typeof value === 'string'
}

function isNullableNumber(value: unknown): value is number | null {
  return value === null || (typeof value === 'number' && Number.isFinite(value))
}


function isCoordinateInRange(
  value: unknown,
  minimum: number,
  maximum: number,
): value is number {
  return (
    typeof value === 'number' &&
    Number.isFinite(value) &&
    value >= minimum &&
    value <= maximum
  )
}

function hasValidCoordinatePair(
  longitude: unknown,
  latitude: unknown,
): boolean {
  if (longitude === null || latitude === null) {
    return longitude === null && latitude === null
  }
  return (
    isCoordinateInRange(longitude, -180, 180) &&
    isCoordinateInRange(latitude, -90, 90)
  )
}

function isDay(value: unknown): value is Day {
  if (!isRecord(value)) {
    return false
  }
  return (
    typeof value.id === 'string' &&
    typeof value.trip_id === 'string' &&
    typeof value.date === 'string' &&
    typeof value.title === 'string' &&
    isNullableString(value.summary) &&
    Number.isInteger(value.position) &&
    Number.isInteger(value.order_version) &&
    typeof value.created_at === 'string' &&
    typeof value.updated_at === 'string'
  )
}

function isTrip(value: unknown): value is Trip {
  if (!isRecord(value)) {
    return false
  }
  return (
    typeof value.id === 'string' &&
    typeof value.name === 'string' &&
    isNullableString(value.summary) &&
    typeof value.start_date === 'string' &&
    typeof value.end_date === 'string' &&
    typeof value.timezone === 'string' &&
    typeof value.created_at === 'string' &&
    typeof value.updated_at === 'string'
  )
}

function isPlace(value: unknown): value is Place {
  if (!isRecord(value)) {
    return false
  }
  return (
    typeof value.id === 'string' &&
    typeof value.name === 'string' &&
    value.name.trim().length > 0 &&
    typeof value.type === 'string' &&
    isNullableString(value.address) &&
    hasValidCoordinatePair(value.longitude, value.latitude) &&
    isNullableString(value.amap_poi_id) &&
    isNullableString(value.navigation_note) &&
    isNullableString(value.description) &&
    typeof value.needs_location_review === 'boolean' &&
    typeof value.created_at === 'string' &&
    typeof value.updated_at === 'string'
  )
}

function isItineraryItem(value: unknown): value is ItineraryItem {
  if (!isRecord(value)) {
    return false
  }
  return (
    typeof value.id === 'string' &&
    typeof value.day_id === 'string' &&
    isNullableString(value.place_id) &&
    typeof value.title === 'string' &&
    typeof value.item_type === 'string' &&
    Number.isInteger(value.position) &&
    isNullableString(value.planned_start) &&
    isNullableString(value.planned_end) &&
    isNullableNumber(value.duration_minutes) &&
    typeof value.time_mode === 'string' &&
    timeModes.has(value.time_mode as TimeMode) &&
    typeof value.priority === 'string' &&
    priorities.has(value.priority as Priority) &&
    typeof value.status === 'string' &&
    statuses.has(value.status) &&
    isNullableString(value.description) &&
    isNullableString(value.user_note) &&
    isNullableNumber(value.rating) &&
    isNullableString(value.skip_reason) &&
    isNullableNumber(value.actual_duration_minutes) &&
    typeof value.created_at === 'string' &&
    typeof value.updated_at === 'string' &&
    (value.place === null || isPlace(value.place))
  )
}

function isDayItinerary(value: unknown): value is DayItinerary {
  return (
    isRecord(value) &&
    isDay(value.day) &&
    Number.isInteger(value.order_version) &&
    Array.isArray(value.items) &&
    value.items.every(isItineraryItem)
  )
}

function unexpectedPayload(): ApiRequestError {
  return new ApiRequestError('服务器返回了无法识别的数据。', {
    code: 'unexpected_response',
    retryable: true,
    status: null,
  })
}

function parseTrip(value: unknown): Trip {
  if (!isTrip(value)) {
    throw unexpectedPayload()
  }
  return value
}

function parseDays(value: unknown): Day[] {
  if (!Array.isArray(value) || !value.every(isDay)) {
    throw unexpectedPayload()
  }
  return value
}

function parsePlaces(value: unknown): Place[] {
  if (!Array.isArray(value) || !value.every(isPlace)) {
    throw unexpectedPayload()
  }
  return value
}

function parseItinerary(value: unknown): DayItinerary {
  if (!isDayItinerary(value)) {
    throw unexpectedPayload()
  }
  return value
}

function parseMutation(value: unknown): ItineraryMutation {
  if (
    !isRecord(value) ||
    (value.item !== null && !isItineraryItem(value.item)) ||
    !isDayItinerary(value.itinerary)
  ) {
    throw unexpectedPayload()
  }
  return value as unknown as ItineraryMutation
}

function apiErrorFromPayload(
  payload: unknown,
  status: number,
): ApiRequestError {
  if (isRecord(payload) && isRecord(payload.error)) {
    const error = payload.error
    const message =
      typeof error.message === 'string'
        ? error.message
        : `请求失败（${status}）`
    return new ApiRequestError(message, {
      code: typeof error.code === 'string' ? error.code : 'request_failed',
      retryable: error.retryable === true,
      status,
    })
  }
  return new ApiRequestError(`请求失败（${status}）。`, {
    code: 'request_failed',
    retryable: status >= 500,
    status,
  })
}

async function requestJson<Result>(
  path: string,
  parser: (value: unknown) => Result,
  init: RequestInit = {},
): Promise<Result> {
  try {
    const response = await fetch(path, {
      ...init,
      headers: {
        Accept: 'application/json',
        ...init.headers,
      },
    })
    let payload: unknown = null
    try {
      payload = await response.json()
    } catch {
      if (response.ok) {
        throw unexpectedPayload()
      }
    }
    if (!response.ok) {
      throw apiErrorFromPayload(payload, response.status)
    }
    return parser(payload)
  } catch (error) {
    if (error instanceof ApiRequestError) {
      throw error
    }
    if (error instanceof DOMException && error.name === 'AbortError') {
      throw error
    }
    throw new ApiRequestError('无法连接到 TripTrack，请检查网络后重试。', {
      code: 'network_error',
      retryable: true,
      status: null,
    })
  }
}

export function getCurrentTrip(signal?: AbortSignal): Promise<Trip> {
  return requestJson('/api/trips/current', parseTrip, { signal })
}

export function getTripDays(
  tripId: string,
  signal?: AbortSignal,
): Promise<Day[]> {
  return requestJson(`/api/trips/${tripId}/days`, parseDays, { signal })
}

export function getPlaces(signal?: AbortSignal): Promise<Place[]> {
  return requestJson('/api/places', parsePlaces, { signal })
}

export function getDayItinerary(
  dayId: string,
  signal?: AbortSignal,
): Promise<DayItinerary> {
  return requestJson(
    `/api/days/${dayId}/itinerary`,
    parseItinerary,
    { signal },
  )
}

export function createItineraryItem(
  dayId: string,
  payload: CreateItemPayload,
): Promise<ItineraryMutation> {
  return requestJson(
    `/api/days/${dayId}/itinerary-items`,
    parseMutation,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    },
  )
}

export function updateItineraryItem(
  dayId: string,
  itemId: string,
  payload: EditableItemPayload,
): Promise<ItineraryMutation> {
  return requestJson(
    `/api/days/${dayId}/itinerary-items/${itemId}`,
    parseMutation,
    {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    },
  )
}

export function deleteItineraryItem(
  dayId: string,
  itemId: string,
): Promise<ItineraryMutation> {
  return requestJson(
    `/api/days/${dayId}/itinerary-items/${itemId}`,
    parseMutation,
    { method: 'DELETE' },
  )
}
