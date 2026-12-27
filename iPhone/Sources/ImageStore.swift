import UIKit
import SwiftUI
import CryptoKit

/// Cover art: memory + disk cache keyed without the token, so covers survive
/// offline and no URL carrying a secret is ever written down.
actor ImageStore {
    static let shared = ImageStore()

    private let memory = NSCache<NSString, UIImage>()
    private let session = URLSession(configuration: .ephemeral)
    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Covers", isDirectory: true)

    /// Server address and token vary; the path and the size identify a cover.
    nonisolated static func key(_ url: URL) -> String {
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        c?.queryItems?.removeAll { $0.name == "X-Plex-Token" }
        let id = "\(c?.path ?? url.path)?\(c?.query ?? "")"
        return SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Stands for a server cover while no server is connected: it has the same
    /// key, so a cover seen once is still drawn.
    nonisolated static func offlineURL(_ thumb: String?, size: Int) -> URL? {
        guard let thumb else { return nil }
        var c = URLComponents(string: "https://offline.invalid/photo/:/transcode")!
        c.queryItems = [.init(name: "width", value: String(size)), .init(name: "height", value: String(size)),
                        .init(name: "url", value: thumb)]
        return c.url
    }

    func data(for url: URL) async -> Data? {
        if url.isFileURL { return try? Data(contentsOf: url) }
        let file = folder.appendingPathComponent(Self.key(url))
        if let d = try? Data(contentsOf: file) { return d }
        guard let (d, resp) = try? await session.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200, UIImage(data: d) != nil else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? d.write(to: file)
        return d
    }

    func image(for url: URL) async -> UIImage? {
        let k = (url.isFileURL ? url.path : Self.key(url)) as NSString
        if let i = memory.object(forKey: k) { return i }
        guard let d = await data(for: url), let i = UIImage(data: d) else { return nil }
        memory.setObject(i, forKey: k)
        return i
    }
}

/// A square cover with a placeholder, decorative for VoiceOver.
struct Cover: View {
    let url: URL?
    var corner: CGFloat = 6
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemFill)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note").foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .task(id: url) {
                if let url { image = await ImageStore.shared.image(for: url) } else { image = nil }
            }
            .accessibilityHidden(true)
    }
}
