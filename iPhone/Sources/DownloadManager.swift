import Foundation
import Combine

/// Offline copies on iPhone: a background `URLSession` writes into the app's own
/// container, so a transfer goes on while the app is suspended. Same surface as
/// the Mac's DownloadManager, which the shared `AppModel` talks to.
@MainActor
final class DownloadManager: NSObject, ObservableObject {
    static let shared = DownloadManager()
    nonisolated static let identifier = "eu.savethemall.spectra.ios.downloads"

    /// ratingKey → 0…1 while queued or running.
    @Published private(set) var inFlight: [String: Double] = [:]
    @Published private(set) var downloaded: Set<String> = []
    @Published var lastError: String?
    /// Albums / playlists asked for as a whole: collection key → ratingKeys.
    @Published private(set) var collections: [String: [String]] =
        (UserDefaults.standard.dictionary(forKey: "downloads.collections") as? [String: [String]]) ?? [:]

    /// Kept for the shared code: nothing is ever parked on iOS.
    var resume: ((PlexMetadata) -> Bool)?
    /// Given by the system when it relaunches the app for this session.
    var backgroundCompletion: (() -> Void)?

    enum State: Equatable { case none, downloading(Int, Int), partial(Int, Int), full }

    /// What a task needs once it ends, possibly in another launch. Stored by the
    /// system in `taskDescription`: no token, no server address.
    struct Job: Codable, Equatable {
        let ratingKey: String
        let title: String
        let artist: String?
        let album: String?
        let durationMs: Int
        let ext: String
        /// Path below `root`.
        let path: String
    }

