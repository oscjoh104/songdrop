import CoreImage.CIFilterBuiltins
import SongdropCore
import SwiftUI

struct SetupView: View {
    @EnvironmentObject var model: AppModel

    /// Opens the website at the iPhone and iPad steps.
    private let phoneSteps = URL(string: "https://oscjoh104.github.io/songdrop/?devices=mac,phone#phone")!

    var body: some View {
        Form {
            Section("Spotify on this Mac") {
                LabeledContent {
                    AddToSpotifyButton()
                } label: {
                    Text("Show your songs in Spotify")
                    Text("Copies the folder's path and shows you where to paste it.")
                }
                LabeledContent("Your songs are in \(model.songsPath)") {
                    CopyButton(title: "Copy path", text: model.songsPath)
                    Button("Show in Finder") { NSWorkspace.shared.open(model.library.songsFolder) }
                }
            }

            Section("iPhone and iPad") {
                HStack(spacing: 16) {
                    QRCode(text: phoneSteps.absoluteString).frame(width: 112, height: 112)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Point the iPhone or iPad camera at the code")
                        Text("The steps open there, with the shortcut ready to add.").font(.callout).foregroundStyle(.secondary)
                        CopyButton(title: "Copy link", text: phoneSteps.absoluteString).padding(.top, 4)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Windows PC") {
                Steps([windowsInstall, windowsFolder, "In Spotify, open Settings and turn on Show Local Files. Click Add a source, paste into the Folder box and click Select Folder."])
            }

            Section {
                ServicePicker()
                ForEach(model.folderProblems.sorted(by: { $0.key < $1.key }), id: \.key) { _, problem in
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
                if let service = model.service, let folder = model.folder(for: service) {
                    LabeledContent("To add songs from any device, put them in “\(SyncFolder.inboxName)”") {
                        Button("Open folder") { NSWorkspace.shared.open(folder.inbox) }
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

            Section("Options") {
                Toggle(isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin)) {
                    Text("Open Songdrop when I log in")
                    Text("Songs from your other devices are sent out while Songdrop is open.")
                }
                Toggle("Even out the volume of new songs", isOn: Binding(get: { model.evensOutNewSongs }, set: model.setEvensOutNewSongs))
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Setup")
    }

    private var windowsInstall: String {
        switch model.service {
        case .oneDrive: "Sign in to OneDrive with the same account as on this Mac."
        case .googleDrive: "Install Google Drive for desktop and sign in with the same account as on this Mac."
        default: "Install iCloud for Windows, sign in with your Apple Account and turn on iCloud Drive."
        }
    }

    private var windowsFolder: String {
        let keep = model.service == .googleDrive ? "Offline access, then Available offline" : "Always keep on this device"
        return "In File Explorer, open \(model.service?.name ?? "iCloud Drive"), then Songdrop. Right-click \(SyncFolder.songsName) and choose \(keep). Then open \(SyncFolder.songsName), right-click the address bar at the top and choose Copy address."
    }
}

/// One click copies the path, opens Spotify and keeps the steps in view on top of it.
struct AddToSpotifyButton: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Add to Spotify…") {
            if model.openSpotifyToAddFolder() { openWindow(id: SpotifySteps.windowID) }
        }
        .buttonStyle(.borderedProminent)
    }
}

/// A small window that stays above Spotify while the folder is added.
struct SpotifySteps: View {
    static let windowID = "spotify"
    @EnvironmentObject var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("The folder's path is copied", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
            Steps([
                "In Spotify, press **⌘** and **,** to open Settings.",
                "Turn on **Show Local Files** and click **Add a source**.",
                "Press **Shift ⌘ G**, then **⌘ V**, then **Return**.",
                "Click **Open**. Your songs are in Your Library, under **Local Files**.",
            ])
            HStack {
                CopyButton(title: "Copy path again", text: model.songsPath)
                Spacer()
                Button("Done") { dismissWindow(id: Self.windowID) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 360)
    }
}

/// Copies text, and says so for a moment.
struct CopyButton: View {
    let title: String
    let text: String
    @ViewState private var isCopied = false

    var body: some View {
        Button {
            copyToClipboard(text)
            isCopied = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                isCopied = false
            }
        } label: {
            // Both labels take up space, so the button keeps its size.
            ZStack {
                Text(title).opacity(isCopied ? 0 : 1)
                Text("Copied").opacity(isCopied ? 1 : 0)
            }
        }
        .accessibilityLabel(isCopied ? "Copied" : title)
    }
}

@MainActor
func copyToClipboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

struct QRCode: View {
    let text: String

    var body: some View {
        if let image = Self.image(for: text) {
            // The white edge is part of the code. Cameras need it, also in dark mode.
            Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit()
                .padding(6).background(.white, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel("QR code with a link to the steps")
        }
    }

    private static func image(for text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}

struct Steps: View {
    let steps: [LocalizedStringKey]
    init(_ steps: [String]) { self.steps = steps.map { LocalizedStringKey($0) } }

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
