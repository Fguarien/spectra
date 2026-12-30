import Foundation

/// « Radio ♥ » — loving a track grows a Spectra-local playlist:
/// 1. Last.fm `track.getSimilar` gives ~50 candidates (free);
/// 2. optionally, a model behind any OpenAI-compatible endpoint (Settings →
///    Radio ♥: LiteLLM, Ollama, OpenAI…) drops duplicates / remixes / live
///    takes and orders the flow — if none is set, it fails or answers badly,
///    the raw Last.fm order is used instead;
/// 3. each pick is found in the user's sources (Local > Plex > YouTube Music);
/// 4. found tracks are appended, deduplicated, to the « Radio ♥ » playlist.
///
/// The endpoint key lives in the Keychain only. It arrives via a one-shot
/// provisioning file (see `importProvisioningFile`), imported then deleted —
/// best scoped to a single cheap model with a small budget.
@MainActor
final class RadioBuilder: ObservableObject {
    static let shared = RadioBuilder()
    static let playlistPrefix = "Radio ♥ — "
    static let lengths = [10, 30, 50]

    /// Tracks per radio (seed included): 10, 30 or 50 — Settings → Radio ♥.
    @Published var length: Int = {
        let v = UserDefaults.standard.integer(forKey: "radio.length")
        return RadioBuilder.lengths.contains(v) ? v : 30
    }() {
        didSet { UserDefaults.standard.set(length, forKey: "radio.length") }
    }

    @Published private(set) var status: String?
    weak var model: AppModel?

    /// OpenAI-compatible chat-completions URL, e.g.
    /// `http://localhost:4000/v1/chat/completions`. Empty = no LLM step.
    @Published var llmEndpoint: String = UserDefaults.standard.string(forKey: "radio.llmEndpoint") ?? "" {
        didSet { UserDefaults.standard.set(llmEndpoint, forKey: "radio.llmEndpoint") }
    }
    @Published var llmModel: String = UserDefaults.standard.string(forKey: "radio.llmModel") ?? "" {
        didSet { UserDefaults.standard.set(llmModel, forKey: "radio.llmModel") }
    }
    private let keyAccount = "litellm.key"

    func start() { importProvisioningFile() }

    var hasKey: Bool { Keychain.get(account: keyAccount) != nil }

