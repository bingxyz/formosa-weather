import CoreLocation
import Foundation

enum WeatherError: LocalizedError, Equatable {
    case missingKey
    case keychain
    case keychainAccessRequired
    case unauthorized
    case rateLimited
    case offline
    case timeout
    case http(Int)
    case invalidResponse
    case noObservation
    case noForecast

    var errorDescription: String? {
        switch self {
        case .missingKey: "請先設定中央氣象署 API Key。"
        case .keychain: "無法存取 Keychain，請確認系統授權。"
        case .keychainAccessRequired: "請授權 App 讀取鑰匙圈裡已儲存的 API Key。"
        case .unauthorized: "API Key 未獲授權，請確認或更換金鑰。"
        case .rateLimited: "中央氣象署已限制請求頻率，請稍後再試。"
        case .offline: "無法連線至中央氣象署，請確認網路狀態。"
        case .timeout: "中央氣象署回應逾時，請稍後再試。"
        case .http(let status): "中央氣象署回傳 HTTP \(status)。"
        case .invalidResponse: "無法讀取中央氣象署回應。"
        case .noObservation: "此地區附近沒有可用的近期氣溫觀測。"
        case .noForecast: "中央氣象署目前沒有此地區的短期預報。"
        }
    }

    var permitsHourlyFallback: Bool {
        switch self {
        case .noObservation, .invalidResponse: true
        case .http(let status): status == 404 || (500...599).contains(status)
        default: false
        }
    }
}

