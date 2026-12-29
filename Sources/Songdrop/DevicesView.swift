import SongdropCore
import SwiftUI

struct DevicesView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section {
                ServicePicker()
                ForEach(model.folderProblems.sorted(by: { $0.key < $1.key }), id: \.key) { _, problem in
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
                if let service = model.service, let folder = model.folder(for: service) {
                    LabeledContent("Add songs from any device") {
                        Button("Show “\(SyncFolder.inboxName)”") { NSWorkspace.shared.open(folder.inbox) }
                    }
                }
            } header: {
                Text("Sync service")
            } footer: {
                if model.service != .iCloud {
                    Text(SyncService.iCloud.detectRoot(home: homeFolder) == nil
                         ? "Songs can't reach your iPhone and iPad until iCloud Drive is on, because the shortcuts read from there."
                         : "Songs are also copied to iCloud Drive, because the iPhone and iPad shortcuts read from there.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section("This Mac") {
                Steps([
                    "In Spotify, open Settings and turn on Show Local Files.",
                    "Click Add a source and choose the Songdrop folder inside Music.",
                ])
                LabeledContent("Finished songs") {
                    Button("Show in Finder") { NSWorkspace.shared.open(model.library.songsFolder) }
                }
                Toggle("Open Songdrop when I log in", isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin))
                Toggle("Even out the volume of new songs", isOn: Binding(get: { model.evensOutNewSongs }, set: model.setEvensOutNewSongs))
            }

            Section("Windows PC") {
                Steps([
                    windowsInstall,
                    windowsOffline,
                    "In Spotify, open Settings and turn on Show Local Files. Click Add a source and choose Songdrop, then \(SyncFolder.songsName).",
                ])
            }

            Section("iPhone and iPad") {
                Steps([
                    "In Spotify, open Settings and privacy, then Apps and devices, and turn on Local audio files. A Spotify folder then appears in the Files app under On My iPhone or On My iPad.",
                    "In the Files app, open iCloud Drive, then Songdrop. Tap Songdrop iPhone or Songdrop iPad to add the shortcut.",
                    "It asks for three folders. Choose the Spotify folder on the device, then Songdrop and \(SyncFolder.songsName) in iCloud Drive. The third one says Shortcuts, so change it to the Spotify folder too.",
                    "In the Shortcuts app, open the Songdrop shortcut, tap Edit, then Automation. Choose App, then Spotify and Is Opened. On iOS 26 or earlier, use the Automation tab instead and choose Run Immediately.",
                ])
                Text("To add a song from the phone, tap Share, then Save to Files, and pick Songdrop, then \(SyncFolder.inboxName).").foregroundStyle(.secondary)
                LabeledContent("Edit songs or see what's in Spotify's folder") {
                    Link("Open Fix your songs", destination: URL(string: "https://oscjoh104.github.io/songdrop/fix.html")!)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Sync and devices")
    }

    private var windowsOffline: String {
        model.service == .googleDrive
            ? "In File Explorer, right-click the Songdrop folder in Google Drive, choose Offline access, then Available offline."
            : "In File Explorer, right-click the Songdrop folder in \(model.service?.name ?? "iCloud Drive") and choose Always keep on this device."
    }

    private var windowsInstall: String {
        switch model.service {
        case .oneDrive: "Sign in to OneDrive with the same account as on this Mac."
        case .googleDrive: "Install Google Drive for desktop and sign in with the same account as on this Mac."
        default: "Install iCloud for Windows, sign in with your Apple account and turn on iCloud Drive."
        }
    }
}

private struct Steps: View {
    let steps: [String]
    init(_ steps: [String]) { self.steps = steps }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1).").monospacedDigit().foregroundStyle(.secondary)
                    Text(step).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
