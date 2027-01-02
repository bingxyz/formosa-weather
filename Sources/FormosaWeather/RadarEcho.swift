import CoreGraphics
import Foundation

enum WeatherImageryKind: String, CaseIterable, Identifiable, Sendable {
    case radar
    case rainfall
    case satellite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .radar: "雷達回波"
        case .rainfall: "累積雨量"
        case .satellite: "衛星雲圖"
        }
    }

    var options: [WeatherImageryOption] {
        switch self {
        case .radar: [.radarLocal, .radarWide]
        case .rainfall: [.rainfallFine, .rainfallCoarse]
        case .satellite: [.satelliteTaiwan, .satelliteEastAsia]
        }
    }

    var defaultOption: WeatherImageryOption {
        options[0]
    }

    var webURL: URL {
        switch self {
        case .radar:
            URL(string: "https://www.cwa.gov.tw/V8/C/W/OBS_Radar.html")!
        case .rainfall:
            URL(string: "https://www.cwa.gov.tw/V8/C/P/Rainfall/Rainfall_QZJ.html")!
        case .satellite:
            URL(string: "https://www.cwa.gov.tw/V8/C/W/OBS_Sat.html")!
        }
    }
}

enum WeatherImageryOption: String, CaseIterable, Identifiable, Sendable {
    case radarLocal = "O-A0058-003"
    case radarWide = "O-A0058-001"
    case rainfallFine = "O-A0040-002"
    case rainfallCoarse = "O-A0040-001"
    case satelliteTaiwan = "O-B0028-003"
    case satelliteEastAsia = "O-B0028-002"

    var id: String { rawValue }

    var kind: WeatherImageryKind {
        switch self {
        case .radarLocal, .radarWide: .radar
        case .rainfallFine, .rainfallCoarse: .rainfall
        case .satelliteTaiwan, .satelliteEastAsia: .satellite
        }
    }

    var title: String {
        switch self {
        case .radarLocal: "臺灣鄰近"
        case .radarWide: "較大範圍"
        case .rainfallFine: "一般色階"
        case .rainfallCoarse: "豪雨色階"
        case .satelliteTaiwan: "臺灣"
        case .satelliteEastAsia: "東亞"
        }
    }

    var cacheLifetime: TimeInterval {
        switch kind {
        case .radar, .satellite: 600
        case .rainfall: 1_800
        }
    }

    var supportsLocationMarker: Bool {
        kind == .radar
    }

    var defaultBounds: RadarBounds? {
        switch self {
        case .radarLocal:
            RadarBounds(minLatitude: 20.5, maxLatitude: 26.5, minLongitude: 118.0, maxLongitude: 124.0)
        case .radarWide:
            RadarBounds(minLatitude: 17.75, maxLatitude: 29.25, minLongitude: 115.0, maxLongitude: 126.5)
        case .rainfallFine, .rainfallCoarse, .satelliteTaiwan, .satelliteEastAsia:
            nil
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
        // Handle negative latitudes such as "-90.0-90.0" by splitting on a hyphen preceded by a digit.
        var splitIndex: String.Index?
        var previousWasDigit = false
        for index in text.indices {
            let ch = text[index]
            if ch == "-", previousWasDigit {
                splitIndex = index
                break
            }
            previousWasDigit = ch.isNumber
        }
        guard let splitIndex else { return nil }
        let lowText = text[..<splitIndex].trimmingCharacters(in: .whitespaces)
        let highText = text[text.index(after: splitIndex)...].trimmingCharacters(in: .whitespaces)
        guard let low = Double(lowText), let high = Double(highText) else { return nil }
        return (low, high)
    }
}

struct WeatherImageryMetadata: Equatable, Sendable {
    let option: WeatherImageryOption
    let date: Date
    let imageURL: URL
    let bounds: RadarBounds?
}

struct WeatherImagery: Sendable {
    let option: WeatherImageryOption
    let date: Date
    let imageData: Data
    let bounds: RadarBounds?
}

enum RadarEchoParser {
    static func isTrustedHost(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else { return false }
        return host.hasSuffix(".cwa.gov.tw") || host == "cwaopendata.s3.ap-northeast-1.amazonaws.com"
    }

    static func parseMetadata(from data: Data, option: WeatherImageryOption) throws -> WeatherImageryMetadata {
        let response = try JSONDecoder().decode(ImageryFileResponse.self, from: data)
        let dataset = response.cwaopendata.dataset

        let productURL = dataset.resource?.productURL ?? dataset.upperResource?.productURL
        guard let urlString = productURL,
              let url = URL(string: urlString),
              isTrustedHost(url)
        else {
            throw WeatherError.invalidResponse
        }

        let clock = ISO8601DateFormatter()
        let fractionalClock = ISO8601DateFormatter()
        fractionalClock.formatOptions.insert(.withFractionalSeconds)
        let rawDate = dataset.dateTime
            ?? dataset.obsTime?.dateTime
            ?? dataset.obsTime?.lowercaseDatetime
        guard let dateText = rawDate,
              let date = clock.date(from: dateText) ?? fractionalClock.date(from: dateText)
        else {
            throw WeatherError.invalidResponse
        }

        let params = dataset.datasetInfo?.parameterSet
        let geo = dataset.geoInfo
        let parsedBounds = RadarBounds.parse(
            latitudeRange: params?.latitudeRange ?? geo?.latitudeRange,
            longitudeRange: params?.longitudeRange ?? geo?.longitudeRange
        )
        let bounds = option.supportsLocationMarker ? (parsedBounds ?? option.defaultBounds) : parsedBounds

        return WeatherImageryMetadata(option: option, date: date, imageURL: url, bounds: bounds)
    }
}

private struct ImageryFileResponse: Decodable {
    let cwaopendata: Root

    struct Root: Decodable {
        let dataset: Dataset
    }

    struct Dataset: Decodable {
        let datasetInfo: DatasetInfo?
        let geoInfo: GeoRange?
        let resource: Resource?
        let upperResource: Resource?
        let dateTime: String?
        let obsTime: ObsTime?

        enum CodingKeys: String, CodingKey {
            case datasetInfo
            case geoInfo = "GeoInfo"
            case resource
            case upperResource = "Resource"
            case dateTime = "DateTime"
            case obsTime = "ObsTime"
        }
    }

    struct DatasetInfo: Decodable {
        let parameterSet: GeoRange?
    }

    struct GeoRange: Decodable {
        let longitudeRange: String?
        let latitudeRange: String?

        enum CodingKeys: String, CodingKey {
            case longitudeRange = "LongitudeRange"
            case latitudeRange = "LatitudeRange"
        }
    }

    struct ObsTime: Decodable {
        let dateTime: String?
        let lowercaseDatetime: String?

        enum CodingKeys: String, CodingKey {
            case dateTime = "DateTime"
            case lowercaseDatetime = "Datetime"
        }
    }

    struct Resource: Decodable {
        let productURL: String?

        enum CodingKeys: String, CodingKey {
            case productURL = "ProductURL"
        }
    }
}
