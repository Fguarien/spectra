import SwiftUI

struct PlaylistsView: View {
    @EnvironmentObject var model: AppModel
    @State private var naming = false
    @State private var name = ""

    private var mine: [LocalPlaylist] { model.localPlaylists.filter { $0.kind != "radio" } }
    private var radios: [LocalPlaylist] { model.localPlaylists.filter { $0.kind == "radio" } }

    var body: some View {
        List {
            Section {
                NavigationLink(value: Route.favourites) {
                    Label("Favourite Songs", systemImage: "heart.fill")
                }
            }
            Section("Radio ♥") {
                if radios.isEmpty {
                    Text("Favourite a song to build a radio from similar tracks. This needs a Last.fm API key (Settings).")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(radios) { row($0, icon: "dot.radiowaves.left.and.right") }
            }
            Section("Spectra playlists") {
                ForEach(mine) { row($0, icon: "music.note.list") }
                Button { name = ""; naming = true } label: { Label("New playlist", systemImage: "plus") }
                    .accessibilityIdentifier("newPlaylist")
            }
            if !model.allPlaylists.isEmpty {
                Section("Plex playlists") {
                    ForEach(model.allPlaylists) { p in
                        NavigationLink(value: Route.playlist(p)) {
                            HStack {
                                Label(p.title, systemImage: "server.rack")
                                Spacer()
                                if let n = p.leafCount { Text("\(n)").foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Playlists")
        .refreshable { model.reloadPlaylists(); model.reloadLocalPlaylists() }
        .alert("New playlist", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Create") { model.newLocalPlaylist(named: name) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func row(_ p: LocalPlaylist, icon: String) -> some View {
        NavigationLink(value: Route.localPlaylist(p.id)) {
            HStack {
                Label(p.name, systemImage: icon)
                Spacer()
                Text("\(p.count)").foregroundStyle(.secondary)
            }
        }
    }
}

/// Songs of a playlist with its play buttons.
private struct PlaylistSongs: View {
    let tracks: [PlexMetadata]
    var removeTitle: LocalizedStringKey? = nil
    var remove: ((PlexMetadata) -> Void)? = nil
    @EnvironmentObject var model: AppModel

    var body: some View {
        if tracks.isEmpty {
            Text("No songs yet. Use “Add to playlist” on any song.")
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            PlayButtons(tracks: tracks).listRowSeparator(.hidden)
            Button { model.downloadAll(tracks) } label: { Label("Download all", systemImage: "arrow.down.circle") }
            ForEach(Array(tracks.enumerated()), id: \.offset) { i, t in
                TrackRow(track: t, coverURL: model.coverURL(t, size: 120),
                         play: { model.play(tracks, startAt: i) },
                         removeTitle: removeTitle,
                         remove: remove.map { f in { f(t) } })
            }
        }
    }
}

struct FavouritesView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        // `likesVersion` redraws the list when a heart changes.
        let _ = model.likesVersion
        List { PlaylistSongs(tracks: AppDatabase.shared.likedTracks()) }
            .listStyle(.plain)
            .navigationTitle("Favourite Songs")
    }
}

struct LocalPlaylistView: View {
    let id: Int64
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var tracks: [PlexMetadata] = []
    @State private var renaming = false
    @State private var deleting = false
    @State private var doomed: PlexMetadata?
    @State private var name = ""

    private var playlist: LocalPlaylist? { model.localPlaylists.first { $0.id == id } }

    var body: some View {
        List {
            PlaylistSongs(tracks: tracks, removeTitle: "Remove from playlist") { doomed = $0 }
        }
        .listStyle(.plain)
        .navigationTitle(playlist?.name ?? "")
        .task(id: playlist?.count) { tracks = playlist.map(model.localPlaylistTracks) ?? [] }
        .toolbar {
            Menu {
                Button { name = playlist?.name ?? ""; renaming = true } label: { Label("Rename…", systemImage: "pencil") }
                Button(role: .destructive) { deleting = true } label: { Label("Delete playlist…", systemImage: "trash") }
            } label: { Label("Playlist actions", systemImage: "ellipsis.circle") }
                .accessibilityIdentifier("playlistActions")
        }
        .alert("Rename playlist", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Rename") { if let playlist { model.renameLocalPlaylist(playlist, to: name) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this playlist?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete playlist", role: .destructive) {
                if let playlist { model.deleteLocalPlaylist(playlist) }
                dismiss()
            }
        }
        .confirmationDialog("Remove from playlist?", isPresented: Binding(
            get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
            titleVisibility: .visible, presenting: doomed) { track in
            Button("Remove from playlist", role: .destructive) {
                if let playlist { model.removeFromLocalPlaylist(playlist, track) }
                tracks.removeAll { $0 == track }
            }
        }
    }
}

struct ServerPlaylistView: View {
    let playlist: PlexMetadata
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var tracks: [PlexMetadata] = []
    @State private var loading = true
    @State private var deleting = false

    var body: some View {
        List {
            if loading { ProgressView().frame(maxWidth: .infinity) }
            else { PlaylistSongs(tracks: tracks) }
        }
        .listStyle(.plain)
        .navigationTitle(playlist.title)
        .task {
            tracks = await model.playlistTracks(playlist)
            loading = false
        }
        .toolbar {
            Menu {
                Button(role: .destructive) { deleting = true } label: {
                    Label("Delete on the server…", systemImage: "trash")
                }
            } label: { Label("Playlist actions", systemImage: "ellipsis.circle") }
        }
        .confirmationDialog("Delete this playlist from your Plex server?", isPresented: $deleting,
                            titleVisibility: .visible) {
            Button("Delete on the server", role: .destructive) {
                model.deletePlaylist(playlist)
                dismiss()
            }
        }
    }
}

struct AddToPlaylistView: View {
    let request: Screen.AddRequest
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                Section("New playlist") {
                    TextField("Name", text: $name)
                    Button("Create and add") {
                        model.newLocalPlaylist(named: name, with: request.tracks)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Section("Spectra playlists") {
                    ForEach(model.localPlaylists.filter { $0.kind != "radio" }) { p in
                        Button(p.name) {
                            AppDatabase.shared.append(request.tracks, toPlaylist: p.id)
                            model.reloadLocalPlaylists()
                            dismiss()
                        }
                    }
                }
                // Plex only accepts songs of the server the playlist lives on.
                if !model.playlists.isEmpty {
                    Section("Plex playlists") {
                        ForEach(model.playlists) { p in
                            Button(p.title) { model.addToPlaylist(p, tracks: request.tracks); dismiss() }
                        }
                    }
                }
            }
            .navigationTitle("Add to playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
