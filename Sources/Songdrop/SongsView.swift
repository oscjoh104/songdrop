import SongdropCore
import SwiftUI

struct SongsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.undoManager) private var undoManager
    @ViewState private var search = ""
    @ViewState private var editing: EditTarget?
    @ViewState private var removing: Song?
    @ViewState private var isTargeted = false

    private var songs: [Song] {
        guard !search.isEmpty else { return model.state.songs }
        return model.state.songs.filter { "\($0.title) \($0.artist) \($0.album)".localizedStandardContains(search) }
    }

    private var isEmpty: Bool {
        model.state.songs.isEmpty && model.state.pending.isEmpty && model.state.problems.isEmpty && model.ignored.isEmpty
    }

    var body: some View {
        Group {
            if isEmpty {
                ContentUnavailableView {
                    Label("Drop songs here", systemImage: "music.note")
                } description: {
                    Text("Add audio files you already have. MP3, M4A, WAV, AIFF and FLAC all work.")
                } actions: {
                    Button("Add songs…") { model.pickSongs() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
        }
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 3).padding(6).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls)
            return true
        } isTargeted: { isTargeted = $0 }
        .searchable(text: $search, prompt: "Search songs")
        .toolbar {
            if model.isWorking { ProgressView().controlSize(.small) }
            Button { model.pickSongs() } label: { Label("Add songs", systemImage: "plus") }.help("Add songs")
        }
        .navigationTitle("Songs")
        .sheet(item: $editing) { EditView(target: $0, undoManager: undoManager) }
        .confirmationDialog("Remove “\(removing?.title ?? "")”?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) { if let removing { model.remove(removing.id) } }
        } message: {
            Text("It's moved to the Trash on this Mac and removed from your sync folder. Copies already in Spotify's folder on your iPhone and iPad stay there until you delete them in the Files app.")
        }
    }

    private var list: some View {
        List {
            if !model.state.pending.isEmpty {
                Section("Needs details before it can sync") {
                    ForEach(model.state.pending) { song in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.originalName).lineLimit(1)
                                Text("Title or artist is missing").font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Add details…") { editing = EditTarget(id: song.id, isReleased: false) }
                            Button("Remove", role: .destructive) { model.remove(song.id) }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            if !model.state.problems.isEmpty || !model.ignored.isEmpty {
                Section("Couldn't be added") {
                    ForEach(model.state.problems) { problem in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(problem.fileName).lineLimit(1)
                                Text(problem.message).font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Dismiss") { model.dismiss(problem) }
                        }
                        .padding(.vertical, 4)
                    }
                    ForEach(model.ignored, id: \.self) { name in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).lineLimit(1)
                            Text("Songdrop can't use this type of file. It's still in “\(SyncFolder.inboxName)”.").font(.callout).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            Section(songs.isEmpty ? "" : "Ready to play") {
                ForEach(songs) { song in
                    SongRow(song: song, edit: { editing = EditTarget(id: song.id, isReleased: true) })
                        .contextMenu {
                            Button("Edit details…") { editing = EditTarget(id: song.id, isReleased: true) }
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([model.library.songsFolder.appendingPathComponent(song.fileName)])
                            }
                            Divider()
                            Button("Remove…", role: .destructive) { removing = song }
                        }
                        .onTapGesture(count: 2) { editing = EditTarget(id: song.id, isReleased: true) }
                }
            }
        }
        .overlay { if songs.isEmpty && !search.isEmpty { ContentUnavailableView.search(text: search) } }
    }
}

private struct SongRow: View {
    @EnvironmentObject var model: AppModel
    let song: Song
    let edit: () -> Void
    @ViewState private var cover: NSImage?

    var body: some View {
        HStack(spacing: 12) {
            CoverView(image: cover, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).lineLimit(1)
                Text(song.album.isEmpty ? song.artist : "\(song.artist) · \(song.album)")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if !song.hasCover { Text("No cover").font(.callout).foregroundStyle(.secondary) }
            Text(Duration.seconds(song.duration).formatted(.time(pattern: .minuteSecond)))
                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            Button(action: edit) { Label("Edit details", systemImage: "pencil").labelStyle(.iconOnly) }
                .buttonStyle(.borderless).help("Edit details")
        }
        .padding(.vertical, 3).contentShape(Rectangle())
        .task(id: "\(song.id)\(song.version)") {
            cover = nil
            guard song.hasCover, let data = await model.library.tags(for: song.id)?.cover else { return }
            cover = AudioFile.cover(from: data, maxPixels: 120).flatMap(NSImage.init(data:))
        }
    }
}

struct CoverView: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.36)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.1))
        .accessibilityHidden(true)
    }
}

