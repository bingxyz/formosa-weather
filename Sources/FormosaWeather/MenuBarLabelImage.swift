import AppKit

@MainActor
final class MenuBarLabelImage {
    static let cloudQuestionmarkSymbol = WeatherSymbol.unknown
    private var cached: (
        symbol: String?,
        temperature: String?,
        style: MenuBarColorStyle,
        advisoryTone: AdvisoryTone?,
        isNight: Bool,
        image: NSImage
    )?

    func image(
        symbol: String?,
        temperature: String?,
        style: MenuBarColorStyle = .system,
        advisoryTone: AdvisoryTone? = nil,
        isNight: Bool = false
    ) -> NSImage {
        if let cached,
           cached.symbol == symbol,
           cached.temperature == temperature,
           cached.style == style,
           cached.advisoryTone == advisoryTone,
           cached.isNight == isNight {
            return cached.image
        }

        let usesTemplate = style.usesTemplateImage && advisoryTone == nil
        let baseConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let measureSymbolName: String? = switch symbol {
        case Self.cloudQuestionmarkSymbol: "cloud"
        case WeatherSymbol.cloudy: "cloud.fill"
        case "cloud.moon", "cloud.moon.fill": "cloud.sun.fill"
        default: symbol
        }
        let measureIcon = measureSymbolName.flatMap {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil)?
                .withSymbolConfiguration(baseConfig)
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        let measureCaption = temperature.map {
            NSAttributedString(string: $0, attributes: [.font: font])
        }

        let baseIconSize = measureIcon?.size ?? .zero
        let iconSize = symbol == WeatherSymbol.cloudy
            ? NSSize(width: ceil(baseIconSize.width * 1.12), height: ceil(baseIconSize.height * 1.08))
            : baseIconSize
        let captionSize = measureCaption?.size() ?? .zero
        let spacing: CGFloat = measureIcon != nil && captionSize.width > 0 ? 5 : 0
        let contentWidth = iconSize.width + spacing + captionSize.width
        let dotDiameter: CGFloat = 5.5
        let dotSpacing: CGFloat = advisoryTone != nil && contentWidth > 0 ? 4.5 : 0
        let dotWidth: CGFloat = advisoryTone != nil ? dotDiameter : 0
        let size = NSSize(
            width: ceil(contentWidth + dotSpacing + dotWidth),
            height: ceil(max(iconSize.height, captionSize.height, dotDiameter))
        )

        let result = NSImage(size: size, flipped: false) { _ in
            if let symbol {
                let iconRect = NSRect(
                    x: 0,
                    y: (size.height - iconSize.height) / 2,
                    width: iconSize.width,
                    height: iconSize.height
                )
                if symbol == Self.cloudQuestionmarkSymbol {
                    Self.drawCloudQuestionmark(
                        in: iconRect, base: baseConfig, style: style, usesTemplate: usesTemplate, isNight: isNight
                    )
                    if isNight {
                        Self.drawNightSparkle(in: iconRect, style: style, usesTemplate: usesTemplate)
                    }
                } else if symbol == WeatherSymbol.cloudy {
                    Self.drawDualCloud(
                        in: iconRect, pointSize: 14, style: style, usesTemplate: usesTemplate, isNight: isNight
                    )
                    if isNight {
                        Self.drawNightSparkle(in: iconRect, style: style, usesTemplate: usesTemplate)
                    }
                } else if symbol == "cloud.moon" || symbol == "cloud.moon.fill" {
                    let matchedConfig = NSImage.SymbolConfiguration(pointSize: 14.6, weight: .medium)
                    if let matchedIcon = Self.configuredSymbol(
                        name: symbol, base: matchedConfig, style: style, usesTemplate: usesTemplate, isNight: isNight
                    ) {
                        let s = matchedIcon.size
                        let drawRect = NSRect(
                            x: iconRect.midX - s.width / 2,
                            y: iconRect.midY - s.height / 2,
                            width: s.width,
                            height: s.height
                        )
                        matchedIcon.draw(in: drawRect)
                    }
                } else {
                    let configuredIcon = Self.configuredSymbol(
                        name: symbol, base: baseConfig, style: style, usesTemplate: usesTemplate, isNight: isNight
                    )
                    configuredIcon?.draw(in: iconRect)
                    if isNight, Self.supportsNightCloudSparkle(symbol) {
                        Self.drawNightSparkle(in: iconRect, style: style, usesTemplate: usesTemplate)
                    }
                }
            }
            if let temperature {
                let textColor = Self.textColor(for: style, usesTemplate: usesTemplate)
                let caption = NSAttributedString(string: temperature, attributes: [
                    .font: font,
                    .foregroundColor: textColor
                ])
                caption.draw(at: NSPoint(x: iconSize.width + spacing, y: (size.height - captionSize.height) / 2))
            }
            if let advisoryTone {
                let dotRect = NSRect(
                    x: contentWidth + dotSpacing,
                    y: (size.height - dotDiameter) / 2,
                    width: dotDiameter,
                    height: dotDiameter
                )
                let path = NSBezierPath(ovalIn: dotRect)
                Self.advisoryDotColor(for: advisoryTone).setFill()
                path.fill()
            }
            return true
        }
        // Only when icon, text, and no colored advisory dot are default do we emit a monochrome template image.
        result.isTemplate = usesTemplate
        cached = (
            symbol: symbol, temperature: temperature, style: style,
            advisoryTone: advisoryTone, isNight: isNight, image: result
        )
        return result
    }

