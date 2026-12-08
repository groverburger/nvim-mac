import AppKit

/// Reads and writes Neovim's 'guifont' option, using the syntax shared by MacVim, gVim and
/// Neovim GUIs: a comma-separated list of fonts, the first one installed wins. Each entry is a
/// font name followed by `:` options, e.g. `JetBrainsMono Nerd Font:h14`, `Menlo:h12:b`,
/// `Courier_New:h11` (gVim writes spaces as underscores). Options: `hN` size in points
/// (fractions allowed), `b` bold, `i` italic; others (`w`, `c`, `q`, `#`…) are ignored.
enum GuiFont {
    /// The first available font in `value`, or nil if none is installed. An entry with no name
    /// (`:h16`) keeps the current font and changes only its size or style.
    static func parse(_ value: String, current: NSFont) -> NSFont? {
        for entry in splitEntries(value) {
            if let font = font(for: entry, current: current) { return font }
        }
        return nil
    }

    /// The 'guifont' value naming `font`, as MacVim writes it: `PostScriptName:hSize`.
    static func describe(_ font: NSFont) -> String {
        let size = font.pointSize
        let sizeText = size == size.rounded() ? String(Int(size)) : String(format: "%g", size)
        return font.fontName.replacingOccurrences(of: ",", with: "\\,") + ":h" + sizeText
    }

    /// Splits on commas that are not escaped with a backslash.
    private static func splitEntries(_ value: String) -> [String] {
        var entries: [String] = []
        var current = ""
        var escaped = false
        for ch in value {
            if escaped {
                current.append(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "," {
                entries.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        entries.append(current)
        return entries.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func font(for entry: String, current: NSFont) -> NSFont? {
        let parts = entry.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let name = parts[0].trimmingCharacters(in: .whitespaces)
        var size = current.pointSize
        var traits: NSFontTraitMask = []
        for option in parts.dropFirst() {
            guard let flag = option.first else { continue }
            let rest = option.dropFirst()
            switch flag {
            case "h": if let s = Double(rest), s > 0 { size = CGFloat(min(s, 200)) }
            case "b": traits.insert(.boldFontMask)
            case "i": traits.insert(.italicFontMask)
            default: break
            }
        }

        var font: NSFont?
        if name.isEmpty || name == "*" {
            font = NSFontManager.shared.convert(current, toSize: size)
        } else {
            for candidate in [name, name.replacingOccurrences(of: "_", with: " ")] {
                font = NSFont(name: candidate, size: size)
                    ?? NSFontManager.shared.font(withFamily: candidate, traits: [], weight: 5, size: size)
                if font != nil { break }
            }
        }
        guard var result = font else { return nil }
        for trait in [NSFontTraitMask.boldFontMask, .italicFontMask] where traits.contains(trait) {
            result = NSFontManager.shared.convert(result, toHaveTrait: trait)
        }
        return result
    }
}
