import SwiftUI

/// Searches the local copy of the library: instant, and works offline.
struct SearchView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var catalog = CatalogStore.shared
    @State private var query = ""

    var body: some View {
        let found = catalog.search(query)
        let songs = found.songs.sorted { $0.key < $1.key }.flatMap(\.value)
        let artists = query.count < 2 ? [] : catalog.artists.filter {
            CatalogStore.matches(CatalogStore.words(query), CatalogStore.words($0.name))
        }
        let playlists = query.count < 2 ? [] : model.allPlaylists.filter { $0.title.localizedStandardContains(query) }
        List {
            if !artists.isEmpty {
                Section("Artists") {
                    ForEach(artists.prefix(8)) { a in
                        NavigationLink(value: Route.artist(a.id)) { ArtistRow(artist: a) }
                    }
                }
            }
            if !found.albums.isEmpty {
                Section("Albums") {
                    ForEach(found.albums.prefix(10)) { album in
                        NavigationLink(value: Route.album(album.id)) {
                            HStack(spacing: 12) {
                                Cover(url: model.coverURL(album.coverTrack, size: 120)).frame(width: 44, height: 44)
                                VStack(alignment: .leading) {
                                    Text(album.title)
                                    Text(album.artist).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            if !songs.isEmpty {
                Section("Songs") {
                    ForEach(songs) { t in
                        TrackRow(track: t.meta, coverURL: model.coverURL(t, size: 120)) {
                            model.play([t.meta], startAt: 0)
                        }
                    }
                }
            }
            if !playlists.isEmpty {
                Section("Playlists") {
                    ForEach(playlists) { p in
                        NavigationLink(value: Route.playlist(p)) { Label(p.title, systemImage: "music.note.list") }
                    }
                }
            }
        }
        .overlay {
            if query.count < 2 {
                ContentUnavailableView("Search your music", systemImage: "magnifyingglass",
                                       description: Text("Artists, albums, songs and playlists."))
            } else if artists.isEmpty, songs.isEmpty, found.albums.isEmpty, playlists.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: Text("Search your music"))
        .autocorrectionDisabled()
    }
}
