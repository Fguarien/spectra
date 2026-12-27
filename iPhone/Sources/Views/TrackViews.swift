import SwiftUI

extension AppModel {
    func coverURL(_ track: CatalogTrack?, size: Int = 300) -> URL? {
        guard let track else { return nil }
        if let local = DownloadManager.shared.localURL(track.ratingKey),
           let cover = DownloadManager.cover(beside: local) { return cover }
        return coverURL(track.meta, size: size)
    }

    func coverURL(_ m: PlexMetadata, size: Int = 300) -> URL? {
        let thumb = m.thumb ?? m.parentThumb
        return provider(for: m)?.artworkURL(thumb, size: size) ?? ImageStore.offlineURL(thumb, size: size)
    }
}

func timeText(_ seconds: Double) -> String {
    let s = max(0, Int(seconds.isFinite ? seconds : 0))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
        : String(format: "%d:%02d", s / 60, s % 60)
}

/// One song of any list. Tap plays; the menu holds everything else.
struct TrackRow: View {
    let track: PlexMetadata
    var number: Int? = nil
    var coverURL: URL? = nil
    var showsCover = true
    let play: () -> Void
    var removeTitle: LocalizedStringKey? = nil
    var remove: (() -> Void)? = nil

    @EnvironmentObject var model: AppModel
    @ObservedObject private var player = AudioPlayer.shared
    @ObservedObject private var downloads = DownloadManager.shared

    private var isCurrent: Bool { player.current?.id == track.ratingKey }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: play) {
                HStack(spacing: 12) {
                    if showsCover {
                        Cover(url: coverURL).frame(width: 44, height: 44)
                    } else {
                        Text(number.map(String.init) ?? "–")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 24)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .lineLimit(2)
                            .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        if let artist = track.grandparentTitle {
                            Text(artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    badge
                    if let ms = track.duration {
                        Text(timeText(Double(ms) / 1000)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("track.\(track.ratingKey)")
            Menu {
                TrackActions(track: track, removeTitle: removeTitle, remove: remove)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More actions for \(track.title)")
            .accessibilityIdentifier("more.\(track.ratingKey)")
        }
        .contextMenu { TrackActions(track: track, removeTitle: removeTitle, remove: remove) }
        .swipeActions(edge: .leading) {
            Button { model.enqueue(track, albumTitle: "", artist: "", playNext: true) } label: {
                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            .tint(.indigo)
        }
    }

    @ViewBuilder private var badge: some View {
        if downloads.isDownloading(track.ratingKey) {
            ProgressView().controlSize(.small).accessibilityLabel("Downloading")
        } else if downloads.isDownloaded(track.ratingKey) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityLabel("Downloaded")
        }
    }
}

struct TrackActions: View {
    let track: PlexMetadata
    var removeTitle: LocalizedStringKey? = nil
    var remove: (() -> Void)? = nil

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var screen: Screen
    @ObservedObject private var downloads = DownloadManager.shared

    var body: some View {
        Button { model.enqueue(track, albumTitle: "", artist: "", playNext: true) } label: {
            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button { model.enqueue(track, albumTitle: "", artist: "", playNext: false) } label: {
            Label("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward")
        }
        Button { model.toggleLike(track) } label: {
            if model.isLiked(track) {
                Label("Remove from favourites", systemImage: "heart.slash")
            } else {
                Label("Favourite", systemImage: "heart")
            }
        }
        Button { screen.adding = .init(tracks: [track]) } label: {
            Label("Add to playlist…", systemImage: "text.badge.plus")
        }
        Menu {
            ForEach((0...5).reversed(), id: \.self) { stars in
                Button(stars == 0 ? String(localized: "No rating") : String(repeating: "★", count: stars)) {
                    model.rate(track, stars: stars)
                }
            }
        } label: { Label("Rate", systemImage: "star") }
        if downloads.isDownloaded(track.ratingKey) {
            // Removing a download only frees space; the song stays on the server.
            Button(role: .destructive) { screen.removing = track } label: {
                Label("Remove download…", systemImage: "trash")
            }
        } else if downloads.isDownloading(track.ratingKey) {
            Button { downloads.cancel(track.ratingKey) } label: { Label("Cancel download", systemImage: "xmark.circle") }
        } else {
            Button { model.download(track) } label: { Label("Download", systemImage: "arrow.down.circle") }
        }
        if let remove, let removeTitle {
            Button(role: .destructive, action: remove) { Label(removeTitle, systemImage: "minus.circle") }
        }
    }
}

/// Play / shuffle, side by side under a title.
struct PlayButtons: View {
    let tracks: [PlexMetadata]
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            Button {
                AudioPlayer.shared.shuffle = false
                model.play(tracks, startAt: 0)
            } label: { Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity) }
                .accessibilityIdentifier("playAll")
            Button {
                AudioPlayer.shared.shuffle = true
                model.play(tracks, startAt: tracks.indices.randomElement() ?? 0)
            } label: { Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity) }
                .accessibilityIdentifier("shuffleAll")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(tracks.isEmpty)
    }
}
