import {
  cleanup,
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'

import TodayPage from './TodayPage'
import type {
  Day,
  DayItinerary,
  ItineraryItem,
  Place,
  Trip,
} from './types'

const TIMESTAMP = '2026-08-04T00:00:00.000Z'
const TRIP_ID = '10000000-0000-4000-8000-000000000001'
const DAY_ONE_ID = '20000000-0000-4000-8000-000000000001'
const DAY_TWO_ID = '20000000-0000-4000-8000-000000000002'
const VERIFIED_PLACE_ID = '30000000-0000-4000-8000-000000000001'
const REVIEW_PLACE_ID = '30000000-0000-4000-8000-000000000002'
const FIXED_ITEM_ID = '40000000-0000-4000-8000-000000000001'
const NEXT_ITEM_ID = '40000000-0000-4000-8000-000000000002'
const TASK_ITEM_ID = '40000000-0000-4000-8000-000000000003'
const NEW_ITEM_ID = '40000000-0000-4000-8000-000000000004'

const trip: Trip = {
  id: TRIP_ID,
  name: '测试家庭旅行',
  summary: '松弛地走完每一天',
  start_date: '2026-08-04',
  end_date: '2026-08-05',
  timezone: 'Asia/Shanghai',
  created_at: TIMESTAMP,
  updated_at: TIMESTAMP,
}

const days: Day[] = [
  {
    id: DAY_ONE_ID,
    trip_id: TRIP_ID,
    date: '2026-08-04',
    title: '抵达与散步',
    summary: '第一天慢慢来',
    position: 0,
    order_version: 7,
    created_at: TIMESTAMP,
    updated_at: TIMESTAMP,
  },
  {
    id: DAY_TWO_ID,
    trip_id: TRIP_ID,
    date: '2026-08-05',
    title: '第二天主题',
    summary: null,
    position: 1,
    order_version: 2,
    created_at: TIMESTAMP,
    updated_at: TIMESTAMP,
  },
]

const verifiedPlace: Place = {
  id: VERIFIED_PLACE_ID,
  name: '已核实车站',
  type: 'station',
  address: '测试地址 1 号',
  longitude: 102.7001,
  latitude: 25.0401,
  amap_poi_id: null,
  navigation_note: null,
  description: null,
  needs_location_review: false,
  created_at: TIMESTAMP,
  updated_at: TIMESTAMP,
}

const reviewPlace: Place = {
  id: REVIEW_PLACE_ID,
  name: '待核实地点',
  type: 'place',
  address: '待核实地址',
  longitude: null,
  latitude: null,
  amap_poi_id: null,
  navigation_note: null,
  description: null,
  needs_location_review: true,
  created_at: TIMESTAMP,
  updated_at: TIMESTAMP,
}

function item(
  overrides: Partial<ItineraryItem> & Pick<ItineraryItem, 'id' | 'title'>,
): ItineraryItem {
  const { id, title, ...remainingOverrides } = overrides
  return {
    id,
    day_id: DAY_ONE_ID,
    place_id: null,
    title,
    item_type: 'task',
    position: 0,
    planned_start: null,
    planned_end: null,
    duration_minutes: null,
    time_mode: 'flexible',
    priority: 'core',
    status: 'planned',
    description: null,
    user_note: null,
    rating: null,
    skip_reason: null,
    actual_duration_minutes: null,
    created_at: TIMESTAMP,
    updated_at: TIMESTAMP,
    place: null,
    ...remainingOverrides,
  }
}

const fixedItem = item({
  id: FIXED_ITEM_ID,
  title: '固定动车',
  item_type: 'transport',
  position: 0,
  planned_start: '08:00:00',
  planned_end: '09:00:00',
  duration_minutes: 60,
  time_mode: 'fixed',
  status: 'completed',
  place_id: VERIFIED_PLACE_ID,
  place: verifiedPlace,
})

const nextItem = item({
  id: NEXT_ITEM_ID,
  title: '待核实下一站',
  item_type: 'place',
  position: 1,
  planned_start: '10:00:00',
  planned_end: '11:00:00',
  duration_minutes: 60,
  time_mode: 'suggested',
  priority: 'optional',
  place_id: REVIEW_PLACE_ID,
  place: reviewPlace,
})

const taskItem = item({
  id: TASK_ITEM_ID,
  title: '寄存行李',
  position: 2,
  description: '无地点任务',
})

const dayOneItinerary: DayItinerary = {
  day: days[0],
  order_version: 7,
  items: [fixedItem, nextItem, taskItem],
}

const dayTwoItinerary: DayItinerary = {
  day: days[1],
  order_version: 2,
  items: [
    item({
      id: '40000000-0000-4000-8000-000000000005',
      day_id: DAY_TWO_ID,
      title: '第二天安排',
    }),
  ],
}

type OverrideResponse = Response | Promise<Response> | undefined
type RequestOverride = (
  path: string,
  init: RequestInit | undefined,
) => OverrideResponse

function jsonResponse(payload: unknown, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

function installFetch(override?: RequestOverride) {
  const fetchMock = vi.fn(
    async (input: RequestInfo | URL, init?: RequestInit): Promise<Response> => {
      const path = String(input)
      const overridden = override?.(path, init)
      if (overridden !== undefined) {
        return overridden
      }
      if (path === '/api/trips/current') {
        return jsonResponse(trip)
      }
      if (path === `/api/trips/${TRIP_ID}/days`) {
        return jsonResponse(days)
      }
      if (path === '/api/places') {
        return jsonResponse([verifiedPlace, reviewPlace])
      }
      if (path === `/api/days/${DAY_ONE_ID}/itinerary`) {
        return jsonResponse(dayOneItinerary)
      }
      if (path === `/api/days/${DAY_TWO_ID}/itinerary`) {
        return jsonResponse(dayTwoItinerary)
      }
      return jsonResponse({ detail: 'Not Found' }, 404)
    },
  )
  vi.stubGlobal('fetch', fetchMock)
  return fetchMock
}

function requestBodies(fetchMock: ReturnType<typeof installFetch>) {
  return fetchMock.mock.calls
    .map(([, init]) => init?.body)
    .filter((body): body is string => typeof body === 'string')
    .map((body) => JSON.parse(body) as Record<string, unknown>)
}

async function deleteButtonFor(title: string): Promise<HTMLButtonElement> {
  const timelineHeading = await screen.findByRole('heading', {
    name: '当天时间线',
  })
  const timeline = timelineHeading.closest('section')
  expect(timeline).not.toBeNull()
  const itemHeading = within(timeline as HTMLElement).getByRole('heading', {
    name: title,
  })
  const itemCard = itemHeading.closest('article')
  expect(itemCard).not.toBeNull()
  return within(itemCard as HTMLElement).getByRole('button', {
    name: '删除',
  }) as HTMLButtonElement
}

afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
  vi.unstubAllGlobals()
})

