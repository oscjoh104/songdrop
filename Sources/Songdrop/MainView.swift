import SongdropCore
import SwiftUI

enum Page: Hashable { case songs, setup }

struct MainView: View {
    @EnvironmentObject var model: AppModel
    @ViewState private var page: Page? = .songs

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                Label("Songs", systemImage: "music.note").badge(model.state.pending.count).tag(Page.songs)
                Label("Setup", systemImage: "laptopcomputer.and.iphone").tag(Page.setup)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
            .safeAreaInset(edge: .bottom) {
                Label(model.status, systemImage: model.folderProblems.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
        } detail: {
            if model.service == nil {
                WelcomeView(done: { page = .setup })
            } else if page == .setup {
                SetupView()
            } else {
                SongsView()
            }
        }
        .alert("Songdrop", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.message ?? "")
        }
    }
}

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    @ViewState private var opensAtLogin = true
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Choose where your songs sync").font(.title2.bold())
                Text("Songdrop makes a Songdrop folder there. Songs you put in it on any device are picked up by this Mac and sent to all of them.")
                    .foregroundStyle(.secondary)
                Toggle("Open Songdrop when I log in, so songs from other devices always come through", isOn: $opensAtLogin)
                ServicePicker(onChoose: {
                    if opensAtLogin { model.setOpensAtLogin(true) }
                    done()
                })
                .padding(.horizontal, 12).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            }
            .frame(maxWidth: 520, alignment: .leading).padding(32)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ServicePicker: View {
    @EnvironmentObject var model: AppModel
    var onChoose: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            ForEach(SyncService.allCases) { service in
                let found = service.detectRoot(home: homeFolder) != nil
                Button {
                    model.choose(service)
                    onChoose()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: model.service == service ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(model.service == service ? Color.accentColor : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(service.name)
                            Text(found ? "Ready on this Mac" : missing(service)).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 10).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!found)
                .accessibilityAddTraits(model.service == service ? .isSelected : [])
                if service != SyncService.allCases.last { Divider() }
            }
        }
    }

    private func missing(_ service: SyncService) -> String {
        service == .iCloud ? "Turn on iCloud Drive in System Settings first" : "Install \(service.name) on this Mac and sign in first"
    }
}
