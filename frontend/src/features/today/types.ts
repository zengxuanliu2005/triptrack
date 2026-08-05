export type TimeMode = 'fixed' | 'suggested' | 'flexible'
export type Priority = 'core' | 'optional'
export type ItineraryStatus = 'planned' | 'completed' | 'skipped'

export interface Trip {
  id: string
  name: string
  summary: string | null
  start_date: string
  end_date: string
  timezone: string
  created_at: string
  updated_at: string
}

export interface Day {
  id: string
  trip_id: string
  date: string
  title: string
  summary: string | null
  position: number
  order_version: number
  created_at: string
  updated_at: string
}

export interface Place {
  id: string
  name: string
  type: string
  address: string | null
  longitude: number | null
  latitude: number | null
  amap_poi_id: string | null
  navigation_note: string | null
  description: string | null
  needs_location_review: boolean
  created_at: string
  updated_at: string
}

export interface ItineraryItem {
  id: string
  day_id: string
  place_id: string | null
  title: string
  item_type: string
  position: number
  planned_start: string | null
  planned_end: string | null
  duration_minutes: number | null
  time_mode: TimeMode
  priority: Priority
  status: ItineraryStatus
  description: string | null
  user_note: string | null
  rating: number | null
  skip_reason: string | null
  actual_duration_minutes: number | null
  created_at: string
  updated_at: string
  place: Place | null
}

export interface DayItinerary {
  day: Day
  order_version: number
  items: ItineraryItem[]
}

export interface EditableItemPayload {
  place_id: string | null
  title: string
  item_type: string
  planned_start: string | null
  planned_end: string | null
  duration_minutes: number | null
  time_mode: TimeMode
  priority: Priority
  description: string | null
  user_note: string | null
}

export interface CreateItemPayload extends EditableItemPayload {
  id: string
}

export interface ItineraryMutation {
  item: ItineraryItem | null
  itinerary: DayItinerary
}
