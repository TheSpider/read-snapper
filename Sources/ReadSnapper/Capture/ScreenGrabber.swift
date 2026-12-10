import AppKit
import ScreenCaptureKit

struct FrozenScreen {
    let screen: NSScreen
    let image: CGImage
}

enum ScreenGrabber {
    /// Snapshot every connected display at native pixel resolution.
    @MainActor
    static func grabAll() async throws -> [FrozenScreen] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screens = NSScreen.screens

        var jobs: [(NSScreen, SCDisplay)] = []
        for screen in screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let display = content.displays.first(where: { $0.displayID == number.uint32Value })
            else { continue }
            jobs.append((screen, display))
        }

        // Capture all displays concurrently.
        return try await withThrowingTaskGroup(of: (Int, CGImage).self) { group in
            for (index, job) in jobs.enumerated() {
                let display = job.1
                let scale = job.0.backingScaleFactor
                group.addTask {
                    let filter = SCContentFilter(display: display, excludingWindows: [])
                    let config = SCStreamConfiguration()
                    config.width = Int((CGFloat(display.width) * scale).rounded())
                    config.height = Int((CGFloat(display.height) * scale).rounded())
                    config.showsCursor = false
                    config.captureResolution = .best
                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    return (index, image)
                }
            }
            var results: [FrozenScreen] = []
            for try await (index, image) in group {
                results.append(FrozenScreen(screen: jobs[index].0, image: image))
            }
            return results
        }
    }
}
