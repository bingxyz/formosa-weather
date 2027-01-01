import Foundation
import Testing
@testable import FormosaWeather

struct MenuBarDisplayTests {
    @Test func preservesTheExistingIconOnlyPreferenceAndSavesTheNewMode() throws {
        let domain = "formosa-weather-display-test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }

        #expect(MenuBarDisplay.load(from: defaults) == .iconAndTemperature)
        defaults.set(false, forKey: "showsMenuBarTemperature")
        #expect(MenuBarDisplay.load(from: defaults) == .iconOnly)
        MenuBarDisplay.temperatureOnly.save(to: defaults)
        #expect(MenuBarDisplay.load(from: defaults) == .temperatureOnly)
    }

    @Test func temperatureOnlyKeepsTheMenuBarReachableWithoutAnObservation() {
        let available = MenuBarDisplay.temperatureOnly.content(symbol: "cloud", temperature: "17°", isCurrent: true)
        #expect(available.symbol == nil)
        #expect(available.temperature == "17°")

        let unavailable = MenuBarDisplay.temperatureOnly.content(symbol: "cloud", temperature: nil, isCurrent: false)
        #expect(unavailable.symbol == "cloud")
        #expect(unavailable.temperature == nil)

        let stale = MenuBarDisplay.temperatureOnly.content(symbol: "clock", temperature: "17°", isCurrent: false)
        #expect(stale.symbol == "clock")
        #expect(stale.temperature == nil)
    }
}
