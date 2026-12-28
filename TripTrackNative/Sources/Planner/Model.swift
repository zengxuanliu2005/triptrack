import Foundation
import SwiftUI
import TripCore

enum SectionID: String, CaseIterable, Identifiable {
    case plan = "行程"
    case proposals = "方案"
    case bookings = "预订"

    case favorites = "收藏"
    case journey = "实际行程"
    case calendar = "日历"
    case journal = "旅行记录"
    case ledger = "账本"
    case review = "待确认"
    case source = "素材箱"
    case mobile = "随身预览"
    static let sidebar: [SectionID] = [.plan, .favorites, .proposals, .calendar]
    var parent: SectionID {
        switch self {
        case .journey: return .plan
        case .review, .source: return .proposals
        case .ledger, .journal, .bookings: return .calendar
        default: return self
        }
    }
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .plan: return "calendar"
        case .proposals: return "square.stack.3d.up"
        case .bookings: return "ticket"
        case .favorites: return "bookmark"
        case .review: return "tray.and.arrow.down"
        case .source: return "doc.on.doc"
        case .journey: return "checkmark.circle"
        case .calendar: return "book"
        case .journal: return "photo.on.rectangle"
        case .ledger: return "creditcard"
        case .mobile: return "iphone"
        }
    }
}

@MainActor final class Planner: ObservableObject {
    let store: Store
    @Published var trips: [Trip] = []
    @Published var days: [Day] = []
    @Published var stops: [Stop] = []
    @Published var places: [Place] = []
    @Published var library: [Place] = []
    @Published var members: [Member] = []
    @Published var cities: [Destination] = []
    @Published var pending: [ReviewItem] = []
    @Published var materials: [URL] = []
    @Published var tripID = ""
    @Published private(set) var live: TravelModel?
    @Published var dayID = ""
    @Published var section = SectionID.plan
    @Published var selected: String?
    @Published var error: String?
    @Published var notice: String?
    @Published var newTrip = false
    @Published var editingTrip = false
    @Published var editItem: Stop?
    struct Insertion: Identifiable {
        let id = UUID()
        let before: String?
    }
    @Published var insertion: Insertion?
    private var noticeTask: Task<Void, Never>?
    var trip: Trip? { trips.first { $0.id == tripID } }
    var day: Day? { days.first { $0.id == dayID } }
    var dayNumber: Int { (days.firstIndex { $0.id == dayID } ?? 0) + 1 }
    func place(_ id: String) -> Place? { places.first { $0.id == id } }
    func stopTitle(_ id: String) -> String {
        guard let s = stops.first(where: { $0.id == id }) else { return "未命名" }
        return place(s.placeId)?.name ?? "未命名"
    }
    init(store: Store) throws {
        self.store = store
        try refresh()
    }
    func refresh() throws {
        trips = try store.trips().sorted {
            ($0.startDate ?? "", $0.endDate ?? "", $0.id) > ($1.startDate ?? "", $1.endDate ?? "", $1.id)
        }
        if trip == nil { tripID = trips.first(where: { $0.status != "archived" })?.id ?? trips.first?.id ?? "" }
        materials = try store.inboxFiles()
        library = try store.places()
        days = try store.days(tripID)
        if day == nil { dayID = days.first?.id ?? "" }
        places = try store.places(tripID)
        members = try store.members(tripID)
        cities = try store.destinations(tripID)
        stops = try store.stops(day: dayID)
        pending = try store.pending(tripID)
        if trip == nil {
            live = nil
        } else if live?.state?.plan.id != tripID {
            live = TravelModel(store: store, desktop: true, trip: tripID)
        } else if let live {
            live.refreshLocal()
        }
        if let live, !dayID.isEmpty && live.dayID != dayID { live.dayID = dayID }
        if !stops.contains(where: { $0.id == selected }) { selected = nil }
    }
    func switchTo(_ trip: Trip) {
        perform {
            tripID = trip.id
            dayID = ""
            if section == .mobile { section = .plan }
        }
    }
    func showDay(_ id: String) {
        perform {
            dayID = id
            section = .plan
        }
    }
    @discardableResult
    func perform(_ message: String? = nil, _ work: () throws -> Void) -> Bool {
        do {
            try work()
            try refresh()
            if let message { toast(message) }
            return true
        } catch let issue as TripError {
            error = issue.errorDescription
        } catch {
            self.error = "未能保存或刷新。请检查输入、剩余空间和资料目录权限。"
        }
        return false
    }
    func toast(_ message: String) {
        noticeTask?.cancel()
        notice = message
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled { self?.notice = nil }
        }
    }
    func add(_ place: Place, day: String? = nil, before: String? = nil) {
        perform("已加入行程") {
            let d = day ?? dayID
            guard !d.isEmpty else { throw TripError("请先设置旅行日期") }
            if places.contains(where: { $0.id == place.id }) {
                selected = try store.insert(trip: tripID, day: d, place: place.id, before: before)
            } else {
                selected = try store.savePlaceAndSchedule(
                    trip: tripID, name: place.name, city: place.city, category: place.category, address: place.address,
                    point: nil, day: d, before: before, merge: place.id)
            }
            dayID = d
            section = .plan
        }
    }
    func move(_ item: Stop, to day: String, before: String?) {
        perform("行程顺序已保存") {
            try store.move(item, day: day, before: before)
            selected = item.id
        }
    }
    func drop(_ payload: [String], day: String, before: String?) -> Bool {
        guard let first = payload.first else { return false }
        if let item = stops.first(where: { first == "stop/" + $0.id }) {
            move(item, to: day, before: before)
            return true
        }
        if let place = library.first(where: { first == "place/" + $0.id }) {
            add(place, day: day, before: before)
            return true
        }
        return false
    }
}

