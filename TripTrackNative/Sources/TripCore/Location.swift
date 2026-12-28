import Foundation

package enum PlaceQuery {
    package static func words(city: String, name: String) -> String {
        let region = city.trimmingCharacters(in: .whitespacesAndNewlines)
        let term = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !region.isEmpty, !term.hasPrefix(region) else { return term }
        return region + " " + term
    }

    // City evidence is required independently, so a branch across the border
    // cannot be selected just because the text happens to match.
    package static func matches(city: String, name: String, result: String, locality: String) -> Bool {
        func compact(_ s: String) -> String {
            s.filter { !$0.isWhitespace }.lowercased()
        }
        let region = compact(city)
        let short = region.hasSuffix("市") && region.count > 2 ? String(region.dropLast()) : region
        let candidate = compact(locality)
        guard !short.isEmpty, candidate == short || candidate == short + "市" else { return false }
        let a = compact(name)
        let b = compact(result)
        guard !a.isEmpty && !b.isEmpty else { return false }
        if a == b { return true }
        let smaller = a.count < b.count ? a : b
        let larger = a.count < b.count ? b : a
        return smaller.count >= 2 && (larger == short + smaller || larger == short + "市" + smaller)
    }

    // The coarse geographic check at the call site is only a rejection test.
    // A name alone must never override a city or numbered street mismatch.
    package static func matchesBranch(
        city: String, name: String, address: String, result: String, locality: String, candidateAddress: String
    ) -> Bool {
        guard matches(city: city, name: name, result: result, locality: locality) else { return false }
        func mainAddress(_ s: String) -> String {
            let trimmed = s.prefix { !"（(，,;；".contains($0) }
            let normalized = trimmed.folding(options: [.widthInsensitive, .caseInsensitive], locale: nil)
                .filter { !$0.isWhitespace }
            guard let number = normalized.range(of: #"[0-9]+(?:-[0-9]+)?号"#, options: .regularExpression)
            else { return "" }
            let street = normalized[..<number.lowerBound]
            let start =
                street.lastIndex(where: { "省市区县".contains($0) }).map { street.index(after: $0) }
                ?? street.startIndex
            guard start < number.lowerBound else { return "" }
            return String(normalized[start..<number.upperBound])
        }
        let required = mainAddress(address)
        guard !required.isEmpty else { return true }
        return mainAddress(candidateAddress) == required
    }
}

package struct Point: Codable, Hashable {
    package let latitude, longitude: Double
    package let system, source: String
    package init(_ lat: Double, _ lon: Double, _ system: String, _ source: String) {
        latitude = lat
        longitude = lon
        self.system = system
        self.source = source
    }
    package var valid: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude)
            && ["GCJ02", "WGS84", "MapKit"].contains(system) && !source.isEmpty
    }
}
package enum Mode: String, Codable, CaseIterable, Identifiable {
    case walk, drive, taxi, transit
    package var id: String { rawValue }
    package var title: String {
        switch self {
        case .walk: return "步行"
        case .drive: return "自驾"
        case .taxi: return "打车"
        case .transit: return "公交"
        }
    }
    package var icon: String {
        switch self {
        case .walk: return "figure.walk"
        case .drive: return "car"
        case .taxi: return "car.side"
        case .transit: return "bus"
        }
    }
}