struct EditTarget: Identifiable {
    let id: UUID
    let isReleased: Bool
}

struct EditView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let target: EditTarget
    /// The main window's, because the sheet's own one goes away with it.
    let undoManager: UndoManager?
    @ViewState private var tags = SongTags()
    @ViewState private var evenVolume = false
    @ViewState private var original = SongTags()
    /// The details from before the first edit.
    @ViewState private var first: SongTags?
    @ViewState private var isLoaded = false
    @ViewState private var isSaving = false
    @ViewState private var problem: String?

    private var changesIdentity: Bool {
        target.isReleased && (tags.title != original.title || tags.artist != original.artist || tags.album != original.album)
    }

    private var volumeText: String {
        guard target.isReleased, let song = model.state.songs.first(where: { $0.id == target.id }), song.evenVolume == evenVolume, evenVolume else {
            return "Makes it as loud as the other songs."
        }
        let change = song.volume ?? 0
        guard abs(change) >= 0.05 else { return "It's already as loud as the other songs." }
        return "Turned \(change > 0 ? "up" : "down") \(abs(change).formatted(.number.precision(.fractionLength(0...1)))) decibels."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(target.isReleased ? "Edit details" : "Add details").font(.title3.bold())
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 8) {
                    CoverView(image: tags.cover.flatMap(NSImage.init(data:)), size: 140)
                        .dropDestination(for: URL.self) { urls, _ in urls.first.map(useCover) ?? false }
                    Button("Choose cover…", action: chooseCover)
                }
                Form {
                    TextField("Title", text: $tags.title)
                    TextField("Artist", text: $tags.artist)
                    TextField("Album", text: $tags.album)
                    Toggle(isOn: $evenVolume) {
                        Text("Even out the volume")
                        Text(volumeText)
                    }
                    .padding(.top, 6)
                }
                .frame(width: 300)
            }
            if changesIdentity {
                Label("If this song is already in a playlist, add it there again after saving. Spotify sees it as a new song.", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: 456, alignment: .leading)
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.red).frame(maxWidth: 456, alignment: .leading) }
            HStack {
                if let first { Button("Original details") { tags = first }.disabled(tags == first) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(target.isReleased ? "Save" : "Save and sync", action: save)
                    .keyboardShortcut(.defaultAction).disabled(!tags.isComplete || !isLoaded || isSaving)
            }
        }
        .padding(20)
        .task {
            guard let loaded = await model.library.details(for: target.id) else { problem = "This song's file can't be read."; return }
            tags = loaded.tags
            original = loaded.tags
            evenVolume = loaded.evenVolume
            first = await model.library.firstDetails(for: target.id)
            isLoaded = true
        }
    }

    private func save() {
        isSaving = true
        Task {
            problem = await model.save(target.id, details: SongDetails(tags: tags, evenVolume: evenVolume), undo: undoManager)
            isSaving = false
            if problem == nil { dismiss() }
        }
    }

    private func chooseCover() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url { _ = useCover(url) }
    }

    private func useCover(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url), let cover = AudioFile.cover(from: data) else {
            problem = "That file isn't an image Songdrop can read."
            return false
        }
        tags.cover = cover
        return true
    }
}