extension Color {
    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(
            nsColor: NSColor(
                name: nil,
                dynamicProvider: { appearance in
                    let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                    return NSColor(
                        srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                        blue: CGFloat(rgb & 255) / 255, alpha: 1)
                }))
    }
    static let ink = adaptive(0x182F32, 0xEAF5F3)
    static let slate = adaptive(0x54686C, 0xA7BABB)
    static let lagoon = adaptive(0x006D67, 0x61DBCA)
    static let solidTeal = adaptive(0x08746F, 0x096A67)
    static let tide = adaptive(0xD9F1EB, 0x153D3C)
    static let ember = adaptive(0xB3481D, 0xFFAB7C)
    static let linen = adaptive(0xF5F7F7, 0x171B1C)
    static let paper = adaptive(0xFFFFFF, 0x202526)
    static let rail = adaptive(0xEFF3F3, 0x141919)
    static let hairline = Color.primary.opacity(0.1)
}
extension View {
    func panel(_ radius: CGFloat = 13) -> some View {
        background(Color.paper, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.hairline, lineWidth: 0.8))
    }
    func pill(_ color: Color = .lagoon) -> some View {
        font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            .padding(.horizontal, 9).padding(.vertical, 4).background(color.opacity(0.09), in: Capsule())
    }
}
struct Primary: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 15).frame(minHeight: 34)
            .background(
                Color.solidTeal.opacity(configuration.isPressed ? 0.65 : 1), in: RoundedRectangle(cornerRadius: 9)
            )
            .contentShape(Rectangle())
    }
}
struct EmptyPanel: View {
    let icon: String
    let title: String
    let hint: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 26, weight: .medium)).foregroundStyle(Color.lagoon)
                .frame(width: 56, height: 56).background(Color.tide, in: Circle())
            Text(title).font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.ink)
            Text(hint).font(.callout).foregroundStyle(Color.slate).multilineTextAlignment(.center).lineSpacing(4)
        }.padding(24).frame(maxWidth: .infinity)
    }
}
