import CoreGraphics
import Foundation

enum RadarScope: String, CaseIterable, Identifiable, Sendable {
    case local = "O-A0058-003"
    case wide = "O-A0058-001"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .local: "臺灣鄰近"
        case .wide: "較大範圍"
        }
    }

    var defaultBounds: RadarBounds {
        switch self {
        case .local:
            RadarBounds(minLatitude: 20.5, maxLatitude: 26.5, minLongitude: 118.0, maxLongitude: 124.0)
        case .wide:
            RadarBounds(minLatitude: 17.75, maxLatitude: 29.25, minLongitude: 115.0, maxLongitude: 126.5)
        }
    }
}

struct RadarBounds: Equatable, Sendable {
    let minLatitude: Double
    let maxLatitude: Double
    let minLongitude: Double
    let maxLongitude: Double

    /// Maps a WGS84 geographic point into normalized image coordinates (0...1, origin at top-left).
    func normalizedPoint(for point: GeoPoint) -> CGPoint? {
        guard maxLongitude > minLongitude, maxLatitude > minLatitude else { return nil }
        let x = (point.longitude - minLongitude) / (maxLongitude - minLongitude)
        let y = (maxLatitude - point.latitude) / (maxLatitude - minLatitude)
        guard (0.0...1.0).contains(x), (0.0...1.0).contains(y) else { return nil }
        return CGPoint(x: x, y: y)
    }

    static func parse(latitudeRange: String?, longitudeRange: String?) -> RadarBounds? {
        guard let lat = parseRange(latitudeRange), let lon = parseRange(longitudeRange),
              lat.0 < lat.1, lon.0 < lon.1 else {
            return nil
        }
        return RadarBounds(minLatitude: lat.0, maxLatitude: lat.1, minLongitude: lon.0, maxLongitude: lon.1)
    }

    private static func parseRange(_ text: String?) -> (Double, Double)? {
        guard let text else { return nil }
        let parts = text.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let low = Double(parts[0]), let high = Double(parts[1]) else { return nil }
        return (low, high)
    }
}

struct RadarEchoMetadata: Equatable, Sendable {
    let scope: RadarScope
    let date: Date
    let imageURL: URL
    let bounds: RadarBounds
}

struct RadarEcho: Sendable {
    let scope: RadarScope
    let date: Date
    let imageData: Data
    let bounds: RadarBounds
}

enum RadarEchoParser {
    static func isTrustedHost(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else { return false }
        return host.hasSuffix(".cwa.gov.tw") || host == "cwaopendata.s3.ap-northeast-1.amazonaws.com"
    }

    static func parseMetadata(from data: Data, scope: RadarScope) throws -> RadarEchoMetadata {
        let response = try JSONDecoder().decode(RadarFileResponse.self, from: data)
        let dataset = response.cwaopendata.dataset

        guard let urlString = dataset.resource.productURL,
              let url = URL(string: urlString),
              isTrustedHost(url)
        else {
            throw WeatherError.invalidResponse
        }

        let clock = ISO8601DateFormatter()
        let fractionalClock = ISO8601DateFormatter()
        fractionalClock.formatOptions.insert(.withFractionalSeconds)
        guard let dateText = dataset.dateTime,
              let date = clock.date(from: dateText) ?? fractionalClock.date(from: dateText)
        else {
            throw WeatherError.invalidResponse
        }

        let params = dataset.datasetInfo?.parameterSet
        let bounds = RadarBounds.parse(
            latitudeRange: params?.latitudeRange,
            longitudeRange: params?.longitudeRange
        ) ?? scope.defaultBounds

        return RadarEchoMetadata(scope: scope, date: date, imageURL: url, bounds: bounds)
    }
}

private struct RadarFileResponse: Decodable {
    let cwaopendata: Root

    struct Root: Decodable {
        let dataset: Dataset
    }

    struct Dataset: Decodable {
        let datasetInfo: DatasetInfo?
        let resource: Resource
        let dateTime: String?

        enum CodingKeys: String, CodingKey {
            case datasetInfo
            case resource
            case dateTime = "DateTime"
        }
    }

    struct DatasetInfo: Decodable {
        let parameterSet: ParameterSet?
    }

    struct ParameterSet: Decodable {
        let longitudeRange: String?
        let latitudeRange: String?

        enum CodingKeys: String, CodingKey {
            case longitudeRange = "LongitudeRange"
            case latitudeRange = "LatitudeRange"
        }
    }

    struct Resource: Decodable {
        let productURL: String?

        enum CodingKeys: String, CodingKey {
            case productURL = "ProductURL"
        }
    }
}
