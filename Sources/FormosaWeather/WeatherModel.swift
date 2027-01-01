import AppKit
import Combine
import Foundation
import OSLog

@MainActor
final class WeatherModel: ObservableObject {
    @Published private(set) var observation: Observation?
    @Published private(set) var forecast: ShortForecast?
    @Published private(set) var forecastError: WeatherError?
    @Published private(set) var error: WeatherError?
    @Published private(set) var isBusy = false
    @Published private(set) var hasKey = false

    private let client = CWAClient()
    private let logger = Logger(subsystem: "tw.formosa-weather.app", category: "Observations")
    private var apiKey: String?
    private var scheduledRefresh: Task<Void, Never>?
    private var lastAttempt: Date?
    private var nextForecastAttempt: Date?
    private var rateLimitUntil: Date?
    private var wakeNotification: AnyCancellable?

    func start() {
        wakeNotification = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        loadStoredKey(allowInteraction: false)
    }

    var canRefresh: Bool { !isBusy && apiKey != nil }

    func refresh(manual: Bool = false) {
        guard canRefresh, let apiKey else { return }
        if let rateLimitUntil, rateLimitUntil > .now { return }
        if let lastAttempt {
            let elapsed = Date.now.timeIntervalSince(lastAttempt)
            guard elapsed < 0 || elapsed >= (manual ? 10 : 600) else { return }
        }
        isBusy = true
        Task {
            defer { isBusy = false }
            await fetchWeather(using: apiKey)
        }
    }

    func authorizeStoredKey() {
        guard error == .keychainAccessRequired else { return }
        loadStoredKey(allowInteraction: true)
    }

    func saveKey(_ input: String) {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isBusy, !key.isEmpty else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await Task.detached { try APIKeyStore.save(key) }.value
                apiKey = key
                hasKey = true
                observation = nil
                forecast = nil
                forecastError = nil
                nextForecastAttempt = nil
                rateLimitUntil = nil
                await fetchWeather(using: key)
            } catch {
                self.error = .keychain
            }
        }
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
                nextForecastAttempt = nil
                error = .missingKey
                hasKey = false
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
                let key = try await Task.detached { try APIKeyStore.read(allowInteraction: allowInteraction) }.value
                apiKey = key
                hasKey = true
                await fetchWeather(using: key)
            } catch let failure as WeatherError {
                error = failure
                hasKey = failure == .keychainAccessRequired
                logger.info("\(failure.localizedDescription, privacy: .public)")
            } catch {
                self.error = .keychain
            }
        }
    }

    private func fetchWeather(using key: String) async {
        async let forecastUpdate: Void = updateForecast(using: key)
        await fetchObservation(using: key)
        await forecastUpdate
    }

    private func updateForecast(using key: String) async {
        guard nextForecastAttempt.map({ $0 <= .now }) ?? true else { return }
        do {
            forecast = try await client.shortForecast(key: key)
            forecastError = nil
            nextForecastAttempt = WeatherTime.nextForecastRefresh(after: .now)
        } catch let failure as WeatherError {
            forecastError = failure
            nextForecastAttempt = Date.now.addingTimeInterval(failure == .rateLimited ? 1_800 : 600)
        } catch {
            forecastError = .invalidResponse
            nextForecastAttempt = Date.now.addingTimeInterval(600)
        }
    }

    private func fetchObservation(using key: String) async {
        scheduledRefresh?.cancel()
        lastAttempt = .now
        do {
            let latest = try await client.observation(key: key)
            observation = latest
            error = nil
            rateLimitUntil = nil
            logger.info("Loaded station \(latest.stationID, privacy: .public)")
            scheduleRefresh(after: 600)
        } catch let failure as WeatherError {
            error = failure
            logger.info("\(failure.localizedDescription, privacy: .public)")
            switch failure {
            case .unauthorized:
                apiKey = nil
            case .rateLimited:
                rateLimitUntil = .now.addingTimeInterval(1_800)
                scheduleRefresh(after: 1_800)
            default:
                scheduleRefresh(after: 600)
            }
        } catch {
            self.error = .invalidResponse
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
