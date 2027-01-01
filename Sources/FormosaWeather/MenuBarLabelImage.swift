import AppKit

@MainActor
final class MenuBarLabelImage {
    private var cached: (symbol: String?, temperature: String?, image: NSImage)?

    func image(symbol: String?, temperature: String?) -> NSImage {
        if let cached, cached.symbol == symbol, cached.temperature == temperature {
            return cached.image
        }

        let icon = symbol.flatMap {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        }
        let caption = temperature.map {
            NSAttributedString(string: $0, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular),
                .foregroundColor: NSColor.black
            ])
        }

        let iconSize = icon?.size ?? .zero
        let captionSize = caption?.size() ?? .zero
        let spacing: CGFloat = icon != nil && caption != nil ? 5 : 0
        let size = NSSize(
            width: ceil(iconSize.width + spacing + captionSize.width),
            height: ceil(max(iconSize.height, captionSize.height))
        )
        // MenuBarExtra consumes an image label. Drawing both elements as a template
        // keeps the number visible and lets the system apply the menu bar color.
        let result = NSImage(size: size, flipped: false) { _ in
            icon?.draw(in: NSRect(x: 0, y: (size.height - iconSize.height) / 2,
                                  width: iconSize.width, height: iconSize.height))
            caption?.draw(at: NSPoint(x: iconSize.width + spacing, y: (size.height - captionSize.height) / 2))
            return true
        }
        result.isTemplate = true
        cached = (symbol: symbol, temperature: temperature, image: result)
        return result
    }
}
