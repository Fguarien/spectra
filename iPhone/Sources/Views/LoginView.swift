import SwiftUI
import SafariServices

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

/// plex.tv shown inside the app: the sign-in resumes as soon as it is approved.
struct SafariPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct LoginView: View {
    @EnvironmentObject var model: AppModel

    private var linking: Bool { if case .linking = model.phase { return true }; return false }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "music.note.house.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("Spectra").font(.largeTitle.bold())
                Text("Your Plex music, on the go and offline.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                if linking {
                    ProgressView()
                    Text("Approve Spectra on the Plex page.")
                        .multilineTextAlignment(.center)
                    Button("Cancel", role: .cancel) { model.cancelLink() }
                } else {
                    Button { model.startLink() } label: {
                        Text("Sign in with Plex").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("signIn")
                }
                if case .error(let message) = model.phase {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
                Text("Spectra never sees your password: you sign in on plex.tv. The access token stays in this device's Keychain.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .sheet(item: $model.authPage) { url in SafariPage(url: url).ignoresSafeArea() }
    }
}