actor CWAClient {
    private let session: URLSession
    private var observationData: [ObservationDataset: (data: Data, fetchedAt: Date)] = [:]
    private var advisoryCache: [String: (data: Data, fetchedAt: Date)] = [:]
    private var imageryCache: [WeatherImageryOption: (imagery: WeatherImagery, fetchedAt: Date)] = [:]
    private var earthquakeListCache: [EarthquakeKind: (reports: [EarthquakeReport], fetchedAt: Date)] = [:]
    private var earthquakeImageCache: [URL: Data] = [:]
    private let onEvent: (@Sendable (RequestEvent) -> Void)?

    init(onEvent: (@Sendable (RequestEvent) -> Void)? = nil) {
        self.onEvent = onEvent
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 25
        session = URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
    }

    func observation(key: String, region: WeatherRegion, origin: GeoPoint? = nil, bypassCache: Bool = false) async throws -> Observation {
        do {
            return try await fetch(.tenMinute, key: key, region: region, origin: origin, bypassCache: bypassCache)
        } catch let error as WeatherError where error.permitsHourlyFallback {
            return try await fetch(.hourly, key: key, region: region, origin: origin, bypassCache: bypassCache)
        }
    }

    func advisories(key: String, region: WeatherRegion, bypassCache: Bool = false) async -> [WeatherAdvisory] {
        let general = await fetchAdvisoryDataset("W-C0033-002", key: key, bypassCache: bypassCache) { data in
            try Self.parseAdvisories(data, county: region.county, now: .now)
        }
        let coldSurge = await fetchAdvisoryDataset("W-C0033-004", key: key, bypassCache: bypassCache) { data in
            try Self.parseCAPAdvisories(data, county: region.county, district: region.district, now: .now)
        }
        let heat = await fetchAdvisoryDataset("W-C0033-005", key: key, bypassCache: bypassCache) { data in
            try Self.parseCAPAdvisories(data, county: region.county, district: region.district, now: .now)
        }
        return Self.mergeAdvisories([general, coldSurge, heat])
    }

    func weatherImagery(key: String, option: WeatherImageryOption, bypassCache: Bool = false) async throws -> WeatherImagery {
        let now = Date.now
        let lifetime = option.cacheLifetime
        if let cached = imageryCache[option], !bypassCache,
           (0..<lifetime).contains(now.timeIntervalSince(cached.fetchedAt)) {
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .radarEcho,
                datasetCode: option.rawValue,
                outcome: .cacheHit,
                durationMs: 0,
                bytes: nil
            ))
            return cached.imagery
        }

        let started = Date.now
        var components = URLComponents()
        components.scheme = "https"
        components.host = "opendata.cwa.gov.tw"
        components.path = "/fileapi/v1/opendataapi/\(option.rawValue)"
        components.queryItems = [
            URLQueryItem(name: "Authorization", value: key),
            URLQueryItem(name: "format", value: "JSON")
        ]
        guard let metadataURL = components.url else { throw WeatherError.invalidResponse }

        do {
            var metaRequest = URLRequest(url: metadataURL)
            metaRequest.setValue("application/json", forHTTPHeaderField: "Accept")
            let (rawMetaData, metaResponse) = try await session.data(for: metaRequest)
            guard let httpMeta = metaResponse as? HTTPURLResponse else { throw WeatherError.invalidResponse }
            let metaData: Data
            switch httpMeta.statusCode {
            case 200:
                metaData = rawMetaData
            case 301, 302, 303, 307, 308:
                guard let location = httpMeta.value(forHTTPHeaderField: "Location"),
                      let redirectURL = URL(string: location, relativeTo: metadataURL)?.absoluteURL,
                      RadarEchoParser.isTrustedHost(redirectURL)
                else {
                    throw WeatherError.http(httpMeta.statusCode)
                }
                var redirectedRequest = URLRequest(url: redirectURL)
                redirectedRequest.setValue("application/json", forHTTPHeaderField: "Accept")
                let (redirectData, redirectResponse) = try await session.data(for: redirectedRequest)
                guard let httpRedirect = redirectResponse as? HTTPURLResponse else { throw WeatherError.invalidResponse }
                guard httpRedirect.statusCode == 200 else { throw WeatherError.http(httpRedirect.statusCode) }
                metaData = redirectData
            case 401, 403:
                throw WeatherError.unauthorized
            case 429:
                throw WeatherError.rateLimited
            default:
                throw WeatherError.http(httpMeta.statusCode)
            }

            let metadata = try RadarEchoParser.parseMetadata(from: metaData, option: option)
            var imageRequest = URLRequest(url: metadata.imageURL)
            imageRequest.setValue("image/*", forHTTPHeaderField: "Accept")
            let (imageData, imageResponse) = try await session.data(for: imageRequest)
            guard let httpImage = imageResponse as? HTTPURLResponse else { throw WeatherError.invalidResponse }
            guard httpImage.statusCode == 200, !imageData.isEmpty else {
                throw WeatherError.http(httpImage.statusCode)
            }

            let imagery = WeatherImagery(
                option: option,
                date: metadata.date,
                imageData: imageData,
                bounds: metadata.bounds
            )
            imageryCache[option] = (imagery, .now)
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .radarEcho,
                datasetCode: option.rawValue,
                outcome: .success(statusCode: 200),
                durationMs: elapsedMs,
                bytes: metaData.count + imageData.count
            ))
            return imagery
        } catch let failure as WeatherError {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            let outcome: RequestEvent.Outcome = switch failure {
            case .unauthorized: .httpError(statusCode: 401)
            case .rateLimited: .httpError(statusCode: 429)
            case .http(let code): .httpError(statusCode: code)
            case .timeout: .timeout
            case .offline: .offline
            default: .failed
            }
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .radarEcho,
                datasetCode: option.rawValue,
                outcome: outcome,
                durationMs: elapsedMs,
                bytes: nil
            ))
            throw failure
        } catch let urlError as URLError {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            let isTimeout = urlError.code == .timedOut
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .radarEcho,
                datasetCode: option.rawValue,
                outcome: isTimeout ? .timeout : .offline,
                durationMs: elapsedMs,
                bytes: nil
            ))
            throw isTimeout ? WeatherError.timeout : WeatherError.offline
        } catch {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .radarEcho,
                datasetCode: option.rawValue,
                outcome: .failed,
                durationMs: elapsedMs,
                bytes: nil
            ))
            throw WeatherError.invalidResponse
        }
    }

    func earthquakeReports(
        key: String,
        kind: EarthquakeKind,
        bypassCache: Bool = false
    ) async throws -> [EarthquakeReport] {
        let now = Date.now
        if let cached = earthquakeListCache[kind], !bypassCache,
           (0..<EarthquakeKind.listCacheLifetime).contains(now.timeIntervalSince(cached.fetchedAt)) {
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .earthquake,
                datasetCode: kind.rawValue,
                outcome: .cacheHit,
                durationMs: 0,
                bytes: nil
            ))
            return cached.reports
        }

        let started = Date.now
        var components = URLComponents()
        components.scheme = "https"
        components.host = "opendata.cwa.gov.tw"
        components.path = "/api/v1/rest/datastore/\(kind.rawValue)"
        components.queryItems = [
            URLQueryItem(name: "Authorization", value: key),
            URLQueryItem(name: "limit", value: String(EarthquakeKind.listLimit))
        ]
        guard let url = components.url else { throw WeatherError.invalidResponse }

        do {
            var request = URLRequest(url: url)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw WeatherError.invalidResponse }
            switch http.statusCode {
            case 200:
                let reports = try EarthquakeParser.parseReports(from: data, kind: kind)
                earthquakeListCache[kind] = (reports, .now)
                let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
                onEvent?(RequestEvent(
                    timestamp: .now,
                    category: .earthquake,
                    datasetCode: kind.rawValue,
                    outcome: .success(statusCode: 200),
                    durationMs: elapsedMs,
                    bytes: data.count
                ))
                return reports
            case 401, 403:
                throw WeatherError.unauthorized
            case 429:
                throw WeatherError.rateLimited
            default:
                throw WeatherError.http(http.statusCode)
            }
        } catch let failure as WeatherError {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            let outcome: RequestEvent.Outcome = switch failure {
            case .unauthorized: .httpError(statusCode: 401)
            case .rateLimited: .httpError(statusCode: 429)
            case .http(let code): .httpError(statusCode: code)
            case .timeout: .timeout
            case .offline: .offline
            default: .failed
            }
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .earthquake,
                datasetCode: kind.rawValue,
                outcome: outcome,
                durationMs: elapsedMs,
                bytes: nil
            ))
            throw failure
        } catch let urlError as URLError {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            let isTimeout = urlError.code == .timedOut
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .earthquake,
                datasetCode: kind.rawValue,
                outcome: isTimeout ? .timeout : .offline,
                durationMs: elapsedMs,
                bytes: nil
            ))
            throw isTimeout ? WeatherError.timeout : WeatherError.offline
        } catch {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .earthquake,
                datasetCode: kind.rawValue,
                outcome: .failed,
                durationMs: elapsedMs,
                bytes: nil
            ))
            throw WeatherError.invalidResponse
        }
    }

    func earthquakeReportImage(
        url: URL,
        datasetCode: String,
        bypassCache: Bool = false
    ) async throws -> Data {
        guard EarthquakeParser.isTrustedHost(url) else {
            throw WeatherError.invalidResponse
        }
        if let cached = earthquakeImageCache[url], !bypassCache {
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .earthquake,
                datasetCode: datasetCode,
                outcome: .cacheHit,
                durationMs: 0,
                bytes: nil
            ))
            return cached
        }

        let started = Date.now
        do {
            var request = URLRequest(url: url)
            request.setValue("image/*", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw WeatherError.invalidResponse }
            guard http.statusCode == 200, !data.isEmpty else {
                throw WeatherError.http(http.statusCode)
            }
            earthquakeImageCache[url] = data
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .earthquake,
                datasetCode: datasetCode,
                outcome: .success(statusCode: 200),
                durationMs: elapsedMs,
                bytes: data.count
            ))
            return data
        } catch let failure as WeatherError {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            let outcome: RequestEvent.Outcome = switch failure {
            case .http(let code): .httpError(statusCode: code)
            case .timeout: .timeout
            case .offline: .offline
            default: .failed
            }
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .earthquake,
                datasetCode: datasetCode,
                outcome: outcome,
                durationMs: elapsedMs,
                bytes: nil
            ))
            throw failure
        } catch let urlError as URLError {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            let isTimeout = urlError.code == .timedOut
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .earthquake,
                datasetCode: datasetCode,
                outcome: isTimeout ? .timeout : .offline,
                durationMs: elapsedMs,
                bytes: nil
            ))
            throw isTimeout ? WeatherError.timeout : WeatherError.offline
        } catch {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .earthquake,
                datasetCode: datasetCode,
                outcome: .failed,
                durationMs: elapsedMs,
                bytes: nil
            ))
            throw WeatherError.invalidResponse
        }
    }

    private func fetchAdvisoryDataset(
        _ dataset: String,
        key: String,
        bypassCache: Bool,
        parse: (Data) throws -> [WeatherAdvisory]
    ) async -> [WeatherAdvisory] {
        let now = Date.now
        let lifetime: TimeInterval = 540
        if let cached = advisoryCache[dataset], !bypassCache,
           (0..<lifetime).contains(now.timeIntervalSince(cached.fetchedAt)) {
            let started = Date.now
            let parsed = (try? parse(cached.data)) ?? []
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            onEvent?(RequestEvent(
                timestamp: .now,
                category: .weatherAdvisory,
                datasetCode: dataset,
                outcome: .cacheHit,
                durationMs: elapsedMs,
                bytes: nil
            ))
            return parsed
        }
        guard let data = try? await responseData(
            dataset: dataset,
            category: .weatherAdvisory,
            key: key
        ) else {
            return (advisoryCache[dataset].flatMap { try? parse($0.data) }) ?? []
        }
        advisoryCache[dataset] = (data, .now)
        return (try? parse(data)) ?? []
    }

    private func fetch(
        _ dataset: ObservationDataset, key: String, region: WeatherRegion, origin: GeoPoint?, bypassCache: Bool
    ) async throws -> Observation {
        let now = Date.now
        let lifetime: TimeInterval = dataset == .tenMinute ? 540 : 3_300
        let category: RequestEvent.Category = dataset == .tenMinute ? .tenMinuteObservation : .hourlyObservation
        let data: Data
        if let cached = observationData[dataset], !bypassCache,
           (0..<lifetime).contains(now.timeIntervalSince(cached.fetchedAt)) {
            let started = Date.now
            data = cached.data
            let observation = try Self.parse(data, dataset: dataset, now: .now, region: region, origin: origin)
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            onEvent?(RequestEvent(
                timestamp: .now,
                category: category,
                datasetCode: dataset.rawValue,
                outcome: .cacheHit,
                durationMs: elapsedMs,
                bytes: nil
            ))
            return observation
        } else {
            data = try await responseData(dataset: dataset.rawValue, category: category, key: key)
            observationData[dataset] = (data, .now)
        }
        return try Self.parse(data, dataset: dataset, now: .now, region: region, origin: origin)
    }

    func responseData(
        dataset: String,
        category: RequestEvent.Category,
        key: String,
        filters: [URLQueryItem] = []
    ) async throws -> Data {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "opendata.cwa.gov.tw"
        url.path = "/api/v1/rest/datastore/\(dataset)"
        url.queryItems = [
            URLQueryItem(name: "Authorization", value: key),
            URLQueryItem(name: "format", value: "JSON")
        ] + filters
        guard let endpoint = url.url else { throw WeatherError.invalidResponse }
        let started = Date.now
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: endpoint)
        } catch let error as URLError where error.code == .timedOut {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            onEvent?(RequestEvent(
                timestamp: .now, category: category, datasetCode: dataset,
                outcome: .timeout, durationMs: elapsedMs, bytes: nil
            ))
            throw WeatherError.timeout
        } catch {
            let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
            onEvent?(RequestEvent(
                timestamp: .now, category: category, datasetCode: dataset,
                outcome: .offline, durationMs: elapsedMs, bytes: nil
            ))
            throw WeatherError.offline
        }
        let elapsedMs = Int((Date.now.timeIntervalSince(started) * 1_000).rounded())
        guard let response = response as? HTTPURLResponse else {
            onEvent?(RequestEvent(
                timestamp: .now, category: category, datasetCode: dataset,
                outcome: .failed, durationMs: elapsedMs, bytes: nil
            ))
            throw WeatherError.invalidResponse
        }
        switch response.statusCode {
        case 200:
            onEvent?(RequestEvent(
                timestamp: .now, category: category, datasetCode: dataset,
                outcome: .success(statusCode: 200), durationMs: elapsedMs, bytes: data.count
            ))
        case 401, 403:
            onEvent?(RequestEvent(
                timestamp: .now, category: category, datasetCode: dataset,
                outcome: .httpError(statusCode: response.statusCode), durationMs: elapsedMs, bytes: nil
            ))
            throw WeatherError.unauthorized
        case 429:
            onEvent?(RequestEvent(
                timestamp: .now, category: category, datasetCode: dataset,
                outcome: .httpError(statusCode: 429), durationMs: elapsedMs, bytes: nil
            ))
            throw WeatherError.rateLimited
        default:
            onEvent?(RequestEvent(
                timestamp: .now, category: category, datasetCode: dataset,
                outcome: .httpError(statusCode: response.statusCode), durationMs: elapsedMs, bytes: nil
            ))
            throw WeatherError.http(response.statusCode)
        }
        return data
    }

    static func parse(
        _ data: Data, dataset: ObservationDataset, now: Date, region: WeatherRegion = .daan, origin: GeoPoint? = nil
    ) throws -> Observation {
        guard let response = try? JSONDecoder().decode(ObservationResponse.self, from: data),
              response.success == "true" else { throw WeatherError.invalidResponse }

        let point = origin ?? region.referencePoint
        let reference = CLLocation(latitude: point.latitude, longitude: point.longitude)
        let clock = ISO8601DateFormatter()
        let fractionalClock = ISO8601DateFormatter()
        fractionalClock.formatOptions.insert(.withFractionalSeconds)

        let maximumUVDistance: Double = 25_000
        let maximumUVAltitudeDifference: Double = 500
        struct UVCandidate {
            let stationID: String
            let stationName: String
            let date: Date
            let distance: Double
            let altitude: Double?
            let uvIndex: Double
        }

        var primaryCandidates: [(observation: Observation, altitude: Double?)] = []
        var uvCandidates: [UVCandidate] = []

        for station in response.records.stations {
            guard let elements = station.elements,
                  let timestamp = station.time?.date,
                  let date = clock.date(from: timestamp) ?? fractionalClock.date(from: timestamp),
                  let name = station.name, !name.isEmpty,
                  let id = station.id, !id.isEmpty,
                  let coordinate = station.geo?.coordinates?.first(where: { $0.name == "WGS84" }),
                  let latitude = coordinate.latitude?.value, (-90...90).contains(latitude),
                  let longitude = coordinate.longitude?.value, (-180...180).contains(longitude)
            else { continue }

            let age = now.timeIntervalSince(date)
            guard age >= -60 && age <= dataset.maximumAge else { continue }

            let distance = reference.distance(from: CLLocation(latitude: latitude, longitude: longitude))
            let altitude = station.geo?.altitude?.value.flatMap { (-100...4_500).contains($0) ? $0 : nil }
            let uvIndex = elements.uvIndex?.value.flatMap { (0...30).contains($0) ? $0 : nil }

            if let uvIndex, distance <= maximumUVDistance {
                uvCandidates.append(UVCandidate(
                    stationID: id, stationName: name, date: date,
                    distance: distance, altitude: altitude, uvIndex: uvIndex
                ))
            }

            guard distance <= WeatherRegion.maximumStationDistance,
                  let temperature = elements.temperature?.value
            else { continue }

            let cleanText: (String?) -> String? = { value in
                guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !["", "-99", "-99.0", "X", "-"].contains(trimmed)
                else { return nil }
                return trimmed
            }
            let parseDate: (String?) -> Date? = { value in
                guard let value else { return nil }
                return clock.date(from: value) ?? fractionalClock.date(from: value)
            }
            let parseExtreme: (ObservationResponse.ExtremeEntry?) -> Observation.TemperatureExtreme? = { entry in
                guard let info = entry?.temperatureInfo,
                      let value = info.temperature?.value,
                      (-50...60).contains(value) else { return nil }
                return Observation.TemperatureExtreme(
                    temperature: value,
                    occurredAt: parseDate(info.occurredAt?.date)
                )
            }
            let gustSpeed = elements.gustInfo?.peakGustSpeed?.value.flatMap { $0 >= 0 ? $0 : nil }
            let gustDirection = gustSpeed == nil
                ? nil
                : elements.gustInfo?.occurredAt?.windDirection?.value.flatMap { (0...360).contains($0) ? $0 : nil }
            let gustOccurredAt = gustSpeed == nil ? nil : parseDate(elements.gustInfo?.occurredAt?.date)
            let observation = Observation(
                stationID: id, stationName: name, date: date, distance: distance,
                temperature: temperature, weather: cleanText(elements.weather),
                humidity: elements.humidity?.value.flatMap { (0...100).contains($0) ? $0 : nil },
                windSpeed: elements.windSpeed?.value.flatMap { $0 >= 0 ? $0 : nil },
                windDirection: elements.windDirection?.value.flatMap { (0...360).contains($0) ? $0 : nil },
                gustSpeed: gustSpeed,
                gustDirection: gustDirection,
                gustOccurredAt: gustOccurredAt,
                airPressure: elements.airPressure?.value.flatMap { (800...1_100).contains($0) ? $0 : nil },
                visibility: cleanText(elements.visibility),
                sunshineDuration: elements.sunshineDuration?.value.flatMap { (0...24).contains($0) ? $0 : nil },
                altitude: altitude,
                countyName: cleanText(station.geo?.countyName),
                townName: cleanText(station.geo?.townName),
                precipitation: elements.now?.precipitation?.value,
                dailyHigh: parseExtreme(elements.dailyExtreme?.dailyHigh),
                dailyLow: parseExtreme(elements.dailyExtreme?.dailyLow),
                uvIndex: uvIndex,
                dataset: dataset
            )
            primaryCandidates.append((observation, altitude))
        }

        guard let closest = primaryCandidates.min(by: {
            if $0.observation.distance != $1.observation.distance {
                return $0.observation.distance < $1.observation.distance
            }
            if $0.observation.date != $1.observation.date {
                return $0.observation.date > $1.observation.date
            }
            return $0.observation.stationID < $1.observation.stationID
        }) else { throw WeatherError.noObservation }

        let primary = closest.observation
        if primary.uvIndex != nil {
            return primary
        }

        let fallbackUV = uvCandidates.filter { candidate in
            if let primaryAltitude = closest.altitude, let candidateAltitude = candidate.altitude {
                return abs(candidateAltitude - primaryAltitude) <= maximumUVAltitudeDifference
            }
            if let candidateAltitude = candidate.altitude {
                return candidateAltitude <= maximumUVAltitudeDifference
            }
            return true
        }.min(by: {
            if $0.distance != $1.distance { return $0.distance < $1.distance }
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.stationID < $1.stationID
        })

        guard let fallbackUV else { return primary }
        return Observation(
            stationID: primary.stationID,
            stationName: primary.stationName,
            date: primary.date,
            distance: primary.distance,
            temperature: primary.temperature,
            weather: primary.weather,
            humidity: primary.humidity,
            windSpeed: primary.windSpeed,
            windDirection: primary.windDirection,
            gustSpeed: primary.gustSpeed,
            gustDirection: primary.gustDirection,
            gustOccurredAt: primary.gustOccurredAt,
            airPressure: primary.airPressure,
            visibility: primary.visibility,
            sunshineDuration: primary.sunshineDuration,
            altitude: primary.altitude,
            countyName: primary.countyName,
            townName: primary.townName,
            precipitation: primary.precipitation,
            dailyHigh: primary.dailyHigh,
            dailyLow: primary.dailyLow,
            uvIndex: fallbackUV.uvIndex,
            uvSource: Observation.UVSource(
                stationName: fallbackUV.stationName,
                distance: fallbackUV.distance,
                date: fallbackUV.date
            ),
            dataset: primary.dataset
        )
    }
}

