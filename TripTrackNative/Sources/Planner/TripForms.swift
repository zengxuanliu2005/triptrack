import SwiftUI
import TripCore

struct TripForm: View {
    @ObservedObject var plan: Planner
    let editing: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var start = Date()
    @State private var undated = false
    @State private var destinations = [Destination("", days: 3)]
    @State private var people = "我"
    @State private var currency = "CNY"
    @State private var error = ""
    var count: Int { destinations.reduce(0) { $0 + $1.days } }
    var dates: DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }
    func offset(_ n: Int) -> String {
        dates.string(from: Calendar(identifier: .gregorian).date(byAdding: .day, value: n, to: start) ?? start)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(editing ? "编辑旅行" : "新的旅行").font(.title.bold())
            HStack {
                Text("名称").frame(width: 46, alignment: .leading)
                TextField("旅行名称", text: $title).controlSize(.large)
            }
            HStack {
                Text("日期").frame(width: 46, alignment: .leading)
                if !undated {
                    DatePicker("出发", selection: $start, displayedComponents: .date).labelsHidden()
                    Text("至 \(offset(count-1))").monospacedDigit()
                    Text("\(count) 天").pill()
                }
                Spacer()
                Toggle("日期待定", isOn: $undated)
            }
            HStack {
                Text("目的地").font(.headline)
                Spacer()
                Button("添加城市", systemImage: "plus") {
                    destinations.append(
                        Destination("", days: 1, timezone: destinations.last?.timezone ?? "Asia/Shanghai"))
                }
            }
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(destinations.indices, id: \.self) { i in
                        HStack {
                            Text("\(i+1)").foregroundStyle(Color.lagoon).frame(width: 20)
                            TextField("城市", text: $destinations[i].name).frame(minWidth: 112)
                            Stepper("\(destinations[i].days) 天", value: $destinations[i].days, in: 1...366)
                                .frame(width: 75)
                            ComboZone(zone: $destinations[i].timezone).frame(width: 165)
                            Button {
                                _ = destinations.remove(at: i)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain).disabled(destinations.count < 2)
                        }
                    }
                }.padding(.vertical, 4)
            }.frame(height: min(160, CGFloat(max(2, destinations.count)) * 39 + 6))
            HStack {
                Text("同行人")
                TextField("姓名，用逗号分隔", text: $people)
                Picker("币种", selection: $currency) {
                    ForEach(["CNY", "HKD", "JPY", "USD", "EUR", "GBP", "AUD", "THB", "KRW", "SGD"], id: \.self) {
                        Text($0)
                    }
                }.frame(width: 130)
            }
            Text(editing ? "变更出发日期会平移日程，预订时间保持不变。" : "同行人首位是你自己。").font(.caption).foregroundStyle(Color.slate)
            Divider()
            if !error.isEmpty { Text(error).foregroundStyle(Color.ember) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editing ? "保存修改" : "开始规划") { save() }.buttonStyle(Primary()).keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder).padding(26).frame(width: 570)
        .onAppear {
            guard editing, let trip = plan.trip else { return }
            title = trip.name
            undated = trip.startDate == nil
            if let date = trip.startDate.flatMap({ dates.date(from: $0) }) { start = date }
            currency = trip.baseCurrency
            destinations = plan.cities.map { Destination($0.name, days: max(1, $0.days), timezone: $0.timezone) }
            people = plan.members.map(\.name).joined(separator: "，")
        }
    }
    func save() {
        do {
            let id = try plan.store.saveTrip(
                id: editing ? plan.tripID : nil, name: title,
                start: undated ? "" : offset(0), end: undated ? "" : offset(count - 1), cities: destinations,
                members: people.components(separatedBy: CharacterSet(charactersIn: ",，、")).filter { !$0.isEmpty },
                currency: currency)
            plan.tripID = id
            try plan.refresh()
            plan.section = .plan
            plan.toast("旅行已保存")
            dismiss()
        } catch let e as TripError { error = e.errorDescription ?? "请检查输入" } catch { self.error = "保存失败，请检查输入并重试" }
    }
}
struct ComboZone: View {
    @Binding var zone: String
    var body: some View {
        HStack(spacing: 4) {
            TextField("时区", text: $zone).help("IANA 时区，如 Asia/Tokyo")
            Menu {
                ForEach(
                    [
                        "Asia/Shanghai", "Asia/Tokyo", "Asia/Bangkok", "Europe/Paris", "Europe/London",
                        "America/New_York", "America/Los_Angeles", "Australia/Sydney",
                    ], id: \.self
                ) { z in
                    Button(z) { zone = z }
                }
            } label: {
                Image(systemName: "globe")
            }.menuStyle(.borderlessButton).fixedSize()
        }
    }
}
struct StopForm: View {
    @ObservedObject var plan: Planner
    let item: Stop
    @Environment(\.dismiss) private var dismiss
    @State private var duration = 60
    @State private var fixed = false
    @State private var minute = 540
    @State private var manual = false
    @State private var travel = 20
    @State private var mode = Mode.walk
    @State private var note = ""
    @State private var message = ""
    var previous: String? {
        guard let i = plan.stops.firstIndex(where: { $0.id == item.id }), i > 0 else { return nil }
        return plan.stops[i - 1].id
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(plan.stopTitle(item.id)).font(.title2.bold()).lineLimit(2)
            Divider()
            HStack {
                Text("停留时长")
                Spacer()
                TextField("分钟", value: $duration, format: .number.grouping(.never)).frame(width: 60)
                    .multilineTextAlignment(.trailing)
                Text("分钟")
                Stepper("分钟", value: $duration, in: 1...1440, step: 5).labelsHidden()
            }
            HStack {
                Text("到达时间")
                Spacer()
                if fixed { ClockPicker(minute: $minute) } else { Text("自动顺延").foregroundStyle(Color.slate) }
                Toggle("固定", isOn: $fixed).toggleStyle(.switch)
            }
            if previous != nil {
                Divider()
                Picker("从上一站出发", selection: $mode) { ForEach(Mode.allCases) { Text($0.title).tag($0) } }.pickerStyle(
                    .segmented
                )
                .onChange(of: mode) { _, newMode in
                    if newMode != item.transport { manual = false }
                }
                HStack {
                    Toggle("手填交通时间", isOn: $manual).toggleStyle(.switch)
                    if manual {
                        TextField("用时", value: $travel, format: .number).frame(width: 60)
                        Text("分钟")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("备注").font(.headline)
                TextField("预约、入口或其他提醒", text: $note, axis: .vertical).textFieldStyle(.plain).lineLimit(3...6)
                    .padding(10).frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading).background(
                        Color.linen, in: RoundedRectangle(cornerRadius: 10))
            }
            Divider()
            if !message.isEmpty { Text(message).foregroundStyle(Color.ember) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    guard (1...1440).contains(duration), !manual || (0...1440).contains(travel) else {
                        message = "请检查停留和交通时间"
                        return
                    }
                    if plan.perform(
                        "行程已保存",
                        {
                            try plan.store.edit(
                                item, duration: duration, fixed: fixed ? minute : nil, mode: mode,
                                manual: manual ? travel : nil, previous: previous, note: note)
                        })
                    {
                        dismiss()
                    } else {
                        message = plan.error ?? "保存失败"
                        plan.error = nil
                    }
                }.buttonStyle(Primary()).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 442).textFieldStyle(.roundedBorder).onAppear {
            duration = item.plannedDuration
            fixed = item.fixedMinute != nil
            minute = item.fixedMinute ?? 540
            mode = item.transport
            note = item.note
            travel = item.manualMinutes ?? 20
            manual = previous != nil && previous == item.manualFrom && item.manualMinutes != nil
        }
    }
}
struct ClockPicker: View {
    @Binding var minute: Int
    var body: some View {
        HStack(spacing: 2) {
            Picker("时", selection: Binding(get: { minute / 60 }, set: { minute = $0 * 60 + minute % 60 })) {
                ForEach(0..<24, id: \.self) { Text(String(format: "%02d", $0)) }
            }
            Text(":")
            Picker("分", selection: Binding(get: { minute % 60 }, set: { minute = minute / 60 * 60 + $0 })) {
                ForEach(0..<60, id: \.self) { Text(String(format: "%02d", $0)) }
            }
        }.labelsHidden().fixedSize()
    }
}
