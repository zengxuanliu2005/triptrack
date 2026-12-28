import SwiftUI
import TripCore
import UIKit

struct MovePicker: View {
    @ObservedObject var model: TravelModel
    let item: FieldStop
    @Environment(\.dismiss) private var dismiss
    @State private var selected: TripCore.Day?
    var body: some View {
        NavigationStack {
            List {
                if let state = model.state {
                    Section {
                        Button("移回想去", systemImage: "bookmark") {
                            dismiss()
                            model.move(item, to: nil, index: 0)
                        }
                    }
                    Section("选择日期") {
                        ForEach(state.plan.days) { day in
                            let rows = state.itinerary(day.id).filter { $0.id != item.id }
                            Button {
                                selected = day
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(day.date + " · " + day.city).font(.headline)
                                        Text(rows.isEmpty ? "暂无其他安排" : rows.map(\.title).joined(separator: " → "))
                                            .font(.footnote).lineLimit(2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if day.id == item.day { Text("当天").font(.caption).foregroundStyle(.teal) }
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.navigationTitle("移动到").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
                .navigationDestination(item: $selected) { day in
                    let rows = model.state?.itinerary(day.id).filter { $0.id != item.id } ?? []
                    List {
                        Section(day.date + " · " + day.city) {
                            Button(rows.isEmpty ? "设为第一站" : "在第一站之前") {
                                dismiss()
                                model.move(item, to: day, index: 0)
                            }
                            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                                Button("在「" + row.title + "」之后") {
                                    dismiss()
                                    model.move(item, to: day, index: i + 1)
                                }
                            }
                        }
                    }.navigationTitle("选择位置").navigationBarTitleDisplayMode(.inline)
                }
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}

// Geometry is registered by the actual rows, including the dates outside
// the UIKit scroll view. A drag never exports an identifier to another app.
struct MoveAnchor: UIViewRepresentable {
    let session: MoveSession
    var stop: FieldStop?
    var date: TripCore.Day?
    func makeUIView(context: Context) -> Marker {
        let view = Marker()
        view.isUserInteractionEnabled = false
        session.targets.add(view)
        return view
    }
    func updateUIView(_ view: Marker, context: Context) {
        view.item = stop
        view.day = date
    }
    final class Marker: UIView {
        var item: FieldStop?
        var day: TripCore.Day?
        var boundsInWindow: CGRect { convert(bounds, to: nil) }
    }
}

// UIKit's native context menu and SwiftUI's native drag interaction negotiate
// the long press together. The drag payload is opaque and only visible here.
private final class DragLifetime: @unchecked Sendable {
    let token = UUID()
    weak var session: MoveSession?
    init(_ session: MoveSession) { self.session = session }
    deinit {
        let token = self.token
        Task { @MainActor [weak session] in if session?.token == token { session?.cancel() } }
    }
}
@MainActor final class MoveSession: ObservableObject {
    static let type = "org.triptrack.mobile.local-stop"
    let slide = DaySwipe()
    let targets = NSHashTable<MoveAnchor.Marker>.weakObjects()
    @Published var item: FieldStop?
    @Published var preview: TripCore.Day?
    @Published var before: String?
    @Published var atEnd = false
    private var hoverTask: Task<Void, Never>?
    private var hoverID: String?
    fileprivate var token: UUID?
    private weak var model: TravelModel?

    func attach(to scroll: UIScrollView, model: TravelModel) {
        self.model = model
        slide.attach(scroll, to: self, model: model)
    }

    func begin(_ row: FieldStop) -> NSItemProvider {
        cancel()
        slide.close()
        let lifetime = DragLifetime(self)
        token = lifetime.token
        item = row
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: Self.type, visibility: .ownProcess) { done in
            done(Data(lifetime.token.uuidString.utf8), nil)
            return nil
        }
        return provider
    }

    func enter(day: TripCore.Day?, row: FieldStop?) {
        hoverTask?.cancel()
        hoverID = day?.id
        before = row?.id
        atEnd = row == nil && day == nil
        guard item != nil, let day else { return }
        hoverTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self, self.item != nil, self.hoverID == day.id else { return }
            self.preview = day
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }
    func leave(day: TripCore.Day?, row: FieldStop?) {
        if let day, hoverID == day.id {
            hoverTask?.cancel()
            hoverID = nil
        }
        if let row, before == row.id { before = nil }
        if day == nil && row == nil { atEnd = false }
    }
    func commit(day: TripCore.Day?, before row: FieldStop?) -> Bool {
        defer { cancel() }
        guard let model, let state = model.state, let item, let day = day ?? preview ?? model.day,
            state.itinerary(item.day).contains(item), item.id != row?.id
        else { return false }
        let rows = state.itinerary(day.id)
        let remaining = rows.filter { $0.id != item.id }
        if let row, !remaining.contains(row) { return false }
        let target = row.flatMap { remaining.firstIndex(of: $0) } ?? remaining.count
        if day.id == item.day && rows.firstIndex(of: item) == target { return true }
        model.move(item, to: day, index: target)
        return true
    }
    func cancel() {
        hoverTask?.cancel()
        hoverID = nil
        token = nil
        item = nil
        preview = nil
        before = nil
        atEnd = false
    }
}

struct StationDrop: DropDelegate {
    let session: MoveSession
    var date: TripCore.Day?
    var row: FieldStop?
    func validateDrop(info: DropInfo) -> Bool {
        session.item != nil && info.hasItemsConforming(to: [MoveSession.type])
    }
    func dropEntered(info: DropInfo) { session.enter(day: date, row: row) }
    func dropExited(info: DropInfo) { session.leave(day: date, row: row) }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        guard validateDrop(info: info) else { return false }
        return session.commit(day: date, before: row)
    }
}
