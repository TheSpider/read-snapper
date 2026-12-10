import AppKit

import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @AppStorage(Prefs.saveFolderKey) private var saveFolder = Prefs.defaultSaveFolder
    @AppStorage(Prefs.colorKey) private var colorIndex = 0
    @AppStorage(Prefs.widthKey) private var widthIndex = 1
    @AppStorage(Prefs.closeAfterCopyKey) private var closeAfterCopy = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Capture") {
                LabeledContent("Capture shortcut:") { ShortcutRecorder() }
            }
            Section("Editor") {
                Picker("Default color:", selection: $colorIndex) {
                    ForEach(Palette.colors.indices, id: \.self) { i in
                        Text(Palette.colors[i].name).tag(i)
                    }
                }
                Picker("Default line width:", selection: $widthIndex) {
                    ForEach(Palette.widths.indices, id: \.self) { i in
                        Text(Palette.widths[i].name).tag(i)
                    }
                }
                Toggle("Close editor after copying", isOn: $closeAfterCopy)
            }
            Section("Saving") {
                LabeledContent("Save folder:") {
                    HStack {
                        Text((saveFolder as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("Choose…", action: chooseFolder)
                    }
                }
            }
            Section("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                LabeledContent("Quit ReadSnapper:") {
                    Button("Quit") { NSApp.terminate(nil) }
                }
            }
            Section {
                Text("Tip: if the menu-bar icon is hidden (e.g. behind the MacBook notch), open ReadSnapper again from Spotlight to get back to this window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: saveFolder)
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            saveFolder = url.path
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
