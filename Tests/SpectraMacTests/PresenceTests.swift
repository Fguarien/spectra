import XCTest
@testable import Spectra

@MainActor final class PresenceTests: XCTestCase {
    func testDockChoiceIsMadeOnceAtFirstLaunch() throws {
        for known in [false, true] {
            let suite = "presence-" + UUID().uuidString
            let d = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { d.removePersistentDomain(forName: suite) }
            Presence.settleDock(d, known: known)
            Presence.settleDock(d, known: true) // second launch: the app now has settings of its own
            XCTAssertEqual(d.bool(forKey: SocleApp.dockKey), known)
        }
    }
}
