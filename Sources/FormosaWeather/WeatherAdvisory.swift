import Foundation

enum AdvisoryTone: Int, Sendable, Equatable, Comparable {
    case neutral = 0
    case yellow = 1
    case orange = 2
    case red = 3

    static func < (lhs: AdvisoryTone, rhs: AdvisoryTone) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct WeatherAdvisory: Identifiable, Sendable, Equatable {
    enum Severity: Int, Sendable, Comparable {
        case advisory = 0
        case warning = 1
        case extreme = 2

        static func < (lhs: Severity, rhs: Severity) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    enum AlertLamp: Int, Sendable, Equatable, Comparable {
        case yellow = 0
        case orange = 1
        case red = 2

        static func < (lhs: AlertLamp, rhs: AlertLamp) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        var label: String {
            switch self {
            case .yellow: "黃色燈號"
            case .orange: "橙色燈號"
            case .red: "紅色燈號"
            }
        }

        static func detect(in text: String?) -> AlertLamp? {
            guard let text else { return nil }
            if text.contains("紅色燈號") || text.contains("紅燈") { return .red }
            if text.contains("橙色燈號") || text.contains("橘色燈號") || text.contains("橙燈") { return .orange }
            if text.contains("黃色燈號") || text.contains("黃燈") { return .yellow }
            return nil
        }
    }

    let id: String
    let title: String
    let phenomena: String?
    let significance: String?
    let lamp: AlertLamp?
    let content: String?
    let issueTime: Date?
    let startTime: Date?
    let endTime: Date?
    let affectedAreas: [String]
    let webURL: URL?

    init(
        id: String,
        title: String,
        phenomena: String?,
        significance: String?,
        lamp: AlertLamp?,
        content: String?,
        issueTime: Date?,
        startTime: Date?,
        endTime: Date?,
        affectedAreas: [String],
        webURL: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.phenomena = phenomena
        self.significance = significance
        self.lamp = lamp
        self.content = content
        self.issueTime = issueTime
        self.startTime = startTime
        self.endTime = endTime
        self.affectedAreas = affectedAreas
        self.webURL = webURL
    }

    struct LampCriterion: Identifiable, Sendable, Equatable {
        let lamp: AlertLamp
        let description: String
        var id: AlertLamp { lamp }
    }

    var lampCriteriaLegend: [LampCriterion] {
        let combined = "\(title) \(phenomena ?? "")"
        if combined.contains("低溫") || combined.contains("寒") {
            return [
                LampCriterion(lamp: .red, description: "平地連續 24 小時氣溫 6°C 以下"),
                LampCriterion(lamp: .orange, description: "平地最低氣溫 6°C 以下，或 10°C 以下且連續 24 小時 12°C 以下"),
                LampCriterion(lamp: .yellow, description: "平地最低氣溫 10°C 以下")
            ]
        }
        if combined.contains("強風") || combined.contains("風") {
            return [
                LampCriterion(lamp: .red, description: "平均風 12 級以上或陣風 14 級以上"),
                LampCriterion(lamp: .orange, description: "平均風 9 級以上或陣風 11 級以上"),
                LampCriterion(lamp: .yellow, description: "平均風 6 級以上或陣風 8 級以上")
            ]
        }
        if combined.contains("高溫") {
            return [
                LampCriterion(lamp: .red, description: "氣溫達 38°C 以上，且持續 3 日以上"),
                LampCriterion(lamp: .orange, description: "氣溫達 38°C 以上，或 36°C 以上且持續 3 日以上"),
                LampCriterion(lamp: .yellow, description: "氣溫達 36°C 以上")
            ]
        }
        return []
    }

    var tone: AdvisoryTone {
        if let lamp {
            switch lamp {
            case .yellow: return .yellow
            case .orange: return .orange
            case .red: return .red
            }
        }
        let combined = "\(title) \(phenomena ?? "") \(significance ?? "")"
        if combined.contains("颱風") || combined.contains("超大豪雨") {
            return .red
        }
        if combined.contains("豪雨") || combined.contains("大豪雨") {
            return .orange
        }
        return .neutral
    }

    var severity: Severity {
        if lamp == .red { return .extreme }
        if lamp == .orange { return .warning }
        let combined = "\(title) \(phenomena ?? "") \(significance ?? "")"
        if combined.contains("颱風") || combined.contains("超大豪雨") {
            return .extreme
        }
        if combined.contains("豪雨") || combined.contains("大豪雨") || combined.contains("警報") {
            return .warning
        }
        return .advisory
    }

    var symbolName: String {
        let combined = "\(title) \(phenomena ?? "")"
        if combined.contains("颱風") { return "hurricane" }
        if combined.contains("雷") { return "cloud.bolt.rain.fill" }
        if combined.contains("雨") { return "cloud.heavyrain.fill" }
        if combined.contains("低溫") || combined.contains("寒") { return "snowflake" }
        if combined.contains("高溫") { return "thermometer.sun.fill" }
        if combined.contains("強風") || combined.contains("風") { return "wind" }
        if combined.contains("霧") { return "cloud.fog.fill" }
        return "exclamationmark.triangle.fill"
    }

    func isActive(at now: Date) -> Bool {
        if let endTime, endTime <= now { return false }
        return true
    }

    func matches(county: String) -> Bool {
        let target = Self.normalizeCounty(county)
        guard !target.isEmpty else { return false }
        for area in affectedAreas {
            if Self.area(area, matchesNormalizedCounty: target) {
                return true
            }
        }
        return false
    }

    static func normalizeCounty(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "台", with: "臺")
    }

    static func area(_ rawArea: String, matchesNormalizedCounty target: String) -> Bool {
        let area = normalizeCounty(rawArea)
        guard !area.isEmpty else { return false }
        if area == target || area.contains(target) {
            return true
        }
        if area.contains("基隆北海岸") && (target == "基隆市" || target == "新北市") {
            return true
        }
        if area.contains("恆春半島") && target == "屏東縣" {
            return true
        }
        if (area.contains("蘭嶼") || area.contains("綠島")) && target == "臺東縣" {
            return true
        }
        if area.contains("馬祖") && target == "連江縣" {
            return true
        }
        return false
    }
}

extension Array where Element == WeatherAdvisory {
    var highestTone: AdvisoryTone? {
        map(\.tone).max()
    }
}

extension CWAClient {
    static func parseAdvisories(_ data: Data, county: String, now: Date) throws -> [WeatherAdvisory] {
        guard let response = try? JSONDecoder().decode(AdvisoryResponse.self, from: data),
              response.success == "true" else {
            throw WeatherError.invalidResponse
        }

        let clock = AdvisoryClock()
        let normalizedTarget = WeatherAdvisory.normalizeCounty(county)
        var results: [WeatherAdvisory] = []

        for record in response.records.allRecords {
            let datasetTitle = record.datasetInfo?.datasetDescription?.trimmedNonEmpty
            let issueTime = clock.date(record.datasetInfo?.issueTime)
            let defaultStart = clock.date(record.datasetInfo?.validTime?.startTime)
            let defaultEnd = clock.date(record.datasetInfo?.validTime?.endTime)
            let contentText = record.contents?.firstChineseText

            let hazards = record.hazardConditions?.allHazards ?? []
            if hazards.isEmpty {
                continue
            }

            var areas: [String] = []
            var seenAreas: Set<String> = []
            var matchedPhenomena: String?
            var matchedSignificance: String?
            var matchedLamp: WeatherAdvisory.AlertLamp?
            var startTime = defaultStart
            var endTime = defaultEnd

            for hazard in hazards {
                let hazardAreas = hazard.info?.affectedAreas?.locations.compactMap(\.locationName?.trimmedNonEmpty) ?? []
                let hazardMatchesCounty = hazardAreas.contains {
                    WeatherAdvisory.area($0, matchesNormalizedCounty: normalizedTarget)
                }
                for area in hazardAreas where seenAreas.insert(area).inserted {
                    areas.append(area)
                }
                if hazardMatchesCounty {
                    if let lamp = WeatherAdvisory.AlertLamp.detect(in: hazard.info?.significance)
                        ?? WeatherAdvisory.AlertLamp.detect(in: hazard.info?.phenomena) {
                        matchedLamp = matchedLamp.map { max($0, lamp) } ?? lamp
                    }
                    if matchedPhenomena == nil {
                        matchedPhenomena = hazard.info?.phenomena?.trimmedNonEmpty
                    }
                    if matchedSignificance == nil {
                        matchedSignificance = hazard.info?.significance?.trimmedNonEmpty
                    }
                }
                if startTime == nil {
                    startTime = clock.date(hazard.validTime?.startTime)
                }
                if endTime == nil {
                    endTime = clock.date(hazard.validTime?.endTime)
                }
            }

            if matchedPhenomena == nil {
                matchedPhenomena = hazards.first?.info?.phenomena?.trimmedNonEmpty
            }
            if matchedSignificance == nil {
                matchedSignificance = hazards.first?.info?.significance?.trimmedNonEmpty
            }
            if matchedLamp == nil, let contentText {
                matchedLamp = Self.detectLamp(in: contentText, normalizedCounty: normalizedTarget)
            }

            let title: String
            if let datasetTitle {
                title = datasetTitle
            } else if let phenomena = matchedPhenomena {
                title = "\(phenomena)\(matchedSignificance ?? "")"
            } else {
                continue
            }

            let idBase = "\(title)-\(issueTime?.timeIntervalSince1970 ?? 0)-\(endTime?.timeIntervalSince1970 ?? 0)"
            let advisory = WeatherAdvisory(
                id: idBase,
                title: title,
                phenomena: matchedPhenomena,
                significance: matchedSignificance,
                lamp: matchedLamp,
                content: contentText,
                issueTime: issueTime,
                startTime: startTime,
                endTime: endTime,
                affectedAreas: areas
            )
            if advisory.isActive(at: now), advisory.matches(county: county) {
                results.append(advisory)
            }
        }

        return mergeAdvisories([results])
    }

