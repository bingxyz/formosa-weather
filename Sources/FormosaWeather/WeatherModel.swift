import AppKit
import Combine
import CoreLocation
import Foundation
import OSLog

@MainActor
final class WeatherModel: ObservableObject {
    @Published private(set) var selection: WeatherSelection
    @Published private(set) var restoresCurrentLocation: Bool
    @Published private(set) var pinnedRegions: [WeatherRegion]
    var region: WeatherRegion { selection.region }
    var usesCurrentLocation: Bool { selection.location != nil }
    let locationRequest = CurrentLocationRequest()
    let requestStatistics = RequestStatistics()
    @Published private(set) var observation: Observation?
    @Published private(set) var advisories: [WeatherAdvisory] = []
    @Published private(set) var forecast: ShortForecast?
    @Published private(set) var forecastError: WeatherError?
    @Published private(set) var weeklyForecast: WeeklyForecast?
    @Published private(set) var weeklyForecastError: WeatherError?
    @Published var imageryOption: WeatherImageryOption = .radarLocal
    @Published var isRadarPanelOpen = false
    @Published private(set) var weatherImagery: WeatherImagery?
    @Published private(set) var isLoadingRadar = false
    @Published private(set) var radarError: WeatherError?
    @Published var earthquakeKind: EarthquakeKind = .significant
    @Published var isEarthquakePanelOpen = false
    @Published private(set) var earthquakeReportsByKind: [EarthquakeKind: [EarthquakeReport]] = [:]
    @Published private(set) var selectedEarthquakeIDByKind: [EarthquakeKind: String] = [:]
    @Published private(set) var earthquakeImageDataByURL: [URL: Data] = [:]
    @Published private(set) var isLoadingEarthquakeList = false
    @Published private(set) var isLoadingEarthquakeImage = false
    @Published private(set) var earthquakeError: WeatherError?
    @Published private(set) var earthquakeImageError: WeatherError?
    @Published private(set) var error: WeatherError?
    @Published private(set) var isBusy = false
    @Published private(set) var hasKey = false
    @Published private(set) var isKeyVerified = false
    @Published private(set) var canImportLegacyKey = false
    @Published var menuBarDisplay = MenuBarDisplay.load(from: .standard) {
        didSet { menuBarDisplay.save(to: .standard) }
    }
    @Published var showsMenuBarDecimal = MenuBarDisplay.loadShowsDecimal(from: .standard) {
        didSet { MenuBarDisplay.saveShowsDecimal(showsMenuBarDecimal, to: .standard) }
    }
    @Published var showsMenuBarAdvisoryDot = MenuBarDisplay.loadShowsAdvisoryDot(from: .standard) {
        didSet { MenuBarDisplay.saveShowsAdvisoryDot(showsMenuBarAdvisoryDot, to: .standard) }
    }
    @Published var menuBarIconColorMode = MenuBarIconColorMode.load(from: .standard) {
        didSet { menuBarIconColorMode.save(to: .standard) }
    }
    @Published var menuBarTextColorMode = MenuBarTextColorMode.load(from: .standard) {
        didSet { menuBarTextColorMode.save(to: .standard) }
    }
    @Published var menuBarCustomTextColor = MenuBarColor.load(from: .standard) {
        didSet { menuBarCustomTextColor.save(to: .standard) }
    }

    var menuBarAdvisoryTone: AdvisoryTone? {
        showsMenuBarAdvisoryDot ? advisories.highestTone : nil
    }

    var menuBarColorStyle: MenuBarColorStyle {
        MenuBarColorStyle(
            iconMode: menuBarIconColorMode,
            textMode: menuBarTextColorMode,
            textColor: menuBarCustomTextColor
        )
    }

    private lazy var client: CWAClient = makeClient()
    private let logger = Logger(subsystem: "tw.formosa-weather.app", category: "Observations")
    private var apiKey: String?
    private var scheduledRefresh: Task<Void, Never>?
    private var lastAttempt: Date?
    private var forecastCache: [String: ForecastEntry<ShortForecast>] = [:]
    private var weeklyForecastCache: [String: ForecastEntry<WeeklyForecast>] = [:]

    private struct ForecastEntry<Value> {
        var forecast: Value?
        var error: WeatherError?
        let nextAttempt: Date
    }
    private var rateLimitUntil: Date?
    private var wakeNotification: AnyCancellable?
    private var radarTask: Task<Void, Never>?
    private var earthquakeListTask: Task<Void, Never>?
    private var earthquakeImageTask: Task<Void, Never>?

    var currentEarthquakeReports: [EarthquakeReport] {
        earthquakeReportsByKind[earthquakeKind] ?? []
    }

