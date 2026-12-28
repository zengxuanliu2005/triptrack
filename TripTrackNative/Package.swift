// swift-tools-version: 6.1
import Foundation
import PackageDescription

// An offline build can use the verified, pinned archive fetched by Tools/bootstrap.sh.
let local = FileManager.default.fileExists(
    atPath: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appendingPathComponent(".deps/GRDB.swift/Package.swift").path)
let db: Package.Dependency =
    local
    ? .package(path: ".deps/GRDB.swift")
    : .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.1")

// Only Tools/build.sh supplies the verified framework for the packaged Mac app.
// Ordinary SwiftPM builds, tests, the CLI and iPhone builds do not need Sparkle.
let planner = Target.executableTarget(name: "Planner", dependencies: ["TripCore"])
if let frameworks = Context.environment["TRIPTRACK_MAC_FRAMEWORKS"] {
    let mac = BuildSettingCondition.when(platforms: [.macOS], configuration: .release)
    planner.swiftSettings = [.define("TRIPTRACK_SPARKLE", mac), .unsafeFlags(["-F", frameworks], mac)]
    planner.linkerSettings = [
        .linkedFramework("Sparkle", mac),
        .unsafeFlags(["-F", frameworks, "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"], mac),
    ]
}

let package = Package(
    name: "TripTrack",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "TripCore", targets: ["TripCore"]),
        .executable(name: "TripTrack", targets: ["Planner"]),
        .executable(name: "triptrack-cli", targets: ["TripCLI"]),
    ],
    dependencies: [db],
    targets: [
        .target(name: "TripCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        planner,
        .executableTarget(name: "TripCLI", dependencies: ["TripCore"]),
        .testTarget(name: "TripCoreTests", dependencies: ["TripCore"]),
    ],
    swiftLanguageModes: [.v5]
)
