#if DEBUG
import Foundation

/// Hooks for the UI tests, absent from Release builds: a fresh state, a token
/// for the local stand-in server, no lock.
enum TestSupport {
    static let env = ProcessInfo.processInfo.environment
    static var noLock: Bool { env["SPECTRA_TEST_NOLOCK"] == "1" }

    static func prepare() {
        guard env["SPECTRA_TEST_PLEX_TV"] != nil else { return }
        if env["SPECTRA_TEST_RESET"] == "1" {
            for account in AccountStore.shared.accounts { AccountStore.shared.remove(account.id) }
            if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.removeItem(at: support.appendingPathComponent("Spectra"))
        }
        if let token = env["SPECTRA_TEST_TOKEN"], AccountStore.shared.accounts.isEmpty {
            AccountStore.shared.add(Account(id: "test", kind: .plex, name: "Plex"), token: token)
        }
    }
}
#endif
