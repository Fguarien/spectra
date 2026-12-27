import Foundation
import Testing
@testable import Spectra

/// Queue editing and transport on the real engine, fed with silent files.
@MainActor
@Suite(.serialized)
struct AudioPlayerQueueTests {

    /// One second of silence, so running the tests makes no sound.
    private static let silence: URL = {
        let rate = 8000, bytes = rate * 2
        var d = Data()
        func le<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: "RIFF".utf8); le(UInt32(36 + bytes)); d.append(contentsOf: "WAVEfmt ".utf8)
        le(UInt32(16)); le(UInt16(1)); le(UInt16(1)); le(UInt32(rate)); le(UInt32(rate * 2)); le(UInt16(2)); le(UInt16(16))
        d.append(contentsOf: "data".utf8); le(UInt32(bytes)); d.append(Data(count: bytes))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("spectra-test-silence.wav")
        try! d.write(to: url)
        return url
    }()

    private func player(_ ids: [String], startAt: Int = 0) -> AudioPlayer {
        let p = AudioPlayer.shared
        p.clearQueue()
        p.shuffle = false
        p.repeatMode = .off
        p.play(tracks: ids.map {
            PlayableTrack(id: $0, title: $0, artist: "a", album: "b", url: Self.silence,
                          durationMs: 1000, artworkURL: nil)
        }, startAt: startAt)
        return p
    }

    private func upcoming(_ p: AudioPlayer) -> [String] { p.upcoming.map { p.queue[$0].id } }

    @Test func upcomingFollowsTheStartingSong() {
        let p = player(["1", "2", "3", "4"], startAt: 1)
        #expect(p.current?.id == "2")
        #expect(upcoming(p) == ["3", "4"])
        p.clearQueue()
    }

    @Test func movingUpcomingSongsReordersWhatPlaysNext() {
        let p = player(["1", "2", "3", "4"])
        p.moveUpcoming(fromOffsets: [2], toOffset: 0)
        #expect(upcoming(p) == ["4", "2", "3"])
        p.next()
        #expect(p.current?.id == "4")
        p.clearQueue()
    }

    @Test func removingAnUpcomingSongKeepsTheCurrentOne() {
        let p = player(["1", "2", "3", "4"], startAt: 1)
        p.removeUpcoming(atOffsets: [0])
        #expect(p.current?.id == "2")
        #expect(upcoming(p) == ["4"])
        #expect(p.queue.map(\.id) == ["1", "2", "4"])
        p.clearQueue()
    }

    @Test func removingAPlayedSongKeepsTheCurrentOne() {
        let p = player(["1", "2", "3"], startAt: 2)
        p.remove(atQueueIndex: 0)
        #expect(p.current?.id == "3")
        p.clearQueue()
    }

    @Test func playNextComesBeforeTheRest() {
        let p = player(["1", "2", "3"])
        p.playNext(PlayableTrack(id: "9", title: "9", artist: "", album: "", url: Self.silence,
                                 durationMs: 1000, artworkURL: nil))
        #expect(upcoming(p) == ["9", "2", "3"])
        p.clearQueue()
    }

    @Test func shuffleKeepsTheCurrentSongAndEverySong() {
        let p = player(["1", "2", "3", "4", "5"], startAt: 2)
        p.shuffle = true
        #expect(p.current?.id == "3")
        #expect(upcoming(p).sorted() == ["1", "2", "4", "5"])
        p.shuffle = false
        #expect(upcoming(p) == ["4", "5"])
        p.clearQueue()
    }

    @Test func repeatCyclesThroughItsThreeModes() {
        let p = player(["1"])
        p.cycleRepeat(); #expect(p.repeatMode == .all)
        p.cycleRepeat(); #expect(p.repeatMode == .one)
        p.cycleRepeat(); #expect(p.repeatMode == .off)
        p.clearQueue()
    }

    @Test func rebaseChangesTheAddressAndKeepsTheSong() {
        let p = player(["1", "2"], startAt: 1)
        let other = FileManager.default.temporaryDirectory.appendingPathComponent("spectra-test-other.wav")
        try? FileManager.default.removeItem(at: other)
        try? FileManager.default.copyItem(at: Self.silence, to: other)
        p.pause()
        p.rebase { _ in other }
        #expect(p.current?.id == "2")
        #expect(p.current?.url == other)
        #expect(!p.isPlaying)
        p.clearQueue()
    }
}
