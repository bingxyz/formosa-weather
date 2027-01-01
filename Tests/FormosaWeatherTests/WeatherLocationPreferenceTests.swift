import Foundation
import Testing
@testable import FormosaWeather

struct WeatherLocationPreferenceTests {
    @Test func reopeningUsesLastLocatedDistrictAndStoresNoCoordinates() throws {
        let name = "formosa-weather-location-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(WeatherRegion.daan.id, forKey: "selectedDistrict")
        let located = try #require(RegionCatalog.region(id: "65000010"))
        preference(located, automatic: true).save(to: defaults)

        let reopened = try #require(UserDefaults(suiteName: name))
        let restored = WeatherLocationPreference.load(from: reopened)
        #expect(restored.region == located)
        #expect(restored.restoresCurrentLocation)
        let stored = try #require(reopened.dictionary(forKey: "weatherLocation"))
        #expect(Set(stored.keys) == ["district", "currentLocation"])
    }

    @Test func choosingManuallyClearsAutomaticLocationAndSupportsOlderPreferences() throws {
        let name = "formosa-weather-location-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let manual = try #require(RegionCatalog.region(id: "65000010"))
        defaults.set(manual.id, forKey: "selectedDistrict")
        #expect(WeatherLocationPreference.load(from: defaults) == preference(manual, automatic: false))

        preference(.daan, automatic: true).save(to: defaults)
        preference(.daan, automatic: false).save(to: defaults)
        #expect(WeatherLocationPreference.load(from: defaults) == preference(.daan, automatic: false))
    }

    private func preference(_ region: WeatherRegion, automatic: Bool) -> WeatherLocationPreference {
        WeatherLocationPreference(region: region, restoresCurrentLocation: automatic)
    }
}
