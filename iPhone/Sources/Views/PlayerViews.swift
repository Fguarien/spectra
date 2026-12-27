import SwiftUI
import AVKit

struct MiniPlayerBar: View {
    @EnvironmentObject var screen: Screen
    @ObservedObject private var player = AudioPlayer.shared

    var body: some View {
        if let track = player.current {
            HStack(spacing: 10) {
                Button { screen.showingPlayer = true } label: {
                    HStack(spacing: 10) {
                        Cover(url: track.artworkURL).frame(width: 30, height: 30)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(track.title).font(.subheadline).lineLimit(1)
                            Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Now playing: \(track.title), \(track.artist)")
                .accessibilityIdentifier("miniPlayer")
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 36, height: 36)
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("miniPlayPause")
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").frame(width: 36, height: 36)
                }
                .accessibilityLabel("Next")
            }
            .padding(.horizontal, 12)
            // The accessory has a fixed height.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        } else {
            Text("Nothing playing").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// AirPlay and Bluetooth outputs, as the system lists them.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.prioritizesVideoDevices = false
        v.accessibilityLabel = String(localized: "AirPlay")
        return v
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

struct NowPlayingView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @ObservedObject private var player = AudioPlayer.shared
    @State private var scrub: Double?
    @State private var showingQueue = false

    var body: some View {
        NavigationStack {
            Group {
                if let track = player.current {
                    if height == .compact {
                        HStack(spacing: 24) {
                            cover(track)
                            ScrollView { controls(track) }
                        }
                    } else {
                        ScrollView {
                            VStack(spacing: 20) { cover(track); controls(track) }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollClipDisabled()
                    }
                } else {
                    ContentUnavailableView("Nothing playing", systemImage: "music.note")
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Close", systemImage: "chevron.down") }
                        .accessibilityIdentifier("closePlayer")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showingQueue = true } label: { Label("Queue", systemImage: "list.bullet") }
                        .accessibilityIdentifier("queue")
                }
            }
            .sheet(isPresented: $showingQueue) { QueueView() }
        }
    }

    private func cover(_ track: PlayableTrack) -> some View {
        Cover(url: track.largeArtworkURL ?? track.artworkURL, corner: 16)
            .frame(maxWidth: 420, maxHeight: 420)
            .shadow(radius: 12, y: 6)
    }

    private func controls(_ track: PlayableTrack) -> some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title).font(.title3.bold()).lineLimit(2)
                        .accessibilityIdentifier("playerTitle")
                    Text(track.artist).foregroundStyle(.secondary).lineLimit(1)
                    Text(track.album).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                let liked = model.isLikedCurrent()
                Button { model.toggleLikeCurrent() } label: {
                    Image(systemName: liked ? "heart.fill" : "heart").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel(liked ? "Remove from favourites" : "Favourite")
                .accessibilityIdentifier("love")
            }
            VStack(spacing: 2) {
                Slider(value: Binding(get: { scrub ?? min(player.currentTime, max(player.duration, 1)) },
                                      set: { scrub = $0 }),
                       in: 0...max(player.duration, 1)) { editing in
                    if !editing, let s = scrub { player.seek(to: s); scrub = nil }
                }
                .accessibilityLabel("Position")
                .accessibilityValue(timeText(player.currentTime))
                HStack {
                    Text(timeText(scrub ?? player.currentTime)).accessibilityIdentifier("elapsed")
                    Spacer()
                    Text(timeText(player.duration))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            HStack {
                toggle("shuffle", on: player.shuffle, label: "Shuffle", id: "shuffle") { player.shuffle.toggle() }
                Spacer()
                transport("backward.fill", "Previous", "previous") { player.previous() }
                Spacer()
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 68))
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("playPause")
                Spacer()
                transport("forward.fill", "Next", "next") { player.next() }
                Spacer()
                toggle(player.repeatMode == .one ? "repeat.1" : "repeat", on: player.repeatMode != .off,
                       label: player.repeatMode == .one ? "Repeat one" : player.repeatMode == .all ? "Repeat all" : "Repeat off",
                       id: "repeat") { player.cycleRepeat() }
            }
            HStack {
                StarRating(stars: track.userRating ?? 0) { model.rateCurrent(stars: $0) }
                Spacer()
                RoutePicker().frame(width: 44, height: 44)
            }
        }
    }

    private func transport(_ icon: String, _ label: LocalizedStringKey, _ id: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.title).frame(width: 44, height: 44) }
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
    }

    private func toggle(_ icon: String, on: Bool, label: LocalizedStringKey, id: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

struct StarRating: View {
    let stars: Int
    let rate: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { n in
                Button { rate(n == stars ? 0 : n) } label: {
                    Image(systemName: n <= stars ? "star.fill" : "star").frame(width: 30, height: 44)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Rating")
        .accessibilityValue("\(stars) of 5")
        .accessibilityAdjustableAction { direction in
            rate(max(0, min(5, stars + (direction == .increment ? 1 : -1))))
        }
    }
}

struct QueueView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var player = AudioPlayer.shared

    var body: some View {
        NavigationStack {
            List {
                if let current = player.current {
                    Section("Now playing") { line(current) }
                }
                let upcoming = player.upcoming
                Section("Playing next") {
                    if upcoming.isEmpty {
                        Text("Nothing after this song.").font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(upcoming, id: \.self) { i in
                        if player.queue.indices.contains(i) {
                            Button { player.jump(toQueueIndex: i) } label: { line(player.queue[i]) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("next.\(player.queue[i].id)")
                        }
                    }
                    .onMove { player.moveUpcoming(fromOffsets: $0, toOffset: $1) }
                    .onDelete { player.removeUpcoming(atOffsets: $0) }
                }
                Section {
                    NavigationLink("History") { HistoryView() }
                }
            }
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.accessibilityIdentifier("closeQueue")
                }
                ToolbarItem(placement: .primaryAction) { EditButton() }
            }
        }
    }

    private func line(_ t: PlayableTrack) -> some View {
        HStack(spacing: 12) {
            Cover(url: t.artworkURL).frame(width: 40, height: 40)
            VStack(alignment: .leading) {
                Text(t.title).lineLimit(1)
                Text(t.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }
}

struct HistoryView: View {
    @EnvironmentObject var model: AppModel
    @State private var entries: [(Date, PlexMetadata)] = []
    @State private var confirming = false

    var body: some View {
        List {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                TrackRow(track: entry.1, coverURL: model.coverURL(entry.1, size: 120)) {
                    model.play([entry.1], startAt: 0)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if entries.isEmpty { ContentUnavailableView("No history", systemImage: "clock") }
        }
        .navigationTitle("Recently played")
        .task(id: model.historyVersion) { entries = AppDatabase.shared.history() }
        .toolbar {
            if !entries.isEmpty {
                Button(role: .destructive) { confirming = true } label: { Label("Clear history", systemImage: "trash") }
                    .confirmationDialog("Clear the listening history?", isPresented: $confirming, titleVisibility: .visible) {
                        Button("Clear history", role: .destructive) {
                            AppDatabase.shared.clearHistory()
                            entries = []
                        }
                    }
            }
        }
    }
}
