import Foundation
import AVFoundation
import Testing
@testable import Spectra

@MainActor
struct DownloadRulesTests {

    @Test func theTokenLeavesTheURLForAHeader() {
        let url = URL(string: "https://server:32400/library/parts/1/file.flac?X-Plex-Token=secret&download=1")!
        let request = DownloadManager.request(url, cellular: false)
        #expect(request.url?.absoluteString == "https://server:32400/library/parts/1/file.flac?download=1")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == "secret")
        #expect(!request.allowsCellularAccess)
    }

    @Test func filePathsAreSafeAndDistinctPerSong() {
        let a = DownloadManager.relativePath(artist: "AC/DC", album: "..", index: 3, title: "T", ratingKey: "7", ext: "flac")
        #expect(a == "AC_DC/Singles/03 T [7].flac")
        let b = DownloadManager.relativePath(artist: "AC/DC", album: "..", index: 3, title: "T", ratingKey: "8", ext: "flac")
        #expect(a != b)
    }

    @Test func collectionState() {
        func state(_ done: Set<String>, _ running: Set<String>) -> DownloadManager.State {
            DownloadManager.state(of: ["1", "2"], downloaded: done, inFlight: running)
        }
        #expect(state([], []) == .none)
        #expect(state(["1"], []) == .partial(1, 2))
        #expect(state(["1"], ["2"]) == .downloading(1, 2))
        #expect(state(["1", "2"], []) == .full)
    }
}

struct StorageOnIOSTests {

    @Test func downloadPathsSurviveAContainerMove() {
        let stored = AppDatabase.storedPath("/var/old/Library/a.flac", home: "/var/old")
        #expect(stored == "Library/a.flac")
        #expect(AppDatabase.resolvedPath(stored) == NSHomeDirectory() + "/Library/a.flac")
        #expect(AppDatabase.resolvedPath("/absolute/a.flac") == "/absolute/a.flac")
    }

    @Test func coverKeyIgnoresServerAddressAndToken() {
        let home = URL(string: "https://10.0.0.2:32400/photo/:/transcode?width=300&url=/t/1&X-Plex-Token=a")!
        let away = URL(string: "https://relay.example/photo/:/transcode?width=300&url=/t/1&X-Plex-Token=b")!
        let other = URL(string: "https://relay.example/photo/:/transcode?width=300&url=/t/2&X-Plex-Token=b")!
        #expect(ImageStore.key(home) == ImageStore.key(away))
        #expect(ImageStore.key(home) != ImageStore.key(other))
    }

    @Test func keychainItemsStayOnThisDevice() {
        Keychain.set("v", account: "test.accessibility")
        defer { Keychain.delete(account: "test.accessibility") }
        var out: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "eu.savethemall.spectra",
            kSecAttrAccount: "test.accessibility",
            kSecReturnAttributes: true,
        ] as CFDictionary, &out)
        #expect(status == errSecSuccess)
        let attributes = out as? [String: Any]
        #expect(attributes?[kSecAttrAccessible as String] as? String
                == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }
}

/// Phone calls and unplugged headphones, as the system reports them.
@MainActor
@Suite(.serialized)
struct AudioSessionTests {

    private func playing() -> AudioPlayer {
        let p = AudioPlayer.shared
        p.clearQueue()
        p.play(tracks: [PlayableTrack(id: "1", title: "t", artist: "a", album: "b",
                                      url: URL(fileURLWithPath: "/dev/null"), durationMs: 1000, artworkURL: nil)])
        return p
    }

    @Test func aCallPausesThenResumes() {
        let p = playing()
        p.interrupted(.began, shouldResume: false)
        #expect(!p.isPlaying)
        p.interrupted(.ended, shouldResume: true)
        #expect(p.isPlaying)
        p.clearQueue()
    }

    @Test func nothingResumesUnlessTheSystemAsks() {
        let p = playing()
        p.interrupted(.began, shouldResume: false)
        p.interrupted(.ended, shouldResume: false)
        #expect(!p.isPlaying)
        p.clearQueue()
    }

    @Test func unpluggingHeadphonesPauses() {
        let p = playing()
        p.routeChanged(.newDeviceAvailable)
        #expect(p.isPlaying)
        p.routeChanged(.oldDeviceUnavailable)
        #expect(!p.isPlaying)
        p.clearQueue()
    }
}

struct OfflineCoverTests {

    @Test func aCoverSeenOnlineIsFoundOffline() {
        let online = URL(string: "https://server:32400/photo/:/transcode?width=300&height=300&url=/thumb/1&X-Plex-Token=t")!
        #expect(ImageStore.offlineURL("/thumb/1", size: 300).map(ImageStore.key) == ImageStore.key(online))
    }
}
