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

    static func formatTemperature(_ celsius: Double, showsDecimal: Bool) -> String {
        let digits = showsDecimal ? 1 : 0
        return "\(celsius.formatted(.number.precision(.fractionLength(digits))))°"
    }

    static func loadShowsDecimal(from defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: "showsMenuBarDecimal")
    }

    static func saveShowsDecimal(_ value: Bool, to defaults: UserDefaults) {
        defaults.set(value, forKey: "showsMenuBarDecimal")
    }

    static func loadShowsAdvisoryDot(from defaults: UserDefaults) -> Bool {
        if defaults.object(forKey: "showsMenuBarAdvisoryDot") == nil {
            return true
        }
        return defaults.bool(forKey: "showsMenuBarAdvisoryDot")
    }

    static func saveShowsAdvisoryDot(_ value: Bool, to defaults: UserDefaults) {
        defaults.set(value, forKey: "showsMenuBarAdvisoryDot")
    }
}

enum MenuBarIconColorMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case system
    case colorful

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "預設"
        case .colorful: "彩色"
        }
    }

    static func load(from defaults: UserDefaults) -> Self {
        if let value = defaults.string(forKey: "menuBarIconColorMode"),
           let mode = Self(rawValue: value) {
            return mode
        }
        if defaults.string(forKey: "menuBarColorMode") == Self.colorful.rawValue {
            return .colorful
        }
        return .system
    }

    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: "menuBarIconColorMode")
    }
}

enum MenuBarTextColorMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case system
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "預設"
        case .custom: "自訂"
        }
    }

    static func load(from defaults: UserDefaults) -> Self {
        if let value = defaults.string(forKey: "menuBarTextColorMode"),
           let mode = Self(rawValue: value) {
            return mode
        }
        if defaults.string(forKey: "menuBarColorMode") == Self.custom.rawValue {
            return .custom
        }
        return .system
    }

    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: "menuBarTextColorMode")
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
    var iconMode: MenuBarIconColorMode
    var textMode: MenuBarTextColorMode
    var textColor: MenuBarColor

    var usesTemplateImage: Bool {
        iconMode == .system && textMode == .system
    }

    static let system = MenuBarColorStyle(iconMode: .system, textMode: .system, textColor: .defaultCustom)
}
