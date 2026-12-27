import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var catalog = CatalogStore.shared

    var body: some View {
        List {
            Section { ConnectionBanner() }
                .listSectionSpacing(.compact)
            Section {
                row("Recently added", "clock", .recentlyAdded)
                row("Recently played", "play.circle", .recentlyPlayed)
                row("Artists", "music.mic", .artists)
                row("Albums", "square.stack", .albums)
                row("Songs", "music.note", .songs)
                row("Genres", "guitars", .genres)
            }
            if !catalog.albums.isEmpty {
                Section("Latest albums") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(recent) { album in
                                NavigationLink(value: Route.album(album.id)) {
                                    AlbumCell(album: album).frame(width: 140)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .navigationTitle("Library")
        .refreshable { model.refreshCatalog(force: true) }
        .toolbar {
            Button { model.refreshCatalog(force: true) } label: {
                Label("Refresh Library", systemImage: "arrow.clockwise")
            }
        }
    }

    private var recent: [CatalogAlbum] {
        Array(catalog.albums.sorted { $0.addedAt > $1.addedAt }.prefix(12))
    }

    private func row(_ title: LocalizedStringKey, _ icon: String, _ route: Route) -> some View {
        NavigationLink(value: route) { Label(title, systemImage: icon) }
    }
}

struct AlbumCell: View {
    let album: CatalogAlbum
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Cover(url: model.coverURL(album.coverTrack), corner: 10)
            Text(album.title).font(.subheadline).lineLimit(1)
            Text(album.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("album.\(album.title)")
    }
}

struct AlbumGrid: View {
    let albums: [CatalogAlbum]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 150), spacing: 16,
                                     alignment: .top)], spacing: 18) {
            ForEach(albums) { album in
                NavigationLink(value: Route.album(album.id)) { AlbumCell(album: album) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal)
    }
}

struct EmptyLibrary: View {
    var body: some View {
        ContentUnavailableView("Nothing here yet", systemImage: "music.note",
                               description: Text("The library appears once your server has answered."))
    }
}

struct AlbumsView: View {
    var recentOnly = false
    @ObservedObject private var catalog = CatalogStore.shared
    @AppStorage("albums.sort") private var sort = "title"

    private var albums: [CatalogAlbum] {
        if recentOnly { return Array(catalog.albums.sorted { $0.addedAt > $1.addedAt }.prefix(100)) }
        switch sort {
        case "artist": return catalog.albums.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case "year": return catalog.albums.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        default: return catalog.albums
        }
    }

    var body: some View {
        ScrollView {
            if albums.isEmpty { EmptyLibrary() } else { AlbumGrid(albums: albums) }
        }
        .navigationTitle(recentOnly ? "Recently added" : "Albums")
        .toolbar {
            if !recentOnly {
                Menu {
                    Picker("Sort by", selection: $sort) {
                        Text("Title").tag("title")
                        Text("Artist").tag("artist")
                        Text("Year").tag("year")
                    }
                } label: { Label("Sort by", systemImage: "arrow.up.arrow.down") }
            }
        }
    }
}

struct ArtistsView: View {
    @ObservedObject private var catalog = CatalogStore.shared
    @State private var filter = ""

    private var artists: [CatalogArtist] {
        filter.isEmpty ? catalog.artists : catalog.artists.filter { $0.name.localizedStandardContains(filter) }
    }

    var body: some View {
        List(artists) { artist in
            NavigationLink(value: Route.artist(artist.id)) { ArtistRow(artist: artist) }
        }
        .overlay { if catalog.artists.isEmpty { EmptyLibrary() } }
        .navigationTitle("Artists")
        .searchable(text: $filter, prompt: Text("Filter"))
    }
}