    var selectedEarthquakeReport: EarthquakeReport? {
        let reports = currentEarthquakeReports
        if let selectedID = selectedEarthquakeIDByKind[earthquakeKind],
           let match = reports.first(where: { $0.id == selectedID }) {
            return match
        }
        return reports.first
    }

    var selectedEarthquakeImage: (url: URL, data: Data)? {
        guard let report = selectedEarthquakeReport else { return nil }
        for url in report.imageCandidateURLs {
            if let data = earthquakeImageDataByURL[url] {
                return (url, data)
            }
        }
        return nil
    }

    init() {
        let preference = WeatherLocationPreference.load(from: .standard)
        selection = WeatherSelection(region: preference.region)
        restoresCurrentLocation = preference.restoresCurrentLocation
        pinnedRegions = PinnedRegions.load(from: .standard)
    }

    private func makeClient() -> CWAClient {
        let statistics = requestStatistics
        return CWAClient { event in
            Task { @MainActor in
                statistics.record(event)
            }
        }
    }

    func start() {
        wakeNotification = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.refreshCurrentLocationSilently()
                    self?.refresh()
                }
            }
        loadStoredKey(allowInteraction: false)
        refreshCurrentLocationSilently()
    }

    private func refreshCurrentLocationSilently() {
        guard restoresCurrentLocation else { return }
        locationRequest.request(allowAuthorizationPrompt: false, silent: true) { [weak self] region, point in
            guard let self, self.restoresCurrentLocation else { return }
            if region == self.selection.region, let previous = self.selection.location {
                let moved = CLLocation(latitude: previous.latitude, longitude: previous.longitude)
                    .distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
                if moved < 500 { return }
            }
            self.selectCurrentLocation(region, point: point)
        }
    }

    var canRefresh: Bool { !isBusy && apiKey != nil }

    func refresh(manual: Bool = false) {
        guard canRefresh, let apiKey else { return }
        if let rateLimitUntil, rateLimitUntil > .now { return }
        if let lastAttempt {
            let elapsed = Date.now.timeIntervalSince(lastAttempt)
            guard elapsed < 0 || elapsed >= (manual ? 10 : 600) else { return }
        }
        if manual {
            refreshCurrentLocationSilently()
        }
        isBusy = true
        Task {
            defer { isBusy = false }
            await fetchWeather(using: apiKey, bypassObservationCache: manual)
        }
    }

    func selectRegion(_ region: WeatherRegion) {
        locationRequest.cancel()
        restoresCurrentLocation = false
        WeatherLocationPreference(region: region, restoresCurrentLocation: false).save(to: .standard)
        select(WeatherSelection(region: region))
    }

    func selectCurrentLocation(_ region: WeatherRegion, point: GeoPoint) {
        restoresCurrentLocation = true
        WeatherLocationPreference(region: region, restoresCurrentLocation: true).save(to: .standard)
        select(WeatherSelection(region: region, location: point))
    }

    func locateAndSelectCurrentLocation() {
        locationRequest.request { [weak self] region, point in
            self?.selectCurrentLocation(region, point: point)
        }
    }

    func isPinned(_ region: WeatherRegion) -> Bool {
        pinnedRegions.contains(region)
    }

    var canPinMore: Bool {
        pinnedRegions.count < PinnedRegions.maximumCount
    }

    func togglePinned(_ region: WeatherRegion) {
        if let index = pinnedRegions.firstIndex(of: region) {
            pinnedRegions.remove(at: index)
        } else if canPinMore {
            pinnedRegions.append(region)
        } else {
            return
        }
        PinnedRegions.save(pinnedRegions, to: .standard)
    }

    func removePinned(_ region: WeatherRegion) {
        guard pinnedRegions.contains(region) else { return }
        pinnedRegions.removeAll { $0 == region }
        PinnedRegions.save(pinnedRegions, to: .standard)
    }

    private func select(_ next: WeatherSelection) {
        guard next != selection else { return }
        selection = next
        observation = nil
        advisories = []
        setDisplayedForecast(forecastCache[next.region.id])
        setDisplayedWeek(weeklyForecastCache[next.region.id])
        if apiKey != nil {
            lastAttempt = nil
            if rateLimitUntil.map({ $0 <= .now }) ?? true {
                error = nil
                refresh()
            }
        }
    }

    func loadImagery(option: WeatherImageryOption? = nil, forceRefresh: Bool = false) {
        if let option {
            imageryOption = option
        }
        let targetOption = imageryOption
        guard let apiKey else {
            radarError = .missingKey
            return
        }
        radarTask?.cancel()
        isLoadingRadar = true
        radarError = nil
        radarTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.imageryOption == targetOption {
                    self.isLoadingRadar = false
                }
            }
            do {
                let imagery = try await self.client.weatherImagery(
                    key: apiKey,
                    option: targetOption,
                    bypassCache: forceRefresh
                )
                guard !Task.isCancelled, self.imageryOption == targetOption else { return }
                self.weatherImagery = imagery
                self.radarError = nil
            } catch let failure as WeatherError {
                guard !Task.isCancelled, self.imageryOption == targetOption else { return }
                self.radarError = failure
            } catch {
                guard !Task.isCancelled, self.imageryOption == targetOption else { return }
                self.radarError = .invalidResponse
            }
        }
    }

    func loadEarthquakes(kind: EarthquakeKind? = nil, forceRefresh: Bool = false) {
        if let kind {
            earthquakeKind = kind
        }
        let targetKind = earthquakeKind
        guard let apiKey else {
            earthquakeError = .missingKey
            return
        }
        let previousReports = earthquakeReportsByKind[targetKind] ?? []
        let previousSelectedID = selectedEarthquakeIDByKind[targetKind]
        let wasViewingLatest = previousSelectedID == nil || previousSelectedID == previousReports.first?.id

        earthquakeListTask?.cancel()
        isLoadingEarthquakeList = true
        earthquakeError = nil
        earthquakeListTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.earthquakeKind == targetKind {
                    self.isLoadingEarthquakeList = false
                }
            }
            do {
                let reports = try await self.client.earthquakeReports(
                    key: apiKey,
                    kind: targetKind,
                    bypassCache: forceRefresh
                )
                guard !Task.isCancelled else { return }
                self.earthquakeReportsByKind[targetKind] = reports
                let nextSelected: EarthquakeReport?
                if !wasViewingLatest,
                   let previousSelectedID,
                   let existing = reports.first(where: { $0.id == previousSelectedID }) {
                    nextSelected = existing
                } else {
                    nextSelected = reports.first
                }
                self.selectedEarthquakeIDByKind[targetKind] = nextSelected?.id
                guard self.earthquakeKind == targetKind else { return }
                self.earthquakeError = nil
                if let nextSelected {
                    self.loadEarthquakeImage(for: nextSelected, forceRefresh: false)
                } else {
                    self.earthquakeImageTask?.cancel()
                    self.isLoadingEarthquakeImage = false
                    self.earthquakeImageError = nil
                }
            } catch let failure as WeatherError {
                guard !Task.isCancelled, self.earthquakeKind == targetKind else { return }
                self.earthquakeError = failure
            } catch {
                guard !Task.isCancelled, self.earthquakeKind == targetKind else { return }
                self.earthquakeError = .invalidResponse
            }
        }
    }

    func selectEarthquake(_ report: EarthquakeReport) {
        earthquakeKind = report.kind
        selectedEarthquakeIDByKind[report.kind] = report.id
        earthquakeImageError = nil
        loadEarthquakeImage(for: report, forceRefresh: false)
    }

    func retrySelectedEarthquakeImage() {
        guard let report = selectedEarthquakeReport else { return }
        loadEarthquakeImage(for: report, forceRefresh: true)
    }

    private func loadEarthquakeImage(for report: EarthquakeReport, forceRefresh: Bool) {
        earthquakeImageTask?.cancel()
        let candidates = report.imageCandidateURLs
        guard !candidates.isEmpty else {
            isLoadingEarthquakeImage = false
            earthquakeImageError = nil
            return
        }
        if !forceRefresh, candidates.contains(where: { earthquakeImageDataByURL[$0] != nil }) {
            isLoadingEarthquakeImage = false
            earthquakeImageError = nil
            return
        }
        let targetReportID = report.id
        let targetKind = report.kind
        isLoadingEarthquakeImage = true
        earthquakeImageError = nil
        earthquakeImageTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.earthquakeKind == targetKind,
                   self.selectedEarthquakeIDByKind[targetKind] == targetReportID {
                    self.isLoadingEarthquakeImage = false
                }
            }
            var lastError: WeatherError = .invalidResponse
            for (index, imageURL) in candidates.enumerated() {
                guard !Task.isCancelled else { return }
                do {
                    let data = try await self.client.earthquakeReportImage(
                        url: imageURL,
                        datasetCode: targetKind.rawValue,
                        bypassCache: forceRefresh
                    )
                    guard !Task.isCancelled else { return }
                    self.earthquakeImageDataByURL[imageURL] = data
                    if self.earthquakeKind == targetKind,
                       self.selectedEarthquakeIDByKind[targetKind] == targetReportID {
                        self.earthquakeImageError = nil
                    }
                    return
                } catch let failure as WeatherError {
                    lastError = failure
                    let hasNext = index + 1 < candidates.count
                    if case .http(404) = failure, hasNext {
                        continue
                    }
                    break
                } catch {
                    lastError = .invalidResponse
                    break
                }
            }
            guard !Task.isCancelled,
                  self.earthquakeKind == targetKind,
                  self.selectedEarthquakeIDByKind[targetKind] == targetReportID else { return }
            self.earthquakeImageError = lastError
        }
    }

    func authorizeStoredKey() {
        guard error == .keychainAccessRequired else { return }
        loadStoredKey(allowInteraction: true)
    }

    func importLegacyKey() {
        guard !isBusy, canImportLegacyKey, !hasKey else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let key = try await Task.detached {
                    let key = try APIKeyStore.read(.legacy, allowInteraction: true)
                    try APIKeyStore.save(key)
                    return key
                }.value
                await useNewKey(key)
            } catch let failure as WeatherError {
                // Keep explicit import available if the legacy ACL denied this attempt.
                error = failure == .keychainAccessRequired ? .missingKey : failure
                if failure == .missingKey { canImportLegacyKey = false }
            } catch {
                self.error = .keychain
            }
        }
    }

    func saveKey(_ input: String) {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isBusy, !key.isEmpty else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await Task.detached { try APIKeyStore.save(key) }.value
                await useNewKey(key)
            } catch {
                self.error = .keychain
            }
        }
    }

    private func useNewKey(_ key: String) async {
        apiKey = key
        hasKey = true
        isKeyVerified = false
        canImportLegacyKey = false
        observation = nil
        advisories = []
        forecast = nil
        forecastError = nil
        forecastCache.removeAll()
        weeklyForecastCache.removeAll()
        setDisplayedWeek(nil)
        radarTask?.cancel()
        weatherImagery = nil
        radarError = nil
        isLoadingRadar = false
        earthquakeListTask?.cancel()
        earthquakeImageTask?.cancel()
        earthquakeReportsByKind.removeAll()
        selectedEarthquakeIDByKind.removeAll()
        earthquakeImageDataByURL.removeAll()
        isLoadingEarthquakeList = false
        isLoadingEarthquakeImage = false
        earthquakeError = nil
        earthquakeImageError = nil
        client = makeClient()
        rateLimitUntil = nil
        await fetchWeather(using: key)
    }

    func removeKey() {
        guard !isBusy else { return }
        scheduledRefresh?.cancel()
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await Task.detached { try APIKeyStore.remove() }.value
                apiKey = nil
                observation = nil
                forecast = nil
                forecastError = nil
                forecastCache.removeAll()
                weeklyForecastCache.removeAll()
                setDisplayedWeek(nil)
                radarTask?.cancel()
                weatherImagery = nil
                radarError = nil
                isLoadingRadar = false
                earthquakeListTask?.cancel()
                earthquakeImageTask?.cancel()
                earthquakeReportsByKind.removeAll()
                selectedEarthquakeIDByKind.removeAll()
                earthquakeImageDataByURL.removeAll()
                isLoadingEarthquakeList = false
                isLoadingEarthquakeImage = false
                earthquakeError = nil
                earthquakeImageError = nil
                client = makeClient()
                error = .missingKey
                hasKey = false
                isKeyVerified = false
                canImportLegacyKey = false
                lastAttempt = nil
                rateLimitUntil = nil
            } catch {
                self.error = .keychain
                if apiKey != nil { scheduleRefresh(after: 600) }
            }
        }
    }

    private func loadStoredKey(allowInteraction: Bool) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let key = try await Task.detached { try APIKeyStore.read(.app, allowInteraction: allowInteraction) }.value
                apiKey = key
                hasKey = true
                await fetchWeather(using: key)
            } catch let failure as WeatherError {
                error = failure
                hasKey = failure == .keychainAccessRequired
                if failure == .missingKey {
                    canImportLegacyKey = await Task.detached { APIKeyStore.hasLegacyKey() }.value
                }
                logger.info("\(failure.localizedDescription, privacy: .public)")
            } catch {
                self.error = .keychain
            }
        }
    }

    private func fetchWeather(using key: String, bypassObservationCache: Bool = false) async {
        var bypassCache = bypassObservationCache
        while true {
            let target = selection
            let shouldBypassCache = bypassCache
            async let forecastUpdate: Void = updateForecast(using: key, for: target.region, retryFailed: shouldBypassCache)
            async let weekUpdate: Void = updateWeeklyForecast(using: key, for: target.region, retryFailed: shouldBypassCache)
            async let advisoryUpdate: Void = updateAdvisories(using: key, for: target.region, bypassCache: shouldBypassCache)
            await fetchObservation(using: key, for: target, bypassCache: shouldBypassCache)
            await forecastUpdate
            await weekUpdate
            await advisoryUpdate
            guard target != selection, apiKey != nil, rateLimitUntil.map({ $0 <= .now }) ?? true else { return }
            bypassCache = false
        }
    }

    private func updateAdvisories(using key: String, for target: WeatherRegion, bypassCache: Bool) async {
        let latest = await client.advisories(key: key, region: target, bypassCache: bypassCache)
        if target == region {
            advisories = latest
        }
    }

    private func updateForecast(using key: String, for target: WeatherRegion, retryFailed: Bool) async {
        let entry = await refreshedForecast(
            previous: forecastCache[target.id],
            category: .shortForecast,
            datasetCode: target.dataset,
            retryFailed: retryFailed
        ) {
            try await client.shortForecast(key: key, region: target)
        }
        forecastCache[target.id] = entry
        if target == region { setDisplayedForecast(entry) }
    }

    private func updateWeeklyForecast(using key: String, for target: WeatherRegion, retryFailed: Bool) async {
        let entry = await refreshedForecast(
            previous: weeklyForecastCache[target.id],
            category: .weeklyForecast,
            datasetCode: target.weeklyDataset,
            retryFailed: retryFailed
        ) {
            try await client.weeklyForecast(key: key, region: target)
        }
        weeklyForecastCache[target.id] = entry
        if target == region { setDisplayedWeek(entry) }
    }

    private func refreshedForecast<Value: Sendable>(
        previous: ForecastEntry<Value>?,
        category: RequestEvent.Category,
        datasetCode: String,
        retryFailed: Bool,
        fetch: () async throws -> Value
    ) async -> ForecastEntry<Value> {
        if let previous, previous.nextAttempt > .now {
            let shouldRetryFailure = retryFailed && previous.error != nil && previous.error != .rateLimited
            if !shouldRetryFailure {
                if previous.forecast != nil {
                    requestStatistics.record(RequestEvent(
                        timestamp: .now,
                        category: category,
                        datasetCode: datasetCode,
                        outcome: .cacheHit,
                        durationMs: 0,
                        bytes: nil
                    ))
                }
                return previous
            }
        }
        do {
            let latest = try await fetch()
            return ForecastEntry(forecast: latest, error: nil, nextAttempt: WeatherTime.nextForecastRefresh(after: .now))
        } catch {
            let failure = error as? WeatherError ?? .invalidResponse
            let delay: TimeInterval = failure == .rateLimited ? 1_800 : 600
            return ForecastEntry(
                forecast: previous?.forecast, error: failure, nextAttempt: Date.now.addingTimeInterval(delay)
            )
        }
    }

    private func setDisplayedForecast(_ entry: ForecastEntry<ShortForecast>?) {
        forecast = entry?.forecast
        forecastError = entry?.error
    }

    private func setDisplayedWeek(_ entry: ForecastEntry<WeeklyForecast>?) {
        weeklyForecast = entry?.forecast
        weeklyForecastError = entry?.error
    }

    private func fetchObservation(using key: String, for target: WeatherSelection, bypassCache: Bool) async {
        scheduledRefresh?.cancel()
        lastAttempt = .now
        do {
            let latest = try await client.observation(
                key: key, region: target.region, origin: target.location, bypassCache: bypassCache
            )
            isKeyVerified = true
            if target == selection {
                observation = latest
                error = nil
                logger.info("Loaded station \(latest.stationID, privacy: .public)")
            }
            rateLimitUntil = nil
            scheduleRefresh(after: 600)
        } catch let failure as WeatherError {
            if target == selection || failure == .unauthorized || failure == .rateLimited {
                error = failure
                logger.info("\(failure.localizedDescription, privacy: .public)")
            }
            switch failure {
            case .unauthorized:
                apiKey = nil
                isKeyVerified = false
            case .rateLimited:
                rateLimitUntil = .now.addingTimeInterval(1_800)
                scheduleRefresh(after: 1_800)
            default:
                scheduleRefresh(after: 600)
            }
        } catch {
            if target == selection { self.error = .invalidResponse }
            scheduleRefresh(after: 600)
        }
    }

    private func scheduleRefresh(after seconds: Int) {
        scheduledRefresh = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(seconds))
                self?.refresh()
            } catch {}
        }
    }
}
