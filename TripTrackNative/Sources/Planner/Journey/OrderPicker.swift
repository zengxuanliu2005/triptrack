import SwiftUI
import TripCore

struct OrderPicker: View {
    @ObservedObject var model: TravelModel
    let day: String
    #if os(macOS)
        var plan: Planner?
    #endif
    var after: String?
    var first = false
    var success: (() -> Void)?
    var body: some View {
        if let state = model.state, !state.suggestions(day).isEmpty {
            Menu {
                ForEach(state.suggestions(day)) { s in
                    let done = s.added(in: state)
                    Button {
                        add([s], state)
                    } label: {
                        Label(
                            s.clock + " · " + s.label + " · " + s.place.name + (done ? "（已加入）" : ""),
                            systemImage: done ? "checkmark" : "plus")
                    }.disabled(done)
                }
                ForEach(state.reservations) { order in
                    let pair = state.suggestions(day).filter { $0.booking == order.id && !$0.added(in: state) }
                    if pair.count == 2 {
                        Button("一起加入 " + pair[0].place.name + " → " + pair[1].place.name) { add(pair, state) }
                    }
                }
            } label: {
                Label("从订单添加", systemImage: "ticket")
            }
            .accessibilityLabel("从订单快速添加")
        }
    }
    private func add(_ rows: [QuickStop], _ state: TravelState) {
        #if os(macOS)
            if let plan {
                plan.perform("已加入计划") { try plan.store.scheduleOrders(state, stops: rows) }
                return
            }
        #endif
        if model.action("已加入行程", { try model.store.addTickets(state, rows, after: after, first: first) }) { success?() }
    }
}

struct BookingList: View {
    @ObservedObject var model: TravelModel
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if let state = model.state {
                    ForEach(state.reservations) { b in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(
                                    systemName: b.category == "hotel"
                                        ? "bed.double.fill"
                                        : b.category == "flight"
                                            ? "airplane" : b.category == "train" ? "tram.fill" : "car.fill"
                                )
                                .foregroundStyle(.teal)
                                Text(b.name).font(.headline)
                                Spacer()
                                Text(b.type).font(.subheadline).foregroundStyle(.secondary)
                            }
                            ForEach(0..<2, id: \.self) { i in
                                HStack {
                                    Text(b.labels[i]).foregroundStyle(.secondary)
                                    Text(String(b.dates[i].suffix(5)) + " " + b.times[i]).monospacedDigit()
                                    if let id = (i == 0 ? b.origin : b.destination),
                                        let p = state.plan.places.first(where: { $0.id == id })
                                    {
                                        Text(p.name).lineLimit(2)
                                    }
                                }.font(.subheadline)
                            }
                            if let ref = b.reference, !ref.isEmpty {
                                Text("订单号 " + ref).font(.footnote).textSelection(.enabled)
                            }
                            let stops = b.suggestions(state.plan)
                            if stops.isEmpty { Text("尚无可加入的地点").font(.caption).foregroundStyle(.secondary) }
                            if stops.count == 2 && stops.allSatisfy({ !$0.added(in: state) }) {
                                Button(b.category == "hotel" ? "一起加入入住和退房" : "一起加入出发和到达") {
                                    if model.action("已加入两站", { try model.store.addTickets(state, stops) }) {
                                        model.dayID = stops[0].day
                                    }
                                }.buttonStyle(.bordered)
                            }
                            ForEach(stops) { s in
                                let done = s.added(in: state)
                                Button(done ? "已加入 · " + s.place.name : "＋ " + s.place.name) {
                                    if model.action("已加入行程", { try model.store.addTickets(state, [s]) }) {
                                        model.dayID = s.day
                                    }
                                }.disabled(done)
                            }
                        }.padding(16).background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 17))
                    }
                    if state.reservations.isEmpty { Text("暂无预订").foregroundStyle(.secondary) }
                }
            }.padding()
        }
    }
}
