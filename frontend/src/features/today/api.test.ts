import { afterEach, describe, expect, it, vi } from 'vitest'

import { getPlaces } from './api'

const TIMESTAMP = '2026-08-04T00:00:00.000Z'

function place(longitude: unknown, latitude: unknown, name: unknown = '测试地点') {
  return {
    id: '30000000-0000-4000-8000-000000000001',
    name,
    type: 'place',
    address: null,
    longitude,
    latitude,
    amap_poi_id: null,
    navigation_note: null,
    description: null,
    needs_location_review: false,
    created_at: TIMESTAMP,
    updated_at: TIMESTAMP,
  }
}

function installPayload(payload: unknown) {
  vi.stubGlobal(
    'fetch',
    vi.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: () => Promise.resolve(payload),
    } as Response),
  )
}

afterEach(() => {
  vi.unstubAllGlobals()
})

describe('Place API 坐标解码', () => {
  it('接受合法边界、常规坐标和成对为空的未定位地点', async () => {
    installPayload([
      place(0, 0),
      place(180, 90),
      place(-180, -90),
      place(102.7001, 25.0401),
      place(null, null),
    ])

    const places = await getPlaces()

    expect(places).toHaveLength(5)
    expect(places.map(({ longitude, latitude }) => [longitude, latitude])).toEqual(
      [
        [0, 0],
        [180, 90],
        [-180, -90],
        [102.7001, 25.0401],
        [null, null],
      ],
    )
  })

  it.each([
    [180.000001, 0],
    [-180.000001, 0],
    [0, 90.000001],
    [0, -90.000001],
    [181, 0],
    [-181, 0],
    [0, 91],
    [0, -91],
    [181, 91],
    [Number.NaN, 0],
    [Number.POSITIVE_INFINITY, 0],
    [Number.NEGATIVE_INFINITY, 0],
    ['102.7', 25],
    [null, 25],
    [102, null],
    [undefined, 25],
    [102, undefined],
  ])('拒绝无效服务端坐标 (%s, %s)', async (longitude, latitude) => {
    installPayload([place(longitude, latitude)])

    await expect(getPlaces()).rejects.toMatchObject({
      code: 'unexpected_response',
      retryable: true,
    })
  })

  it('拒绝空地点名而不是把坏响应转为可信 Place', async () => {
    installPayload([place(102, 25, '   ')])

    await expect(getPlaces()).rejects.toMatchObject({
      code: 'unexpected_response',
    })
  })
})
