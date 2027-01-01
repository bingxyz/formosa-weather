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

    @Test func savesAndLoadsMenuBarColorModeAndCustomColor() throws {
        let domain = "formosa-weather-color-test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }

        #expect(MenuBarColorMode.load(from: defaults) == .system)
        #expect(MenuBarColor.load(from: defaults) == .defaultCustom)

        MenuBarColorMode.colorful.save(to: defaults)
        #expect(MenuBarColorMode.load(from: defaults) == .colorful)

        MenuBarColorMode.custom.save(to: defaults)
        #expect(MenuBarColorMode.load(from: defaults) == .custom)

        let orange = try #require(MenuBarColor(hex: "#FF9500"))
        #expect(orange.hexString == "#FF9500")
        orange.save(to: defaults)
        #expect(MenuBarColor.load(from: defaults) == orange)
        #expect(MenuBarColor(hex: "invalid") == nil)
    }

    @Test @MainActor func menuBarImageUsesTemplateOnlyInDefaultMode() {
        let renderer = MenuBarLabelImage()
        let systemImage = renderer.image(symbol: "sun.max.fill", temperature: "22°", style: .system)
        #expect(systemImage.isTemplate)

        let colorfulImage = renderer.image(
            symbol: "sun.max.fill",
            temperature: "22°",
            style: MenuBarColorStyle(mode: .colorful, customColor: .defaultCustom)
        )
        #expect(!colorfulImage.isTemplate)

        let customImage = renderer.image(
            symbol: "sun.max.fill",
            temperature: "22°",
            style: MenuBarColorStyle(mode: .custom, customColor: .defaultCustom)
        )
        #expect(!customImage.isTemplate)
    }
}
