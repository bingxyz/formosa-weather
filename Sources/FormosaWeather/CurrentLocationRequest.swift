import Combine
import CoreLocation
import Foundation

@MainActor
final class CurrentLocationRequest: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published private(set) var isLocating = false
    @Published private(set) var message: String?

    private var manager: CLLocationManager?
    private var timeout: Task<Void, Never>?
    private var completion: ((WeatherRegion, GeoPoint) -> Void)?
    private var waitingForFix = false
    private var silent = false

    func request(
        allowAuthorizationPrompt: Bool = true,
        silent: Bool = false,
        onSuccess: @escaping (WeatherRegion, GeoPoint) -> Void
    ) {
        guard manager == nil else { return }

        let manager = CLLocationManager()
        let authorization = manager.authorizationStatus
        if !allowAuthorizationPrompt, authorization != .authorizedAlways {
            return
        }
        self.manager = manager
        self.silent = silent
        completion = onSuccess
        isLocating = true
        if !silent { message = nil }
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.delegate = self
        if authorization == .notDetermined {
            scheduleTimeout(seconds: 60, message: "未取得定位授權。請再試一次，或手動選擇地區。")
            manager.requestWhenInUseAuthorization()
        } else {
            locationManagerDidChangeAuthorization(manager)
        }
    }

    func cancel() {
        timeout?.cancel()
        timeout = nil
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
        completion = nil
        waitingForFix = false
        silent = false
        isLocating = false
        message = nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard self.manager === manager else { return }

        switch manager.authorizationStatus {
        case .notDetermined:
            break
        case .authorizedAlways, .authorizedWhenInUse:
            guard !waitingForFix else { return }
            waitingForFix = true
            scheduleTimeout(seconds: 20, message: "定位逾時。請再試一次，或手動選擇地區。")
            manager.requestLocation()
        case .denied, .restricted:
            fail("定位權限未開啟。可在「系統設定 → 隱私權與安全性 → 定位服務」允許，或手動選擇地區。")
        @unknown default:
            fail("目前無法使用定位服務。請手動選擇地區。")
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard self.manager === manager else { return }
        let now = Date.now
        guard let fix = locations.reversed().first(where: {
            (0...2_000).contains($0.horizontalAccuracy)
                && abs($0.timestamp.timeIntervalSince(now)) <= 120
                && CLLocationCoordinate2DIsValid($0.coordinate)
        }) else {
            fail("目前的定位精度不足。請再試一次，或手動選擇地區。")
            return
        }
        let point = GeoPoint(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
        Task {
            let match = await Task.detached(priority: .userInitiated) { () -> (loaded: Bool, id: String?) in
                guard let boundaries = DistrictBoundaries.bundled else { return (false, nil) }
                return (true, boundaries.districtID(containing: point))
            }.value

            guard self.manager === manager else { return }
            guard match.loaded else {
                fail("無法讀取本機行政區界線。請手動選擇地區。")
                return
            }
            guard let id = match.id, let region = RegionCatalog.region(id: id) else {
                fail("目前位置無法對應到台灣支援的鄉鎮市區。請手動選擇地區。")
                return
            }
            let onSuccess = completion
            cancel()
            onSuccess?(region, point)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        guard self.manager === manager else { return }
        if (error as? CLError)?.code == .denied {
            locationManagerDidChangeAuthorization(manager)
            if self.manager === manager { fail("定位服務目前無法使用。請手動選擇地區。") }
        } else {
            fail("無法取得目前位置。請再試一次，或手動選擇地區。")
        }
    }

    private func fail(_ text: String) {
        let shouldShowMessage = !silent
        cancel()
        if shouldShowMessage { message = text }
    }

    private func scheduleTimeout(seconds: Int, message: String) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.fail(message)
        }
    }
}