    private static func advisoryDotColor(for tone: AdvisoryTone) -> NSColor {
        switch tone {
        case .red:
            NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark
                    ? NSColor(srgbRed: 1.0, green: 0.36, blue: 0.36, alpha: 1)
                    : NSColor(srgbRed: 0.86, green: 0.14, blue: 0.14, alpha: 1)
            }
        case .orange:
            NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark
                    ? NSColor(srgbRed: 1.0, green: 0.62, blue: 0.14, alpha: 1)
                    : NSColor(srgbRed: 0.90, green: 0.44, blue: 0.02, alpha: 1)
            }
        case .yellow:
            NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark
                    ? NSColor(srgbRed: 0.98, green: 0.84, blue: 0.22, alpha: 1)
                    : NSColor(srgbRed: 0.82, green: 0.64, blue: 0.0, alpha: 1)
            }
        case .neutral:
            .secondaryLabelColor
        }
    }

    private static func drawCloudQuestionmark(
        in rect: NSRect, base: NSImage.SymbolConfiguration, style: MenuBarColorStyle, usesTemplate: Bool, isNight: Bool
    ) {
        let cloud = configuredSymbol(
            name: "cloud", base: base, style: style, usesTemplate: usesTemplate, isNight: isNight
        )
        cloud?.draw(in: rect)

        let questionConfig = NSImage.SymbolConfiguration(pointSize: 7.5, weight: .bold)
        let question = configuredSymbol(
            name: "questionmark", base: questionConfig, style: style, usesTemplate: usesTemplate, isNight: isNight
        )
        guard let question else { return }
        let qSize = question.size
        // Shift slightly below the geometric center to sit visually centered inside the wider lower cloud body.
        let qRect = NSRect(
            x: rect.minX + (rect.width - qSize.width) / 2,
            y: rect.minY + (rect.height - qSize.height) / 2 - 1.2,
            width: qSize.width,
            height: qSize.height
        )
        question.draw(in: qRect)
    }

    private static func configuredSymbol(
        name: String, base: NSImage.SymbolConfiguration, style: MenuBarColorStyle, usesTemplate: Bool, isNight: Bool
    ) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        switch style.iconMode {
        case .system:
            if usesTemplate {
                return symbol.withSymbolConfiguration(base)
            }
            let config = base.applying(NSImage.SymbolConfiguration(paletteColors: [.labelColor, .labelColor, .labelColor]))
            return symbol.withSymbolConfiguration(config)
        case .colorful:
            let colors = colorfulPalette(for: name, isNight: isNight)
            let config = base.applying(NSImage.SymbolConfiguration(paletteColors: colors))
            return symbol.withSymbolConfiguration(config)
        }
    }

    private static func textColor(for style: MenuBarColorStyle, usesTemplate: Bool) -> NSColor {
        switch style.textMode {
        case .system:
            return usesTemplate ? .black : .labelColor
        case .custom:
            return style.textColor.nsColor
        }
    }

    private static func supportsNightCloudSparkle(_ symbol: String) -> Bool {
        switch symbol {
        case "cloud", "cloud.fill",
             "cloud.rain", "cloud.rain.fill",
             "cloud.bolt.rain", "cloud.bolt.rain.fill",
             "cloud.fog", "cloud.fog.fill",
             "cloud.snow", "cloud.snow.fill":
            return true
        default:
            return false
        }
    }

    private static func drawNightSparkle(in rect: NSRect, style: MenuBarColorStyle, usesTemplate: Bool) {
        let color: NSColor = switch style.iconMode {
        case .system:
            usesTemplate ? NSColor.black.withAlphaComponent(0.9) : NSColor.labelColor.withAlphaComponent(0.9)
        case .colorful:
            moonColor
        }
        color.setFill()

        // Crisp 4-point star near the upper-right of the cloud.
        let mainCenter = NSPoint(x: rect.maxX - 2.2, y: rect.maxY - 2.4)
        fourPointStarPath(center: mainCenter, radius: 2.3).fill()
    }

    private static func fourPointStarPath(center: NSPoint, radius: CGFloat) -> NSBezierPath {
        let inner = radius * 0.28
        let path = NSBezierPath()
        for i in 0..<8 {
            let angle = CGFloat(i) * (.pi / 4.0)
            let r = (i % 2 == 0) ? radius : inner
            let point = NSPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
            if i == 0 {
                path.move(to: point)
            } else {
                path.line(to: point)
            }
        }
        path.close()
        return path
    }

    private static func drawDualCloud(
        in rect: NSRect, pointSize: CGFloat, style: MenuBarColorStyle, usesTemplate: Bool, isNight: Bool
    ) {
        let (backColor, frontColor): (NSColor, NSColor) = switch style.iconMode {
        case .system:
            usesTemplate
                ? (NSColor.black.withAlphaComponent(0.45), .black)
                : (NSColor.labelColor.withAlphaComponent(0.45), .labelColor)
        case .colorful:
            isNight ? (nightCloudDeepColor, nightCloudLightColor) : (cloudDeepColor, cloudLightColor)
        }

        let backConfig = NSImage.SymbolConfiguration(pointSize: pointSize * 0.78, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [backColor]))
        let frontConfig = NSImage.SymbolConfiguration(pointSize: pointSize * 0.88, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [frontColor]))

        if let back = NSImage(systemSymbolName: "cloud.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(backConfig) {
            let s = back.size
            let r = NSRect(
                x: rect.midX - s.width / 2 + pointSize * 0.20,
                y: rect.midY - s.height / 2 + pointSize * 0.14,
                width: s.width,
                height: s.height
            )
            back.draw(in: r)
        }
        if let front = NSImage(systemSymbolName: "cloud.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(frontConfig) {
            let s = front.size
            let r = NSRect(
                x: rect.midX - s.width / 2 - pointSize * 0.14,
                y: rect.midY - s.height / 2 - pointSize * 0.08,
                width: s.width,
                height: s.height
            )
            front.draw(in: r)
        }
    }

    private static let cloudLightColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.68, green: 0.82, blue: 0.96, alpha: 1.0)
            : NSColor(srgbRed: 0.32, green: 0.50, blue: 0.70, alpha: 1.0)
    }

    private static let cloudMidColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.58, green: 0.74, blue: 0.90, alpha: 1.0)
            : NSColor(srgbRed: 0.26, green: 0.44, blue: 0.65, alpha: 1.0)
    }

    private static let cloudDeepColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.42, green: 0.57, blue: 0.74, alpha: 1.0)
            : NSColor(srgbRed: 0.18, green: 0.33, blue: 0.52, alpha: 1.0)
    }

    private static let nightCloudLightColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.62, green: 0.68, blue: 0.94, alpha: 1.0)
            : NSColor(srgbRed: 0.30, green: 0.35, blue: 0.60, alpha: 1.0)
    }

    private static let nightCloudMidColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.50, green: 0.56, blue: 0.85, alpha: 1.0)
            : NSColor(srgbRed: 0.24, green: 0.28, blue: 0.54, alpha: 1.0)
    }

    private static let nightCloudDeepColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.34, green: 0.39, blue: 0.68, alpha: 1.0)
            : NSColor(srgbRed: 0.16, green: 0.19, blue: 0.42, alpha: 1.0)
    }

    private static let nightRainColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.36, green: 0.76, blue: 1.0, alpha: 1.0)
            : NSColor(srgbRed: 0.10, green: 0.42, blue: 0.82, alpha: 1.0)
    }

    private static let nightFogColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.58, green: 0.78, blue: 0.84, alpha: 1.0)
            : NSColor(srgbRed: 0.24, green: 0.46, blue: 0.54, alpha: 1.0)
    }

    private static let moonColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.99, green: 0.86, blue: 0.42, alpha: 1.0)
            : NSColor(srgbRed: 0.84, green: 0.58, blue: 0.04, alpha: 1.0)
    }

    private static let boltColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? .systemYellow
            : NSColor(srgbRed: 0.82, green: 0.55, blue: 0.0, alpha: 1.0)
    }

    private static func colorfulPalette(for symbolName: String, isNight: Bool) -> [NSColor] {
        let cloud = isNight ? nightCloudMidColor : cloudMidColor
        let rain = isNight ? nightRainColor : NSColor.systemBlue
        let fog = isNight ? nightFogColor : NSColor.systemTeal
        switch symbolName {
        case "sun.max", "sun.max.fill":
            return [.systemOrange]
        case "moon.stars", "moon.stars.fill":
            return [moonColor, moonColor]
        case "cloud.sun", "cloud.sun.fill":
            return [cloud, .systemOrange]
        case "cloud.moon", "cloud.moon.fill":
            return [cloud, moonColor]
        case "cloud", "cloud.fill":
            return [cloud]
        case "cloud.rain", "cloud.rain.fill":
            return [cloud, rain]
        case "cloud.bolt.rain", "cloud.bolt.rain.fill":
            return [cloud, boltColor, rain]
        case "cloud.snow", "cloud.snow.fill":
            return [cloud, .systemCyan]
        case "cloud.fog", "cloud.fog.fill":
            return [cloud, fog]
        case "clock":
            return [.systemOrange]
        default:
            return [cloud]
        }
    }
}

extension MenuBarColor {
    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1.0)
    }

    init(nsColor: NSColor) {
        let srgb = nsColor.usingColorSpace(.sRGB) ?? nsColor
        self.init(
            red: Double(srgb.redComponent),
            green: Double(srgb.greenComponent),
            blue: Double(srgb.blueComponent)
        )
    }
}
