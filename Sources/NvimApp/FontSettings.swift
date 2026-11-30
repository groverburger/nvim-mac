import AppKit

extension Notification.Name {
    static let terminalFontChanged = Notification.Name("terminalFontChanged")
}

/// The terminal font, persisted in UserDefaults. Prefers an installed Nerd Font so icons in
/// popular Neovim plugins render correctly, falling back to SF Mono.
final class FontSettings {
    static let shared = FontSettings()

    private let defaults = UserDefaults.standard
    private let defaultSize: CGFloat = 13

    private static let preferredFamilies = [
        "JetBrainsMono Nerd Font Mono", "JetBrainsMono Nerd Font",
        "FiraCode Nerd Font Mono", "FiraCode Nerd Font",
        "Hack Nerd Font Mono", "Hack Nerd Font",
        "MesloLGS Nerd Font Mono", "MesloLGS NF",
        "SauceCodePro Nerd Font Mono", "SauceCodePro Nerd Font",
    ]

    var font: NSFont {
        get {
            let size = defaults.double(forKey: "FontSize")
            let pointSize = size > 0 ? CGFloat(size) : defaultSize
            if let name = defaults.string(forKey: "FontName"), let f = NSFont(name: name, size: pointSize) {
                return f
            }
            for family in Self.preferredFamilies {
                if let f = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: pointSize) {
                    return f
                }
            }
            return NSFont.monospacedSystemFont(ofSize: pointSize, weight: .regular)
        }
        set {
            defaults.set(newValue.fontName, forKey: "FontName")
            defaults.set(Double(newValue.pointSize), forKey: "FontSize")
            NotificationCenter.default.post(name: .terminalFontChanged, object: nil)
        }
    }

    func adjustSize(by delta: CGFloat) {
        let current = font
        let size = min(max(current.pointSize + delta, 8), 40)
        font = NSFontManager.shared.convert(current, toSize: size)
    }

    func resetSize() {
        font = NSFontManager.shared.convert(font, toSize: defaultSize)
    }
}