    static func parseCAPAdvisories(
        _ data: Data, county: String, district: String, now: Date
    ) throws -> [WeatherAdvisory] {
        guard let response = try? JSONDecoder().decode(CAPAdvisoryResponse.self, from: data),
              response.success == "true" else {
            throw WeatherError.invalidResponse
        }

        let clock = AdvisoryClock()
        let normalizedCounty = WeatherAdvisory.normalizeCounty(county)
        let normalizedDistrict = district.trimmingCharacters(in: .whitespacesAndNewlines)
        var results: [WeatherAdvisory] = []

        for info in response.records.info?.values ?? [] {
            if let language = info.language?.trimmedNonEmpty, !language.lowercased().contains("zh") {
                continue
            }
            if info.urgency?.caseInsensitiveCompare("Past") == .orderedSame {
                continue
            }
            let headline = info.headline?.trimmedNonEmpty
            if let headline, headline.contains("解除") {
                continue
            }

            let startTime = clock.date(info.onset) ?? clock.date(info.effective)
            let endTime = clock.date(info.expires)
            if let endTime, endTime <= now {
                continue
            }

            let areaNames = (info.area?.values ?? []).compactMap(\.areaDesc?.trimmedNonEmpty)
            let matchesRegion = areaNames.contains { rawArea in
                let area = WeatherAdvisory.normalizeCounty(rawArea)
                if area.hasPrefix(normalizedCounty), area.count > normalizedCounty.count, !normalizedDistrict.isEmpty {
                    let remainder = String(area.dropFirst(normalizedCounty.count))
                    if remainder.hasSuffix("區") || remainder.hasSuffix("鎮") || remainder.hasSuffix("鄉") || remainder.hasSuffix("市") {
                        return remainder == normalizedDistrict
                    }
                }
                return WeatherAdvisory.area(area, matchesNormalizedCounty: normalizedCounty)
            }
            guard matchesRegion else { continue }

            let params = info.parameter?.values ?? []
            let paramValue: (String) -> String? = { name in
                params.first { $0.valueName == name }?.value?.trimmedNonEmpty
            }

            let title = paramValue("alert_title") ?? headline ?? info.event?.trimmedNonEmpty
            guard let title else { continue }

            let lamp = WeatherAdvisory.AlertLamp.detect(in: paramValue("severity_level"))
                ?? Self.lampFromColorName(paramValue("alert_color"))
                ?? WeatherAdvisory.AlertLamp.detect(in: headline)

            let description = info.description?.cleanedAdvisoryContent
            let webURL = info.web?.trimmedNonEmpty.flatMap(URL.init(string:))
            let issueTime = clock.date(info.effective) ?? startTime
            let idBase = "cap-\(title)-\(lamp?.rawValue ?? -1)-\(issueTime?.timeIntervalSince1970 ?? 0)-\(endTime?.timeIntervalSince1970 ?? 0)"

            results.append(WeatherAdvisory(
                id: idBase,
                title: title,
                phenomena: info.event?.trimmedNonEmpty,
                significance: paramValue("severity_level"),
                lamp: lamp,
                content: description,
                issueTime: issueTime,
                startTime: startTime,
                endTime: endTime,
                affectedAreas: areaNames,
                webURL: webURL
            ))
        }

        return mergeAdvisories([results])
    }