    nonisolated static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Spectra/Music", isDirectory: true)
    }

    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        c.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    private override init() {
        super.init()
        var root = Self.root
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Music that can be fetched again has no business in an iCloud backup.
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? root.setResourceValues(values)
        downloaded = AppDatabase.shared.downloadedKeys()
        session.getAllTasks { [weak self] tasks in
            let jobs = tasks.compactMap { Self.job($0) }
            Task { @MainActor in
                for j in jobs where self?.inFlight[j.ratingKey] == nil { self?.inFlight[j.ratingKey] = 0 }
            }
        }
    }

    // MARK: queries

    nonisolated static func collectionKey(_ m: PlexMetadata) -> String { "\(m.sourceAccountID ?? "")|\(m.ratingKey)" }

    func remember(collection m: PlexMetadata, tracks: [PlexMetadata]) {
        guard !tracks.isEmpty else { return }
        collections[Self.collectionKey(m)] = tracks.map(\.ratingKey)
        UserDefaults.standard.set(collections, forKey: "downloads.collections")
    }

    func state(of keys: [String]) -> State {
        Self.state(of: keys, downloaded: downloaded, inFlight: Set(inFlight.keys))
    }

    nonisolated static func state(of keys: [String], downloaded: Set<String>, inFlight: Set<String>) -> State {
        guard !keys.isEmpty else { return .none }
        let done = keys.filter(downloaded.contains).count
        if keys.contains(where: inFlight.contains) { return .downloading(done, keys.count) }
        if done == keys.count { return .full }
        return done == 0 ? .none : .partial(done, keys.count)
    }

    func state(ofCollection m: PlexMetadata) -> State {
        collections[Self.collectionKey(m)].map(state(of:)) ?? .none
    }

    func isDownloaded(_ ratingKey: String) -> Bool { downloaded.contains(ratingKey) }
    func isDownloading(_ ratingKey: String) -> Bool { inFlight[ratingKey] != nil }

    /// File URL of a downloaded track.
    func localURL(_ ratingKey: String) -> URL? {
        guard downloaded.contains(ratingKey) else { return nil }
        return AppDatabase.shared.localPath(forRatingKey: ratingKey).map { URL(fileURLWithPath: $0) }
    }

    /// The `cover.jpg` next to a downloaded file, if `url` is one.
    nonisolated static func cover(beside url: URL) -> URL? {
        guard url.isFileURL else { return nil }
        let cover = url.deletingLastPathComponent().appendingPathComponent("cover.jpg")
        return FileManager.default.fileExists(atPath: cover.path) ? cover : nil
    }

    func size(_ ratingKey: String) -> Int64 {
        guard let p = AppDatabase.shared.localPath(forRatingKey: ratingKey) else { return 0 }
        return (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? Int64) ?? 0
    }

    // MARK: fetching

    /// `<Artist>/<Album>/<NN> <Title> [ratingKey].<ext>`
    nonisolated static func relativePath(artist: String?, album: String?, index: Int?, title: String,
                                         ratingKey: String, ext: String) -> String {
        let n = index.map { String(format: "%02d ", $0) } ?? ""
        let name = "\(n)\(Storage.safe(title, fallback: "Track")) [\(Storage.safe(ratingKey, fallback: "0"))]"
        let ext = Storage.safe(ext, fallback: "m4a")
        return [Storage.safe(artist, fallback: "Unknown Artist"),
                Storage.safe(album, fallback: "Singles"),
                "\(name).\(ext)"].joined(separator: "/")
    }

    /// The token travels as a header, never in a URL the system writes down.
    nonisolated static func request(_ url: URL, cellular: Bool) -> URLRequest {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let token = parts?.queryItems?.first { $0.name == "X-Plex-Token" }?.value
        parts?.queryItems?.removeAll { $0.name == "X-Plex-Token" }
        if parts?.queryItems?.isEmpty == true { parts?.queryItems = nil }
        var req = URLRequest(url: parts?.url ?? url)
        if let token { req.setValue(token, forHTTPHeaderField: "X-Plex-Token") }
        req.allowsCellularAccess = cellular
        return req
    }

    static var cellularAllowed: Bool { UserDefaults.standard.bool(forKey: "downloads.cellular") }

    func download(_ m: PlexMetadata, from url: URL, ext: String, coverURL: URL?) {
        let key = m.ratingKey
        guard inFlight[key] == nil, !downloaded.contains(key) else { return }
        let ext = ext.replacingOccurrences(of: "/", with: "")
        let job = Job(ratingKey: key, title: m.title, artist: m.grandparentTitle, album: m.parentTitle,
                      durationMs: m.duration ?? 0, ext: ext,
                      path: Self.relativePath(artist: m.grandparentTitle, album: m.parentTitle, index: m.index,
                                              title: m.title, ratingKey: key, ext: ext))
        let task = session.downloadTask(with: Self.request(url, cellular: Self.cellularAllowed))
        task.taskDescription = (try? JSONEncoder().encode(job)).map { String(decoding: $0, as: UTF8.self) }
        inFlight[key] = 0
        lastError = nil
        task.resume()
        if let coverURL { saveCover(coverURL, folder: Self.root.appendingPathComponent(job.path).deletingLastPathComponent()) }
    }

    private func saveCover(_ url: URL, folder: URL) {
        let cover = folder.appendingPathComponent("cover.jpg")
        guard !FileManager.default.fileExists(atPath: cover.path) else { return }
        Task {
            guard let data = await ImageStore.shared.data(for: url) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: cover)
        }
    }

    // MARK: removal

    func cancel(_ ratingKey: String) {
        session.getAllTasks { tasks in
            for t in tasks where Self.job(t)?.ratingKey == ratingKey { t.cancel() }
        }
        inFlight[ratingKey] = nil
    }

    func removeDownload(ratingKey: String) {
        cancel(ratingKey)
        if let p = AppDatabase.shared.localPath(forRatingKey: ratingKey) {
            let file = URL(fileURLWithPath: p)
            try? FileManager.default.removeItem(at: file)
            // Drop the album and artist folders once only the cover is left.
            var folder = file.deletingLastPathComponent()
            while folder.lastPathComponent != Self.root.lastPathComponent,
                  let left = try? FileManager.default.contentsOfDirectory(atPath: folder.path),
                  left.allSatisfy({ $0 == "cover.jpg" }) {
                try? FileManager.default.removeItem(at: folder)
                folder = folder.deletingLastPathComponent()
            }
        }
        AppDatabase.shared.setLocalPath(nil, ratingKey: ratingKey, title: nil, artist: nil,
                                        album: nil, durationMs: 0, codec: nil)
        downloaded.remove(ratingKey)
    }

    func removeAll() {
        for key in Array(inFlight.keys) { cancel(key) }
        for key in downloaded { removeDownload(ratingKey: key) }
        collections = [:]
        UserDefaults.standard.removeObject(forKey: "downloads.collections")
    }

    func migrateLegacyDownloads() {}

    // MARK: completion

    nonisolated static func job(_ task: URLSessionTask) -> Job? {
        task.taskDescription.flatMap { try? JSONDecoder().decode(Job.self, from: Data($0.utf8)) }
    }

    fileprivate func finished(_ job: Job, error: String?) {
        inFlight[job.ratingKey] = nil
        if let error {
            lastError = String(localized: "Download failed for “\(job.title)”: \(error)")
            return
        }
        AppDatabase.shared.setLocalPath(Self.root.appendingPathComponent(job.path).path, ratingKey: job.ratingKey,
                                        title: job.title, artist: job.artist, album: job.album,
                                        durationMs: job.durationMs, codec: job.ext)
        downloaded.insert(job.ratingKey)
    }
}

extension DownloadManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let job = Self.job(downloadTask), totalBytesExpectedToWrite > 0 else { return }
        let done = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            if self.inFlight[job.ratingKey] != nil { self.inFlight[job.ratingKey] = done }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        guard let job = Self.job(downloadTask) else { return }
        var failure: String?
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let size = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? Int) ?? 0
        if !(200..<300).contains(status) {
            failure = "HTTP \(status)"
        } else if size == 0 {
            failure = String(localized: "empty file")
        } else {
            // The temporary file is gone as soon as this method returns.
            let dest = Self.root.appendingPathComponent(job.path)
            do {
                try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: location, to: dest)
            } catch {
                failure = error.localizedDescription
            }
        }
        if failure != nil { Journal.add("download: failed, HTTP \(status)") }
        let message = failure
        Task { @MainActor in self.finished(job, error: message) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, let job = Self.job(task), (error as? URLError)?.code != .cancelled else { return }
        Journal.add("download: error \((error as NSError).code)")
        let message = error.localizedDescription
        Task { @MainActor in self.finished(job, error: message) }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }
}
