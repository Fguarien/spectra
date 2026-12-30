import SwiftUI
import UIKit

// The iPhone and iPad side of the shared settings: language, help with search, About, log.
// Same rules as the Mac app (Sources/Spectra/UI/Socle.swift); here the keys are English, like the
// rest of the iPhone app. What is proper to Spectra is in SocleApp.swift.

/// Log to attach to a report: events, codes and numbers. No name, address or secret. Bounded.
enum Journal {
    static let limit = 256 * 1024
    static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(SocleApp.name)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("journal.log")
    }
    private static let lock = NSLock()

    static func add(_ event: String, to file: URL = url, limit: Int = limit) {
        lock.lock(); defer { lock.unlock() }
        var data = (try? Data(contentsOf: file)) ?? Data()
        data.append(Data("\(ISO8601DateFormatter().string(from: Date())) \(event)\n".utf8))
        if data.count > limit {
            data = Data(data.suffix(limit / 2))
            if let cut = data.firstIndex(of: 10) { data = Data(data[data.index(after: cut)...]) }
        }
        try? data.write(to: file, options: .atomic)
    }
}

/// iOS keeps the language of each app in its own settings.
struct LanguageRow: View {
    var body: some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        } label: {
            LabeledContent("Language") { Image(systemName: "arrow.up.forward.app") }
        }
        .foregroundStyle(.primary)
        .accessibilityIdentifier("language")
    }
}

/// Last section of the settings: help, about.
struct AboutSection: View {
    var body: some View {
        Section {
            NavigationLink { HelpView() } label: { Label("Help", systemImage: "questionmark.circle") }
                .accessibilityIdentifier("help")
            NavigationLink { AboutView() } label: { Label("About", systemImage: "info.circle") }
                .accessibilityIdentifier("about")
        }
    }
}

struct AboutView: View {
    static let contact = "contact@savethemall.eu"
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "" }

    static func mail(version: String) -> URL? {
        var link = URLComponents()
        link.scheme = "mailto"; link.path = contact
        link.queryItems = [URLQueryItem(name: "subject", value: "\(SocleApp.name) \(version)")]
        return link.url
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image("Logo").resizable().scaledToFit().frame(width: 88, height: 88)
                        .clipShape(.rect(cornerRadius: 20)).accessibilityHidden(true)
                    Text(verbatim: SocleApp.name).font(.title.bold())
                    Text("Version \(Self.version) (\(Self.build))").foregroundStyle(.secondary).textSelection(.enabled)
                    Text(SocleApp.tagline).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
            Section {
                if let mail = Self.mail(version: Self.version) {
                    Link(destination: mail) { Label("Write to \(Self.contact)", systemImage: "envelope") }
                }
                Link(destination: SocleApp.repository) {
                    Label("View the Code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                ShareLink(item: Journal.url) { Label("Export Log…", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("exportLog")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("The log holds events, error codes and numbers: no song, account or server name, no address, no token.")
                    Text("Original code, MIT licence.")
                }
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
        // An empty file cannot be shared.
        .onAppear { if !FileManager.default.fileExists(atPath: Journal.url.path) { Journal.add("journal opened") } }
    }
}

struct HelpTopic: Identifiable {
    let title: LocalizedStringResource
    let symbol: String
    let entries: [(name: LocalizedStringResource, text: LocalizedStringResource)]
    var id: String { title.key }
}

struct HelpView: View {
    @State private var search = ""

    private var topics: [HelpTopic] {
        guard !search.isEmpty else { return SocleApp.help }
        return SocleApp.help.compactMap { topic in
            let found = topic.entries.filter { entry in
                [topic.title, entry.name, entry.text].contains { String(localized: $0).localizedStandardContains(search) }
            }
            return found.isEmpty ? nil : HelpTopic(title: topic.title, symbol: topic.symbol, entries: found)
        }
    }

    var body: some View {
        List {
            if topics.isEmpty { Text("Nothing found for “\(search)”.").foregroundStyle(.secondary) }
            ForEach(topics) { topic in
                Section {
                    ForEach(topic.entries, id: \.name.key) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.name).font(.headline)
                            Text(entry.text).foregroundStyle(.secondary).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true) // List cut the last line of some texts
                        }
                    }
                } header: {
                    Label { Text(topic.title) } icon: { Image(systemName: topic.symbol) }
                }
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search Help"))
        .navigationTitle("\(SocleApp.name) Help")
        .navigationBarTitleDisplayMode(.inline)
    }
}
