import Foundation
import Testing
@testable import Spectra

struct PlexSignInTests {

    @Test func theSignInPageHasNoForwardURLAndEncodesOnce() {
        let url = PlexAuth().authURL(code: "abc123").absoluteString
        #expect(url.hasPrefix("https://app.plex.tv/auth#?clientID="))
        #expect(url.contains("&code=abc123"))
        #expect(url.contains("context%5Bdevice%5D%5Bproduct%5D=Spectra"))
        #expect(!url.contains("forwardUrl"))
    }

    @Test func ownServersComeBeforeSharedOnes() {
        func server(_ name: String, owned: Bool, provides: String = "server") -> PlexResource {
            PlexResource(name: name, clientIdentifier: name, provides: provides, owned: owned,
                         accessToken: nil, connections: [])
        }
        let order = PlexClient.servers([server("shared", owned: false), server("player", owned: true, provides: "player"),
                                        server("mine", owned: true)])
        #expect(order.map(\.name) == ["mine", "shared"])
    }

    @Test func localBeforeRemoteBeforeRelay() {
        func link(_ uri: String, local: Bool, relay: Bool) -> PlexConnection {
            PlexConnection(uri: uri.contains("://") ? uri : "https://" + uri, address: uri, port: 32400, local: local, relay: relay)
        }
        let order = PlexClient.ordered([link("relay", local: false, relay: true), link("remote", local: false, relay: false),
                                        link("http://10.0.0.4", local: true, relay: false), link("home", local: true, relay: false)])
        #expect(order.map(\.address) == ["home", "remote", "relay"], "an unencrypted address is never tried, even at home")
        #expect(PlexClient.ordered([link("http://127.0.0.1:32400", local: true, relay: false)]).count == 1, "this very machine stays allowed")
    }
}