    static func mergeAdvisories(_ lists: [[WeatherAdvisory]]) -> [WeatherAdvisory] {
        var uniqueByTitle: [String: WeatherAdvisory] = [:]
        for item in lists.joined() {
            if let existing = uniqueByTitle[item.title] {
                let itemRank = (item.lamp?.rawValue ?? -1, item.webURL != nil ? 1 : 0, item.issueTime ?? .distantPast)
                let existingRank = (existing.lamp?.rawValue ?? -1, existing.webURL != nil ? 1 : 0, existing.issueTime ?? .distantPast)
                if itemRank > existingRank {
                    uniqueByTitle[item.title] = item
                }
            } else {
                uniqueByTitle[item.title] = item
            }
        }
        return uniqueByTitle.values.sorted {
            if $0.severity != $1.severity { return $0.severity > $1.severity }
            if $0.issueTime != $1.issueTime { return ($0.issueTime ?? .distantPast) > ($1.issueTime ?? .distantPast) }
            return $0.title < $1.title
        }
    }

    private static func lampFromColorName(_ color: String?) -> WeatherAdvisory.AlertLamp? {
        guard let color else { return nil }
        if color.contains("紅") { return .red }
        if color.contains("橙") || color.contains("橘") { return .orange }
        if color.contains("黃") { return .yellow }
        return nil
    }