describe('TodayPage', () => {
  it('renders progress, first planned stop, fixed time, and safe navigation', async () => {
    installFetch()

    render(<TodayPage today="2026-08-04" />)

    expect(
      await screen.findByRole('heading', { name: '测试家庭旅行' }),
    ).toBeDefined()
    expect(
      await screen.findByRole('heading', { name: '抵达与散步' }),
    ).toBeDefined()
    expect(screen.getAllByText('待核实下一站')).toHaveLength(2)
    expect(screen.getByText('1 / 3')).toBeDefined()
    expect(
      screen.getByRole('progressbar', { name: '完成进度' }).getAttribute(
        'aria-valuenow',
      ),
    ).toBe('33')
    expect(screen.getAllByText('08:00–09:00').length).toBeGreaterThan(0)
    expect(
      screen.getAllByText('位置待人工核实，暂不可导航').length,
    ).toBeGreaterThan(0)

    const navigationLinks = screen.getAllByRole('link', {
      name: '打开高德导航',
    })
    expect(navigationLinks).toHaveLength(1)
    const navigationUrl = new URL(
      navigationLinks[0].getAttribute('href') ?? '',
    )
    expect(navigationUrl.origin).toBe('https://uri.amap.com')
    expect(navigationUrl.pathname).toBe('/navigation')
    expect(navigationUrl.searchParams.get('to')).toBe(
      '102.7001,25.0401,已核实车站',
    )
    expect(navigationUrl.searchParams.get('callnative')).toBe('1')
  })

  it('shows an out-of-range empty state and opens the first trip day', async () => {
    const fetchMock = installFetch()

    render(<TodayPage today="2026-09-01" />)

    expect(
      await screen.findByRole('heading', { name: '今天不在旅行日期内' }),
    ).toBeDefined()
    expect(
      fetchMock.mock.calls.some(([input]) =>
        String(input).includes('/itinerary'),
      ),
    ).toBe(false)

    fireEvent.click(
      screen.getByRole('button', { name: /前往第一天/ }),
    )

    expect(
      await screen.findByRole('heading', { name: '抵达与散步' }),
    ).toBeDefined()
  })

  it('switches dates through the minimal day selector', async () => {
    installFetch()
    render(<TodayPage today="2026-08-04" />)
    await screen.findByRole('heading', { name: '抵达与散步' })

    fireEvent.change(screen.getByLabelText('查看日期'), {
      target: { value: DAY_TWO_ID },
    })

    expect(
      await screen.findByRole('heading', { name: '第二天主题' }),
    ).toBeDefined()
    expect(await screen.findAllByText('第二天安排')).toHaveLength(2)
  })

  it('keeps create input on failure and reuses the stable UUID on retry', async () => {
    let resolveCreate: ((response: Response) => void) | undefined
    let createAttempts = 0
    const pendingCreate = new Promise<Response>((resolve) => {
      resolveCreate = resolve
    })
    const createdItem = item({
      id: NEW_ITEM_ID,
      title: '失败后仍保留的咖啡店',
      item_type: 'place',
      position: 3,
      place_id: VERIFIED_PLACE_ID,
      place: verifiedPlace,
    })
    const createdItinerary: DayItinerary = {
      ...dayOneItinerary,
      day: { ...dayOneItinerary.day, order_version: 8 },
      order_version: 8,
      items: [...dayOneItinerary.items, createdItem],
    }
    const fetchMock = installFetch((path, init) => {
      if (
        path === `/api/days/${DAY_ONE_ID}/itinerary-items` &&
        init?.method === 'POST'
      ) {
        createAttempts += 1
        if (createAttempts === 1) {
          return pendingCreate
        }
        return jsonResponse({ item: createdItem, itinerary: createdItinerary })
      }
      return undefined
    })

    render(
      <TodayPage today="2026-08-04" createId={() => NEW_ITEM_ID} />,
    )
    await screen.findByRole('heading', { name: '当天时间线' })
    fireEvent.click(
      screen.getByRole('button', { name: '添加到当天末尾' }),
    )
    fireEvent.change(screen.getByLabelText('标题'), {
      target: { value: '失败后仍保留的咖啡店' },
    })
    fireEvent.change(screen.getByLabelText('类型'), {
      target: { value: 'place' },
    })
    fireEvent.change(screen.getByLabelText('关联地点（可选）'), {
      target: { value: VERIFIED_PLACE_ID },
    })
    fireEvent.click(screen.getByRole('button', { name: '保存行程' }))

    expect(
      await screen.findByRole('button', { name: '保存中…' }),
    ).toBeDefined()
    resolveCreate?.(
      jsonResponse(
        {
          error: {
            code: 'database_unavailable',
            message: '数据库暂时繁忙，请重试。',
            retryable: true,
          },
        },
        500,
      ),
    )

    expect(
      await screen.findByRole('button', { name: '重试保存' }),
    ).toBeDefined()
    expect(
      (screen.getByLabelText('标题') as HTMLInputElement).value,
    ).toBe('失败后仍保留的咖啡店')
    fireEvent.click(screen.getByRole('button', { name: '重试保存' }))

    expect(await screen.findByText('行程已保存。')).toBeDefined()
    expect(await screen.findByText('失败后仍保留的咖啡店')).toBeDefined()
    const bodies = requestBodies(fetchMock)
    expect(bodies).toHaveLength(2)
    expect(bodies[0].id).toBe(NEW_ITEM_ID)
    expect(bodies[1].id).toBe(NEW_ITEM_ID)
    expect(bodies[1].place_id).toBe(VERIFIED_PLACE_ID)
  })

  it('keeps a no-place task draft when the save request is offline', async () => {
    let createAttempts = 0
    const createdTask = item({
      id: NEW_ITEM_ID,
      title: '断网后保留的退房任务',
      position: 3,
    })
    const createdItinerary: DayItinerary = {
      ...dayOneItinerary,
      day: { ...dayOneItinerary.day, order_version: 8 },
      order_version: 8,
      items: [...dayOneItinerary.items, createdTask],
    }
    const fetchMock = installFetch((path, init) => {
      if (
        path === `/api/days/${DAY_ONE_ID}/itinerary-items` &&
        init?.method === 'POST'
      ) {
        createAttempts += 1
        if (createAttempts === 1) {
          return Promise.reject(new TypeError('offline'))
        }
        return jsonResponse({ item: createdTask, itinerary: createdItinerary })
      }
      return undefined
    })

    render(
      <TodayPage today="2026-08-04" createId={() => NEW_ITEM_ID} />,
    )
    await screen.findByRole('heading', { name: '当天时间线' })
    fireEvent.click(
      screen.getByRole('button', { name: '添加到当天末尾' }),
    )
    fireEvent.change(screen.getByLabelText('标题'), {
      target: { value: '断网后保留的退房任务' },
    })
    fireEvent.click(screen.getByRole('button', { name: '保存行程' }))

    expect(
      await screen.findByRole('button', { name: '重试保存' }),
    ).toBeDefined()
    expect(
      (screen.getByLabelText('标题') as HTMLInputElement).value,
    ).toBe('断网后保留的退房任务')
    expect(
      screen.getAllByText('无法连接到 TripTrack，请检查网络后重试。').length,
    ).toBeGreaterThan(0)
    fireEvent.click(screen.getByRole('button', { name: '重试保存' }))

    expect(await screen.findByText('行程已保存。')).toBeDefined()
    const bodies = requestBodies(fetchMock)
    expect(bodies).toHaveLength(2)
    expect(bodies[0].id).toBe(NEW_ITEM_ID)
    expect(bodies[1].id).toBe(NEW_ITEM_ID)
    expect(bodies[1].place_id).toBeNull()
    expect(bodies[1].item_type).toBe('task')
  })

  it('edits title and fixed times without submitting order or status fields', async () => {
    let submittedBody: Record<string, unknown> | null = null
    const editedItem = item({
      ...nextItem,
      title: '编辑后的下一站',
      planned_start: '12:00:00',
      planned_end: '13:00:00',
      time_mode: 'fixed',
    })
    const editedItinerary: DayItinerary = {
      ...dayOneItinerary,
      items: [fixedItem, editedItem, taskItem],
    }
    installFetch((path, init) => {
      if (
        path.endsWith(`/itinerary-items/${NEXT_ITEM_ID}`) &&
        init?.method === 'PATCH'
      ) {
        submittedBody = JSON.parse(String(init.body)) as Record<string, unknown>
        return jsonResponse({ item: editedItem, itinerary: editedItinerary })
      }
      return undefined
    })

    render(<TodayPage today="2026-08-04" />)
    const timelineHeading = await screen.findByRole('heading', {
      name: '当天时间线',
    })
    const timeline = timelineHeading.closest('section')
    expect(timeline).not.toBeNull()
    const itemHeading = within(timeline as HTMLElement).getByRole('heading', {
      name: '待核实下一站',
    })
    const itemCard = itemHeading.closest('article')
    expect(itemCard).not.toBeNull()
    fireEvent.click(
      within(itemCard as HTMLElement).getByRole('button', { name: '编辑' }),
    )
    fireEvent.change(screen.getByLabelText('标题'), {
      target: { value: '编辑后的下一站' },
    })
    fireEvent.change(screen.getByLabelText('开始时间（可选）'), {
      target: { value: '12:00:00' },
    })
    fireEvent.change(screen.getByLabelText('结束时间（可选）'), {
      target: { value: '13:00:00' },
    })
    fireEvent.change(screen.getByLabelText('时间模式'), {
      target: { value: 'fixed' },
    })
    fireEvent.click(screen.getByRole('button', { name: '保存行程' }))

    expect(await screen.findByText('行程已保存。')).toBeDefined()
    await waitFor(() => {
      expect(
        within(timeline as HTMLElement).getByRole('heading', {
          name: '编辑后的下一站',
        }),
      ).toBeDefined()
    })
    expect(submittedBody).not.toBeNull()
    expect(submittedBody).not.toHaveProperty('position')
    expect(submittedBody).not.toHaveProperty('status')
    expect(screen.getByText('顺序版本 7')).toBeDefined()
  })

  it('requires delete confirmation and reflects the authoritative result', async () => {
    const confirm = vi
      .spyOn(window, 'confirm')
      .mockReturnValueOnce(false)
      .mockReturnValueOnce(true)
    let deleteCount = 0
    const deletedItinerary: DayItinerary = {
      ...dayOneItinerary,
      day: { ...dayOneItinerary.day, order_version: 8 },
      order_version: 8,
      items: [fixedItem, { ...taskItem, position: 1 }],
    }
    installFetch((path, init) => {
      if (
        path.endsWith(`/itinerary-items/${NEXT_ITEM_ID}`) &&
        init?.method === 'DELETE'
      ) {
        deleteCount += 1
        return jsonResponse({ item: null, itinerary: deletedItinerary })
      }
      return undefined
    })

    render(<TodayPage today="2026-08-04" />)
    const timelineHeading = await screen.findByRole('heading', {
      name: '当天时间线',
    })
    const timeline = timelineHeading.closest('section')
    expect(timeline).not.toBeNull()
    const heading = within(timeline as HTMLElement).getByRole('heading', {
      name: '待核实下一站',
    })
    const card = heading.closest('article')
    expect(card).not.toBeNull()
    const deleteButton = within(card as HTMLElement).getByRole('button', {
      name: '删除',
    })

    fireEvent.click(deleteButton)
    expect(deleteCount).toBe(0)
    expect(
      within(timeline as HTMLElement).getByRole('heading', {
        name: '待核实下一站',
      }),
    ).toBeDefined()

    fireEvent.click(deleteButton)

    expect(await screen.findByText('删除已确认，地点仍保留。')).toBeDefined()
    await waitFor(() => {
      expect(screen.queryByText('待核实下一站')).toBeNull()
    })
    expect(deleteCount).toBe(1)
    expect(confirm).toHaveBeenCalledTimes(2)
    expect(screen.getByText('顺序版本 8')).toBeDefined()
  })

  it('reconciles a lost DELETE response with an authoritative missing-item snapshot', async () => {
    vi.spyOn(window, 'confirm').mockReturnValue(true)
    let resolveReconciliation: ((response: Response) => void) | undefined
    const pendingReconciliation = new Promise<Response>((resolve) => {
      resolveReconciliation = resolve
    })
    let dayReads = 0
    let deleteAttempts = 0
    const deletedItinerary: DayItinerary = {
      ...dayOneItinerary,
      day: { ...dayOneItinerary.day, order_version: 8 },
      order_version: 8,
      items: [fixedItem, { ...taskItem, position: 1 }],
    }
    installFetch((path, init) => {
      if (path === `/api/days/${DAY_ONE_ID}/itinerary`) {
        dayReads += 1
        return dayReads === 1
          ? jsonResponse(dayOneItinerary)
          : pendingReconciliation
      }
      if (
        path.endsWith(`/itinerary-items/${NEXT_ITEM_ID}`) &&
        init?.method === 'DELETE'
      ) {
        deleteAttempts += 1
        return Promise.reject(new TypeError('response lost after commit'))
      }
      return undefined
    })

    render(<TodayPage today="2026-08-04" />)
    fireEvent.click(await deleteButtonFor('待核实下一站'))

    expect(
      await screen.findByText('正在核对服务器状态…'),
    ).toBeDefined()
    resolveReconciliation?.(jsonResponse(deletedItinerary))

    expect(await screen.findByText('删除已确认，地点仍保留。')).toBeDefined()
    await waitFor(() => {
      expect(screen.queryByText('待核实下一站')).toBeNull()
    })
    expect(
      screen.queryByRole('button', { name: '重试删除' }),
    ).toBeNull()
    expect(deleteAttempts).toBe(1)
    expect(dayReads).toBe(2)
  })

  it('reconciles a successful DELETE 204 through the authoritative snapshot', async () => {
    vi.spyOn(window, 'confirm').mockReturnValue(true)
    let dayReads = 0
    let deleteAttempts = 0
    const deletedItinerary: DayItinerary = {
      ...dayOneItinerary,
      day: { ...dayOneItinerary.day, order_version: 8 },
      order_version: 8,
      items: [fixedItem, { ...taskItem, position: 1 }],
    }
    installFetch((path, init) => {
      if (path === `/api/days/${DAY_ONE_ID}/itinerary`) {
        dayReads += 1
        return jsonResponse(dayReads === 1 ? dayOneItinerary : deletedItinerary)
      }
      if (
        path.endsWith(`/itinerary-items/${NEXT_ITEM_ID}`) &&
        init?.method === 'DELETE'
      ) {
        deleteAttempts += 1
        return new Response(null, { status: 204 })
      }
      return undefined
    })

    render(<TodayPage today="2026-08-04" />)
    fireEvent.click(await deleteButtonFor('待核实下一站'))

    expect(await screen.findByText('删除已确认，地点仍保留。')).toBeDefined()
    expect(screen.queryByText('待核实下一站')).toBeNull()
    expect(
      screen.queryByRole('button', { name: '重试删除' }),
    ).toBeNull()
    expect(deleteAttempts).toBe(1)
    expect(dayReads).toBe(2)
  })

  it('reconciles a retry 404 when the authoritative snapshot confirms deletion', async () => {
    vi.spyOn(window, 'confirm').mockReturnValue(true)
    let dayReads = 0
    let deleteAttempts = 0
    const deletedItinerary: DayItinerary = {
      ...dayOneItinerary,
      day: { ...dayOneItinerary.day, order_version: 8 },
      order_version: 8,
      items: [fixedItem, { ...taskItem, position: 1 }],
    }
    installFetch((path, init) => {
      if (path === `/api/days/${DAY_ONE_ID}/itinerary`) {
        dayReads += 1
        return jsonResponse(dayReads < 3 ? dayOneItinerary : deletedItinerary)
      }
      if (
        path.endsWith(`/itinerary-items/${NEXT_ITEM_ID}`) &&
        init?.method === 'DELETE'
      ) {
        deleteAttempts += 1
        if (deleteAttempts === 1) {
          return Promise.reject(new TypeError('response lost after commit'))
        }
        return jsonResponse(
          {
            error: {
              code: 'not_found',
              message: 'Itinerary item not found',
              retryable: false,
            },
          },
          404,
        )
      }
      return undefined
    })

    render(<TodayPage today="2026-08-04" />)
    fireEvent.click(await deleteButtonFor('待核实下一站'))

    expect(
      await screen.findByText('服务器仍保留这条安排，删除未完成，可重试。'),
    ).toBeDefined()
    fireEvent.click(screen.getByRole('button', { name: '重试删除' }))

    expect(await screen.findByText('删除已确认，地点仍保留。')).toBeDefined()
    expect(screen.queryByText('待核实下一站')).toBeNull()
    expect(
      screen.queryByRole('button', { name: '重试删除' }),
    ).toBeNull()
    expect(deleteAttempts).toBe(2)
    expect(dayReads).toBe(3)
  })

  it('keeps the item and retry state when DELETE is 404 but the snapshot still contains it', async () => {
    vi.spyOn(window, 'confirm').mockReturnValue(true)
    let dayReads = 0
    installFetch((path, init) => {
      if (path === `/api/days/${DAY_ONE_ID}/itinerary`) {
        dayReads += 1
        return jsonResponse(dayOneItinerary)
      }
      if (
        path.endsWith(`/itinerary-items/${NEXT_ITEM_ID}`) &&
        init?.method === 'DELETE'
      ) {
        return jsonResponse(
          {
            error: {
              code: 'not_found',
              message: 'Itinerary item not found',
              retryable: false,
            },
          },
          404,
        )
      }
      return undefined
    })

    render(<TodayPage today="2026-08-04" />)
    fireEvent.click(await deleteButtonFor('待核实下一站'))

    expect(
      await screen.findByText('服务器仍保留这条安排，删除未完成，可重试。'),
    ).toBeDefined()
    expect(screen.getAllByText('待核实下一站')).toHaveLength(2)
    expect(screen.getByRole('button', { name: '重试删除' })).toBeDefined()
    expect(screen.queryByText('删除已确认，地点仍保留。')).toBeNull()
    expect(dayReads).toBe(2)
  })

  it('preserves the item and offers recheck or retry when authoritative reconciliation fails', async () => {
    vi.spyOn(window, 'confirm').mockReturnValue(true)
    let dayReads = 0
    let deleteAttempts = 0
    const deletedItinerary: DayItinerary = {
      ...dayOneItinerary,
      day: { ...dayOneItinerary.day, order_version: 8 },
      order_version: 8,
      items: [fixedItem, { ...taskItem, position: 1 }],
    }
    installFetch((path, init) => {
      if (path === `/api/days/${DAY_ONE_ID}/itinerary`) {
        dayReads += 1
        if (dayReads === 1) {
          return jsonResponse(dayOneItinerary)
        }
        if (dayReads === 2) {
          return Promise.reject(new TypeError('reconciliation offline'))
        }
        return jsonResponse(deletedItinerary)
      }
      if (
        path.endsWith(`/itinerary-items/${NEXT_ITEM_ID}`) &&
        init?.method === 'DELETE'
      ) {
        deleteAttempts += 1
        return Promise.reject(new TypeError('delete response uncertain'))
      }
      return undefined
    })

    render(<TodayPage today="2026-08-04" />)
    fireEvent.click(await deleteButtonFor('待核实下一站'))

    expect(
      await screen.findByText(
        '无法核对服务器状态：无法连接到 TripTrack，请检查网络后重试。',
      ),
    ).toBeDefined()
    expect(screen.getAllByText('待核实下一站')).toHaveLength(2)
    expect(screen.getByRole('button', { name: '重新核对' })).toBeDefined()
    expect(screen.getByRole('button', { name: '重试删除' })).toBeDefined()

    fireEvent.click(screen.getByRole('button', { name: '重新核对' }))

    expect(await screen.findByText('删除已确认，地点仍保留。')).toBeDefined()
    expect(screen.queryByText('待核实下一站')).toBeNull()
    expect(deleteAttempts).toBe(1)
    expect(dayReads).toBe(3)
  })

  it('does not apply an old-day reconciliation after switching dates', async () => {
    vi.spyOn(window, 'confirm').mockReturnValue(true)
    let resolveOldDayReconciliation: ((response: Response) => void) | undefined
    const oldDayReconciliation = new Promise<Response>((resolve) => {
      resolveOldDayReconciliation = resolve
    })
    let oldDayReads = 0
    const deletedItinerary: DayItinerary = {
      ...dayOneItinerary,
      day: { ...dayOneItinerary.day, order_version: 8 },
      order_version: 8,
      items: [fixedItem, { ...taskItem, position: 1 }],
    }
    installFetch((path, init) => {
      if (path === `/api/days/${DAY_ONE_ID}/itinerary`) {
        oldDayReads += 1
        return oldDayReads === 1
          ? jsonResponse(dayOneItinerary)
          : oldDayReconciliation
      }
      if (
        path.endsWith(`/itinerary-items/${NEXT_ITEM_ID}`) &&
        init?.method === 'DELETE'
      ) {
        return Promise.reject(new TypeError('delete response uncertain'))
      }
      return undefined
    })

    render(<TodayPage today="2026-08-04" />)
    fireEvent.click(await deleteButtonFor('待核实下一站'))
    expect(
      await screen.findByText('正在核对服务器状态…'),
    ).toBeDefined()

    const dateSelector = screen.getByLabelText('查看日期') as HTMLSelectElement
    expect(dateSelector.disabled).toBe(false)
    fireEvent.change(dateSelector, { target: { value: DAY_TWO_ID } })

    expect(
      await screen.findByRole('heading', { name: '第二天主题' }),
    ).toBeDefined()
    resolveOldDayReconciliation?.(jsonResponse(deletedItinerary))

    await waitFor(() => {
      expect((screen.getByLabelText('查看日期') as HTMLSelectElement).value).toBe(
        DAY_TWO_ID,
      )
      expect(screen.getAllByText('第二天安排')).toHaveLength(2)
    })
    expect(screen.queryByText('删除已确认，地点仍保留。')).toBeNull()
    expect(screen.queryByText('待核实下一站')).toBeNull()
  })
})
