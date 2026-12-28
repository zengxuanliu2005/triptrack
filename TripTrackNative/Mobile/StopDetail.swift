import MapKit
import SwiftUI
import TripCore

struct StopDetail: View {
    @ObservedObject var model: TravelModel
    let item: FieldStop
    @ObservedObject var paths: DayPaths
    @Environment(\.dismiss) private var dismiss
    @State private var bill: BillDraft?
    @State private var note: NoteDraft?
    @State var editing: Bool
    @State private var discard = false
    @State var changes: StopChanges
    @State var name: String
    @State var selection: Place?
    @State var day: String
    @State var index: Int
    @State var error = ""
    @FocusState var finding: Bool

    init(model: TravelModel, item: FieldStop, paths: DayPaths, startsEditing: Bool = false) {
        _editing = State(initialValue: startsEditing)
        self.model = model
        self.item = item
        self.paths = paths
        _changes = State(initialValue: StopChanges(item))
        _name = State(initialValue: item.title)
        _day = State(initialValue: item.day)
        _index = State(initialValue: model.rows.firstIndex(of: item) ?? 0)
    }

    @State private var navigating = false
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var copied = false
    var row: FieldStop { model.state?.stop(item.id) ?? item }
    private var costs: [FieldEvent] { model.state?.bills.filter { $0.station == item.id } ?? [] }

    var body: some View {
        NavigationStack {
            List {
                if let coordinate, !editing || (name == row.title && selection == nil) {
                    Section {
                        Map(
                            initialPosition: .region(
                                MKCoordinateRegion(
                                    center: coordinate, latitudinalMeters: 1000, longitudinalMeters: 1000)),
                            interactionModes: []
                        ) {
                            Marker(row.title, coordinate: coordinate).tint(.teal)
                        }.frame(height: 156).listRowInsets(EdgeInsets()).id(row.point)
                    }
                }
                if editing {
                    editFields
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(row.title).font(.title2.bold()).textSelection(.enabled)
                            if !row.address.isEmpty {
                                Button {
                                    UIPasteboard.general.string = row.address
                                    copied = true
                                } label: {
                                    HStack {
                                        Text(row.address).font(.subheadline).foregroundStyle(.secondary)
                                        Spacer()
                                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                    }
                                }.buttonStyle(.borderless).accessibilityHint("复制地址")
                            }
                        }
                        LabeledContent(row.mode.title, value: row.label)
                        if let state = model.state, let day = model.day {
                            let t = state.timings(
                                model.rows, start: day.startMinute,
                                estimates: paths.route?.rows == model.rows ? paths.estimates : [:])[item.id]
                            if let arrival = t?.arrival, let departure = t?.departure {
                                LabeledContent(
                                    row.fixed == nil ? "预计时间" : "固定到达",
                                    value: Dates.clock(arrival) + " – " + Dates.clock(departure))
                            }
                        }
                        if !row.memo.isEmpty { Text(row.memo).textSelection(.enabled) }
                        Button("导航", systemImage: "location.fill") { navigating = true }
                    }
                }
                StopNotes(model: model, item: row, note: $note).disabled(editing)
                Section {
                    ForEach(costs) { event in
                        if let record = event.bill {
                            Button {
                                bill = BillDraft(stop: item.id, previous: event)
                            } label: {
                                LabeledContent(record.category, value: Money.show(record.signed, record.currency))
                            }.foregroundStyle(.primary)
                        }
                    }
                    let totals = Dictionary(grouping: costs.compactMap(\.bill), by: \.currency)
                    ForEach(totals.keys.sorted(), id: \.self) { currency in
                        let sum = (totals[currency] ?? []).reduce(0) { $0 + $1.signed }
                        LabeledContent("合计", value: Money.show(sum, currency)).font(.headline)
                    }
                    Button("记一笔", systemImage: "plus") { bill = BillDraft(stop: item.id) }
                } header: {
                    Text("消费 · \(costs.count) 笔")
                }
                .disabled(editing)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("地点详情").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(editing ? "取消" : "关闭") {
                        if editing {
                            if dirty { discard = true } else { editing = false }
                        } else {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if editing {
                        Button("保存") { save() }.disabled(
                            name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || !(1...1440).contains(changes.duration))
                    } else {
                        Button("编辑") { startEditing() }
                    }
                }
            }
            .interactiveDismissDisabled(editing && dirty)
            .alert("放弃未保存的修改？", isPresented: $discard) {
                Button("继续编辑", role: .cancel) {}
                Button("放弃修改", role: .destructive) {
                    finding = false
                    editing = false
                }
            }
            .task(id: row) {
                let target = row
                copied = false
                coordinate = paths.route?.rows == model.rows ? paths.pins[target.id] : nil
                if coordinate == nil {
                    let matched = await DayPaths.pin(target, city: model.day?.city ?? "")
                    if !Task.isCancelled { coordinate = matched }
                }
            }
        }
        .sheet(item: $bill) { BillForm(model: model, draft: $0) }
        .sheet(item: $note) { NoteForm(model: model, draft: $0) }
        .sheet(isPresented: $navigating) { DirectionSheet(model: model, item: row) }
    }
}

struct StopJournal: View {
    @ObservedObject var model: TravelModel
    let item: FieldStop
    @State private var note: NoteDraft?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List { StopNotes(model: model, item: item, note: $note) }
                .navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }.sheet(item: $note) { NoteForm(model: model, draft: $0) }
    }
}
private struct StopNotes: View {
    @ObservedObject var model: TravelModel
    let item: FieldStop
    @Binding var note: NoteDraft?
    private var records: [FieldEvent] { model.state?.notes.filter { $0.station == item.id } ?? [] }
    var body: some View {
        Section {
            ForEach(records) { event in
                if let record = event.note {
                    VStack(alignment: .leading, spacing: 9) {
                        if record.rating > 0 {
                            Text(String(repeating: "★", count: record.rating)).foregroundStyle(.orange)
                        }
                        if !record.text.isEmpty { Text(record.text).textSelection(.enabled) }
                        if !record.photos.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack {
                                    ForEach(record.photos) { photo in PhotoTile(asset: photo, model: model) }
                                }
                            }
                        }
                        Button("编辑记录") { note = NoteDraft(stop: item.id, existing: event) }.font(.subheadline)
                            .buttonStyle(.borderless)
                    }
                }
            }
            Button("照片与简评", systemImage: "square.and.pencil") { note = NoteDraft(stop: item.id) }
        } header: {
            Text("记录")
        }
    }
}
