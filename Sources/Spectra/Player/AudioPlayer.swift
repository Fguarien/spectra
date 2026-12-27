import Foundation
import AVFoundation
import MediaPlayer
import Combine
#if os(iOS)
import UIKit
#endif

/// A playable track as the player needs it (decoupled from Plex/DB models).
/// `url` is already resolved by AppModel to the best source: a local download,
/// a direct stream, or a Plex transcode URL for unsupported codecs.
struct PlayableTrack: Identifiable, Equatable {
    let id: String          // Plex ratingKey
    let title: String
    let artist: String
    let album: String
    let url: URL
    let durationMs: Int
    let artworkURL: URL?
    var userRating: Int? = nil   // 0…5, mirrored for the transport bar
    var sourceAccountID: String? = nil   // account whose provider serves it
    var sourceKind: ProviderKind? = nil  // nil = offline download
    var largeArtworkURL: URL? = nil      // Now Playing / mini player
    var meta: PlexMetadata? = nil        // source row (♥, radio, re-resolution)

    static func == (l: PlayableTrack, r: PlayableTrack) -> Bool { l.id == r.id && l.url == r.url }
}

enum RepeatMode { case off, all, one }

/// AVQueuePlayer-backed engine with a visible queue, gapless playback,
/// shuffle / repeat, queue editing and system Now-Playing / remote-command
/// integration.
@MainActor
final class AudioPlayer: ObservableObject {
    static let shared = AudioPlayer()

    @Published private(set) var queue: [PlayableTrack] = []   // user-visible order
    @Published private(set) var currentIndex: Int? = nil       // index into `queue`
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published var shuffle = false { didSet { if oldValue != shuffle { reshuffle() } } }
    @Published var repeatMode: RepeatMode = .off {
        // Repeat-one must keep the finished item: with `.advance` the seek back
        // to zero would hit the NEXT song.
        didSet { player.actionAtItemEnd = repeatMode == .one ? .none : .advance }
    }
    /// Set when a song could not be played (unreachable server, bad file).
    @Published var lastError: String?
    /// 0…1, remembered across launches (toolbar slider).
    @Published var volume: Float = UserDefaults.standard.object(forKey: "player.volume") as? Float ?? 1 {
        didSet { player.volume = volume; UserDefaults.standard.set(volume, forKey: "player.volume") }
    }

    var current: PlayableTrack? {
        guard let i = currentIndex, queue.indices.contains(i) else { return nil }
        return queue[i]
    }

    private let player = AVQueuePlayer()
    private var order: [Int] = []          // playback order: positions into `queue`
    private var orderPos: Int = 0          // pointer within `order`
    private var itemTracks: [ObjectIdentifier: Int] = [:]  // AVPlayerItem → queue index
    private var timeObserver: Any?
    private var endObserver: AnyCancellable?
    private var statusObserver: AnyCancellable?
    private var failures = 0
    #if os(iOS)
    private var sessionObservers: Set<AnyCancellable> = []
    private var resumeAfterInterruption = false
    private var artwork: (id: String, image: MPMediaItemArtwork)?
    #endif

    /// Called with (ratingKey, state, timeMs, durationMs) for Plex scrobbling.
    var onTimeline: ((String, String, Int, Int) -> Void)?

    /// Called when playback moves to a new track (drives user notifications).
    var onTrackChange: ((PlayableTrack) -> Void)?