struct ArtistRow: View {
    let artist: CatalogArtist
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            Cover(url: model.coverURL(artist.albums.first?.coverTrack), corner: 22).frame(width: 44, height: 44)
            VStack(alignment: .leading) {
                Text(artist.name)
                Text("Albums: \(artist.albums.count)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ArtistView: View {
    let id: String
    @EnvironmentObject var model: AppModel
    @ObservedObject private var catalog = CatalogStore.shared

    private var artist: CatalogArtist? { catalog.artists.first { $0.id == id } }

    /// Similar artists the server knows and the library holds.
    private var similar: [CatalogArtist] {
        let names = Set(model.similarArtists.map { MergedArtist.normalise($0.title) })
        return catalog.artists.filter { names.contains($0.id) && $0.id != id }
    }

    var body: some View {
        ScrollView {
            if let artist {
                VStack(alignment: .leading, spacing: 16) {
                    PlayButtons(tracks: artist.albums.flatMap(\.tracks).map(\.meta)).padding(.horizontal)
                    AlbumGrid(albums: artist.albums)
                    if !similar.isEmpty {
                        Text("Similar artists").font(.title3.bold()).padding(.horizontal)
                        ForEach(similar) { other in
                            NavigationLink(value: Route.artist(other.id)) { ArtistRow(artist: other) }
                                .buttonStyle(.plain)
                                .padding(.horizontal)
                        }
                    }
                }
            }
        }
        .navigationTitle(artist?.name ?? "")
        .task(id: id) {
            model.similarArtists = []
            if let name = artist?.name,
               let row = model.artists.first(where: { MergedArtist.normalise($0.title) == MergedArtist.normalise(name) }) {
                model.loadSimilar(for: row)
            }
        }
    }
}

struct AlbumView: View {
    let id: String
    @EnvironmentObject var model: AppModel
    @ObservedObject private var catalog = CatalogStore.shared
    @ObservedObject private var downloads = DownloadManager.shared
    @State private var confirmingRemoval = false

    private var album: CatalogAlbum? { catalog.albums.first { $0.id == id } }

    var body: some View {
        List {
            if let album {
                let tracks = album.tracks.map(\.meta)
                Section {
                    VStack(spacing: 10) {
                        Cover(url: model.coverURL(album.coverTrack, size: 800), corner: 14)
                            .frame(maxWidth: 280)
                        Text(album.title).font(.title2.bold()).multilineTextAlignment(.center)
                        Text(album.artist).font(.title3).foregroundStyle(.secondary)
                        Text([album.genre, album.year.map(String.init), timeText(Double(album.durationMs) / 1000)]
                            .compactMap(\.self).joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                        PlayButtons(tracks: tracks)
                        download(album, tracks: tracks)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                }
                Section {
                    ForEach(Array(album.tracks.enumerated()), id: \.element.id) { i, t in
                        TrackRow(track: t.meta, number: t.trackNo, showsCover: false) {
                            model.play(tracks, startAt: i)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func download(_ album: CatalogAlbum, tracks: [PlexMetadata]) -> some View {
        switch downloads.state(of: tracks.map(\.ratingKey)) {
        case .full:
            Button(role: .destructive) { confirmingRemoval = true } label: {
                Label("Remove download", systemImage: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("removeAlbum")
            .confirmationDialog("Remove the download of this album?", isPresented: $confirmingRemoval,
                                titleVisibility: .visible) {
                Button("Remove download", role: .destructive) {
                    for t in tracks { downloads.removeDownload(ratingKey: t.ratingKey) }
                }
            }
        case .downloading(let done, let total):
            ProgressView(value: Double(done), total: Double(total)) {
                Text("Downloading \(done) of \(total)").font(.caption)
            }
        case .none, .partial:
            Button { model.downloadAll(tracks) } label: {
                Label("Download", systemImage: "arrow.down.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("downloadAlbum")
        }
    }
}

struct SongsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var catalog = CatalogStore.shared
    @AppStorage("songs.sort") private var sort = "title"
    @State private var filter = ""
    @State private var songs: [CatalogTrack] = []

    var body: some View {
        List {
            if !songs.isEmpty {
                Button { model.shuffle(catalog: songs) } label: { Label("Shuffle all", systemImage: "shuffle") }
                ForEach(Array(songs.enumerated()), id: \.element.id) { i, t in
                    TrackRow(track: t.meta, coverURL: model.coverURL(t, size: 120)) {
                        model.play(catalog: songs, startAt: i)
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay { if catalog.tracks.isEmpty { EmptyLibrary() } }
        .navigationTitle("Songs")
        .searchable(text: $filter, prompt: Text("Filter"))
        .task(id: "\(catalog.version)|\(sort)|\(filter)") {
            var list = filter.isEmpty ? catalog.tracks : catalog.tracks.filter {
                $0.title.localizedStandardContains(filter) || $0.artist.localizedStandardContains(filter)
            }
            switch sort {
            case "artist": list.sort { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
            case "added": list.sort { $0.addedAt > $1.addedAt }
            default: list.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            }
            songs = list
        }
        .toolbar {
            Menu {
                Picker("Sort by", selection: $sort) {
                    Text("Title").tag("title")
                    Text("Artist").tag("artist")
                    Text("Recently added").tag("added")
                }
            } label: { Label("Sort by", systemImage: "arrow.up.arrow.down") }
        }
    }
}

struct GenresView: View {
    @ObservedObject private var catalog = CatalogStore.shared

    var body: some View {
        List(catalog.genres) { genre in
            NavigationLink(value: Route.genre(genre.id)) {
                LabeledContent(genre.name, value: "\(genre.albums.count)")
            }
        }
        .overlay {
            if catalog.genres.isEmpty {
                ContentUnavailableView("No genres", systemImage: "guitars",
                                       description: Text("Your server gives no genre for these albums."))
            }
        }
        .navigationTitle("Genres")
    }
}

struct GenreView: View {
    let id: String
    @ObservedObject private var catalog = CatalogStore.shared

    private var genre: CatalogGenre? { catalog.genres.first { $0.id == id } }

    var body: some View {
        ScrollView {
            if let genre {
                PlayButtons(tracks: genre.albums.flatMap(\.tracks).map(\.meta)).padding(.horizontal)
                AlbumGrid(albums: genre.albums)
            }
        }
        .navigationTitle(genre?.name ?? "")
    }
}
