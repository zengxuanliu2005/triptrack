import SwiftUI
import TripCore

extension StopDetail {
    private var others: [FieldStop] { model.state?.itinerary(day).filter { $0.id != item.id } ?? [] }
    private var automatic: Int? {
        guard let state = model.state, let d = state.plan.days.first(where: { $0.id == day }) else { return nil }
        if index == 0 { return d.startMinute }
        guard paths.route?.rows == model.rows, day == row.day, row.title == name, selection == nil,
            index == model.rows.firstIndex(of: row), changes.mode == row.mode
        else { return nil }
        var rows = model.rows
        var copy = row
        var opts = changes
        opts.fixed = nil
        copy.changes = opts
        rows[index] = copy
        return state.timings(rows, start: d.startMinute, estimates: paths.estimates)[item.id]?.arrival
    }
    @ViewBuilder var editFields: some View {
        Section {
            HStack {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(.teal)
                TextField("名称或收藏地点", text: $name).focused($finding).submitLabel(.done)
                    .onChange(of: name) { _, v in if selection?.name != v { selection = nil } }
                if finding {
                    Button {
                        name = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain)
                }
            }
            if finding {
                let results = model.favorites.filter { p in
                    name.isEmpty || (p.city + p.name + p.address).localizedCaseInsensitiveContains(name)
                }
                ForEach(results.prefix(8)) { place in
                    Button {
                        name = place.name
                        selection = place
                        finding = false
                    } label: {
                        VStack(alignment: .leading) {
                            Text(place.name)
                            Text(place.city + " " + place.address).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if selection == nil && name != item.title {
                Text("手填地名将移除原坐标").font(.footnote).foregroundStyle(.secondary)
            }
            Picker("日期", selection: $day) {
                ForEach(model.state?.plan.days ?? []) { d in
                    Text(String(d.date.suffix(5)) + " · " + d.city).tag(d.id)
                }
            }.onChange(of: day) { _, _ in index = others.count }
            Picker("顺序", selection: $index) {
                Text("第 1 站").tag(0)
                ForEach(Array(others.enumerated()), id: \.element.id) { i, other in
                    Text("第 \(i+2) 站 · \(other.title)之后").tag(i + 1)
                }
            }
        }
        Section {
            Toggle(
                isOn: Binding(
                    get: { changes.fixed != nil },
                    set: { locked in changes.fixed = locked ? (automatic ?? 540) % 1440 : nil })
            ) {
                if changes.fixed != nil {
                    Label("固定到达", systemImage: "lock")
                } else {
                    LabeledContent("到达", value: automatic.map { "自动 · " + Dates.clock($0) } ?? "自动")
                }
            }
            if let fixed = changes.fixed {
                DatePicker(
                    "到达时间",
                    selection: Binding(
                        get: {
                            Calendar.current.date(
                                bySettingHour: fixed / 60, minute: fixed % 60, second: 0, of: Date()) ?? Date()
                        },
                        set: { date in
                            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                            changes.fixed = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                        }), displayedComponents: .hourAndMinute)
                if let auto = automatic, auto > fixed {
                    Label("预计晚到 \(auto-fixed) 分钟", systemImage: "clock.badge.exclamationmark").foregroundStyle(
                        .orange)
                }
            }
            HStack {
                Text("停留")
                Spacer()
                TextField("分钟", value: $changes.duration, format: .number.grouping(.never)).keyboardType(
                    .numberPad
                )
                .multilineTextAlignment(.trailing).frame(width: 64)
                Text("分钟")
                Stepper(
                    "停留时长",
                    onIncrement: { changes.duration = min(1440, max(1, min(changes.duration, 1440)) + 15) },
                    onDecrement: { changes.duration = max(1, max(changes.duration, 1) - 15) }
                ).labelsHidden()
            }
            if let arrival = changes.fixed ?? automatic, (1...1440).contains(changes.duration) {
                LabeledContent("预计离开", value: Dates.clock(max(arrival, automatic ?? 0) + changes.duration))
            }
            Picker("交通方式", selection: $changes.mode) {
                ForEach(Mode.allCases) { m in Text(m.title).tag(m) }
            }.pickerStyle(.segmented)
        }
        Section("备注") {
            TextField("添加备注", text: $changes.note, axis: .vertical).lineLimit(2...6)
        }
        if !error.isEmpty { Text(error).foregroundStyle(.red) }
    }
    var dirty: Bool {
        name != row.title || selection != nil || day != row.day || changes != StopChanges(row)
            || index != (model.rows.firstIndex(of: row) ?? 0)
    }
    func startEditing() {
        changes = StopChanges(row)
        name = row.title
        day = row.day
        selection = nil
        index = model.rows.firstIndex(of: row) ?? 0
        error = ""
        editing = true
    }
    func save() {
        guard let state = model.state else { return }
        do {
            try model.store.editStop(
                state, row, title: name, place: selection, day: day, index: index, changes: changes)
            try model.select(state.plan)
            model.dayID = day
            model.notify("已保存")
            finding = false
            editing = false
        } catch let e { error = (e as? TripError)?.errorDescription ?? "保存失败，请重新打开行程" }
    }
}