private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private struct ObservationResponse: Decodable {
    let success: String
    let records: Records

    struct Records: Decodable {
        let stations: [Station]
        enum CodingKeys: String, CodingKey { case stations = "Station" }
    }

    struct Station: Decodable {
        let id: String?
        let name: String?
        let time: Time?
        let geo: Geography?
        let elements: Elements?

        enum CodingKeys: String, CodingKey {
            case id = "StationId", name = "StationName", time = "ObsTime"
            case geo = "GeoInfo", elements = "WeatherElement"
        }
    }

    struct Time: Decodable {
        let date: String?
        enum CodingKeys: String, CodingKey { case date = "DateTime" }
    }

    struct Geography: Decodable {
        let altitude: FieldNumber?
        let countyName: String?
        let townName: String?
        let coordinates: [Coordinate]?
        enum CodingKeys: String, CodingKey {
            case altitude = "StationAltitude"
            case countyName = "CountyName"
            case townName = "TownName"
            case coordinates = "Coordinates"
        }
    }

    struct Coordinate: Decodable {
        let name: String?
        let latitude: FieldNumber?
        let longitude: FieldNumber?

        enum CodingKeys: String, CodingKey {
            case name = "CoordinateName", latitude = "StationLatitude", longitude = "StationLongitude"
        }
    }

    struct Elements: Decodable {
        let temperature: FieldNumber?
        let weather: String?
        let humidity: FieldNumber?
        let windSpeed: FieldNumber?
        let windDirection: FieldNumber?
        let airPressure: FieldNumber?
        let visibility: String?
        let sunshineDuration: FieldNumber?
        let gustInfo: GustInfo?
        let now: Now?
        let dailyExtreme: DailyExtreme?
        let uvIndex: FieldNumber?

        enum CodingKeys: String, CodingKey {
            case temperature = "AirTemperature", weather = "Weather"
            case humidity = "RelativeHumidity", windSpeed = "WindSpeed"
            case windDirection = "WindDirection", airPressure = "AirPressure"
            case visibility = "VisibilityDescription", sunshineDuration = "SunshineDuration"
            case gustInfo = "GustInfo", now = "Now", dailyExtreme = "DailyExtreme", uvIndex = "UVIndex"
        }
    }

    struct GustInfo: Decodable {
        let peakGustSpeed: FieldNumber?
        let occurredAt: GustOccurredAt?
        enum CodingKeys: String, CodingKey {
            case peakGustSpeed = "PeakGustSpeed"
            case occurredAt = "Occurred_at"
        }
    }

    struct GustOccurredAt: Decodable {
        let windDirection: FieldNumber?
        let date: String?
        enum CodingKeys: String, CodingKey {
            case windDirection = "WindDirection"
            case date = "DateTime"
        }
    }

    struct Now: Decodable {
        let precipitation: PrecipitationField?
        enum CodingKeys: String, CodingKey { case precipitation = "Precipitation" }
    }

    struct DailyExtreme: Decodable {
        let dailyHigh: ExtremeEntry?
        let dailyLow: ExtremeEntry?
        enum CodingKeys: String, CodingKey { case dailyHigh = "DailyHigh", dailyLow = "DailyLow" }
    }

    struct ExtremeEntry: Decodable {
        let temperatureInfo: TemperatureInfo?
        enum CodingKeys: String, CodingKey { case temperatureInfo = "TemperatureInfo" }
    }

    struct TemperatureInfo: Decodable {
        let temperature: FieldNumber?
        let occurredAt: Time?
        enum CodingKeys: String, CodingKey {
            case temperature = "AirTemperature", occurredAt = "Occurred_at"
        }
    }
}

private struct PrecipitationField: Decodable {
    let value: Observation.Precipitation?

    init(from decoder: Decoder) throws {
        let field = try decoder.singleValueContainer()
        if let number = try? field.decode(Double.self) {
            value = number.isFinite && number >= 0 ? .amount(number) : nil
        } else if let raw = try? field.decode(String.self) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.caseInsensitiveCompare("T") == .orderedSame {
                value = .trace
            } else if let number = Double(trimmed), number.isFinite, number >= 0 {
                value = .amount(number)
            } else {
                value = nil
            }
        } else {
            value = nil
        }
    }
}

struct FieldNumber: Decodable {
    let value: Double?

    init(from decoder: Decoder) throws {
        let field = try decoder.singleValueContainer()
        let number = (try? field.decode(Double.self))
            ?? (try? field.decode(String.self)).flatMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        value = number.flatMap { $0.isFinite && $0 != -99 ? $0 : nil }
    }
}
