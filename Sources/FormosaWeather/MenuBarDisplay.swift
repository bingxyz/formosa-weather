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

enum MenuBarColorMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case system
    case colorful
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "預設"
        case .colorful: "彩色"
        case .custom: "自定義"
        }
    }

    static func load(from defaults: UserDefaults) -> Self {
        guard let value = defaults.string(forKey: "menuBarColorMode"),
              let mode = Self(rawValue: value) else {
            return .system
        }
        return mode
    }

    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: "menuBarColorMode")
    }
}

struct MenuBarColor: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    static let defaultCustom = MenuBarColor(red: 0.0, green: 0.48, blue: 1.0)

    init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    init?(hex: String) {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard raw.count == 6, let value = UInt32(raw, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0
        )
    }

    var hexString: String {
        let r = Int((red * 255).rounded())
        let g = Int((green * 255).rounded())
        let b = Int((blue * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    static func load(from defaults: UserDefaults) -> Self {
        guard let hex = defaults.string(forKey: "menuBarCustomColor"),
              let color = Self(hex: hex) else {
            return .defaultCustom
        }
        return color
    }

    func save(to defaults: UserDefaults) {
        defaults.set(hexString, forKey: "menuBarCustomColor")
    }
}

struct MenuBarColorStyle: Equatable, Sendable {
    var mode: MenuBarColorMode
    var customColor: MenuBarColor

    static let system = MenuBarColorStyle(mode: .system, customColor: .defaultCustom)
}
