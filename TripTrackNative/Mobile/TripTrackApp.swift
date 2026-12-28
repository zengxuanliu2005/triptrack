import SwiftUI
import TripCore

@main struct TripTrackPhone: App {
    @AppStorage("appearance") private var style = "system"
    private let store: Store?
    init() { store = try? Store() }
    var body: some Scene {
        WindowGroup {
            if let store {
                TravelHub(store: store).environment(\.locale, Locale(identifier: "zh_Hans_CN")).preferredColorScheme(
                    style == "system" ? nil : style == "dark" ? .dark : .light)
            } else {
                ContentUnavailableView(
                    "无法打开行程库", systemImage: "externaldrive.badge.exclamationmark", description: Text("请检查本机空间，不要卸载应用。"))
            }
        }
    }
}
