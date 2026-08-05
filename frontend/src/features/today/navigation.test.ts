import { describe, expect, it } from 'vitest'

import { amapNavigationUrl, canNavigate } from './navigation'
import type { ItineraryItem } from './types'

function itemWithCoordinates(
  longitude: unknown,
  latitude: unknown,
  options: { name?: unknown; reviewed?: boolean } = {},
): ItineraryItem {
  return {
    place: {
      name: options.name ?? '测试地点',
      needs_location_review: options.reviewed === false,
      longitude,
      latitude,
    },
  } as unknown as ItineraryItem
}

describe('高德导航坐标防护', () => {
  it.each([
    [0, 0],
    [180, 90],
    [-180, -90],
    [102.7001, 25.0401],
  ])('允许已核实的合法坐标 (%s, %s)', (longitude, latitude) => {
    const item = itemWithCoordinates(longitude, latitude)

    expect(canNavigate(item)).toBe(true)
    const navigationUrl = amapNavigationUrl(item)
    expect(navigationUrl).not.toBeNull()
    expect(new URL(navigationUrl ?? '').searchParams.get('to')).toBe(
      `${longitude},${latitude},测试地点`,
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
  ])('拒绝越界坐标 (%s, %s)', (longitude, latitude) => {
    const item = itemWithCoordinates(longitude, latitude)

    expect(canNavigate(item)).toBe(false)
    expect(amapNavigationUrl(item)).toBeNull()
  })

  it.each([
    [Number.NaN, 0],
    [Number.POSITIVE_INFINITY, 0],
    [Number.NEGATIVE_INFINITY, 0],
    ['102.7', 25],
    [null, 25],
    [102, null],
    [undefined, 25],
    [102, undefined],
  ])('拒绝非有限、错误类型或缺失坐标 (%s, %s)', (longitude, latitude) => {
    const item = itemWithCoordinates(longitude, latitude)

    expect(canNavigate(item)).toBe(false)
    expect(amapNavigationUrl(item)).toBeNull()
  })

  it('拒绝未经核实或名称为空的地点', () => {
    expect(
      canNavigate(itemWithCoordinates(102, 25, { reviewed: false })),
    ).toBe(false)
    expect(
      canNavigate(itemWithCoordinates(102, 25, { name: '   ' })),
    ).toBe(false)
  })

  it('固定 scheme 并安全编码地点名中的参数字符', () => {
    const name = '中文 & = ? # 空 格'
    const navigationUrl = amapNavigationUrl(
      itemWithCoordinates(102.7001, 25.0401, { name }),
    )
    const url = new URL(navigationUrl ?? '')

    expect(url.protocol).toBe('https:')
    expect(url.origin).toBe('https://uri.amap.com')
    expect(url.pathname).toBe('/navigation')
    expect(url.searchParams.get('to')).toBe(`102.7001,25.0401,${name}`)
    expect(url.searchParams.get('mode')).toBe('car')
    expect(url.searchParams.get('src')).toBe('triptrack')
    expect(url.searchParams.get('coordinate')).toBe('gaode')
    expect(url.searchParams.get('callnative')).toBe('1')
    expect([...url.searchParams.keys()]).toEqual([
      'to',
      'mode',
      'src',
      'coordinate',
      'callnative',
    ])
  })
})