    private static func detectLamp(in content: String, normalizedCounty: String) -> WeatherAdvisory.AlertLamp? {
        let lines = content.components(separatedBy: .newlines)
        var currentLamp: WeatherAdvisory.AlertLamp?
        var matchedLamp: WeatherAdvisory.AlertLamp?
        var seenLamps: Set<WeatherAdvisory.AlertLamp> = []

        for rawLine in lines {
            let line = WeatherAdvisory.normalizeCounty(rawLine)
            if let lineLamp = WeatherAdvisory.AlertLamp.detect(in: line) {
                currentLamp = lineLamp
                seenLamps.insert(lineLamp)
            }
            if let currentLamp, WeatherAdvisory.area(line, matchesNormalizedCounty: normalizedCounty) {
                matchedLamp = matchedLamp.map { max($0, currentLamp) } ?? currentLamp
            }
        }
        if let matchedLamp {
            return matchedLamp
        }
        return seenLamps.count == 1 ? seenLamps.first : nil
    }
}

private struct AdvisoryClock {
    private let iso = ISO8601DateFormatter()
    private let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter
    }()
    private let taipeiSpace: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    func date(_ raw: String?) -> Date? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return iso.date(from: trimmed)
            ?? isoFractional.date(from: trimmed)
            ?? taipeiSpace.date(from: trimmed)
    }
}

