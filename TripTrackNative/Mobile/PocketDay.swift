import MapKit
import SwiftUI
import TripCore

extension Color {
    static let mintBlue = Color(red: 0.02, green: 0.91, blue: 0.94)
}
struct StopPrompt {
    let item: FieldStop
    let deleting: Bool
}

struct PocketDay: View {
    @ObservedObject var model: TravelModel
    @Binding var pose: DayPose
    @Binding var adding: Bool
    let prompt: (StopPrompt) -> Void
    @StateObject private var lift = MoveSession()
    @State private var exploring = false
    @State private var seed: MKCoordinateRegion?
    @State private var moving: FieldStop?
    @State private var prepend = false
    @State private var restoreVisit: FieldStop?
    @State private var selectedSaved: Place?
    @StateObject private var paths = DayPaths()
    @State private var detail: FieldStop?
    @State private var editing: FieldStop?
    @AppStorage("day.showTimes") private var showTimes = true
    @AppStorage("day.confirmRoute") private var confirmRoute = false
    @State private var options: FieldStop?
    @State private var journal: FieldStop?
    @State private var insertAfter: FieldStop?

    var body: some View {
        VStack(spacing: 10) {
            dates
            if let state = model.state, let day = lift.preview ?? model.day {
                let rows = state.itinerary(day.id)
                let finished = rows.filter {
                    let v = state.visit($0.id)
                    return v?.state == .done || v?.state == .skipped
                }
                let ids = Set(finished.map(\.id))
                let upcoming = rows.filter { !ids.contains($0.id) }
                let route = DayRoute(
                    rows: rows, city: day.city,
                    skipped: Set(finished.filter { state.visit($0.id)?.state == .skipped }.map(\.id)))
                let legs = Dictionary(uniqueKeysWithValues: state.legs(day.id).map { ($0.to, $0) })
                let timing = state.timings(
                    rows, start: day.startMinute, estimates: paths.route == route ? paths.estimates : [:])
                let next = upcoming.first?.id
                DayScroll(
                    model: model, session: lift, identity: day.id + (next ?? "") + String(finished.count), pose: $pose,
                    historyCount: finished.count,
                    list: AnyView(list(rows, lift.preview == nil ? upcoming : rows, timing, legs).tint(.mintBlue)),
                    history: AnyView(past(finished, state).tint(.mintBlue)),
                    map: AnyView(
                        DayMap(
                            paths: paths, route: route, next: next, open: { detail = $0 }, favorites: model.favorites,
                            inspect: { selectedSaved = $0 },
                            expand: {
                                seed = $0
                                exploring = true
                            }, model: model
                        ).id(day.id))
                )
                .task(id: pose.showsMap && lift.item == nil ? route : nil) {
                    if pose.showsMap && lift.item == nil { await paths.load(route) }
                }
                .onChange(of: next) { _, _ in if pose == .history { pose = .focus } }
                .onChange(of: finished.count) { _, _ in if pose == .history { pose = .focus } }
                .accessibilityAction(named: "地图加列表") { pose = .overview }
                .accessibilityAction(named: "展开地图") { pose = .map }
                .accessibilityAction(named: "查看已结束的站点") { pose = finished.isEmpty ? .map : .history }
            } else {
                ContentUnavailableView("还没有旅行日期", systemImage: "calendar")
            }
        }
        .onDisappear {
            lift.cancel()
            lift.slide.close()
        }
        .onChange(of: model.dayID) { _, _ in lift.slide.close() }
        .onChange(of: lift.preview?.id) { _, id in if let id, id != model.dayID { pose = .focus } }
        .fullScreenCover(isPresented: $exploring) { ExploreMap(model: model, paths: paths, seed: seed) }
        .sheet(item: $moving) { item in MovePicker(model: model, item: item) }
        .sheet(isPresented: $prepend) { PlaceChoice(model: model, startFirst: true) }
        .sheet(item: $selectedSaved) { place in FavoriteDetail(model: model, place: place) }
        .alert(
            "恢复到未完成？", isPresented: Binding(get: { restoreVisit != nil }, set: { if !$0 { restoreVisit = nil } }),
            presenting: restoreVisit
        ) { item in
            Button("取消", role: .cancel) {}
            Button("确认恢复") { model.mark(item, nil) }
        } message: { item in
            Text("「" + item.title + "」将回到待游览列表。")
        }
        .sheet(item: $detail) { item in
            StopDetail(model: model, item: item, paths: paths)
        }
        .sheet(item: $insertAfter) { item in PlaceChoice(model: model, insertAfter: item.id) }
        .sheet(item: $journal) { item in
            StopJournal(model: model, item: item)
        }
        .sheet(item: $editing) { item in
            StopDetail(model: model, item: item, paths: paths, startsEditing: true)
        }
        .sheet(item: $options) { item in DirectionSheet(model: model, item: item) }
    }
    private var dates: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(model.state?.plan.days ?? []) { day in
                        dateButton(day)
                    }
                }.padding(.horizontal, 16)
            }.onChange(of: lift.preview?.id) { _, id in
                if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
            .onChange(of: model.dayID, initial: true) { _, id in proxy.scrollTo(id, anchor: .center) }
        }
    }
    private func dateButton(_ day: TripCore.Day) -> some View {
        let selected = day.id == (lift.preview?.id ?? model.dayID)
        return Button {
            if selected {
                pose = pose == .map ? .overview : pose == .overview ? .focus : .map
            } else {
                model.dayID = day.id
                model.toast = nil
                model.completion = nil
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(day.date.suffix(5)).replacingOccurrences(of: "-", with: "/"))
                    .font(.system(size: 17, weight: selected ? .bold : .medium, design: .rounded))
                    .monospacedDigit()
                if pose == .map { Text(day.city).font(.subheadline.weight(.medium)).lineLimit(1) }
            }
            .padding(.horizontal, 15).frame(minHeight: pose == .map ? 56 : 36)
            .foregroundStyle(selected ? Color.black : Color.primary)
            .background(
                selected ? Color.mintBlue : Color(uiColor: .secondarySystemBackground),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).background(MoveAnchor(session: lift, date: day)).id(day.id)
            .onDrop(of: [MoveSession.type], delegate: StationDrop(session: lift, date: day))
            .accessibilityLabel(day.date + " " + day.city)
            .accessibilityHint(selected ? (pose == .map ? "收起地图" : "展开地图") : "切换日期")
    }
    private func list(
        _ rows: [FieldStop], _ upcoming: [FieldStop], _ timing: [String: DayTiming], _ legs: [String: FareLeg]
    ) -> some View {
        VStack(spacing: 0) {
            if let first = upcoming.first {
                if pose == .history, let route = legs[first.id] {
                    leg(first, path: route, travel: timing[first.id]?.travel, leading: true)
                }
                draggableRow(first) { hero(first, number: number(first, rows), time: timing[first.id]) }
                ForEach(upcoming.dropFirst()) { row in
                    if pose == .overview {
                        Spacer().frame(height: 10)
                    } else if let route = legs[row.id] {
                        leg(row, path: route, travel: timing[row.id]?.travel)
                    }
                    draggableRow(row) { upcomingCard(row, number: number(row, rows), time: timing[row.id]) }
                }
            } else {
                Label(rows.isEmpty ? "当天暂无行程" : "当天行程已结束", systemImage: rows.isEmpty ? "calendar" : "checkmark.circle")
                    .font(.headline).foregroundStyle(.secondary).padding(.vertical, 26)
                Button("添加", systemImage: "plus") { adding = true }.buttonStyle(.bordered).accessibilityLabel("添加经停点")
            }
            if lift.item != nil {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.mintBlue.opacity(lift.atEnd ? 0.24 : 0.055))
                    Label("移至当天末尾", systemImage: "arrow.down.to.line").font(.subheadline).foregroundStyle(Color.teal)
                }.frame(height: 54).contentShape(Rectangle())
                    .onDrop(of: [MoveSession.type], delegate: StationDrop(session: lift))
            }
        }.padding(.horizontal, 14).padding(.bottom, 132)
            .frame(maxWidth: .infinity, alignment: .top)
    }
    private func draggableRow<V: View>(_ row: FieldStop, @ViewBuilder content: @escaping () -> V) -> some View {
        SwipeBox(item: row, slide: lift.slide, prompt: prompt) { content() }
            .background(MoveAnchor(session: lift, stop: row))
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
            .contextMenu { actions(row) }
            .onDrag {
                lift.begin(row)
            } preview: {
                Label(row.title, systemImage: "mappin").font(.headline).padding(14).background(
                    .regularMaterial, in: Capsule())
            }
            .onDrop(of: [MoveSession.type], delegate: StationDrop(session: lift, row: row))
            .accessibilityHint("长按可添加、编辑、记账或移动")
            .opacity(lift.item?.id == row.id ? 0.35 : 1)
            .overlay(alignment: .top) { if lift.before == row.id { Capsule().fill(Color.mintBlue).frame(height: 3) } }
            .accessibilityAction(named: "移动到") { moving = row }
    }
    private func number(_ row: FieldStop, _ rows: [FieldStop]) -> Int { (rows.firstIndex { $0.id == row.id } ?? 0) + 1 }
    private func hero(_ item: FieldStop, number: Int, time: DayTiming?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Button {
                    detail = item
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("第 \(number) 站").font(.subheadline.weight(.medium))
                        Text(item.title).font(.system(size: 26, weight: .bold)).lineLimit(2).multilineTextAlignment(
                            .leading)
                    }.padding(.leading, 5).padding(.top, 4).frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            HStack(spacing: 6) {
                caption(item, time)
                Spacer(minLength: 4)
                journalButton(item)
            }.padding(.horizontal, 5)
            HStack {
                capsule("导航", "location.fill", .white) { navigate(item) }
                Spacer(minLength: 10)
                capsule("完成", "checkmark", .mintBlue) { model.mark(item, .done) }
            }
        }
        .padding(.horizontal, 15).padding(.top, 10).padding(.bottom, 14)
        .foregroundStyle(.white)
        .background(
            LinearGradient(
                colors: [Color(red: 0, green: 0.42, blue: 0.38), Color(red: 0, green: 0.23, blue: 0.23)],
                startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 21, style: .continuous))
    }
    private func caption(_ item: FieldStop, _ time: DayTiming?) -> some View {
        HStack(spacing: 8) {
            Text(item.label)
            if let fixed = item.fixed {
                Label(Dates.clock(fixed), systemImage: "lock.fill")
            }
            if let late = time?.late, late > 0 { Text("晚 \(late) 分钟").foregroundStyle(.orange) }
        }.font(.subheadline).lineLimit(1).minimumScaleFactor(0.75)
    }
    @ViewBuilder private func actions(_ item: FieldStop) -> some View {
        Button("在上方添加", systemImage: "arrow.up.to.line") {
            let rows = model.rows
            guard let i = rows.firstIndex(where: { $0.id == item.id }) else { return }
            if i == 0 { prepend = true } else { insertAfter = rows[i - 1] }
        }
        Button("在下方添加", systemImage: "arrow.down.to.line") { insertAfter = item }
        Divider()
        Button("编辑", systemImage: "square.and.pencil") { editing = item }
        if model.next?.id == item.id {
            Button("记账", systemImage: "creditcard") { model.billDraft = BillDraft(stop: item.id) }
            Button("写记录", systemImage: "book") { model.noteDraft = NoteDraft(stop: item.id) }
        }
        Button("移动到", systemImage: "arrow.up.arrow.down") { moving = item }
        Divider()
        Button("跳过", systemImage: "forward.end") { prompt(StopPrompt(item: item, deleting: false)) }
        Button("删除", systemImage: "trash", role: .destructive) { prompt(StopPrompt(item: item, deleting: true)) }
    }
    private func capsule(_ name: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                Text(name)
            }
            .font(.system(size: 17, weight: .semibold))
            .frame(width: 108, height: 40).foregroundStyle(.black)
            .background(color, in: Capsule()).frame(minHeight: 44).contentShape(Capsule())
        }.buttonStyle(.plain)
    }
    private func journalButton(_ item: FieldStop, compact: Bool = false) -> some View {
        let count = model.state?.notes.filter { $0.station == item.id }.count ?? 0
        let label = count == 0 ? "写记录" : "记录 · \(count) 条"
        return Button {
            if count == 0 { model.noteDraft = NoteDraft(stop: item.id) } else { journal = item }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: count == 0 ? "square.and.pencil" : "book.closed")
                if !compact { Text(label) } else if count > 0 { Text("\(count)") }
            }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.mintBlue)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(item.title + " · " + label).fixedSize()
    }
    private func leg(_ item: FieldStop, path: FareLeg, travel: Int?, leading: Bool = false) -> some View {
        let count = model.state?.bills.filter { $0.bill?.leg == path && $0.day == item.day }.count ?? 0
        return HStack(spacing: 9) {
            Menu {
                OrderPicker(model: model, day: item.day, after: path.from)
                Button("插入经停点", systemImage: "mappin.and.ellipse") { insertAfter = model.state?.stop(path.from) }
                Button("记账", systemImage: "creditcard") { model.billDraft = BillDraft(leg: path) }
            } label: {
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: 22, y: 0))
                        p.addLine(to: CGPoint(x: 22, y: 44))
                    }
                    .stroke(Color.secondary.opacity(0.64), style: StrokeStyle(lineWidth: 1.3, dash: [3, 3]))
                    Image(systemName: "plus").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.teal)
                        .frame(width: 22, height: 22).background(
                            Color(uiColor: .secondarySystemBackground), in: Circle()
                        )
                        .overlay(Circle().stroke(Color.teal.opacity(0.4), lineWidth: 1))
                }.frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("在" + path.origin + "和" + path.destination + "之间插入经停点或记账")
            let train = model.state?.stop(path.from).map { item.bookedFrom($0) } ?? false
            Image(systemName: train ? "ticket" : item.mode.icon)
            if train {
                Text("按预订")
            } else if leading {
                Text("从" + path.origin + " · " + item.mode.title).lineLimit(1)
            } else {
                Text(item.mode.title)
            }
            if showTimes, let travel { Text("· \(travel) 分钟").fixedSize() }
            Spacer(minLength: 0)
            if count > 0 { Text("车费 \(count) 笔").font(.caption).fixedSize() }
        }.font(.subheadline).foregroundStyle(.secondary).padding(.leading, 6).padding(.trailing, 12)
    }
    private func upcomingCard(_ item: FieldStop, number: Int, time: DayTiming?) -> some View {
        HStack(spacing: 10) {
            Button {
                detail = item
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Text("\(number)").font(.subheadline.bold()).frame(width: 28, height: 28)
                        .background(Color.secondary.opacity(0.18), in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.headline).lineLimit(2)
                        caption(item, time).foregroundStyle(.secondary)
                    }
                }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(
                    Rectangle())
            }.buttonStyle(.plain)
            Button {
                navigate(item)
            } label: {
                Label("导航", systemImage: "location.fill").font(.callout.bold()).frame(minHeight: 44)
            }.fixedSize()
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(
            Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 17, style: .continuous)
        )

    }

    private func past(_ rows: [FieldStop], _ state: TravelState) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(rows) { item in
                    let visit = state.visit(item.id)
                    HStack(spacing: 10) {
                        Image(systemName: visit?.state == .skipped ? "forward.end.circle" : "checkmark.circle.fill")
                            .font(.title3)
                        Button {
                            detail = item
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.title).font(.headline).lineLimit(1)
                                Text(historyText(visit)).lineLimit(1).font(.caption.monospacedDigit())
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        journalButton(item, compact: true)
                        Button("恢复") { restoreVisit = item }.font(.subheadline).frame(minWidth: 44, minHeight: 44)
                    }.padding(.horizontal, 15).frame(height: 68).foregroundStyle(.secondary)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
                        .padding(.bottom, 10)
                }
            }.padding(.horizontal, 14)
        }.defaultScrollAnchor(.bottom).scrollBounceBehavior(.basedOnSize)
    }
    private func historyText(_ visit: Visit?) -> String {
        guard let visit else { return "" }
        if visit.state == .skipped { return "已跳过  " + visit.reason }
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: model.day?.timezone ?? "")
        f.dateFormat = "HH:mm"
        return "已完成" + (visit.arrival.map { "  到达 " + f.string(from: $0) } ?? "")
            + (visit.departure.map { "  离开 " + f.string(from: $0) } ?? "")
    }
    private func navigate(_ item: FieldStop) {
        guard !confirmRoute, let p = item.point else {
            options = item
            return
        }
        Task { @MainActor in
            for url in Navigation.directions(to: p, name: item.title, mode: item.mode) {
                if url.scheme == "iosamap" && !UIApplication.shared.canOpenURL(url) { continue }
                if await UIApplication.shared.open(url) { return }
            }
            options = item
        }
    }
}
