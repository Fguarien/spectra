import Foundation

/// A music source Spectra can browse and play from. Phase-2 foundation: the
/// Plex client is the first implementation; Local Files and YouTube Music
/// (yt-dlp) follow. Models are Plex-shaped (`PlexMetadata`) and used as the
/// internal interchange — future providers synthesise rows in the same shape.
enum ProviderKind: String, Codable, Hashable, CaseIterable {
    case plex, local, youtubeMusic

    var label: String {
        switch self {
        case .plex: return "Plex"
        case .local: return String(localized: "Local Files")
        case .youtubeMusic: return "YouTube Music"
        }
    }

    var systemImage: String {
        switch self {
        case .plex: return "server.rack"
        case .local: return "folder"
        case .youtubeMusic: return "play.rectangle"
        }
    }

    /// All three providers are wired up (Plex, Local Files, YouTube Music).
    var isImplemented: Bool { true }
}

/// What a provider can do, so the UI can hide actions a source doesn't support.
struct ProviderCapabilities {
    var canRate = false
    var canScrobbleToServer = false
    var canEditPlaylists = false
    var canSearch = false
    var canHaveSimilar = false
    /// The stream URL must be resolved asynchronously at play time (a network
    /// round-trip, e.g. yt-dlp for YouTube Music) rather than built synchronously.
    var resolvesStreamLazily = false
}

protocol MusicProvider: AnyObject {
    var displayName: String { get }
    var kind: ProviderKind { get }
    var capabilities: ProviderCapabilities { get }

    func connect() async throws

    func artists() async throws -> [PlexMetadata]
    func albums(of artist: PlexMetadata) async throws -> [PlexMetadata]
    func tracks(of album: PlexMetadata) async throws -> [PlexMetadata]
    func playlists() async throws -> [PlexMetadata]
    func playlistItems(id: String) async throws -> [PlexMetadata]
    func search(_ query: String) async throws -> [HubContainerResponse.Hub]
    func relatedArtists(ratingKey: String) async throws -> [PlexMetadata]

    /// Best playback URL for a track (native stream or a transcode). Synchronous
    /// for providers that can build the URL directly (Plex, Local Files).
    func playableURL(for m: PlexMetadata) -> URL?
    /// Resolve the real stream URL, possibly via a network call (streaming
    /// providers). Defaults to the synchronous `playableURL`.
    func resolveStreamURL(for m: PlexMetadata) async -> URL?
    /// Download the track to `dest` by the provider's own means, for sources
    /// whose stream URL can't be fetched with a plain GET (googlevideo → 403).
    /// Default: unsupported.
    func downloadFile(for m: PlexMetadata, to dest: URL) async throws
    /// Original-quality URL for offline download (nil if not downloadable).
    func downloadURL(for m: PlexMetadata) -> URL?
    func artworkURL(_ thumb: String?, size: Int) -> URL?
    /// Every track of the account, for the merged Music-style library. Rows
    /// carry album (`parentTitle` / `parentRatingKey`), album artist
    /// (`grandparentTitle`) and, when known, `addedAt`, genre and year.
    func catalog() async throws -> [PlexMetadata]

    func rate(ratingKey: String, stars: Int) async throws
    func reportTimeline(ratingKey: String, state: String, timeMs: Int, durationMs: Int) async

    func createPlaylist(title: String, trackRatingKeys: [String]) async throws
    func addToPlaylist(id: String, trackRatingKeys: [String]) async throws
    func deletePlaylist(id: String) async throws
}

extension MusicProvider {
    func resolveStreamURL(for m: PlexMetadata) async -> URL? { playableURL(for: m) }
    func downloadFile(for m: PlexMetadata, to dest: URL) async throws {
        throw ProviderError.notImplemented(kind)
    }

    /// Generic walk artist → albums → tracks, four albums at a time. Providers
    /// with a flat listing (Plex, Local, YouTube Music) override it.
    func catalog() async throws -> [PlexMetadata] {
        var albums: [PlexMetadata] = []
        for a in try await artists() {
            albums += ((try? await self.albums(of: a)) ?? []).map { al in
                var al = al
                if al.grandparentTitle == nil {   // keep the artist for the tracks
                    al = PlexMetadata(ratingKey: al.ratingKey, title: al.title, type: "album", thumb: al.thumb,
                                      parentTitle: a.title, grandparentTitle: a.title, year: al.year)
                }
                return al
            }
        }
        var out: [PlexMetadata] = []
        var next = 0
        try await withThrowingTaskGroup(of: [PlexMetadata].self) { group in
            func launch() {
                guard next < albums.count else { return }
                let al = albums[next]; next += 1
                group.addTask { [self] in
                    ((try? await self.tracks(of: al)) ?? []).map { t in
                        var t = t
                        if t.parentYear == nil { t.parentYear = al.year }
                        if t.parentThumb == nil { t.parentThumb = al.thumb }
                        return t
                    }
                }
            }
            for _ in 0..<4 { launch() }
            while let batch = try await group.next() { out += batch; launch() }
        }
        return out
    }
}

enum ProviderError: LocalizedError {
    case notImplemented(ProviderKind)
    var errorDescription: String? {
        switch self {
        case .notImplemented(let k): return "\(k.label) support is not available yet."
        }
    }
}

enum ProviderFactory {
    static func make(for account: Account, token: String) -> any MusicProvider {
        switch account.kind {
        case .plex: return PlexProvider(token: token)
        #if os(macOS)
        case .local: return LocalFilesProvider(rootPath: token)   // token = folder path
        case .youtubeMusic: return YouTubeMusicProvider(authPath: token.isEmpty ? nil : token)
        #else
        // Folders and yt-dlp don't exist on iOS.
        case .local, .youtubeMusic: return UnimplementedProvider(kind: account.kind)
        #endif
        }
    }
}

/// Placeholder for a provider kind not built yet (phases B/C). Connecting
/// surfaces a clear error instead of crashing.
final class UnimplementedProvider: MusicProvider {
    let kind: ProviderKind
    var displayName: String { kind.label }
    var capabilities = ProviderCapabilities()
    init(kind: ProviderKind) { self.kind = kind }

    func connect() async throws { throw ProviderError.notImplemented(kind) }
    func artists() async throws -> [PlexMetadata] { [] }
    func albums(of artist: PlexMetadata) async throws -> [PlexMetadata] { [] }
    func tracks(of album: PlexMetadata) async throws -> [PlexMetadata] { [] }
    func playlists() async throws -> [PlexMetadata] { [] }
    func playlistItems(id: String) async throws -> [PlexMetadata] { [] }
    func search(_ query: String) async throws -> [HubContainerResponse.Hub] { [] }
    func relatedArtists(ratingKey: String) async throws -> [PlexMetadata] { [] }
    func playableURL(for m: PlexMetadata) -> URL? { nil }
    func downloadURL(for m: PlexMetadata) -> URL? { nil }
    func artworkURL(_ thumb: String?, size: Int) -> URL? { nil }
    func rate(ratingKey: String, stars: Int) async throws {}
    func reportTimeline(ratingKey: String, state: String, timeMs: Int, durationMs: Int) async {}
    func createPlaylist(title: String, trackRatingKeys: [String]) async throws {}
    func addToPlaylist(id: String, trackRatingKeys: [String]) async throws {}
    func deletePlaylist(id: String) async throws {}
}
