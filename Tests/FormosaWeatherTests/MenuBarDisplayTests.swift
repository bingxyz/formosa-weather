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

        #expect(!MenuBarDisplay.loadShowsDecimal(from: defaults))
        MenuBarDisplay.saveShowsDecimal(true, to: defaults)
        #expect(MenuBarDisplay.loadShowsDecimal(from: defaults))
        #expect(MenuBarDisplay.formatTemperature(14.6, showsDecimal: false) == "15°")
        #expect(MenuBarDisplay.formatTemperature(14.6, showsDecimal: true) == "14.6°")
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

    @Test func savesAndLoadsMenuBarIconAndTextColorPreferences() throws {
        let domain = "formosa-weather-color-test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }

        #expect(MenuBarIconColorMode.load(from: defaults) == .system)
        #expect(MenuBarTextColorMode.load(from: defaults) == .system)
        #expect(MenuBarColor.load(from: defaults) == .defaultCustom)

        MenuBarIconColorMode.colorful.save(to: defaults)
        #expect(MenuBarIconColorMode.load(from: defaults) == .colorful)

        MenuBarTextColorMode.custom.save(to: defaults)
        #expect(MenuBarTextColorMode.load(from: defaults) == .custom)

        let orange = try #require(MenuBarColor(hex: "#FF9500"))
        #expect(orange.hexString == "#FF9500")
        orange.save(to: defaults)
        #expect(MenuBarColor.load(from: defaults) == orange)
        #expect(MenuBarColor(hex: "invalid") == nil)
    }

    @Test @MainActor func menuBarImageUsesTemplateOnlyWhenBothIconAndTextAreDefault() {
        let renderer = MenuBarLabelImage()
        let systemImage = renderer.image(symbol: "sun.max.fill", temperature: "22°", style: .system)
        #expect(systemImage.isTemplate)

        let colorfulIconImage = renderer.image(
            symbol: "sun.max.fill",
            temperature: "22°",
            style: MenuBarColorStyle(iconMode: .colorful, textMode: .system, textColor: .defaultCustom)
        )
        #expect(!colorfulIconImage.isTemplate)

        let customTextImage = renderer.image(
            symbol: "sun.max.fill",
            temperature: "22°",
            style: MenuBarColorStyle(iconMode: .system, textMode: .custom, textColor: .defaultCustom)
        )
        #expect(!customTextImage.isTemplate)

        let missingKeyImage = renderer.image(
            symbol: MenuBarLabelImage.cloudQuestionmarkSymbol,
            temperature: nil,
            style: .system
        )
        #expect(missingKeyImage.isTemplate)
        #expect(missingKeyImage.size.width > 0 && missingKeyImage.size.height > 0)

        let dualCloudImage = renderer.image(
            symbol: WeatherSymbol.cloudy,
            temperature: "21°",
            style: MenuBarColorStyle(iconMode: .colorful, textMode: .system, textColor: .defaultCustom)
        )
        #expect(!dualCloudImage.isTemplate)
        #expect(dualCloudImage.size.width > 0 && dualCloudImage.size.height > 0)

        let advisoryDotImage = renderer.image(
            symbol: "sun.max.fill",
            temperature: "22°",
            style: .system,
            advisoryTone: .yellow
        )
        #expect(!advisoryDotImage.isTemplate)
        #expect(advisoryDotImage.size.width > systemImage.size.width)
    }

    @Test func advisoryDotPreferenceDefaultsToEnabledAndPersists() throws {
        let suite = "tw.formosa-weather.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(MenuBarDisplay.loadShowsAdvisoryDot(from: defaults) == true)
        MenuBarDisplay.saveShowsAdvisoryDot(false, to: defaults)
        #expect(MenuBarDisplay.loadShowsAdvisoryDot(from: defaults) == false)
    }
}
