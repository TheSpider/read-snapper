import AppKit
import SwiftUI

/// Click, then press a key combo. Esc cancels, Delete clears.
struct ShortcutRecorder: View {
    @State private var shortcut = HotkeyManager.shared.shortcut
    @State private var recording = false
    @State private var monitor: Any?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Button(action: toggle) {
                    Text(recording ? "Type shortcut…" : (shortcut?.displayString ?? "None"))
                        .frame(minWidth: 110)
                }
                if shortcut != nil && !recording {
                    Button {
                        save(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .help("Clear shortcut")
                }
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
        .onDisappear(perform: stop)
    }

    private func toggle() {
        recording ? stop() : start()
    }

    private func start() {
        error = nil
        recording = true
        HotkeyManager.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch Int(event.keyCode) {
            case 53: // Esc
                stop()
            case 51, 117: // Delete / Forward Delete
                save(nil)
                stop()
            default:
                if let s = Shortcut(event: event) {
                    save(s)
                    stop()
                } else {
                    NSSound.beep()
                }
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        if !HotkeyManager.shared.activate() {
            error = "That shortcut is already used by another app."
        }
    }

    private func save(_ s: Shortcut?) {
        HotkeyManager.shared.shortcut = s
        shortcut = s
    }
}
