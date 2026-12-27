import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var theme = ThemeManager.shared
    @AppStorage("lock.enabled") private var lock = true
    @AppStorage("downloads.cellular") private var cellular = false
    @State private var removing: Account?

    var body: some View {
        Form {
            Section("Accounts") {
                ConnectionBanner()
                ForEach(model.accounts) { account in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(account.id == model.activeAccountID && !model.serverName.isEmpty
                                 ? model.serverName : account.name)
                            Text(account.kind.label).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Sign out", role: .destructive) { removing = account }
                            .buttonStyle(.borderless)
                    }
                }
                Button { model.startLink() } label: { Label("Add a Plex account", systemImage: "plus") }
            }
            Section("Appearance") {
                Picker("Theme", selection: $theme.appearance) {
                    Text("Auto").tag(ThemeManager.Appearance.auto)
                    Text("Light").tag(ThemeManager.Appearance.light)
                    Text("Dark").tag(ThemeManager.Appearance.dark)
                }
                .pickerStyle(.segmented)
                Picker("Accent colour", selection: $theme.accent) {
                    ForEach(ThemeManager.Accent.allCases) { a in
                        Text(LocalizedStringKey(a.label)).tag(a)
                    }
                }
            }
            Section {
                Toggle("Require Face ID at launch", isOn: $lock)
                Toggle("Download over cellular", isOn: $cellular)
            }
            Section("Listening") {
                NavigationLink("Last.fm") { LastFMSettings() }
                NavigationLink("Radio ♥") { RadioSettings() }
            }
            Section {
                NavigationLink("Help") { HelpView() }
                LabeledContent("Version",
                               value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            } footer: {
                Text("Original code, MIT licence.")
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Sign out of this account?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing) { account in
            Button("Sign out", role: .destructive) {
                AudioPlayer.shared.clearQueue()
                model.removeAccount(account.id)
            }
        } message: { _ in
            Text("The access token and the local copy of its library are erased. Downloads stay on this device.")
        }
    }
}

struct LastFMSettings: View {
    @ObservedObject private var lastfm = LastFM.shared
    @State private var key = ""
    @State private var secret = ""
    @State private var removing = false

    var body: some View {
        Form {
            if lastfm.hasAPIKey {
                Section {
                    if let user = lastfm.username {
                        LabeledContent("Connected as", value: user)
                    } else {
                        Button("Connect Last.fm") { lastfm.connect() }
                    }
                    Toggle("Scrobble", isOn: $lastfm.enabled)
                    Toggle("Also scrobble Plex songs", isOn: $lastfm.scrobblePlex)
                    if lastfm.pendingCount > 0 {
                        LabeledContent("Waiting to be sent", value: "\(lastfm.pendingCount)")
                    }
                }
                Section {
                    Button("Disconnect or remove the key…", role: .destructive) { removing = true }
                }
            } else {
                Section {
                    TextField("API key", text: $key)
                    SecureField("Shared secret", text: $secret)
                    Button("Save") { lastfm.setAPIKey(key, secret: secret); key = ""; secret = "" }
                        .disabled(key.isEmpty || secret.isEmpty)
                } footer: {
                    Text("Create a key at last.fm/api. It is kept in the Keychain.")
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            }
            if let status = lastfm.status { Text(status).font(.footnote) }
        }
        .navigationTitle("Last.fm")
        .confirmationDialog("Disconnect Last.fm?", isPresented: $removing, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { lastfm.disconnect() }
            Button("Remove the API key", role: .destructive) { lastfm.removeAPIKey() }
        }
    }
}

struct RadioSettings: View {
    @ObservedObject private var radio = RadioBuilder.shared
    @State private var key = ""
    @State private var removing = false

    var body: some View {
        Form {
            Section {
                Picker("Songs per radio", selection: $radio.length) {
                    ForEach(RadioBuilder.lengths, id: \.self) { Text("\($0)").tag($0) }
                }
            }
            Section {
                TextField("Endpoint URL", text: $radio.llmEndpoint).keyboardType(.URL)
                TextField("Model", text: $radio.llmModel)
                if radio.hasKey {
                    Button("Remove the key", role: .destructive) { removing = true }
                } else {
                    SecureField("Key", text: $key)
                    Button("Save the key") { radio.setKey(key); key = "" }.disabled(key.isEmpty)
                }
            } header: {
                Text("Curation by a model (optional)")
            } footer: {
                Text("Any OpenAI-compatible chat-completions address, over HTTPS. Without it, radios follow the Last.fm order.")
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        }
        .navigationTitle("Radio ♥")
        .confirmationDialog("Remove the key?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove the key", role: .destructive) { radio.setKey("") }
        }
    }
}

struct HelpView: View {
    var body: some View {
        List {
            topic("Library", "The library is copied to this device and updated in the background: it stays browsable without a connection. Pull down to update it now.")
            topic("Playing", "Tap a song to play it. Swipe right to play it next. The bar above the tabs opens the full player; its list button shows what comes next, which you can reorder or trim.")
            topic("Offline", "Download albums, playlists or single songs. Transfers go on when the app is in the background. Songs in a format iPhone cannot read are downloaded as MP3.")
            topic("Favourites and Radio ♥", "A favourite song builds a radio from similar tracks when a Last.fm API key is set.")
            topic("Not on iPhone", "Local folders and YouTube Music exist only in the Mac app.")
        }
        .navigationTitle("Help")
    }

    private func topic(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        Section(title) { Text(text) }
    }
}
