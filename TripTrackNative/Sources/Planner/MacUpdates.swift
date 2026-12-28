#if TRIPTRACK_SPARKLE
    import Sparkle
    import SwiftUI

    @MainActor
    final class MacUpdates: NSObject, ObservableObject, SPUUpdaterDelegate {
        @Published private(set) var canCheck = false
        @Published private(set) var automaticChecks = false

        private lazy var controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)

        init?(arguments: [String]) {
            // Avoid even starting Sparkle's scheduler in demos, fixtures or command-line helpers.
            guard Bundle.main.bundleURL.pathExtension == "app",
                !arguments.dropFirst().contains(where: { $0.hasPrefix("--") })
            else { return nil }
            super.init()
            let updater = controller.updater
            updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
            updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automaticChecks)
        }

        func check() {
            // The standard user driver presents progress, cancellation and network failures.
            controller.updater.checkForUpdates()
        }

        func setAutomaticChecks(_ enabled: Bool) {
            controller.updater.automaticallyChecksForUpdates = enabled
        }

        func feedURLString(for updater: SPUUpdater) -> String? {
            // Prefer the signed bundle's URL over any pre-existing Sparkle user default.
            Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
        }

        func updater(
            _ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck
        ) throws {
            guard let url = item.fileURL, url.scheme == "https", url.host == "github.com",
                url.path.hasPrefix("/zengxuanliu2005/triptrack/releases/download/"),
                url.user == nil, url.password == nil, url.port == nil
            else {
                throw NSError(
                    domain: "org.triptrack.planner.updates", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "更新包地址不属于 TripTrack 的 GitHub 发布页。"])
            }
        }
    }

    struct UpdateMenu: View {
        @ObservedObject var updates: MacUpdates

        var body: some View {
            Button("检查更新…", action: updates.check).disabled(!updates.canCheck)
            Toggle(
                "自动检查更新",
                isOn: Binding(get: { updates.automaticChecks }, set: updates.setAutomaticChecks))
        }
    }
#endif
