import AppKit

@MainActor
final class MenuBarLabelImage {
    static let cloudQuestionmarkSymbol = WeatherSymbol.unknown
    private var cached: (symbol: String?, temperature: String?, style: MenuBarColorStyle, image: NSImage)?

    func image(symbol: String?, temperature: String?, style: MenuBarColorStyle = .system) -> NSImage {
        if let cached,
           cached.symbol == symbol,
           cached.temperature == temperature,
           cached.style == style {
            return cached.image
        }

        let baseConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let measureSymbolName = symbol == Self.cloudQuestionmarkSymbol ? "cloud" : symbol
        let measureIcon = measureSymbolName.flatMap {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil)?
                .withSymbolConfiguration(baseConfig)
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        let measureCaption = temperature.map {
            NSAttributedString(string: $0, attributes: [.font: font])
        }

        let iconSize = measureIcon?.size ?? .zero
        let captionSize = measureCaption?.size() ?? .zero
        let spacing: CGFloat = measureIcon != nil && captionSize.width > 0 ? 5 : 0
        let size = NSSize(
            width: ceil(iconSize.width + spacing + captionSize.width),
            height: ceil(max(iconSize.height, captionSize.height))
        )

        let result = NSImage(size: size, flipped: false) { _ in
            if let symbol {
                if symbol == Self.cloudQuestionmarkSymbol {
                    Self.drawCloudQuestionmark(
                        in: NSRect(
                            x: 0,
                            y: (size.height - iconSize.height) / 2,
                            width: iconSize.width,
                            height: iconSize.height
                        ),
                        base: baseConfig,
                        style: style
                    )
                } else {
                    let configuredIcon = Self.configuredSymbol(name: symbol, base: baseConfig, style: style)
                    configuredIcon?.draw(in: NSRect(
                        x: 0,
                        y: (size.height - iconSize.height) / 2,
                        width: iconSize.width,
                        height: iconSize.height
                    ))
                }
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
        // Only when both icon and text use the default style do we emit a monochrome template image.
        result.isTemplate = style.usesTemplateImage
        cached = (symbol: symbol, temperature: temperature, style: style, image: result)
        return result
    }

    private static func drawCloudQuestionmark(
        in rect: NSRect, base: NSImage.SymbolConfiguration, style: MenuBarColorStyle
    ) {
        let cloud = configuredSymbol(name: "cloud", base: base, style: style)
        cloud?.draw(in: rect)

        let questionConfig = NSImage.SymbolConfiguration(pointSize: 7.5, weight: .bold)
        let question = configuredSymbol(name: "questionmark", base: questionConfig, style: style)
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
        name: String, base: NSImage.SymbolConfiguration, style: MenuBarColorStyle
    ) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        switch style.iconMode {
        case .system:
            if style.usesTemplateImage {
                return symbol.withSymbolConfiguration(base)
            }
            let config = base.applying(NSImage.SymbolConfiguration(paletteColors: [.labelColor, .labelColor, .labelColor]))
            return symbol.withSymbolConfiguration(config)
        case .colorful:
            let colors = colorfulPalette(for: name)
            let config = base.applying(NSImage.SymbolConfiguration(paletteColors: colors))
            return symbol.withSymbolConfiguration(config)
        }
    }

    private static func textColor(for style: MenuBarColorStyle) -> NSColor {
        switch style.textMode {
        case .system:
            return style.usesTemplateImage ? .black : .labelColor
        case .custom:
            return style.textColor.nsColor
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