    private init() {
        player.actionAtItemEnd = .advance
        player.volume = volume
        setupRemoteCommands()
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 1), queue: .main
        ) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t) }   // delivered on .main
        }
        endObserver = NotificationCenter.default
            .publisher(for: .AVPlayerItemDidPlayToEndTime)
            .sink { [weak self] note in
                Task { @MainActor in self?.itemDidEnd(note.object as? AVPlayerItem) }
            }
        statusObserver = player.publisher(for: \.currentItem)
            .map { item -> AnyPublisher<AVPlayerItem.Status, Never> in
                item?.publisher(for: \.status).eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()
            }
            .switchToLatest()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                Task { @MainActor in self?.itemStatusChanged(status) }
            }
        #if os(iOS)
        observeAudioSession()
        #endif
    }

    private func tick(_ time: CMTime) {
        currentTime = time.seconds
        // Prefer the source's own length: AVPlayer reports about twice the
        // real duration on googlevideo DASH streams (5:54 for a 2:57 file).
        if let ms = current?.durationMs, ms > 0 {
            duration = Double(ms) / 1000
        } else if let item = player.currentItem, item.duration.isNumeric {
            duration = item.duration.seconds
        }
        updateNowPlayingElapsed()
    }

    private func itemStatusChanged(_ status: AVPlayerItem.Status) {
        if status == .readyToPlay { failures = 0; lastError = nil; return }
        guard status == .failed, let t = current else { return }
        lastError = String(localized: "Could not play “\(t.title)”.")
        failures += 1
        // Skip a broken song, but never spin through a whole unreachable queue.
        if failures < 3, orderPos + 1 < order.count { orderPos += 1; rebuildAndPlay() }
        else { pause() }
    }

    // MARK: play a set

    func play(tracks: [PlayableTrack], startAt index: Int = 0) {
        queue = tracks
        order = shuffle ? shuffledOrder(startAt: index) : Array(queue.indices)
        orderPos = shuffle ? 0 : index
        rebuildAndPlay()
    }

    func append(_ track: PlayableTrack) {
        queue.append(track)
        order.append(queue.count - 1)
        if currentIndex == nil { orderPos = 0; rebuildAndPlay() }
        else { reloadTailItems() }
    }

    func playNext(_ track: PlayableTrack) {
        queue.append(track)
        order.insert(queue.count - 1, at: min(orderPos + 1, order.count))
        if currentIndex == nil { orderPos = 0; rebuildAndPlay() } else { reloadTailItems() }
    }

    // MARK: transport

    func togglePlayPause() { isPlaying ? pause() : resume() }

    func resume() {
        guard current != nil else { return }
        // After the last song (or a failure) the player holds nothing to resume.
        if player.currentItem == nil || player.currentItem?.status == .failed { failures = 0; rebuildAndPlay(); return }
        activateSession()
        player.play(); isPlaying = true
        emitTimeline(state: "playing"); updateNowPlayingElapsed()
    }

    func pause() {
        player.pause(); isPlaying = false
        emitTimeline(state: "paused"); updateNowPlayingElapsed()
    }

    func next() {
        if repeatMode == .one { seek(to: 0); return }
        if orderPos + 1 < order.count {
            orderPos += 1; rebuildAndPlay()
        } else if repeatMode == .all {
            orderPos = 0; rebuildAndPlay()
        } else {
            emitTimeline(state: "stopped")
        }
    }

    func previous() {
        if currentTime > 3 { seek(to: 0); return }
        guard orderPos > 0 else { seek(to: 0); return }
        orderPos -= 1; rebuildAndPlay()
    }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        updateNowPlayingElapsed()
    }

    /// Jump to a track by its position in the user-visible queue.
    func jump(toQueueIndex index: Int) {
        guard let pos = order.firstIndex(of: index) else { return }
        orderPos = pos; rebuildAndPlay()
    }

    // MARK: queue editing

    func move(fromOffsets: IndexSet, toOffset: Int) {
        let currentKey = current?.id
        let src = fromOffsets.sorted()
        let moving = src.map { queue[$0] }
        for i in src.reversed() { queue.remove(at: i) }
        let insertAt = min(max(toOffset - src.filter { $0 < toOffset }.count, 0), queue.count)
        queue.insert(contentsOf: moving, at: insertAt)
        rebuildOrderPreservingCurrent(currentKey)
        reloadTailItems()
    }

    func remove(atQueueIndex index: Int) {
        guard queue.indices.contains(index) else { return }
        let wasCurrent = index == currentIndex
        let currentKey = current?.id
        queue.remove(at: index)
        if queue.isEmpty { stopAll(); return }
        rebuildOrderPreservingCurrent(wasCurrent ? nil : currentKey)
        if wasCurrent { rebuildAndPlay() } else { reloadTailItems() }
    }

    func cycleRepeat() {
        repeatMode = repeatMode == .off ? .all : (repeatMode == .all ? .one : .off)
    }

    /// Update the rating the transport bar shows for the current track.
    func setCurrentRating(_ stars: Int) {
        guard let i = currentIndex else { return }
        queue[i].userRating = stars
    }

    // MARK: editing what comes next (play order, shuffled or not)

    /// Queue positions still to be played, in the order they will play.
    var upcoming: [Int] {
        guard currentIndex != nil, orderPos + 1 < order.count else { return [] }
        return Array(order[(orderPos + 1)...])
    }

    func moveUpcoming(fromOffsets source: IndexSet, toOffset destination: Int) {
        var tail = upcoming
        let src = source.sorted().filter { tail.indices.contains($0) }
        guard !src.isEmpty else { return }
        let moving = src.map { tail[$0] }
        for i in src.reversed() { tail.remove(at: i) }
        let at = min(max(destination - src.filter { $0 < destination }.count, 0), tail.count)
        tail.insert(contentsOf: moving, at: at)
        order.replaceSubrange((orderPos + 1)..<order.count, with: tail)
        objectWillChange.send()
        reloadTailItems()
    }

    func removeUpcoming(atOffsets offsets: IndexSet) {
        let tail = upcoming
        let doomed = offsets.filter { tail.indices.contains($0) }.map { tail[$0] }.sorted(by: >)
        guard !doomed.isEmpty else { return }
        for index in doomed {
            queue.remove(at: index)
            order.removeAll { $0 == index }
            order = order.map { $0 > index ? $0 - 1 : $0 }
            if let c = currentIndex, c > index { currentIndex = c - 1 }
        }
        // Positions shifted: the preloaded items must be rebuilt.
        reloadTailItems()
    }

    /// Swap the URL of every queued song (the server moved: Wi-Fi ↔ cellular),
    /// keeping the current song and its position.
    func rebase(_ url: (PlayableTrack) -> URL?) {
        guard currentIndex != nil else { return }
        var changed = false
        queue = queue.map { t in
            guard let new = url(t), new != t.url else { return t }
            changed = true
            var copy = PlayableTrack(id: t.id, title: t.title, artist: t.artist, album: t.album,
                                     url: new, durationMs: t.durationMs, artworkURL: t.artworkURL)
            copy.userRating = t.userRating; copy.sourceAccountID = t.sourceAccountID
            copy.sourceKind = t.sourceKind; copy.largeArtworkURL = t.largeArtworkURL; copy.meta = t.meta
            return copy
        }
        guard changed else { return }
        let wasPlaying = isPlaying, position = currentTime
        rebuildAndPlay()
        if position > 1 { seek(to: position) }
        if !wasPlaying { pause() }
    }

    func clearQueue() { stopAll(); queue = [] }

    // MARK: internals

    private func shuffledOrder(startAt index: Int) -> [Int] {
        var rest = Array(queue.indices); rest.removeAll { $0 == index }
        rest.shuffle()
        return [index] + rest
    }

    private func reshuffle() {
        guard !queue.isEmpty, let cur = currentIndex else { return }
        order = shuffle ? shuffledOrder(startAt: cur) : Array(queue.indices)
        orderPos = shuffle ? 0 : cur
        reloadTailItems()
    }

    private func rebuildOrderPreservingCurrent(_ key: String?) {
        if shuffle {
            let cur = currentIndex ?? 0
            order = shuffledOrder(startAt: min(cur, max(queue.count - 1, 0)))
            orderPos = 0
        } else {
            order = Array(queue.indices)
            orderPos = key.flatMap { k in queue.firstIndex { $0.id == k } } ?? min(orderPos, order.count - 1)
        }
        // The current song moved inside `queue`: follow it.
        if let k = key, let i = queue.firstIndex(where: { $0.id == k }) {
            currentIndex = i
            if shuffle { order = shuffledOrder(startAt: i); orderPos = 0 }
        }
    }

    /// Replace the AVQueuePlayer contents with items for order[orderPos...] and
    /// start the first one. Gapless because AVQueuePlayer preloads the tail.
    private func rebuildAndPlay() {
        guard order.indices.contains(orderPos) else { stopAll(); return }
        player.removeAllItems()
        itemTracks.removeAll()
        for pos in orderPos..<order.count {
            let qi = order[pos]
            guard queue.indices.contains(qi) else { continue }
            let item = AVPlayerItem(url: queue[qi].url)
            itemTracks[ObjectIdentifier(item)] = qi
            player.insert(item, after: nil)
        }
        currentIndex = order[orderPos]
        currentTime = 0
        duration = Double(current?.durationMs ?? 0) / 1000
        activateSession()
        player.play()
        isPlaying = true
        emitTimeline(state: "playing")
        updateNowPlayingInfo()
        if let c = current { onTrackChange?(c) }
    }

    /// Rebuild only the not-yet-played tail after the current item (used when
    /// the queue/order changes without moving the current track).
    private func reloadTailItems() {
        guard let cur = player.currentItem else { rebuildAndPlay(); return }
        for item in player.items() where item != cur { player.remove(item) }
        for pos in (orderPos + 1)..<order.count {
            let qi = order[pos]
            guard queue.indices.contains(qi) else { continue }
            let item = AVPlayerItem(url: queue[qi].url)
            itemTracks[ObjectIdentifier(item)] = qi
            player.insert(item, after: nil)
        }
    }

    private func itemDidEnd(_ item: AVPlayerItem?) {
        guard let item, itemTracks[ObjectIdentifier(item)] != nil else { return }
        if repeatMode == .one { player.seek(to: .zero); player.play(); return }
        // AVQueuePlayer auto-advances; sync our pointer + metadata.
        if orderPos + 1 < order.count {
            orderPos += 1
            currentIndex = order[orderPos]
            emitTimeline(state: "playing")
            updateNowPlayingInfo()
            if let c = current { onTrackChange?(c) }
        } else if repeatMode == .all {
            orderPos = 0; rebuildAndPlay()
        } else {
            isPlaying = false
            emitTimeline(state: "stopped")
        }
    }

    private func stopAll() {
        player.removeAllItems()
        itemTracks.removeAll()
        currentIndex = nil; order = []; orderPos = 0
        isPlaying = false; currentTime = 0; duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    // MARK: audio session

    private func activateSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try? session.setActive(true)
        #endif
    }

    #if os(iOS)
    private func observeAudioSession() {
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let info = note.userInfo
                let type = (info?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
                let options = (info?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init) ?? []
                Task { @MainActor in self?.interrupted(type, shouldResume: options.contains(.shouldResume)) }
            }
            .store(in: &sessionObservers)
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                    .flatMap(AVAudioSession.RouteChangeReason.init)
                Task { @MainActor in self?.routeChanged(reason) }
            }
            .store(in: &sessionObservers)
    }

    /// A phone call, Siri, an alarm: pause, and resume only if the system says so.
    func interrupted(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        switch type {
        case .began:
            resumeAfterInterruption = isPlaying
            if isPlaying { pause() }
        case .ended:
            if resumeAfterInterruption && shouldResume { resume() }
            resumeAfterInterruption = false
        default:
            break
        }
    }

    /// Headphones pulled out or Bluetooth gone: never blast the speaker.
    func routeChanged(_ reason: AVAudioSession.RouteChangeReason?) {
        if reason == .oldDeviceUnavailable { pause() }
    }

    /// Cover for the lock screen and Control Centre.
    func setArtwork(_ image: UIImage, forTrack id: String) {
        artwork = (id, Self.mediaArtwork(image))
        updateNowPlayingInfo()
    }

    /// Built outside the main actor: the system calls the handler on its own queue.
    private nonisolated static func mediaArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
    #endif

    // MARK: timeline / scrobble

    private func emitTimeline(state: String) {
        guard let t = current else { return }
        onTimeline?(t.id, state, Int(currentTime * 1000), t.durationMs)
    }

    // MARK: system Now Playing

    private func updateNowPlayingInfo() {
        guard let t = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyAlbumTitle: t.album,
            MPMediaItemPropertyPlaybackDuration: Double(t.durationMs) / 1000.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        #if os(iOS)
        if let artwork, artwork.id == t.id { info[MPMediaItemPropertyArtwork] = artwork.image }
        #endif
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updateNowPlayingElapsed() {
        guard current != nil else { return }
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
        c.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in self?.togglePlayPause(); return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in self?.previous(); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: e.positionTime); return .success
        }
    }
}
