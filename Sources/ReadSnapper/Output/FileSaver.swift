import CoreGraphics
import Foundation

enum FileSaver {
    /// Writes a PNG into the configured save folder and returns its URL.
    static func save(_ image: CGImage, scale: CGFloat) throws -> URL {
        let folder = Prefs.saveFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = "ReadSnapper \(formatter.string(from: Date()))"

        var url = folder.appendingPathComponent(base + ".png")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) (\(n)).png")
            n += 1
        }

        guard let data = ImageEncoder.png(image, scale: scale) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url, options: .atomic)
        return url
    }
}
