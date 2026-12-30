import SwiftUI
import Network
import LocalAuthentication

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        DownloadManager.shared.backgroundCompletion = completionHandler
    }
}

/// UI state shared across screens (sheets that any row can open).
@MainActor
final class Screen: ObservableObject {
    @Published var showingPlayer = false
    @Published var adding: AddRequest?
    /// Track whose download is about to be removed (confirmed first).
    @Published var removing: PlexMetadata?
    @Published var tab: MainTab = .library

    struct AddRequest: Identifiable {
        let id = UUID()
        let tracks: [PlexMetadata]
    }
}

@main
struct SpectraApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel
    @StateObject private var screen = Screen()
    @ObservedObject private var theme = ThemeManager.shared
    @StateObject private var lock = AppLock()

    init() {
        #if DEBUG
        TestSupport.prepare()
        #endif
        _model = StateObject(wrappedValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if lock.locked { LockView(lock: lock) } else { RootView() }
            }
            .environmentObject(model)
            .environmentObject(screen)
            .tint(theme.accent.color)
            .preferredColorScheme(theme.appearance.colorScheme)
            .task {
                Launcher.shared.start(model)
                await lock.unlock()
            }
        }
    }
}

/// One-time start-up: the model, the lock-screen artwork and network watching.
@MainActor
final class Launcher {
    static let shared = Launcher()
    private var started = false
    private let monitor = NWPathMonitor()
    private var path: String?
    private var cancellables: [Any] = []

    func start(_ model: AppModel) {
        guard !started else { return }
        started = true
        model.bootstrap()
        watch(model)
        // Cover on the lock screen and in Control Centre.
        cancellables.append(AudioPlayer.shared.$currentIndex.combineLatest(AudioPlayer.shared.$queue)
            .map { index, queue in index.flatMap { queue.indices.contains($0) ? queue[$0] : nil } }
            .removeDuplicates()
            .sink { track in
                guard let track, let url = track.largeArtworkURL ?? track.artworkURL else { return }
                Task { @MainActor in
                    if let image = await ImageStore.shared.image(for: url) {
                        AudioPlayer.shared.setArtwork(image, forTrack: track.id)
                    }
                }
            })
        // Leaving or joining Wi-Fi changes which server address answers.
        monitor.pathUpdateHandler = { [weak self, weak model] p in
            let now = p.status == .satisfied
                ? p.availableInterfaces.map { "\($0.type)" }.joined(separator: ",") : "offline"
            Task { @MainActor in
                guard let self else { return }
                let before = self.path
                self.path = now
                if let before, before != now, now != "offline" { Journal.add("network changed: \(now)"); model?.reconnect() }
            }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    /// What goes into the log: states and codes, never a server, account or song name.
    private func watch(_ model: AppModel) {
        Journal.add("launch \(AboutView.version) (\(AboutView.build))")
        cancellables.append(model.$phase.map { phase in
            switch phase {
            case .signedOut: "signed out"
            case .linking: "sign-in started"
            case .loading: "connecting"
            case .ready: "connected"
            case .error: "connection failed"
            }
        }.removeDuplicates().sink { Journal.add($0) })
        cancellables.append(AudioPlayer.shared.$lastError.map { $0 != nil }.removeDuplicates()
            .sink { if $0 { Journal.add("playback error") } })
    }
}

/// Face ID (or the passcode) at launch.
@MainActor
final class AppLock: ObservableObject {
    @Published var locked: Bool
    private var asking = false

    init() {
        locked = UserDefaults.standard.object(forKey: "lock.enabled") as? Bool ?? true
        #if DEBUG
        if TestSupport.noLock { locked = false }
        #endif
    }

    func unlock() async {
        guard locked, !asking else { return }
        asking = true
        defer { asking = false }
        let context = LAContext()
        var error: NSError?
        // A phone without passcode has nothing to check against.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { locked = false; return }
        let reason = String(localized: "Unlock Spectra")
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true {
            locked = false
        }
    }
}

struct LockView: View {
    @ObservedObject var lock: AppLock

    var body: some View {
        ContentUnavailableView {
            Label("Spectra is locked", systemImage: "lock.fill")
        } actions: {
            Button("Unlock") { Task { await lock.unlock() } }
                .buttonStyle(.borderedProminent)
        }
    }
}
