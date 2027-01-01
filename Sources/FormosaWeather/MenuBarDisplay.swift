import Foundation

enum MenuBarDisplay: String, CaseIterable, Identifiable {
    case iconAndTemperature
    case temperatureOnly
    case iconOnly

    var id: Self { self }

    var title: String {
        switch self {
        case .iconAndTemperature: "圖示與氣溫"
        case .temperatureOnly: "僅氣溫"
        case .iconOnly: "僅圖示"
        }
    }

    static func load(from defaults: UserDefaults) -> Self {
        if let value = defaults.string(forKey: "menuBarDisplay"), let display = Self(rawValue: value) {
            return display
        }
        return defaults.object(forKey: "showsMenuBarTemperature") as? Bool == false ? .iconOnly : .iconAndTemperature
    }

    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: "menuBarDisplay")
    }

    func content(symbol: String, temperature: String?, isCurrent: Bool) -> (symbol: String?, temperature: String?) {
        // The menu bar item must remain visible so that settings are accessible before a reading arrives.
        guard let temperature else { return (symbol, nil) }
        switch self {
        case .iconAndTemperature: return (symbol, temperature)
        case .temperatureOnly: return isCurrent ? (nil, temperature) : (symbol, nil)
        case .iconOnly: return (symbol, nil)
        }
    }
}