    /// Typed in Settings on iOS; an empty value removes the key.
    func setKey(_ key: String) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty { Keychain.delete(account: keyAccount) } else { Keychain.set(key, account: keyAccount) }
        objectWillChange.send()
    }

    /// `Application Support/Spectra/litellm-provision.json` = {"key": "sk-…"}.
    private func importProvisioningFile() {
        let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Spectra/litellm-provision.json")
        guard let data = try? Data(contentsOf: file) else { return }
        defer { try? FileManager.default.removeItem(at: file) }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String],
           let key = obj["key"], key.hasPrefix("sk-") {
            Keychain.set(key, account: keyAccount)
        }
    }

    // MARK: entry point

    func grow(from seed: PlexMetadata) {
        Task { await build(seed: seed) }
    }

    private func build(seed: PlexMetadata) async {
        let artist = seed.grandparentTitle ?? ""
        guard !artist.isEmpty else { show(String(localized: "Radio ♥: no artist on “\(seed.title)”.")); return }
        show(String(localized: "Radio ♥: finding tracks like “\(seed.title)”…"), sticky: true)

        let target = length
        let maxPicks = target - 1                       // the seed opens the radio
        // Enough candidates for the LLM to choose from and for misses to resolve.
        let candidates = await LastFM.shared.similarTracks(artist: artist, title: seed.title,
                                                           limit: min(100, max(50, target * 2)))
        guard !candidates.isEmpty else { show(String(localized: "Radio ♥: Last.fm knows nothing similar to “\(seed.title)”.")); return }

        show(String(localized: "Radio ♥: picking the best of \(candidates.count)…"), sticky: true)
        // Ask for a few extra: some picks won't be found in any source.
        let wanted = min(candidates.count, maxPicks + max(3, maxPicks / 5))
        let order = await llmPicks(seed: "\(artist) — \(seed.title)", candidates: candidates, count: wanted)
            ?? Array(candidates.indices.prefix(wanted))
        let picks = order.filter { candidates.indices.contains($0) }.prefix(wanted).map { candidates[$0] }

        show(String(localized: "Radio ♥: finding \(picks.count) tracks in your sources…"), sticky: true)
        guard let model else { return }
        // At most 4 lookups at once: each may spawn a yt-dlp/ytmusicapi process.
        var found: [Int: PlexMetadata] = [:]
        await withTaskGroup(of: (Int, PlexMetadata?).self) { group in
            var next = 0
            func launch() {
                guard next < picks.count else { return }
                let i = next, p = picks[i]; next += 1
                group.addTask { (i, await model.findSong(artist: p.artist, title: p.title)) }
            }
            for _ in 0..<4 { launch() }
            for await (i, m) in group {
                if let m { found[i] = m }
                launch()
            }
        }
        let tracks = [seed] + found.keys.sorted().compactMap { found[$0] }.prefix(maxPicks)
        let name = Self.playlistPrefix + seed.title
        guard let id = AppDatabase.shared.playlistID(named: name, kind: "radio") else { return }
        let added = AppDatabase.shared.append(Array(tracks), toPlaylist: id)
        model.reloadLocalPlaylists()
        show(String(localized: "“\(name)”: \(added) track(s)") + (tracks.count < target ? String(localized: " — only \(tracks.count) of \(target) found") : ""))
    }

    private func show(_ s: String, sticky: Bool = false) {
        status = s
        guard !sticky else { return }
        Task {
            try? await Task.sleep(for: .seconds(8))
            if status == s { status = nil }
        }
    }

    // MARK: LLM curation

    /// Indices into `candidates`, best flow first; nil on any failure.
    private func llmPicks(seed: String, candidates: [LastFM.Similar], count maxPicks: Int) async -> [Int]? {
        guard let endpoint = URL(string: llmEndpoint.trimmingCharacters(in: .whitespaces)),
              !llmModel.isEmpty, let key = Keychain.get(account: keyAccount) else { return nil }
        guard Self.isEncrypted(endpoint) else { Journal.add("radio model: refused, the address is not https"); return nil }
        let list = candidates.enumerated().map { "\($0.offset). \($0.element.artist) — \($0.element.title)" }
            .joined(separator: "\n")
        let likes = AppDatabase.shared.recentLikes(limit: 10).joined(separator: "\n")
        let system = """
            You curate a personal radio playlist. Reply ONLY with JSON {"picks":[indices],"reason":"..."}. \
            Pick at most \(maxPicks) candidates, ordered so they flow well after the seed. \
            Exclude remixes, live versions, karaoke, instrumentals, sped-up/slowed versions, \
            and several versions of the same song. Prefer variety of artists.
            """
        let user = "Seed: \(seed)\n\nRecently loved:\n\(likes.isEmpty ? "(none)" : likes)\n\nCandidates:\n\(list)"
        let body: [String: Any] = [
            "model": llmModel, "temperature": 0.2,
            "response_format": ["type": "json_object"],
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
        ]
        var req = URLRequest(url: endpoint, timeoutInterval: 240)   // measured: 43 s cold (12 picks), 91 s for a 50-track radio
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let data: Data
        do {
            let (body, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { Journal.add("radio model: HTTP \(status)"); return nil }
            data = body
        } catch { Journal.add("radio model: error \((error as NSError).code)"); return nil }
        guard
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = ((json["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String
        else { return nil }
        return Self.parsePicks(content, count: candidates.count)
    }

    /// https everywhere, at home too; only a model on this very machine may answer over http.
    nonisolated static func isEncrypted(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return scheme == "https" || scheme == "http" && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(url.host?.lowercased() ?? "")
    }

    /// The typed address asks for http to another machine: say so under the field.
    var endpointIsPlain: Bool {
        let typed = llmEndpoint.trimmingCharacters(in: .whitespaces)
        return typed.lowercased().hasPrefix("http://") && URL(string: typed).map(Self.isEncrypted) != true
    }

    /// Tolerant parse: the JSON object may be wrapped in prose or a code fence.
    static func parsePicks(_ content: String, count: Int) -> [Int]? {
        guard let start = content.firstIndex(of: "{"), let end = content.lastIndex(of: "}"),
              let obj = try? JSONSerialization.jsonObject(with: Data(content[start...end].utf8)) as? [String: Any],
              let raw = obj["picks"] as? [Any] else { return nil }
        var seen = Set<Int>()
        let picks = raw.compactMap { ($0 as? Int) ?? Int("\($0)") }.filter { (0..<count).contains($0) && seen.insert($0).inserted }
        return picks.isEmpty ? nil : picks
    }
}
