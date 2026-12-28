import MapKit
import SwiftUI
import TripCore

struct ExploreMap: View {
    @ObservedObject var model: TravelModel
    @ObservedObject var paths: DayPaths
    var seed: MKCoordinateRegion?
    @Environment(\.dismiss) var dismiss
    @State private var selected: Place?
    @State private var stop: FieldStop?
    var body: some View {
        let rows = model.rows
        let route = DayRoute(
            rows: rows, city: model.day?.city ?? "",
            skipped: Set(rows.filter { model.state?.visit($0.id)?.state == .skipped }.map(\.id)))
        DayMap(
            paths: paths, route: route, next: model.next?.id, open: { stop = $0 }, favorites: model.favorites,
            inspect: { selected = $0 }, model: model, expanded: true, seed: seed, collapse: { dismiss() }
        )
        .task(id: route) { if paths.route != route || paths.loading { await paths.load(route) } }
        .sheet(item: $selected) { FavoriteDetail(model: model, place: $0) }
        .sheet(item: $stop) { StopDetail(model: model, item: $0, paths: paths) }
    }
}

struct FavoriteSymbol {
    let icon: String
    let color: Color
    init(_ category: String) {
        switch category {
        case "美食":
            icon = "fork.knife"
            color = Color(red: 0.94, green: 0.32, blue: 0.14)
        case "机位":
            icon = "camera.fill"
            color = Color(red: 0.50, green: 0.29, blue: 0.89)
        case "景点", "文化", "寺社", "观景", "公园":
            icon = "mountain.2.fill"
            color = Color(red: 0.04, green: 0.58, blue: 0.41)
        case "咖啡":
            icon = "cup.and.saucer.fill"
            color = Color(red: 0.62, green: 0.36, blue: 0.20)
        case "住宿", "酒店":
            icon = "bed.double.fill"
            color = Color(red: 0.16, green: 0.41, blue: 0.90)
        case "购物":
            icon = "bag.fill"
            color = Color(red: 0.84, green: 0.2, blue: 0.47)
        case "交通", "停车":
            icon = "tram.fill"
            color = Color.indigo
        default:
            icon = "bookmark.fill"
            color = Color(red: 0.18, green: 0.48, blue: 0.56)
        }
    }
}
private struct DropPin: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width
        let h = r.height
        var p = Path()
        p.move(to: CGPoint(x: w / 2, y: h))
        p.addCurve(
            to: CGPoint(x: 0, y: w / 2), control1: CGPoint(x: w * 0.41, y: h * 0.89),
            control2: CGPoint(x: 0, y: h * 0.67))
        p.addArc(
            center: CGPoint(x: w / 2, y: w / 2), radius: w / 2, startAngle: .degrees(180), endAngle: .degrees(360),
            clockwise: false)
        p.addCurve(
            to: CGPoint(x: w / 2, y: h), control1: CGPoint(x: w, y: h * 0.67),
            control2: CGPoint(x: w * 0.59, y: h * 0.89))
        p.closeSubpath()
        return p
    }
}
struct FavoritePin: View {
    let category: String
    let active: Bool
    var body: some View {
        let symbol = FavoriteSymbol(category)
        ZStack(alignment: .top) {
            DropPin().fill(symbol.color.gradient)
                .overlay(DropPin().stroke(.white, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round)))
            Image(systemName: symbol.icon).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).frame(
                width: 33, height: 33)
        }.frame(width: 33, height: 42).shadow(color: .black.opacity(0.28), radius: 3, y: 2)
            .scaleEffect(active ? 1.14 : 1, anchor: .bottom).frame(width: 44, height: 46, alignment: .bottom)
    }
}

struct PlaceBubble: View {
    let title: String
    let category: String
    let subtitle: String
    let highlights: [String]
    let photo: UIImage?
    let action: () -> Void
    var body: some View {
        let symbol = FavoriteSymbol(category)
        Button(action: action) {
            HStack(spacing: 11) {
                Group {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill()
                    } else {
                        Image(systemName: symbol.icon).font(.title2).foregroundStyle(symbol.color)
                    }
                }.frame(width: 62, height: 62)
                    .background(symbol.color.opacity(0.15)).clipShape(
                        RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline).foregroundStyle(.primary).lineLimit(1)
                    Text(highlights.isEmpty ? subtitle : highlights.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
            }.padding(12).contentShape(Rectangle())
        }.buttonStyle(.plain).background(.thickMaterial, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(.white.opacity(0.16)))
            .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
            .accessibilityHint("查看地点详情")
    }
}

extension TravelModel {
    func thumbnail(for place: Place?, station: String? = nil) -> UIImage? {
        guard let state else { return nil }
        for event in state.notes {
            guard let id = event.station, let row = state.stop(id), id == station || place?.matches(row) == true else {
                continue
            }
            for photo in event.note?.photos ?? [] {
                if let image = UIImage(contentsOfFile: photo.thumb(in: store.cacheRoot).path) { return image }
            }
        }
        return nil
    }
}
