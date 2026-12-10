import AppKit

/// Fixed annotation palette and stroke widths.
enum Palette {
    static let colors: [(name: String, color: NSColor)] = [
        ("Red", NSColor(srgbRed: 0.93, green: 0.16, blue: 0.16, alpha: 1)),
        ("Yellow", NSColor(srgbRed: 1.00, green: 0.80, blue: 0.00, alpha: 1)),
        ("Green", NSColor(srgbRed: 0.18, green: 0.72, blue: 0.29, alpha: 1)),
        ("Blue", NSColor(srgbRed: 0.13, green: 0.45, blue: 0.98, alpha: 1)),
        ("Black", NSColor(srgbRed: 0.00, green: 0.00, blue: 0.00, alpha: 1)),
        ("White", NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 1)),
    ]
    /// Widths in points (multiplied by the capture's backing scale when drawn).
    static let widths: [(name: String, points: CGFloat)] = [
        ("Thin", 2), ("Medium", 4), ("Thick", 8),
    ]
}

/// UserDefaults-backed settings.
enum Prefs {
    static let saveFolderKey = "saveFolderPath"
    static let colorKey = "defaultColorIndex"
    static let widthKey = "defaultWidthIndex"
    static let closeAfterCopyKey = "closeAfterCopy"

    static var defaultSaveFolder: String {
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ReadSnapper").path
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            saveFolderKey: defaultSaveFolder,
            colorKey: 0,
            widthKey: 1,
            closeAfterCopyKey: true,
        ])
    }

    static var saveFolder: URL {
        URL(fileURLWithPath: UserDefaults.standard.string(forKey: saveFolderKey) ?? defaultSaveFolder)
    }
    static var colorIndex: Int {
        min(max(UserDefaults.standard.integer(forKey: colorKey), 0), Palette.colors.count - 1)
    }
    static var widthIndex: Int {
        min(max(UserDefaults.standard.integer(forKey: widthKey), 0), Palette.widths.count - 1)
    }
    static var closeAfterCopy: Bool { UserDefaults.standard.bool(forKey: closeAfterCopyKey) }
}
