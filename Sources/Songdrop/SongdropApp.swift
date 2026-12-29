import SwiftUI

@main
struct SongdropApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Songdrop", id: "main") {
            MainView().environmentObject(model).frame(minWidth: 720, minHeight: 480)
        }
        .defaultSize(width: 860, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Songs…") { model.pickSongs() }.keyboardShortcut("o")
            }
            CommandGroup(replacing: .help) {
                Link("Songdrop Setup Guide", destination: URL(string: "https://oscjoh104.github.io/songdrop/")!)
            }
        }

        Window("Add your songs to Spotify", id: SpotifySteps.windowID) {
            SpotifySteps().environmentObject(model)
        }
        .windowLevel(.floating)
        .windowResizability(.contentSize)
        .defaultPosition(.topTrailing)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        MenuBarExtra("Songdrop", systemImage: model.state.pending.isEmpty ? "music.note.list" : "music.note") {
            MenuContent().environmentObject(model)
        }
    }
}

private struct MenuContent: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.status)
        Divider()
        Button("Add Songs…") { model.pickSongs() }
        Button("Open Songdrop") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Divider()
        Button("Quit Songdrop") { NSApp.terminate(nil) }
    }
}