private struct OneOrMany<Element: Decodable>: Decodable {
    let values: [Element]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let array = try? container.decode([Element].self) {
            values = array
        } else if let single = try? container.decode(Element.self) {
            values = [single]
        } else {
            values = []
        }
    }
}

private struct AdvisoryResponse: Decodable {
    let success: String
    let records: Records

    struct Records: Decodable {
        let record: OneOrMany<Record>?
        let datasetInfo: DatasetInfo?
        let contents: Contents?
        let hazardConditions: HazardConditions?

        var allRecords: [Record] {
            if let list = record?.values, !list.isEmpty {
                return list
            }
            if datasetInfo != nil || hazardConditions != nil {
                return [Record(datasetInfo: datasetInfo, contents: contents, hazardConditions: hazardConditions)]
            }
            return []
        }
    }

    struct Record: Decodable {
        let datasetInfo: DatasetInfo?
        let contents: Contents?
        let hazardConditions: HazardConditions?
    }

    struct DatasetInfo: Decodable {
        let datasetDescription: String?
        let issueTime: String?
        let validTime: ValidTime?
    }

    struct ValidTime: Decodable {
        let startTime: String?
        let endTime: String?
    }

    struct Contents: Decodable {
        let content: OneOrMany<ContentItem>?

        var firstChineseText: String? {
            let items = content?.values ?? []
            let preferred = items.first { $0.contentLanguage?.lowercased().contains("zh") == true } ?? items.first
            return preferred?.contentText?.cleanedAdvisoryContent
        }
    }

    struct ContentItem: Decodable {
        let contentLanguage: String?
        let contentText: String?
    }

    struct HazardConditions: Decodable {
        let hazards: HazardsContainer?

        var allHazards: [Hazard] {
            hazards?.values ?? []
        }
    }

    struct HazardsContainer: Decodable {
        let values: [Hazard]

        private struct Wrapped: Decodable {
            let hazard: OneOrMany<Hazard>?
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let array = try? container.decode([Hazard].self) {
                values = array
            } else if let wrapped = try? container.decode(Wrapped.self) {
                values = wrapped.hazard?.values ?? []
            } else if let single = try? container.decode(Hazard.self) {
                values = [single]
            } else {
                values = []
            }
        }
    }

    struct Hazard: Decodable {
        let info: HazardInfo?
        let validTime: ValidTime?
    }

    struct HazardInfo: Decodable {
        let phenomena: String?
        let significance: String?
        let affectedAreas: AffectedAreas?
    }

    struct AffectedAreas: Decodable {
        let location: OneOrMany<AreaLocation>?

        var locations: [AreaLocation] {
            location?.values ?? []
        }
    }

    struct AreaLocation: Decodable {
        let locationName: String?
    }
}

private struct CAPAdvisoryResponse: Decodable {
    let success: String
    let records: Records

    struct Records: Decodable {
        let info: OneOrMany<Info>?
    }

    struct Info: Decodable {
        let language: String?
        let event: String?
        let urgency: String?
        let effective: String?
        let onset: String?
        let expires: String?
        let headline: String?
        let description: String?
        let web: String?
        let parameter: OneOrMany<Parameter>?
        let area: OneOrMany<Area>?
    }

    struct Parameter: Decodable {
        let valueName: String?
        let value: String?
    }

    struct Area: Decodable {
        let areaDesc: String?
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var cleanedAdvisoryContent: String? {
        let lines = replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let joined = lines.joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }
}
