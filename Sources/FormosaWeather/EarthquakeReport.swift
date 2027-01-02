import Foundation

enum EarthquakeKind: String, CaseIterable, Identifiable, Sendable {
    case significant = "E-A0015-001"
    case local = "E-A0016-001"

    static let listLimit = 5
    static let listCacheLifetime: TimeInterval = 120

    var id: String { rawValue }

    var title: String {
        switch self {
        case .significant: "顯著有感"
        case .local: "小區域有感"
        }
    }

    var webListURL: URL {
        URL(string: "https://scweb.cwa.gov.tw/zh-tw/earthquake/data")!
    }
}

struct EarthquakeReport: Identifiable, Equatable, Sendable {
    let id: String
    let kind: EarthquakeKind
    let earthquakeNo: Int
    let originTime: Date
    let location: String
    let shortLocation: String
    let magnitude: Double
    let depthKm: Double
    let maxIntensity: String?
    let maxIntensityRank: Int
    let reportImageURL: URL?
    let shakemapImageURL: URL?
    let webURL: URL?

    var imageCandidateURLs: [URL] {
        var urls: [URL] = []
        if let reportImageURL { urls.append(reportImageURL) }
        if let shakemapImageURL, shakemapImageURL != reportImageURL {
            urls.append(shakemapImageURL)
        }
        return urls
    }

    var formattedMaxIntensity: String? {
        guard let maxIntensity, !maxIntensity.isEmpty else { return nil }
        if maxIntensity.hasSuffix("級") {
            let prefix = maxIntensity.dropLast()
            return "\(prefix) 級"
        }
        return maxIntensity
    }
}

enum EarthquakeParser {
    static func isTrustedHost(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else { return false }
        return host == "cwa.gov.tw" || host.hasSuffix(".cwa.gov.tw")
    }

    static func parseReports(from data: Data, kind: EarthquakeKind) throws -> [EarthquakeReport] {
        let response = try JSONDecoder().decode(EarthquakeResponse.self, from: data)
        let iso = ISO8601DateFormatter()
        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions.insert(.withFractionalSeconds)

        let fallbackFormatter = DateFormatter()
        fallbackFormatter.locale = Locale(identifier: "en_US_POSIX")
        fallbackFormatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        fallbackFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var reports: [EarthquakeReport] = []
        reports.reserveCapacity(response.records.earthquake.count)

        for item in response.records.earthquake {
            let info = item.earthquakeInfo
            guard let originDate = iso.date(from: info.originTime)
                ?? isoFractional.date(from: info.originTime)
                ?? fallbackFormatter.date(from: info.originTime),
                let magnitude = info.earthquakeMagnitude.magnitudeValue,
                let depth = info.focalDepth
            else { continue }

            let rawLocation = info.epicenter.location.trimmingCharacters(in: .whitespacesAndNewlines)
            let shortName = shortLocation(from: rawLocation)

            var bestIntensity: String?
            var bestRank = 0
            for area in item.intensity?.shakingArea ?? [] {
                guard let label = area.areaIntensity?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !label.isEmpty else { continue }
                let rank = intensityRank(label)
                if rank > bestRank {
                    bestRank = rank
                    bestIntensity = label
                }
            }

            let imageURL: URL? = item.reportImageURI
                .flatMap(URL.init(string:))
                .flatMap { isTrustedHost($0) ? $0 : nil }

            let shakemapURL: URL? = item.shakemapImageURI
                .flatMap(URL.init(string:))
                .flatMap { isTrustedHost($0) ? $0 : nil }

            let webURL: URL? = item.web
                .flatMap(URL.init(string:))
                .flatMap { isTrustedHost($0) ? $0 : nil }

            let identifier = "\(kind.rawValue)-\(item.earthquakeNo)-\(Int(originDate.timeIntervalSince1970))"
            reports.append(EarthquakeReport(
                id: identifier,
                kind: kind,
                earthquakeNo: item.earthquakeNo,
                originTime: originDate,
                location: rawLocation,
                shortLocation: shortName,
                magnitude: magnitude,
                depthKm: depth,
                maxIntensity: bestIntensity,
                maxIntensityRank: bestRank,
                reportImageURL: imageURL,
                shakemapImageURL: shakemapURL,
                webURL: webURL
            ))
        }
        return reports
    }

    static func shortLocation(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let open = trimmed.lastIndex(of: "("),
           let close = trimmed.lastIndex(of: ")"),
           open < close {
            var inside = String(trimmed[trimmed.index(after: open)..<close])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if inside.hasPrefix("位於") {
                inside = String(inside.dropFirst(2))
            }
            if !inside.isEmpty {
                return inside
            }
        }
        return trimmed
    }

    static func intensityRank(_ label: String) -> Int {
        switch label.replacingOccurrences(of: " ", with: "") {
        case "1級": 1
        case "2級": 2
        case "3級": 3
        case "4級": 4
        case "5弱": 5
        case "5強": 6
        case "6弱": 7
        case "6強": 8
        case "7級": 9
        default: 0
        }
    }
}

private struct EarthquakeResponse: Decodable {
    let records: Records

    struct Records: Decodable {
        let earthquake: [Item]

        enum CodingKeys: String, CodingKey {
            case earthquake = "Earthquake"
        }
    }

    struct Item: Decodable {
        let earthquakeNo: Int
        let reportImageURI: String?
        let shakemapImageURI: String?
        let web: String?
        let earthquakeInfo: Info
        let intensity: Intensity?

        enum CodingKeys: String, CodingKey {
            case earthquakeNo = "EarthquakeNo"
            case reportImageURI = "ReportImageURI"
            case shakemapImageURI = "ShakemapImageURI"
            case web = "Web"
            case earthquakeInfo = "EarthquakeInfo"
            case intensity = "Intensity"
        }
    }

    struct Info: Decodable {
        let originTime: String
        let focalDepth: Double?
        let epicenter: Epicenter
        let earthquakeMagnitude: Magnitude

        enum CodingKeys: String, CodingKey {
            case originTime = "OriginTime"
            case focalDepth = "FocalDepth"
            case epicenter = "Epicenter"
            case earthquakeMagnitude = "EarthquakeMagnitude"
        }
    }

    struct Epicenter: Decodable {
        let location: String

        enum CodingKeys: String, CodingKey {
            case location = "Location"
        }
    }

    struct Magnitude: Decodable {
        let magnitudeValue: Double?

        enum CodingKeys: String, CodingKey {
            case magnitudeValue = "MagnitudeValue"
        }
    }

    struct Intensity: Decodable {
        let shakingArea: [ShakingArea]?

        enum CodingKeys: String, CodingKey {
            case shakingArea = "ShakingArea"
        }
    }

    struct ShakingArea: Decodable {
        let areaIntensity: String?

        enum CodingKeys: String, CodingKey {
            case areaIntensity = "AreaIntensity"
        }
    }
}
