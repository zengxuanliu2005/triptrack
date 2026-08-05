import type { ItineraryItem } from './types'

function isNavigationCoordinate(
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

export function canNavigate(item: ItineraryItem): boolean {
  return (
    item.place !== null &&
    item.place.needs_location_review === false &&
    typeof item.place.name === 'string' &&
    item.place.name.trim().length > 0 &&
    isNavigationCoordinate(item.place.longitude, -180, 180) &&
    isNavigationCoordinate(item.place.latitude, -90, 90)
  )
}

export function amapNavigationUrl(item: ItineraryItem): string | null {
  if (!canNavigate(item) || item.place === null) {
    return null
  }

  const url = new URL('https://uri.amap.com/navigation')
  url.searchParams.set(
    'to',
    `${item.place.longitude},${item.place.latitude},${item.place.name}`,
  )
  url.searchParams.set('mode', 'car')
  url.searchParams.set('src', 'triptrack')
  url.searchParams.set('coordinate', 'gaode')
  url.searchParams.set('callnative', '1')
  return url.toString()
}
