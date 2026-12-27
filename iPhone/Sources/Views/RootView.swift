import SwiftUI

enum MainTab: Hashable { case library, playlists, downloads, settings, search }

/// Destinations shared by every tab's navigation stack.
enum Route: Hashable {
    case recentlyAdded, recentlyPlayed, artists, albums, songs, genres
    case artist(String), album(String), genre(String)
    case favourites, localPlaylist(Int64), playlist(PlexMetadata)
}

extension View {
    func routes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .recentlyAdded: AlbumsView(recentOnly: true)
            case .recentlyPlayed: HistoryView()
            case .artists: ArtistsView()
            case .albums: AlbumsView()
            case .songs: SongsView()
            case .genres: GenresView()
            case .artist(let id): ArtistView(id: id)
            case .album(let id): AlbumView(id: id)
            case .genre(let id): GenreView(id: id)
            case .favourites: FavouritesView()
            case .localPlaylist(let id): LocalPlaylistView(id: id)
            case .playlist(let p): ServerPlaylistView(playlist: p)
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.accounts.isEmpty {
            LoginView()
        } else {
            MainView()
                .sheet(item: $model.authPage) { url in SafariPage(url: url).ignoresSafeArea() }
        }
    }
}

struct MainView: View {
    @EnvironmentObject var screen: Screen
    @ObservedObject private var player = AudioPlayer.shared
    @ObservedObject private var radio = RadioBuilder.shared

    var body: some View {
        TabView(selection: $screen.tab) {
            Tab("Library", systemImage: "music.note.house", value: MainTab.library) {
                NavigationStack { LibraryView().routes() }
            }
            Tab("Playlists", systemImage: "music.note.list", value: MainTab.playlists) {
                NavigationStack { PlaylistsView().routes() }
            }
            Tab("Downloads", systemImage: "arrow.down.circle", value: MainTab.downloads) {
                NavigationStack { DownloadsView() }
            }
            Tab("Settings", systemImage: "gearshape", value: MainTab.settings) {
                NavigationStack { SettingsView() }
            }
            Tab(value: MainTab.search, role: .search) {
                NavigationStack { SearchView().routes() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .modifier(MiniPlayerAccessory(visible: player.current != nil))
        .fullScreenCover(isPresented: $screen.showingPlayer) { NowPlayingView() }
        .sheet(item: $screen.adding) { AddToPlaylistView(request: $0) }
        .confirmationDialog("Remove this download?", isPresented: Binding(
            get: { screen.removing != nil }, set: { if !$0 { screen.removing = nil } }),
            titleVisibility: .visible, presenting: screen.removing) { track in
            Button("Remove download", role: .destructive) {
                DownloadManager.shared.removeDownload(ratingKey: track.ratingKey)
            }
        } message: { track in
            Text("“\(track.title)” stays on your server.")
        }
        .overlay(alignment: .top) {
            if let status = radio.status ?? player.lastError {
                Text(status)
                    .font(.footnote)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .glassEffect()
                    .padding(.horizontal)
                    .onTapGesture { player.lastError = nil }
            }
        }
    }
}

private struct MiniPlayerAccessory: ViewModifier {
    let visible: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: visible) { MiniPlayerBar() }
        } else {
            content.tabViewBottomAccessory { MiniPlayerBar() }
        }
    }
}

/// Connection state above a list: the library stays usable from its local copy.
struct ConnectionBanner: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var catalog = CatalogStore.shared

    var body: some View {
        switch model.phase {
        case .loading:
            HStack(spacing: 10) { ProgressView(); Text(model.statusLabel) }
                .font(.footnote)
        case .error(let message):
            VStack(alignment: .leading, spacing: 8) {
                Label(message, systemImage: "wifi.exclamationmark").font(.footnote)
                Button("Try again") { model.reconnect() }
                    .buttonStyle(.bordered)
            }
        default:
            if !catalog.syncing.isEmpty {
                HStack(spacing: 10) { ProgressView(); Text("Updating the library…") }
                    .font(.footnote)
            } else if let error = catalog.errors.values.first {
                Label(error, systemImage: "exclamationmark.triangle").font(.footnote)
            }
        }
    }
}
