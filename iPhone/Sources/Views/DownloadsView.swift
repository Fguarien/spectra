import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var downloads = DownloadManager.shared
    @State private var records: [TrackRecord] = []
    @State private var sizes: [String: Int64] = [:]
    @State private var confirmingAll = false
    @State private var doomed: TrackRecord?

    private var total: Int64 { sizes.values.reduce(0, +) }

    private func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

    var body: some View {
        List {
            if let error = downloads.lastError {
                Label(error, systemImage: "exclamationmark.triangle").font(.footnote)
            }
            if !downloads.inFlight.isEmpty {
                Section("In progress") {
                    ForEach(downloads.inFlight.sorted { $0.key < $1.key }, id: \.key) { key, done in
                        ProgressView(value: done) { Text(title(key)).font(.footnote) }
                            .swipeActions { Button("Cancel") { downloads.cancel(key) } }
                    }
                }
            }
            if !records.isEmpty {
                Section {
                    PlayButtons(tracks: records.compactMap(metadata))
                    ForEach(Array(records.enumerated()), id: \.offset) { i, r in
                        Button { model.playDownloaded(records, startAt: i) } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(r.trackTitle ?? "").foregroundStyle(.primary)
                                    Text([r.artistName, r.albumTitle].compactMap(\.self).joined(separator: " — "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(bytes(sizes[r.ratingKey ?? ""] ?? 0))
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Remove") { doomed = r }.tint(.red)
                        }
                        .contextMenu {
                            Button(role: .destructive) { doomed = r } label: { Label("Remove download…", systemImage: "trash") }
                        }
                    }
                } header: {
                    Text("Songs: \(records.count) — \(bytes(total))").accessibilityIdentifier("downloadTotal")
                } footer: {
                    Text("Removing a download frees space; the song stays on your server.")
                }
            }
        }
        .overlay {
            if records.isEmpty, downloads.inFlight.isEmpty {
                ContentUnavailableView("No downloads", systemImage: "arrow.down.circle",
                                       description: Text("Download albums or songs to listen without a connection."))
            }
        }
        .navigationTitle("Downloads")
        .toolbar {
            if !records.isEmpty {
                Button(role: .destructive) { confirmingAll = true } label: { Label("Remove all", systemImage: "trash") }
                    .accessibilityIdentifier("removeAll")
                    .confirmationDialog("Remove every download?", isPresented: $confirmingAll, titleVisibility: .visible) {
                        Button("Remove all", role: .destructive) { downloads.removeAll() }
                    }
            }
        }
        .confirmationDialog("Remove this download?", isPresented: Binding(
            get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
            titleVisibility: .visible, presenting: doomed) { r in
            Button("Remove download", role: .destructive) {
                if let key = r.ratingKey { downloads.removeDownload(ratingKey: key) }
            }
        }
        .task(id: downloads.downloaded) {
            records = model.downloadedTracks()
            sizes = Dictionary(records.compactMap { r in r.ratingKey.map { ($0, downloads.size($0)) } },
                               uniquingKeysWith: { a, _ in a })
        }
    }

    private func title(_ key: String) -> String {
        CatalogStore.shared.tracks.first { $0.ratingKey == key }?.title ?? key
    }

    private func metadata(_ r: TrackRecord) -> PlexMetadata? {
        guard let key = r.ratingKey else { return nil }
        if let known = CatalogStore.shared.tracks.first(where: { $0.ratingKey == key }) { return known.meta }
        return PlexMetadata(ratingKey: key, title: r.trackTitle ?? "", type: "track",
                            parentTitle: r.albumTitle, grandparentTitle: r.artistName, duration: r.durationMs)
    }
}
