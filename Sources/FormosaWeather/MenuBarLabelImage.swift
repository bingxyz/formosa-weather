import AppKit

@MainActor
final class MenuBarLabelImage {
    private var cached: (symbol: String?, temperature: String?, style: MenuBarColorStyle, image: NSImage)?

    func image(symbol: String?, temperature: String?, style: MenuBarColorStyle = .system) -> NSImage {
        if let cached,
           cached.symbol == symbol,
           cached.temperature == temperature,
           cached.style == style {
            return cached.image
        }

        let baseConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let measureIcon = symbol.flatMap {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil)?
                .withSymbolConfiguration(baseConfig)
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        let measureCaption = temperature.map {
            NSAttributedString(string: $0, attributes: [.font: font])
        }

        let iconSize = measureIcon?.size ?? .zero
        let captionSize = measureCaption?.size() ?? .zero
        let spacing: CGFloat = measureIcon != nil && measureCaption != nil ? 5 : 0
        let size = NSSize(
            width: ceil(iconSize.width + spacing + captionSize.width),
            height: ceil(max(iconSize.height, captionSize.height))
        )

        let result = NSImage(size: size, flipped: false) { _ in
            if let symbol {
                let configuredIcon = Self.configuredSymbol(name: symbol, base: baseConfig, style: style)
                configuredIcon?.draw(in: NSRect(
                    x: 0,
                    y: (size.height - iconSize.height) / 2,
                    width: iconSize.width,
                    height: iconSize.height
                ))
            }
            if let temperature {
                let textColor = Self.textColor(for: style)
                let caption = NSAttributedString(string: temperature, attributes: [
                    .font: font,
                    .foregroundColor: textColor
                ])
                caption.draw(at: NSPoint(x: iconSize.width + spacing, y: (size.height - captionSize.height) / 2))
            }
            return true
        }
        // Only the default mode uses a template image so macOS applies the monochrome menu bar tint.
        result.isTemplate = style.mode == .system
        cached = (symbol: symbol, temperature: temperature, style: style, image: result)
        return result
    }

    private static func configuredSymbol(
        name: String, base: NSImage.SymbolConfiguration, style: MenuBarColorStyle
    ) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        switch style.mode {
        case .system:
            return symbol.withSymbolConfiguration(base)
        case .colorful:
            let colors = colorfulPalette(for: name)
            let config = base.applying(NSImage.SymbolConfiguration(paletteColors: colors))
            return symbol.withSymbolConfiguration(config)
        case .custom:
            let color = style.customColor.nsColor
            let config = base.applying(NSImage.SymbolConfiguration(paletteColors: [color, color, color]))
            return symbol.withSymbolConfiguration(config)
        }
    }

    private static func textColor(for style: MenuBarColorStyle) -> NSColor {
        switch style.mode {
        case .system:
            return .black
        case .colorful:
            return .labelColor
        case .custom:
            return style.customColor.nsColor
        }
    }

    private static func colorfulPalette(for symbolName: String) -> [NSColor] {
        let cloudColor = NSColor(srgbRed: 0.58, green: 0.74, blue: 0.90, alpha: 1.0)
        switch symbolName {
        case "sun.max", "sun.max.fill":
            return [.systemOrange]
        case "cloud.sun", "cloud.sun.fill":
            return [cloudColor, .systemOrange]
        case "cloud", "cloud.fill":
            return [cloudColor]
        case "cloud.rain", "cloud.rain.fill":
            return [cloudColor, .systemBlue]
        case "cloud.bolt.rain", "cloud.bolt.rain.fill":
            return [cloudColor, .systemYellow, .systemBlue]
        case "cloud.snow", "cloud.snow.fill":
            return [cloudColor, .systemCyan]
        case "cloud.fog", "cloud.fog.fill":
            return [cloudColor, .systemTeal]
        case "thermometer.medium":
            return [.systemOrange, .secondaryLabelColor]
        case "clock":
            return [.systemOrange]
        default:
            return [cloudColor]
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
