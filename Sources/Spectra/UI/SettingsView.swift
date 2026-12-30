import SwiftUI
import AppKit

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralTab().tabItem { Label(tr("Général"), systemImage: "gearshape") }
            DisplaySettings().tabItem { Label(tr("Appearance"), systemImage: "paintpalette") }
            LibrarySettings().tabItem { Label(tr("Library"), systemImage: "music.note.house") }
            RadioSettings().tabItem { Label(tr("Radio and Last.fm"), systemImage: "dot.radiowaves.left.and.right") }
            AboutTab().tabItem { Label(tr("À propos"), systemImage: "info.circle") }
        }
        .frame(width: 640, height: 560)
    }
}

struct DisplaySettings: View {
    @ObservedObject private var theme = ThemeManager.shared
    @AppStorage("notifyOnTrackChange") private var notifyOnTrackChange = true

    var body: some View {
        Form {
            Section(tr("Appearance")) {
                Picker(tr("Accent"), selection: $theme.accent) {
                    ForEach(ThemeManager.Accent.allCases) { a in
                        HStack { Circle().fill(a.color).frame(width: 12, height: 12); Text(fixed(a.label)) }.tag(a)
                    }
                }
                Picker(tr("Text Size"), selection: $theme.textSize) {
                    ForEach(ThemeManager.TextSize.allCases) { Text(fixed($0.label)).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section(tr("Notifications")) {
                Toggle(tr("Notify on track change"), isOn: $notifyOnTrackChange)
                Text(tr("Shows a notification with the track, artist and album when the song changes while Spectra is in the background."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct RadioSettings: View {
    @ObservedObject private var lastfm = LastFM.shared
    @ObservedObject private var radio = RadioBuilder.shared

    var body: some View {
        Form {
            Section(tr("Radio ♥")) {
                Picker(tr("Tracks per radio"), selection: $radio.length) {
                    ForEach(RadioBuilder.lengths, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                TextField(tr("LLM endpoint (optional)"), text: $radio.llmEndpoint,
                          prompt: Text("https://llm.example.com/v1/chat/completions"))
                if radio.endpointIsPlain {
                    Text(tr("Address refused: https is required, at home too.")).font(.caption).foregroundStyle(.red)
                }
                TextField(tr("Model"), text: $radio.llmModel, prompt: Text(tr("e.g. llama3.2")))
                Text(tr("Loving a track (♥) creates the playlist “Radio ♥ — <title>”: the loved track, then similar ones from Last.fm, optionally curated by a model behind any OpenAI-compatible endpoint, and found in your sources (Local, Plex, YouTube Music)."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(tr("Last.fm")) {
                if let user = lastfm.username {
                    HStack {
                        Label(tr("Scrobbling as \(user)"), systemImage: "dot.radiowaves.left.and.right")
                        Spacer()
                        Button(tr("Disconnect")) { lastfm.disconnect() }.buttonStyle(.borderless)
                    }
                } else {
                    Button(tr("Connect Last.fm…")) { lastfm.connect() }
                        .disabled(!lastfm.hasAPIKey)
                    if !lastfm.hasAPIKey {
                        Text(tr("No Last.fm API key installed yet.")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(tr("Scrobble plays"), isOn: $lastfm.enabled)
                Toggle(tr("Also scrobble Plex plays"), isOn: $lastfm.scrobblePlex)
                Text(tr("Leave off if your Plex account already scrobbles to Last.fm, to avoid duplicates. A track is scrobbled after half its length or 4 minutes of listening."))
                    .font(.caption).foregroundStyle(.secondary)
                if lastfm.pendingCount > 0 {
                    Text(tr("\(lastfm.pendingCount) scrobble(s) waiting to be sent.")).font(.caption)
                }
                if let s = lastfm.status { Text(s).font(.caption).foregroundStyle(.orange) }
            }
        }
        .formStyle(.grouped)
    }
}

struct LibrarySettings: View {
    @EnvironmentObject var model: AppModel
    @State private var storageRoot = Storage.root.path
    @ObservedObject private var catalog = CatalogStore.shared

    var body: some View {
        Form {
            Section(tr("Accounts")) {
                ForEach(model.accounts) { acc in
                    HStack(spacing: 10) {
                        Image(systemName: acc.kind.systemImage).foregroundStyle(.secondary).frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(acc.name)
                            Text(acc.id == model.activeAccountID ? tr("\(acc.kind.label) · active") : acc.kind.label)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if acc.id == model.activeAccountID {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                        } else {
                            Button(tr("Switch")) { model.switchAccount(acc.id) }.buttonStyle(.borderless)
                        }
                        Button(role: .destructive) { model.removeAccount(acc.id) } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                HStack {
                    Button(tr("Add Plex…")) { model.startLink() }
                    Button(tr("Add Local Folder…")) { model.promptAddLocalFolder() }
                    Button(tr("Add YouTube Music")) { model.promptAddYouTubeMusic() }
                }
                .buttonStyle(.bordered).controlSize(.small)
            }

            Section(tr("Library")) {
                ForEach(model.accounts) { acc in
                    LabeledContent {
                        if catalog.syncing.contains(acc.id) { ProgressView().controlSize(.small) }
                        else if let e = catalog.errors[acc.id] { Text(e).foregroundStyle(.red).lineLimit(2) }
                        else {
                            Text(tr("\(AppDatabase.shared.catalogCount(acc.id)) songs") + " · "
                                 + (AppDatabase.shared.catalogSyncedAt(acc.id)?.formatted(date: .abbreviated, time: .shortened) ?? tr("never")))
                        }
                    } label: { Label(acc.name, systemImage: acc.kind.systemImage) }
                }
                Button(tr("Refresh Library Now")) { model.refreshCatalog(force: true) }
                Text(tr("Every source is listed into the local database (backed up to the NAS with it) and re-listed when its copy is an hour old."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(tr("Storage")) {
                LabeledContent(tr("Folder")) {
                    HStack {
                        Text(storageRoot).textSelection(.enabled)
                        Button(tr("Choose…")) {
                            let p = NSOpenPanel()
                            p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
                            if p.runModal() == .OK, let url = p.url { Storage.root = url; storageRoot = url.path }
                        }
                    }
                }
                LabeledContent(tr("Status"), value: Storage.isAvailable ? tr("Mounted") : tr("Not mounted — downloads wait"))
                Text(tr("Downloads go to Music/<Artist>/<Album>/ with a cover.jpg; cover art cache and database backups live here too. The live database stays on this Mac (SQLite over SMB can corrupt); a consistent copy is saved hourly and on quit, 48 kept."))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(tr("Back Up Now")) { model.backupNow() }
                    Button(tr("Restore from Backup…")) { model.promptRestore() }
                }
                .buttonStyle(.bordered).controlSize(.small)
                if let msg = model.backupMessage { Text(msg).font(.caption).foregroundStyle(.secondary) }
            }

            Section(tr("Prism Import")) {
                if let msg = model.importMessage {
                    Text(msg).font(.callout).foregroundStyle(.secondary)
                }
                Button(tr("Import from Prism Items.db…")) { pickPrismDB() }
                Text(tr("Choose the Items.db pulled from Prism’s .imazingapp container. Ratings, play history, tags, similar artists and playlists are migrated."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func pickPrismDB() {
        let panel = NSOpenPanel()
        panel.message = tr("Choose the Prism Items.db exported from the .imazingapp")
        panel.allowsOtherFileTypes = true
        panel.canChooseFiles = true
        if panel.runModal() == .OK, let url = panel.url {
            model.runImport(prismDBPath: url.path)
        }
    }
}
